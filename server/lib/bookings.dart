import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';

import 'auth.dart';
import 'campus_helpers.dart';
import 'db.dart';
import 'errors.dart';
import 'rooms.dart';

Row? _find(Object? id, {int? userId}) {
  final parsed = int.tryParse('$id');
  if (parsed == null) return null;
  final rows = db.select(
      'SELECT * FROM bookings WHERE id = ?${userId == null ? '' : ' AND user_id = ?'}',
      [parsed, if (userId != null) userId]);
  return rows.isEmpty ? null : rows.first;
}

Map<String, Object?> _json(Row row) => {
      'id': row['id'],
      'roomId': row['room_id'],
      'date': row['date'],
      'startTime': row['start_time'],
      'endTime': row['end_time'],
      'participants': row['participants'],
      'purpose': row['purpose'],
      'status': row['status'],
      'createdAt': row['created_at'],
    };

bool _active(Row row) => ['pending', 'approved'].contains(row['status']);

Response? _validate(Map<String, dynamic>? body, {int? exceptId}) {
  if (body == null) return validationError('Body must be a JSON object');
  if (body['roomId'] is! int) {
    return validationError('roomId must be an integer');
  }
  final room = findRoom(body['roomId']);
  if (room == null) return notFound('Room not found');
  final day = calendarDate(body['date']);
  final start = timeMinutes(body['startTime']);
  final end = timeMinutes(body['endTime']);
  if (day == null || start == null || end == null || end <= start) {
    return validationError(
        'Use a real YYYY-MM-DD date and HH:mm startTime < endTime');
  }
  // Campus wall-clock time; run the server in Europe/Chisinau (see guide).
  final startsAt =
      DateTime(day.year, day.month, day.day, start ~/ 60, start % 60);
  if (!startsAt.isAfter(DateTime.now())) {
    return validationError('Booking must start in the future');
  }
  if (start < timeMinutes(room['opens_at'])! ||
      end > timeMinutes(room['closes_at'])!) {
    return validationError('Interval must fit room opening hours');
  }
  if (body['participants'] is! int ||
      body['participants'] < 1 ||
      body['participants'] > room['capacity']) {
    return validationError(
        'participants must be an integer within room capacity');
  }
  final purpose = stringField(body, 'purpose');
  if (purpose == null || purpose.length > 2000) {
    return validationError('purpose is required (max 2000 characters)');
  }
  final overlap = db.select(
      "SELECT id FROM bookings WHERE room_id=? AND date=? AND status IN ('pending','approved') AND start_time < ? AND end_time > ? AND id != ? LIMIT 1",
      [
        body['roomId'],
        body['date'],
        body['endTime'],
        body['startTime'],
        exceptId ?? -1
      ]);
  if (overlap.isNotEmpty) {
    return conflict(
        'BOOKING_CONFLICT', 'Room is already booked for this interval');
  }
  return null;
}

List<Object?> _values(Map<String, dynamic> body) => [
      body['roomId'],
      body['date'],
      body['startTime'],
      body['endTime'],
      body['participants'],
      stringField(body, 'purpose')
    ];

Future<Response> listBookings(Request request) async =>
    _list(request, all: false);

Future<Response> listAdminBookings(Request request) async {
  if (!isAdmin(request)) return forbidden();
  return _list(request, all: true);
}

Response _list(Request request, {required bool all}) {
  final query = PageQuery(request);
  final where =
      "${all ? '1=1' : 'b.user_id=?'} AND (b.purpose LIKE ? ESCAPE '\\' OR r.name LIKE ? ESCAPE '\\')";
  final args = [if (!all) currentUserId(request), query.pattern, query.pattern];
  const tables = 'bookings b JOIN rooms r ON r.id=b.room_id';
  final total = db
      .select('SELECT COUNT(*) n FROM $tables WHERE $where', args)
      .first['n'] as int;
  final rows = db.select(
      'SELECT b.* FROM $tables WHERE $where ORDER BY b.id DESC LIMIT ? OFFSET ?',
      [...args, query.limit, query.offset]);
  return jsonResponse(query.envelope(rows.map(_json).toList(), total));
}

Future<Response> getBooking(Request request) async {
  final row = _find(request.params['id'], userId: currentUserId(request));
  return row == null ? notFound('Booking not found') : jsonResponse(_json(row));
}

Future<Response> createBooking(Request request) async {
  final body = await readJsonBody(request);
  return atomic(() {
    if (body != null &&
        body.containsKey('status') &&
        body['status'] != 'pending') {
      return validationError('New bookings must have pending status');
    }
    final invalid = _validate(body);
    if (invalid != null) return invalid;
    db.execute(
        "INSERT INTO bookings (room_id,date,start_time,end_time,participants,purpose,user_id,status,created_at) VALUES (?,?,?,?,?,?,?,'pending',?)",
        [..._values(body!), currentUserId(request), nowIso()]);
    return jsonResponse(_json(_find(db.lastInsertRowId)!), status: 201);
  });
}

Future<Response> updateBooking(Request request) async {
  final body = await readJsonBody(request);
  return atomic(() {
    final row = _find(request.params['id'], userId: currentUserId(request));
    if (row == null) return notFound('Booking not found');
    if (body == null) return validationError('Body must be a JSON object');
    if (body['status'] == 'cancelled') {
      if (body.length != 1) {
        return validationError('Cancellation accepts only status');
      }
      if (!_active(row)) {
        return conflict(
            'INVALID_STATUS', 'Only active bookings can be cancelled');
      }
      db.execute(
          "UPDATE bookings SET status='cancelled' WHERE id=?", [row['id']]);
    } else {
      if (body.containsKey('status') && body['status'] != 'pending') {
        return validationError(
            'Only an administrator can approve or reject a booking');
      }
      if (row['status'] != 'pending') {
        return conflict(
            'INVALID_STATUS', 'Only pending bookings can be edited');
      }
      final invalid = _validate(body, exceptId: row['id'] as int);
      if (invalid != null) return invalid;
      db.execute(
          'UPDATE bookings SET room_id=?,date=?,start_time=?,end_time=?,participants=?,purpose=? WHERE id=?',
          [..._values(body), row['id']]);
    }
    return jsonResponse(_json(_find(row['id'])!));
  });
}

Future<Response> deleteBooking(Request request) async {
  return atomic(() {
    final row = _find(request.params['id'], userId: currentUserId(request));
    if (row == null) return notFound('Booking not found');
    if (_active(row)) {
      return conflict(
          'BOOKING_ACTIVE', 'Cancel an active booking before deleting it');
    }
    db.execute('DELETE FROM bookings WHERE id=?', [row['id']]);
    return Response(204);
  });
}

Future<Response> changeBookingStatus(Request request) async {
  if (!isAdmin(request)) return forbidden();
  final body = await readJsonBody(request);
  return atomic(() {
    final row = _find(request.params['id']);
    if (row == null) return notFound('Booking not found');
    final next = body?['status'];
    if (body == null ||
        body.length != 1 ||
        !['approved', 'rejected', 'cancelled', 'completed'].contains(next)) {
      return validationError('A supported status is required');
    }
    final allowed = row['status'] == 'pending'
        ? ['approved', 'rejected', 'cancelled']
        : row['status'] == 'approved'
            ? ['completed', 'cancelled']
            : <String>[];
    if (!allowed.contains(next)) {
      return conflict(
          'INVALID_STATUS', 'This status transition is not allowed');
    }
    if (next == 'completed') {
      final day = calendarDate(row['date'])!;
      final end = timeMinutes(row['end_time'])!;
      if (DateTime(day.year, day.month, day.day, end ~/ 60, end % 60)
          .isAfter(DateTime.now())) {
        return conflict('INVALID_STATUS', 'The booking has not ended yet');
      }
    }
    db.execute('UPDATE bookings SET status=? WHERE id=?', [next, row['id']]);
    return jsonResponse(_json(_find(row['id'])!));
  });
}

Future<Response> roomAvailability(Request request) async {
  final room = findRoom(request.params['id']);
  if (room == null) return notFound('Room not found');
  final date = request.url.queryParameters['date'];
  if (calendarDate(date) == null) {
    return validationError('date must be YYYY-MM-DD');
  }
  final rows = db.select(
      "SELECT start_time,end_time FROM bookings WHERE room_id=? AND date=? AND status IN ('pending','approved') ORDER BY start_time",
      [room['id'], date]);
  return jsonResponse({
    'roomId': room['id'],
    'date': date,
    'intervals': rows
        .map((r) => {'startTime': r['start_time'], 'endTime': r['end_time']})
        .toList()
  });
}
