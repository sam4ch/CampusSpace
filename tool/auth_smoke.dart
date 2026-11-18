// Exercise the actual Flutter AuthApi against a real, isolated Dart backend.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:campus_space/data/auth_api.dart';
import 'package:campus_space/data/result.dart';

Future<void> main() async {
  final root = File.fromUri(Platform.script).parent.parent;
  final serverRoot = '${root.path}/server';
  final run = Directory(
    '$serverRoot/.local/auth-smoke-${DateTime.now().microsecondsSinceEpoch}',
  )..createSync(recursive: true);
  final client = http.Client();
  Process? server;
  var passed = 0;
  void require(bool value, String label) {
    if (!value) throw StateError(label);
    stdout.writeln('PASS ${++passed}: $label');
  }

  try {
    final ready = Completer<String>();
    final process = await Process.start(
      Platform.resolvedExecutable,
      ['bin/server.dart'],
      workingDirectory: serverRoot,
      environment: {
        'DB_PATH': '${run.path}/app.db',
        'UPLOAD_DIR': '${run.path}/uploads',
        'PORT': '0',
        'JWT_SECRET': 'isolated-auth-test-secret',
        'DART_SUPPRESS_ANALYTICS': 'true',
        'PATH':
            '$serverRoot/.local${Platform.isWindows ? ';' : ':'}${Platform.environment['PATH'] ?? ''}',
      },
    );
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
    unawaited(
      process.exitCode.then((code) {
        if (!ready.isCompleted) {
          ready.completeError(StateError('Server exited: $code'));
        }
      }),
    );
    final api = AuthApi(
      await ready.future.timeout(const Duration(seconds: 20)),
      client,
    );
    final registration = await api.register(
      'samir@test.md',
      'Campus-123',
      'Самир',
      studyGroup: 'TI-235',
    );
    require(
      registration is Ok<AuthSession>,
      'Register creates a server account',
    );
    final session = (registration as Ok<AuthSession>).value;
    require(
      session.user.name == 'Самир' &&
          session.user.studyGroup == 'TI-235' &&
          session.token.isNotEmpty,
      'UTF-8 user and JWT parsed',
    );
    final duplicate = await api.register(
      'samir@test.md',
      'Campus-123',
      'Самир',
    );
    require(
      duplicate is Err &&
          (duplicate as Err).msg == 'Аккаунт с этим email уже существует',
      'Duplicate email translated',
    );
    final wrong = await api.login('samir@test.md', 'wrong123');
    require(
      wrong is Err && (wrong as Err).msg == 'Неверный email или пароль',
      'Wrong password rejected',
    );
    final login = await api.login('samir@test.md', 'Campus-123');
    require(login is Ok<AuthSession>, 'Login accepts registered credentials');
    final me = await api.me((login as Ok<AuthSession>).value.token);
    require(
      me is Ok<AuthUser?> &&
          me.value?.id == session.user.id &&
          me.value?.studyGroup == 'TI-235',
      'JWT authorizes GET /me',
    );
    final invalid = await api.me('invalid-token');
    require(
      invalid is Ok<AuthUser?> && invalid.value == null,
      'Invalid JWT yields session-expired result',
    );
    process.kill();
    await process.exitCode.timeout(const Duration(seconds: 10));
    server = null;
    final offline = await api.login('samir@test.md', 'Campus-123');
    require(
      offline is Err && (offline as Err).msg.contains('Нет соединения'),
      'Stopped server maps to connection error',
    );
    stdout.writeln('PASS $passed/8 real HTTP auth checks');
  } catch (error, stack) {
    stderr.writeln('FAIL $error\n$stack');
    exitCode = 1;
  } finally {
    client.close();
    final process = server;
    if (process != null) {
      process.kill();
      await process.exitCode.timeout(const Duration(seconds: 10));
    }
  }
}
