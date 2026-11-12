import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'auth.dart';
import 'campus_helpers.dart';
import 'db.dart';
import 'errors.dart';
import 'rooms.dart';

Future<Response> listFavorites(Request request) async {
  final query = PageQuery(request);
  const tables = 'favorites f JOIN rooms r ON r.id=f.room_id';
  const where =
      r"f.user_id=? AND (r.name LIKE ? ESCAPE '\' OR r.building LIKE ? ESCAPE '\' OR r.type LIKE ? ESCAPE '\')";
  final args = [
    currentUserId(request),
    query.pattern,
    query.pattern,
    query.pattern
  ];
  final total = db
      .select('SELECT COUNT(*) n FROM $tables WHERE $where', args)
      .first['n'] as int;
  final rows = db.select(
      'SELECT r.* FROM $tables WHERE $where ORDER BY r.id ASC LIMIT ? OFFSET ?',
      [...args, query.limit, query.offset]);
  return jsonResponse(query.envelope(
      rows.map((r) => roomJson(r, isFavorite: true)).toList(), total));
}

// Idempotent PUT: retries cannot create duplicate favorites.
Future<Response> addFavorite(Request request) async {
  return atomic(() {
    final room = findRoom(request.params['id']);
    if (room == null) return notFound('Room not found');
    db.execute(
        'INSERT OR IGNORE INTO favorites(user_id,room_id,created_at) VALUES (?,?,?)',
        [currentUserId(request), room['id'], nowIso()]);
    return jsonResponse(roomJson(room, isFavorite: true));
  });
}

Future<Response> deleteFavorite(Request request) async {
  final room = findRoom(request.params['id']);
  if (room == null) return notFound('Room not found');
  db.execute('DELETE FROM favorites WHERE user_id=? AND room_id=?',
      [currentUserId(request), room['id']]);
  if (db.updatedRows == 0) return notFound('Favorite not found');
  return Response(204);
}
