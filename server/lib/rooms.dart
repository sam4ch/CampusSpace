import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';

import 'campus_helpers.dart';
import 'auth.dart';
import 'db.dart';
import 'errors.dart';

Row? findRoom(Object? id) {
  final parsed = int.tryParse('$id');
  if (parsed == null) return null;
  final rows = db.select('SELECT * FROM rooms WHERE id = ?', [parsed]);
  return rows.isEmpty ? null : rows.first;
}

Map<String, Object?> roomJson(Row row, {bool isFavorite = false}) => {
      'id': row['id'],
      'name': row['name'],
      'building': row['building'],
      'floor': row['floor'],
      'type': row['type'],
      'capacity': row['capacity'],
      'equipment': jsonDecode(row['equipment'] as String),
      'description': row['description'],
      'opensAt': row['opens_at'],
      'closesAt': row['closes_at'],
      'createdAt': row['created_at'],
      'isFavorite': isFavorite,
    };

// Complete payload for POST/PUT; the server owns id and createdAt.
String? validateRoom(Map<String, dynamic>? body) {
  if (body == null) return 'Body must be a JSON object';
  for (final key in ['name', 'building', 'type', 'description']) {
    final value = stringField(body, key);
    if (value == null || value.length > 2000) {
      return '$key is required (max 2000 characters)';
    }
  }
  if (body['floor'] is! int || body['floor'] < -5 || body['floor'] > 100) {
    return 'floor must be an integer from -5 to 100';
  }
  if (body['capacity'] is! int ||
      body['capacity'] < 1 ||
      body['capacity'] > 10000) {
    return 'capacity must be an integer from 1 to 10000';
  }
  final equipment = body['equipment'];
  if (equipment is! List ||
      equipment.length > 50 ||
      equipment
          .any((e) => e is! String || e.trim().isEmpty || e.length > 100)) {
    return 'equipment must be an array of up to 50 non-empty strings';
  }
  final opens = timeMinutes(body['opensAt']);
  final closes = timeMinutes(body['closesAt']);
  if (opens == null || closes == null || opens >= closes) {
    return 'Use HH:mm opening hours with opensAt < closesAt';
  }
  return null;
}

List<Object?> roomValues(Map<String, dynamic> body) => [
      stringField(body, 'name'),
      stringField(body, 'building'),
      body['floor'],
      stringField(body, 'type'),
      body['capacity'],
      jsonEncode((body['equipment'] as List)
          .map((e) => (e as String).trim())
          .toList()),
      stringField(body, 'description'),
      body['opensAt'],
      body['closesAt'],
    ];

Future<Response> listRooms(Request request) async {
  final query = PageQuery(request);
  var where =
      r"name LIKE ? ESCAPE '\' OR building LIKE ? ESCAPE '\' OR type LIKE ? ESCAPE '\'";
  final args = [query.pattern, query.pattern, query.pattern];
  where = '($where)';
  final params = request.url.queryParameters;
  if (params['type'] != null) {
    where += ' AND type=?';
    args.add(params['type']!);
  }
  if (params['maxCapacity'] != null) {
    final capacity = int.tryParse(params['maxCapacity']!);
    if (capacity == null || capacity < 1) {
      return validationError('Invalid maxCapacity');
    }
    where += ' AND capacity <= ?';
    args.add('$capacity');
  }
  if (params['projector'] == 'true') {
    where += ' AND equipment LIKE ?';
    args.add('%"Проектор"%');
  }

  final total = db
      .select('SELECT COUNT(*) n FROM rooms WHERE $where', args)
      .first['n'] as int;
  final rows = db.select(
      'SELECT * FROM rooms WHERE $where ORDER BY id ASC LIMIT ? OFFSET ?',
      [...args, query.limit, query.offset]);
  final favorites = db
      .select('SELECT room_id FROM favorites WHERE user_id=?',
          [currentUserId(request)])
      .map((r) => r['room_id'])
      .toSet();
  return jsonResponse(query.envelope(
      rows
          .map((r) => roomJson(r, isFavorite: favorites.contains(r['id'])))
          .toList(),
      total));
}

Future<Response> getRoom(Request request) async {
  final room = findRoom(request.params['id']);
  return room == null
      ? notFound('Room not found')
      : jsonResponse(roomJson(room,
          isFavorite: db.select(
              'SELECT room_id FROM favorites WHERE user_id=? AND room_id=?',
              [currentUserId(request), room['id']]).isNotEmpty));
}

Future<Response> createRoom(Request request) async {
  if (!isAdmin(request)) return forbidden();
  final body = await readJsonBody(request);
  final message = validateRoom(body);
  if (message != null) return validationError(message);
  db.execute(
      'INSERT INTO rooms (name, building, floor, type, capacity, equipment, description, opens_at, closes_at, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [...roomValues(body!), nowIso()]);
  return jsonResponse(roomJson(findRoom(db.lastInsertRowId)!), status: 201);
}

Future<Response> updateRoom(Request request) async {
  if (!isAdmin(request)) return forbidden();
  final room = findRoom(request.params['id']);
  if (room == null) return notFound('Room not found');
  final body = await readJsonBody(request);
  final message = validateRoom(body);
  if (message != null) return validationError(message);
  return atomic(() {
    if (findRoom(room['id']) == null) return notFound('Room not found');
    final incompatible = db.select(
        "SELECT id FROM bookings WHERE room_id=? AND status IN ('pending','approved') AND (participants > ? OR start_time < ? OR end_time > ?) LIMIT 1",
        [room['id'], body!['capacity'], body['opensAt'], body['closesAt']]);
    if (incompatible.isNotEmpty) {
      return conflict(
          'ROOM_IN_USE', 'Changes would invalidate an active booking');
    }
    db.execute(
        'UPDATE rooms SET name=?, building=?, floor=?, type=?, capacity=?, equipment=?, description=?, opens_at=?, closes_at=? WHERE id=?',
        [...roomValues(body), room['id']]);
    return jsonResponse(roomJson(findRoom(room['id'])!,
        isFavorite: db.select(
            'SELECT room_id FROM favorites WHERE user_id=? AND room_id=?',
            [currentUserId(request), room['id']]).isNotEmpty));
  });
}

Future<Response> deleteRoom(Request request) async {
  if (!isAdmin(request)) return forbidden();
  final room = findRoom(request.params['id']);
  if (room == null) return notFound('Room not found');
  return atomic(() {
    if (db.select('SELECT id FROM bookings WHERE room_id=? LIMIT 1',
        [room['id']]).isNotEmpty) {
      return conflict('ROOM_IN_USE', 'Room has booking history');
    }
    db.execute('DELETE FROM rooms WHERE id = ?', [room['id']]);
    return Response(204);
  });
}
