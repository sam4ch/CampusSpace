import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_space/data/api_client.dart';
import 'package:campus_space/data/http_booking_repository.dart';
import 'package:campus_space/data/http_room_repository.dart';
import 'package:campus_space/data/result.dart';
import 'package:campus_space/models/booking.dart';
import 'package:campus_space/models/room.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> roomJson({int id = 1, bool favorite = false}) => {
  'id': id,
  'name': 'Аудитория $id',
  'building': 'Корпус 3',
  'floor': 3,
  'type': 'Учебная аудитория',
  'capacity': 30,
  'equipment': ['Проектор', 'Wi-Fi'],
  'description': 'Командная работа',
  'opensAt': '08:00',
  'closesAt': '20:00',
  'isFavorite': favorite,
};
Map<String, dynamic> bookingJson({String status = 'pending'}) => {
  'id': 7,
  'roomId': 1,
  'date': '2028-02-29',
  'startTime': '10:00',
  'endTime': '11:00',
  'participants': 12,
  'purpose': 'Защита проекта',
  'status': status,
};
http.Response reply(Object data, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);
ApiClient transport(Future<http.Response> Function(http.Request) handler) {
  final client = MockClient(handler);
  addTearDown(client.close);
  return ApiClient(
    'http://test.local/',
    client,
    tokenProvider: () => 'jwt',
    onUnauthorized: (_) async {},
  );
}

void main() {
  test('Page envelope requires integer metadata and an items array', () async {
    for (final change in [
      {'page': 1.0},
      {'limit': '100'},
      {'total': -1},
      {'items': null},
    ]) {
      final rooms = HttpRoomRepository(
        transport(
          (_) async => reply({
            'items': <Object>[],
            'page': 1,
            'limit': 100,
            'total': 0,
            ...change,
          }),
        ),
      );
      expect(await rooms.fetchAll(), isA<Err<List<Room>>>());
    }
  });
  test('Room JSON bridges numeric IDs, hours and read-only favorite flag', () {
    final raw = roomJson(favorite: true);
    final room = Room.fromJson(raw);
    expect(room.id, '1');
    expect(room.hours, '08:00–20:00');
    expect(room.isFavorite, isTrue);
    expect(
      room.toJson(),
      {...raw}..removeWhere((key, _) => ['id', 'isFavorite'].contains(key)),
    );
    expect(() => room.equipment.add('New'), throwsUnsupportedError);
  });
  for (final status in BookingStatus.values) {
    test('Booking ${status.name} JSON roundtrip keeps IDs/date/time', () {
      final raw = bookingJson(status: status.name);
      final booking = Booking.fromJson(raw);
      expect(booking.id, '7');
      expect(booking.roomId, '1');
      expect(booking.date, '29.02.2028');
      expect(booking.time, '10:00–11:00');
      expect(booking.toJson(), {...raw}..remove('id'));
    });
  }
  test('Malformed IDs, equipment, dates, intervals and statuses rejected', () {
    for (final change in [
      {'id': '1'},
      {'capacity': 3.5},
      {
        'equipment': [1],
      },
      {'isFavorite': 'true'},
    ]) {
      expect(
        () => Room.fromJson({...roomJson(), ...change}),
        throwsA(isA<TypeError>()),
      );
    }
    for (final change in [
      {'date': '2027-02-29'},
      {'date': '29.02.2028'},
      {'endTime': '09:00'},
      {'startTime': '25:00'},
      {'status': 'unknown'},
    ]) {
      expect(
        () => Booking.fromJson({...bookingJson(), ...change}),
        throwsFormatException,
      );
    }
  });
  test('Absent token makes no HTTP request', () async {
    final client = MockClient((_) async => throw StateError('Must not send'));
    addTearDown(client.close);
    final api = ApiClient(
      'http://test.local',
      client,
      tokenProvider: () => null,
      onUnauthorized: (_) async {},
    );
    expect(
      (await HttpRoomRepository(api).fetchAll() as Err).msg,
      ApiClient.expired,
    );
  });
  test('401 notifies session owner and clears the rejected token', () async {
    String? token = 'expired';
    var calls = 0;
    final client = MockClient((r) async {
      expect(r.headers['Authorization'], 'Bearer expired');
      return reply({
        'error': {'code': 'UNAUTHORIZED'},
      }, 401);
    });
    addTearDown(client.close);
    final api = ApiClient(
      'http://test.local',
      client,
      tokenProvider: () => token,
      onUnauthorized: (rejected) async {
        expect(rejected, 'expired');
        calls++;
        token = null;
      },
    );
    expect(
      (await HttpRoomRepository(api).fetchById('1') as Err).msg,
      ApiClient.expired,
    );
    expect(token, isNull);
    expect(calls, 1);
  });
  test('Late 401 cannot expire a newer session', () async {
    var token = 'old';
    final pending = Completer<http.Response>();
    final client = MockClient((_) => pending.future);
    addTearDown(client.close);
    final api = ApiClient(
      'http://test.local',
      client,
      tokenProvider: () => token,
      onUnauthorized: (_) async => fail('New session must survive'),
    );
    final result = HttpRoomRepository(api).fetchById('1');
    token = 'new';
    pending.complete(reply({}, 401));
    expect((await result as Err).msg, ApiClient.sessionChanged);
  });
  test(
    'HTML server error and invalid success JSON are handled separately',
    () async {
      final html = HttpRoomRepository(
        transport((_) async => http.Response('<html/>', 500)),
      );
      expect((await html.fetchById('1') as Err).msg, 'Ошибка сервера (500)');
      final bad = HttpRoomRepository(
        transport((_) async => http.Response('[]', 200)),
      );
      expect(
        (await bad.fetchById('1') as Err).msg,
        contains('неверный формат'),
      );
    },
  );
  for (final error in [
    const SocketException('offline'),
    http.ClientException('offline'),
  ]) {
    test('Repository transport handles ${error.runtimeType}', () async {
      final rooms = HttpRoomRepository(transport((_) async => throw error));
      expect(
        (await rooms.fetchById('1') as Err).msg,
        contains('Нет соединения'),
      );
    });
  }
  test('Repository timeout bounds response body wait', () async {
    final pending = Completer<http.Response>();
    final client = MockClient((_) => pending.future);
    addTearDown(client.close);
    final api = ApiClient(
      'http://test.local',
      client,
      tokenProvider: () => 'jwt',
      onUnauthorized: (_) async {},
      timeout: const Duration(milliseconds: 10),
    );
    expect(
      (await HttpRoomRepository(api).fetchById('1') as Err).msg,
      contains('Сервер не отвечает'),
    );
    pending.complete(reply(roomJson()));
  });
  test('fetchAll collects every page before returning to L4 models', () async {
    final visited = <int>[];
    final rooms = HttpRoomRepository(
      transport((r) async {
        final page = int.parse(r.url.queryParameters['page']!);
        visited.add(page);
        expect(r.url.queryParameters['limit'], '100');
        return reply({
          'items': page == 1
              ? [for (var i = 1; i <= 100; i++) roomJson(id: i)]
              : [roomJson(id: 101, favorite: true)],
          'page': page,
          'limit': 100,
          'total': 101,
        });
      }),
    );
    final result = await rooms.fetchAll() as Ok<List<Room>>;
    expect(result.value.length, 101);
    expect(result.value.last.isFavorite, isTrue);
    expect(visited, [1, 2]);
  });
  test(
    'Second page failure returns Err, not a partial successful list',
    () async {
      final rooms = HttpRoomRepository(
        transport(
          (r) async => r.url.queryParameters['page'] == '1'
              ? reply({
                  'items': [for (var i = 1; i <= 100; i++) roomJson(id: i)],
                  'page': 1,
                  'limit': 100,
                  'total': 101,
                })
              : reply({
                  'error': {'code': 'SERVER_ERROR'},
                }, 500),
        ),
      );
      expect(await rooms.fetchAll(), isA<Err<List<Room>>>());
    },
  );
  test(
    'Duplicate or empty pages cannot loop or silently truncate results',
    () async {
      for (final second in [
        <Object>[],
        [roomJson()],
      ]) {
        final rooms = HttpRoomRepository(
          transport((r) async {
            final page = int.parse(r.url.queryParameters['page']!);
            return reply({
              'items': page == 1
                  ? [for (var i = 1; i <= 100; i++) roomJson(id: i)]
                  : second,
              'page': page,
              'limit': 100,
              'total': 101,
            });
          }),
        );
        expect(await rooms.fetchAll(), isA<Err<List<Room>>>());
      }
    },
  );
  test(
    'Room create omits server fields and reads server-generated ID',
    () async {
      final rooms = HttpRoomRepository(
        transport((r) async {
          expect(r.method, 'POST');
          expect(r.url.path, '/rooms');
          final body = jsonDecode(r.body) as Map;
          expect(body.containsKey('id'), isFalse);
          expect(body.containsKey('isFavorite'), isFalse);
          return reply(roomJson(id: 99), 201);
        }),
      );
      expect(
        (await rooms.create(Room.fromJson(roomJson())) as Ok<Room>).value.id,
        '99',
      );
    },
  );
  test('Favorite toggle uses user endpoint, not admin room PUT', () async {
    final calls = <String>[];
    final rooms = HttpRoomRepository(
      transport((r) async {
        calls.add('${r.method} ${r.url.path}');
        return reply(roomJson(favorite: r.method == 'PUT'));
      }),
    );
    final result =
        await rooms.update(Room.fromJson(roomJson(favorite: true))) as Ok<Room>;
    expect(result.value.isFavorite, isTrue);
    expect(calls, ['GET /rooms/1', 'PUT /favorites/1']);
  });
  test(
    'Favorite removal accepts empty 204 and returns new projection',
    () async {
      final rooms = HttpRoomRepository(
        transport((r) async {
          if (r.method == 'GET') return reply(roomJson(favorite: true));
          expect(r.url.path, '/favorites/1');
          expect(r.method, 'DELETE');
          return http.Response('', 204);
        }),
      );
      expect(
        (await rooms.update(
          Room.fromJson(roomJson()),
        ) as Ok<Room>).value.isFavorite,
        isFalse,
      );
    },
  );
  test(
    'Metadata edit calls room PUT; combined metadata/favorite edit rejected',
    () async {
      final calls = <String>[];
      final edited = {...roomJson(), 'description': 'Новое описание'};
      final rooms = HttpRoomRepository(
        transport((r) async {
          calls.add(r.method);
          return reply(r.method == 'GET' ? roomJson() : edited);
        }),
      );
      expect(await rooms.update(Room.fromJson(edited)), isA<Ok<Room>>());
      expect(calls, ['GET', 'PUT']);
      calls.clear();
      expect(
        await rooms.update(Room.fromJson({...edited, 'isFavorite': true})),
        isA<Err<Room>>(),
      );
      expect(calls, ['GET']);
    },
  );
  test('Booking creation serializes display fields to API fields', () async {
    final bookings = HttpBookingRepository(
      transport((r) async {
        expect(r.method, 'POST');
        expect(r.url.path, '/bookings');
        expect(jsonDecode(r.body), {...bookingJson()}..remove('id'));
        return reply(bookingJson(), 201);
      }),
    );
    expect(
      (await bookings.create(
        Booking.fromJson(bookingJson()),
      ) as Ok<Booking>).value.date,
      '29.02.2028',
    );
  });
  test(
    'Booking cancellation sends only status, keeping historical date valid',
    () async {
      final bookings = HttpBookingRepository(
        transport((r) async {
          expect(r.method, 'PUT');
          expect(jsonDecode(r.body), {'status': 'cancelled'});
          return reply(bookingJson(status: 'cancelled'));
        }),
      );
      expect(
        (await bookings.update(
          Booking.fromJson(bookingJson(status: 'cancelled')),
        ) as Ok<Booking>).value.status,
        BookingStatus.cancelled,
      );
    },
  );
  test('Both DELETE methods handle 204 without decoding JSON', () async {
    final api = transport((_) async => http.Response('', 204));
    expect(await HttpRoomRepository(api).delete('1'), isA<Ok<void>>());
    expect(await HttpBookingRepository(api).delete('7'), isA<Ok<void>>());
  });
  test('Booking domain conflict is localized and not thrown', () async {
    final bookings = HttpBookingRepository(
      transport(
        (_) async => reply({
          'error': {'code': 'BOOKING_CONFLICT'},
        }, 409),
      ),
    );
    expect(
      (await bookings.create(Booking.fromJson(bookingJson())) as Err).msg,
      'Помещение уже занято в выбранное время',
    );
  });
  test(
    'Invalid draft JSON conversion produces Err before sending HTTP',
    () async {
      final bookings = HttpBookingRepository(
        transport((_) async => throw StateError('Must not send')),
      );
      final invalid = Booking.fromJson(bookingJson())
          .copyWith(date: '31.02.2028');
      expect(await bookings.create(invalid), isA<Err<Booking>>());
    },
  );
}
