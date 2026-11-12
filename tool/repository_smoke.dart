import 'dart:io';

import 'package:campus_space/data/api_client.dart';
import 'package:campus_space/data/auth_api.dart';
import 'package:campus_space/data/booking_repository.dart';
import 'package:campus_space/data/http_booking_repository.dart';
import 'package:campus_space/data/http_room_repository.dart';
import 'package:campus_space/data/result.dart';
import 'package:campus_space/data/room_repository.dart';
import 'package:campus_space/models/booking.dart';
import 'package:campus_space/models/room.dart';
import 'package:http/http.dart' as http;

import 'support/test_backend.dart';

T value<T>(Result<T> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final msg) => throw StateError(msg),
};

Future<void> main() async {
  final client = http.Client();
  TestBackend? server;
  var passed = 0;
  void check(bool condition, String label) {
    if (!condition) throw StateError(label);
    stdout.writeln('PASS ${++passed}: $label');
  }

  try {
    final backend = await TestBackend.start(
      File.fromUri(Platform.script).parent.parent.path,
    );
    server = backend;
    final auth = AuthApi(backend.baseUrl, client);
    String? token = value(
      await auth.register('student@test.md', 'Campus-123', 'Самир'),
    ).token;
    final adminToken = value(
      await auth.register('admin@test.md', 'Manager-123', 'Manager'),
    ).token;
    await backend.command('tool/grant_admin.dart', ['admin@test.md']);
    await backend.command('tool/seed.dart');
    var invalidated = false;
    final studentApi = ApiClient(
      backend.baseUrl,
      client,
      tokenProvider: () => token,
      onUnauthorized: (rejected) async {
        if (token == rejected) {
          token = null;
          invalidated = true;
        }
      },
    );
    final adminApi = ApiClient(
      backend.baseUrl,
      client,
      tokenProvider: () => adminToken,
      onUnauthorized: (_) async {},
    );
    // These variables use the unchanged L4 interfaces, not concrete signatures.
    final RoomRepository rooms = HttpRoomRepository(studentApi);
    final pages = HttpRoomRepository(studentApi);
    check(value(await pages.fetchPage()).items.length == 20, 'First catalogue page contains 20 rooms');
    check(value(await pages.fetchPage(page: 2)).items.length == 4, 'Second catalogue page contains remaining 4 rooms');
    final filtered = value(await pages.fetchPage(search: 'Лаборатория', lab: true, small: true, projector: true));
    check(filtered.total == 2 && filtered.items.length == 2, 'Search and combined filters run on server before pagination');
    final RoomRepository adminRooms = HttpRoomRepository(adminApi);
    final BookingRepository bookings = HttpBookingRepository(studentApi);
    check(
      value(await rooms.fetchAll()).length == 24,
      'All 24 seeded rooms available through L4 fetchAll',
    );

    const draft = Room(
      id: '',
      name: 'Защита HTTP',
      building: 'Корпус 3',
      floor: 3,
      type: 'Аудитория',
      capacity: 30,
      equipment: ['Проектор'],
      description: 'Серверные данные',
      hours: '08:00–20:00',
    );
    final room = value(await adminRooms.create(draft));
    check(
      int.tryParse(room.id) != null && room.hours == '08:00–20:00',
      'Admin creates room, numeric ID adapted to String',
    );
    check(
      await rooms.create(draft) is Err<Room>,
      'Student cannot modify shared catalogue',
    );
    check(
      value(await rooms.fetchById(room.id)).name == draft.name,
      'Room detail parsed as UTF-8',
    );
    final favorite = value(await rooms.update(room.copyWith(isFavorite: true)));
    check(
      favorite.isFavorite &&
          value(await rooms.fetchAll())
              .singleWhere((r) => r.id == room.id)
              .isFavorite,
      'Favorite survives a fresh server read',
    );
    check(
      !value(await adminRooms.fetchById(room.id)).isFavorite,
      'Favorite does not leak to another account',
    );
    check(
      !value(await rooms.update(favorite.copyWith(isFavorite: false)))
          .isFavorite,
      'Favorite DELETE handles empty 204',
    );
    final edited = Room(
      id: room.id,
      name: room.name,
      building: room.building,
      floor: room.floor,
      type: room.type,
      capacity: room.capacity,
      equipment: room.equipment,
      description: 'Описание изменено',
      hours: room.hours,
    );
    check(
      value(await adminRooms.update(edited)).description == edited.description,
      'Metadata update uses admin room endpoint',
    );

    final day = DateTime.now().add(const Duration(days: 2));
    final date =
        '${day.day.toString().padLeft(2, '0')}.${day.month.toString().padLeft(2, '0')}.${day.year}';
    final booking = value(
      await bookings.create(
        Booking(
          id: '',
          roomId: room.id,
          date: date,
          time: '10:00–11:00',
          participants: 12,
          purpose: 'Защита проекта',
          status: BookingStatus.pending,
        ),
      ),
    );
    check(
      booking.date == date &&
          booking.status == BookingStatus.pending &&
          booking.roomId == room.id,
      'Booking creation roundtrips display date and time',
    );
    check(
      value(await bookings.fetchById(booking.id)).purpose == 'Защита проекта',
      'Booking detail parsed',
    );
    check(
      value(await bookings.fetchAll()).single.id == booking.id,
      'Booking list uses owner-scoped endpoint',
    );
    check(
      await HttpBookingRepository(adminApi).fetchById(booking.id)
          is Err<Booking>,
      'Foreign booking is hidden',
    );
    final conflict = await bookings.create(booking.copyWith(id: ''));
    check(
      conflict is Err && (conflict as Err).msg.contains('уже занято'),
      'Overlap translated to a domain message',
    );
    check(
      await bookings.delete(booking.id) is Err<void>,
      'Active booking cannot be silently deleted',
    );
    check(
      value(
            await bookings.update(
              booking.copyWith(status: BookingStatus.cancelled),
            ),
          ).status ==
          BookingStatus.cancelled,
      'Cancellation sends status-only payload',
    );
    check(
      await bookings.delete(booking.id) is Ok<void>,
      'Booking DELETE 204 accepted',
    );
    check(
      await bookings.fetchById(booking.id) is Err<Booking>,
      'Deleted booking returns an error value',
    );
    check(
      await adminRooms.delete(room.id) is Ok<void>,
      'Room DELETE 204 accepted after clearing history',
    );
    token = 'invalid-token';
    check(
      await rooms.fetchAll() is Err<List<Room>> && token == null && invalidated,
      '401 invalidates the rejected session through callback',
    );
    token = adminToken;
    await backend.stop();
    final offline = await rooms.fetchAll();
    check(
      offline is Err && (offline as Err).msg.contains('Нет соединения'),
      'Stopped backend returns network Err',
    );
    stdout.writeln('PASS $passed/23 real HTTP repository checks');
  } catch (error, stack) {
    stderr.writeln('FAIL $error\n$stack');
    exitCode = 1;
  } finally {
    client.close();
    await server?.stop();
  }
}
