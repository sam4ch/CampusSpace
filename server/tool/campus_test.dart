// Real HTTP integration tests in an isolated SQLite database, no extra packages.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../conformance/bin/conformance.dart' as check;

Future<void> main() async {
  final root = File.fromUri(Platform.script).parent.parent;
  final run = Directory(
      '${root.path}/.local/campus-test-${DateTime.now().microsecondsSinceEpoch}')
    ..createSync(recursive: true);
  final environment = <String, String>{
    'DB_PATH': '${run.path}/app.db',
    'UPLOAD_DIR': '${run.path}/uploads',
    'PORT': '0',
    'JWT_SECRET': 'isolated-test-secret',
    'PATH':
        '${root.path}/.local${Platform.isWindows ? ';' : ':'}${Platform.environment['PATH'] ?? ''}',
    'DART_SUPPRESS_ANALYTICS': 'true',
  };
  Process? server;
  var base = '';
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  final results = <Map<String, Object?>>[];

  Future<void> stop() async {
    final process = server;
    if (process == null) return;
    process.kill();
    await process.exitCode.timeout(const Duration(seconds: 10));
    server = null;
  }

  Future<void> start() async {
    final ready = Completer<String>();
    final process = await Process.start(
        Platform.resolvedExecutable, ['bin/server.dart'],
        workingDirectory: root.path, environment: environment);
    server = process;
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (line.startsWith('Backend listening on ') && !ready.isCompleted) {
        ready.complete(line.substring('Backend listening on '.length));
      }
    });
    process.stderr.transform(utf8.decoder).listen(stderr.write);
    unawaited(process.exitCode.then((code) {
      if (!ready.isCompleted) {
        ready.completeError(StateError('Server exited before startup: $code'));
      }
    }));
    base = await ready.future.timeout(const Duration(seconds: 20));
  }

  Future<void> command(String file, [List<String> args = const []]) async {
    final result = await Process.run(
        Platform.resolvedExecutable, [file, ...args],
        workingDirectory: root.path, environment: environment);
    check.require(result.exitCode == 0, '$file failed: ${result.stderr}');
  }

  Future<check.Reply> send(String method, String path,
      {String? token, Object? body}) async {
    return (() async {
      final request = await client.openUrl(method, Uri.parse('$base$path'));
      if (token != null) request.headers.set('Authorization', 'Bearer $token');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      final response = await request.close();
      final bytes = await response.fold<List<int>>([], (a, b) => a..addAll(b));
      final headers = <String, String>{};
      response.headers
          .forEach((key, values) => headers[key] = values.join(','));
      return check.Reply(response.statusCode, headers, bytes);
    })()
        .timeout(const Duration(seconds: 10));
  }

  Future<void> test(String name, Future<void> Function() action) async {
    try {
      await action();
      results.add({'name': name, 'passed': true});
      stdout.writeln('PASS ${results.length.toString().padLeft(2, '0')} $name');
    } catch (e) {
      results.add({'name': name, 'passed': false, 'error': '$e'});
      rethrow;
    }
  }

  var token = '', other = '', admin = '';
  var roomId = 0, bookingId = 0, adjacentId = 0;
  Map<String, dynamic> roomBody = {
    'name': 'Тестовая аудитория 100%',
    'building': 'Корпус 9',
    'floor': 2,
    'type': 'Лаборатория',
    'capacity': 20,
    'equipment': ['Wi-Fi', 'Проектор'],
    'description': 'Проверка реального REST API',
    'opensAt': '08:00',
    'closesAt': '20:00',
  };
  final tomorrow = DateTime.now()
      .add(const Duration(days: 2))
      .toIso8601String()
      .substring(0, 10);
  Map<String, dynamic> draft() => {
        'roomId': roomId,
        'date': tomorrow,
        'startTime': '10:00',
        'endTime': '11:00',
        'participants': 12,
        'purpose': 'Защита проекта'
      };

  try {
    await start();
    await test('All CampusSpace routes require JWT', () async {
      for (final route in [
        '/rooms',
        '/bookings',
        '/favorites',
        '/admin/bookings',
        '/rooms/1/availability?date=$tomorrow'
      ]) {
        check.error(await send('GET', route), 401, 'UNAUTHORIZED');
      }
    });
    await test('Register two students and administrator candidate', () async {
      Future<String> register(String email) async => check.jsonObject(
          await send('POST', '/auth/register', body: {
            'email': email,
            'password': 'Campus-123',
            'name': 'API tester',
            'role': 'admin'
          }),
          201)['token'] as String;
      token = await register('student@test.md');
      other = await register('other@test.md');
      admin = await register('manager@test.md');
    });
    await test('Registration cannot grant administrator rights', () async {
      check.error(await send('POST', '/rooms', token: admin, body: roomBody),
          403, 'FORBIDDEN');
      await command('tool/grant_admin.dart', ['manager@test.md']);
    });
    await test('Seed is repeatable: exactly 24 rooms', () async {
      await command('tool/seed.dart');
      await command('tool/seed.dart');
      check.require(
          check
                  .page(await send('GET', '/rooms', token: token), 1, 20, 24)
                  .length ==
              20,
          'First page length');
    });
    await test('Room pagination, ordering and normalization', () async {
      final first =
          check.page(await send('GET', '/rooms', token: token), 1, 20, 24);
      final second = check.page(
          await send('GET', '/rooms?page=2', token: token), 2, 20, 24);
      check.require(second.length == 4 && first.last['id'] < second.first['id'],
          'Page overlap');
      check.page(await send('GET', '/rooms?page=-1&limit=1000', token: token),
          1, 100, 24);
    });
    await test('Only administrator can create rooms', () async {
      check.error(await send('POST', '/rooms', token: token, body: roomBody),
          403, 'FORBIDDEN');
      final room = check.jsonObject(
          await send('POST', '/rooms', token: admin, body: roomBody), 201);
      roomId = room['id'] as int;
      check.require(
          room['capacity'] == 20 &&
              room['equipment'].length == 2 &&
              room['isFavorite'] == false,
          'Room JSON');
    });
    await test('Room validation rejects capacity, hours and equipment',
        () async {
      for (final change in [
        {'capacity': 0},
        {'floor': '2'},
        {
          'equipment': [1]
        },
        {'closesAt': '07:00'},
        {'name': ' '}
      ]) {
        check.error(
            await send('POST', '/rooms',
                token: admin, body: {...roomBody, ...change}),
            400,
            'VALIDATION_ERROR');
      }
    });
    await test('Room search handles Cyrillic and literal percent', () async {
      for (final term in ['Тестовая', '100%']) {
        final rows = check.page(
            await send('GET', '/rooms?search=${Uri.encodeQueryComponent(term)}',
                token: token),
            1,
            20,
            1);
        check.require(rows.single['id'] == roomId, 'Search target');
      }
      check.page(await send('GET', '/rooms?search=nonexistent', token: token),
          1, 20, 0);
    });
    await test('Room get and missing ID return correct status', () async {
      check.require(
          check.jsonObject(await send('GET', '/rooms/$roomId', token: token),
                  200)['name'] ==
              roomBody['name'],
          'Room get');
      for (final id in ['missing', '999999']) {
        check.error(
            await send('GET', '/rooms/$id', token: token), 404, 'NOT_FOUND');
      }
    });
    await test('Room edit is persisted and restricted', () async {
      roomBody = {...roomBody, 'description': 'Обновлённое описание'};
      check.error(
          await send('PUT', '/rooms/$roomId', token: token, body: roomBody),
          403,
          'FORBIDDEN');
      check.jsonObject(
          await send('PUT', '/rooms/$roomId', token: admin, body: roomBody),
          200);
      check.require(
          check.jsonObject(await send('GET', '/rooms/$roomId', token: other),
                  200)['description'] ==
              roomBody['description'],
          'Room update not persisted');
    });
    await test('Favorites PUT is idempotent', () async {
      for (var i = 0; i < 2; i++) {
        check.require(
            check.jsonObject(
                    await send('PUT', '/favorites/$roomId', token: token),
                    200)['isFavorite'] ==
                true,
            'Favorite flag');
      }
      check.require(
          check
                  .page(await send('GET', '/favorites', token: token), 1, 20, 1)
                  .length ==
              1,
          'Duplicate favorites');
    });
    await test('Favorites are private and projected in room JSON', () async {
      check.page(await send('GET', '/favorites', token: other), 1, 20, 0);
      check.require(
          check.jsonObject(await send('GET', '/rooms/$roomId', token: token),
                  200)['isFavorite'] ==
              true,
          'Missing own favorite');
      check.require(
          check.jsonObject(await send('GET', '/rooms/$roomId', token: other),
                  200)['isFavorite'] ==
              false,
          'Favorite leaked');
      check.error(await send('DELETE', '/favorites/$roomId', token: other), 404,
          'NOT_FOUND');
    });
    await test('Favorite pagination, search and missing room', () async {
      check.page(
          await send('GET',
              '/favorites?limit=1&search=${Uri.encodeQueryComponent('Тестовая')}',
              token: token),
          1,
          1,
          1);
      check.page(await send('GET', '/favorites?page=2&limit=1', token: token),
          2, 1, 1);
      check.error(await send('PUT', '/favorites/999999', token: token), 404,
          'NOT_FOUND');
    });
    await test('Booking creation is pending; server owns userId', () async {
      final b = check.jsonObject(
          await send('POST', '/bookings',
              token: token, body: {...draft(), 'userId': 999}),
          201);
      bookingId = b['id'] as int;
      check.require(
          b['status'] == 'pending' && b['roomId'] == roomId, 'Booking JSON');
      check.jsonObject(
          await send('GET', '/bookings/$bookingId', token: token), 200);
    });
    await test('Booking validation rejects invalid calendar/time/capacity',
        () async {
      for (final change in [
        {'date': '2027-02-30'},
        {'date': '2020-01-01'},
        {'startTime': '07:00'},
        {'endTime': '25:00'},
        {'endTime': '09:00'},
        {'participants': 21},
        {'participants': 1.5},
        {'purpose': ' '},
        {'status': 'approved'}
      ]) {
        check.error(
            await send('POST', '/bookings',
                token: token, body: {...draft(), ...change}),
            400,
            'VALIDATION_ERROR');
      }
      check.error(
          await send('POST', '/bookings',
              token: token, body: {...draft(), 'roomId': 999999}),
          404,
          'NOT_FOUND');
    });
    await test('Overlapping bookings rejected across users', () async {
      check.error(
          await send('POST', '/bookings',
              token: other,
              body: {...draft(), 'startTime': '10:30', 'endTime': '11:30'}),
          409,
          'BOOKING_CONFLICT');
    });
    await test('Adjacent intervals accepted', () async {
      adjacentId = check.jsonObject(
          await send('POST', '/bookings',
              token: other,
              body: {...draft(), 'startTime': '11:00', 'endTime': '12:00'}),
          201)['id'] as int;
    });
    await test('Private bookings do not leak through CRUD', () async {
      for (final method in ['GET', 'PUT', 'DELETE']) {
        check.error(
            await send(method, '/bookings/$bookingId',
                token: other, body: method == 'PUT' ? draft() : null),
            404,
            'NOT_FOUND');
      }
      check.page(await send('GET', '/bookings', token: token), 1, 20, 1);
      check.error(
          await send('GET', '/admin/bookings', token: token), 403, 'FORBIDDEN');
      check.page(
          await send('GET', '/admin/bookings?limit=1', token: admin), 1, 1, 2);
    });
    await test('Booking search and pagination stay scoped to owner', () async {
      check.page(
          await send(
              'GET', '/bookings?search=${Uri.encodeQueryComponent('Защита')}',
              token: token),
          1,
          20,
          1);
      check.page(
          await send('GET', '/bookings?page=2&limit=1', token: token), 2, 1, 1);
      check.page(
          await send('GET', '/bookings?search=nonexistent', token: token),
          1,
          20,
          0);
    });
    await test('Availability exposes intervals without personal data',
        () async {
      final availability = check.jsonObject(
          await send('GET', '/rooms/$roomId/availability?date=$tomorrow',
              token: other),
          200);
      final intervals = availability['intervals'] as List;
      check.require(
          intervals.length == 2 &&
              intervals.every((i) => (i as Map)
                  .keys
                  .toSet()
                  .difference({'startTime', 'endTime'}).isEmpty),
          'Availability privacy');
      check.error(
          await send('GET', '/rooms/$roomId/availability?date=bad',
              token: token),
          400,
          'VALIDATION_ERROR');
    });
    await test('Pending booking edits persist and exclude self from overlap',
        () async {
      check.jsonObject(
          await send('PUT', '/bookings/$bookingId',
              token: token, body: {...draft(), 'purpose': 'Изменённая цель'}),
          200);
      check.require(
          check.jsonObject(
                  await send('GET', '/bookings/$bookingId', token: token),
                  200)['purpose'] ==
              'Изменённая цель',
          'Booking update');
      check.error(
          await send('PUT', '/bookings/$bookingId',
              token: token, body: {...draft(), 'endTime': '11:30'}),
          409,
          'BOOKING_CONFLICT');
      check.require(
          check.jsonObject(
                  await send('GET', '/bookings/$bookingId', token: token),
                  200)['endTime'] ==
              '11:00',
          'Failed edit changed booking');
    });
    await test('Active bookings protect room capacity/hours/deletion',
        () async {
      for (final change in [
        {'capacity': 5},
        {'opensAt': '10:30'},
        {'closesAt': '11:30'}
      ]) {
        check.error(
            await send('PUT', '/rooms/$roomId',
                token: admin, body: {...roomBody, ...change}),
            409,
            'ROOM_IN_USE');
      }
      check.error(await send('DELETE', '/rooms/$roomId', token: admin), 409,
          'ROOM_IN_USE');
      check.error(await send('DELETE', '/bookings/$bookingId', token: token),
          409, 'BOOKING_ACTIVE');
    });
    await test('Only administrator approves, edits then lock', () async {
      check.error(
          await send('PUT', '/bookings/$bookingId/status',
              token: token, body: {'status': 'approved'}),
          403,
          'FORBIDDEN');
      check.require(
          check.jsonObject(
                  await send('PUT', '/bookings/$bookingId/status',
                      token: admin, body: {'status': 'approved'}),
                  200)['status'] ==
              'approved',
          'Approval');
      check.error(
          await send('PUT', '/bookings/$bookingId',
              token: token, body: draft()),
          409,
          'INVALID_STATUS');
      check.error(
          await send('PUT', '/bookings/$bookingId/status',
              token: admin, body: {'status': 'completed'}),
          409,
          'INVALID_STATUS');
    });
    await test('Cancellation releases interval and prevents reactivation',
        () async {
      check.jsonObject(
          await send('PUT', '/bookings/$bookingId',
              token: token, body: {'status': 'cancelled'}),
          200);
      check.error(
          await send('PUT', '/bookings/$bookingId/status',
              token: admin, body: {'status': 'approved'}),
          409,
          'INVALID_STATUS');
      final b = check.jsonObject(
          await send('POST', '/bookings', token: token, body: draft()), 201);
      final newId = b['id'];
      check.jsonObject(
          await send('PUT', '/bookings/$newId/status',
              token: admin, body: {'status': 'rejected'}),
          200);
    });
    await test('Booking delete returns empty 204, repeated delete is 404',
        () async {
      final r = await send('DELETE', '/bookings/$bookingId', token: token);
      check.status(r, 204);
      check.require(r.bytes.isEmpty, '204 body');
      check.error(await send('DELETE', '/bookings/$bookingId', token: token),
          404, 'NOT_FOUND');
    });
    await test('Simultaneous overlapping requests yield one success', () async {
      final responses = await Future.wait([
        for (final who in [token, other])
          send('POST', '/bookings',
              token: who,
              body: {...draft(), 'startTime': '14:00', 'endTime': '15:00'}),
      ]);
      check.require(
          responses.where((r) => r.status == 201).length == 1 &&
              responses.where((r) => r.status == 409).length == 1,
          'Double booking race');
    });
    await test('SQLite and JWT session survive a server restart', () async {
      await stop();
      await start();
      check.jsonObject(await send('GET', '/me', token: token), 200);
      check.require(
          check.jsonObject(
                  await send('GET', '/bookings/$adjacentId', token: other),
                  200)['status'] ==
              'pending',
          'Booking persistence');
      check.require(
          check.jsonObject(await send('GET', '/rooms/$roomId', token: token),
                  200)['isFavorite'] ==
              true,
          'Favorite persistence');
      check.require(
          check.jsonObject(await send('GET', '/rooms/$roomId', token: token),
                  200)['description'] ==
              roomBody['description'],
          'Room persistence');
    });
    await test('Favorite delete returns 204 and updates room flag', () async {
      final r = await send('DELETE', '/favorites/$roomId', token: token);
      check.status(r, 204);
      check.require(r.bytes.isEmpty, '204 body');
      check.error(await send('DELETE', '/favorites/$roomId', token: token), 404,
          'NOT_FOUND');
      check.require(
          check.jsonObject(await send('GET', '/rooms/$roomId', token: token),
                  200)['isFavorite'] ==
              false,
          'Stale favorite flag');
    });
    await test('Room delete cascades favorites but preserves booking history',
        () async {
      final spare = check.jsonObject(
          await send('POST', '/rooms', token: admin, body: roomBody),
          201)['id'];
      check.jsonObject(
          await send('PUT', '/favorites/$spare', token: token), 200);
      check.error(await send('DELETE', '/rooms/$spare', token: token), 403,
          'FORBIDDEN');
      check.status(await send('DELETE', '/rooms/$spare', token: admin), 204);
      check.page(await send('GET', '/favorites', token: token), 1, 20, 0);
      check.error(
          await send('GET', '/rooms/$spare', token: token), 404, 'NOT_FOUND');
      check.error(
          await send('PUT', '/rooms/$spare', token: admin, body: roomBody),
          404,
          'NOT_FOUND');
      check.error(await send('DELETE', '/rooms/$spare', token: admin), 404,
          'NOT_FOUND');
      check.error(await send('DELETE', '/rooms/$roomId', token: admin), 409,
          'ROOM_IN_USE');
    });
    await test('Original custom base contract still passes 37/37', () async {
      final result = await Process.run(
          Platform.resolvedExecutable,
          [
            '../conformance/bin/conformance.dart',
            '--base-url',
            base,
            '--json-output',
            '${run.path}/base-results.json'
          ],
          workingDirectory: root.path,
          environment: environment);
      check.require(result.exitCode == 0,
          'Base suite failed: ${result.stdout}\n${result.stderr}');
    });
    stdout.writeln(
        'PASS ${results.length}/${results.length} CampusSpace scenarios; base API 37/37.');
  } catch (e, stack) {
    stderr.writeln('FAIL $e\n$stack');
    exitCode = 1;
  } finally {
    client.close(force: true);
    await stop();
    File('${run.path}/results.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
      'suite': 'CampusSpace entities',
      'officialCourseSuite': false,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'passed': results.where((r) => r['passed'] == true).length,
      'total': results.length,
      'results': results
    }));
    stdout.writeln('Results: ${run.path}/results.json');
  }
}
