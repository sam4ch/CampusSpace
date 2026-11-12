// PAM backend template - Dart/Shelf reference implementation.
//
// Start:  dart pub get && dart run
// Env:    PORT (default 8080), JWT_SECRET (default dev-secret-change-me)

import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import 'package:server/auth.dart';
import 'package:server/db.dart';
import 'package:server/errors.dart';
import 'package:server/files.dart';
import 'package:server/notes.dart';
import 'package:server/rooms.dart';
import 'package:server/bookings.dart';
import 'package:server/favorites.dart';

Future<void> main() async {
  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;

  initDb(Platform.environment['DB_PATH'] ?? 'app.db');
  initFileStorage(Platform.environment['UPLOAD_DIR'] ?? 'uploads');

  final router =
      Router(notFoundHandler: (Request r) => notFound('Route not found'))
        ..get('/health', (Request r) => jsonResponse({'status': 'ok'}))
        ..post('/auth/register', register)
        ..post('/auth/login', login)
        ..get('/me', requireAuth(me))
        // Notes: the example entity. Register your own routes the same way.
        ..get('/notes', requireAuth(listNotes))
        ..post('/notes', requireAuth(createNote))
        ..get('/notes/<id>', requireAuth(getNote))
        ..put('/notes/<id>', requireAuth(updateNote))
        ..delete('/notes/<id>', requireAuth(deleteNote))
        ..get('/rooms', requireAuth(listRooms))
        ..post('/rooms', requireAuth(createRoom))
        ..get('/rooms/<id>', requireAuth(getRoom))
        ..put('/rooms/<id>', requireAuth(updateRoom))
        ..delete('/rooms/<id>', requireAuth(deleteRoom))
        ..get('/rooms/<id>/availability', requireAuth(roomAvailability))
        ..get('/bookings', requireAuth(listBookings))
        ..post('/bookings', requireAuth(createBooking))
        ..get('/bookings/<id>', requireAuth(getBooking))
        ..put('/bookings/<id>', requireAuth(updateBooking))
        ..delete('/bookings/<id>', requireAuth(deleteBooking))
        ..get('/admin/bookings', requireAuth(listAdminBookings))
        ..put('/bookings/<id>/status', requireAuth(changeBookingStatus))
        ..get('/favorites', requireAuth(listFavorites))
        ..put('/favorites/<id>', requireAuth(addFavorite))
        ..delete('/favorites/<id>', requireAuth(deleteFavorite))
        ..post('/files', requireAuth(uploadFile))
        ..get('/files/<id>', downloadFile);

  final handler = const Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(_cors)
      .addHandler(router.call);

  final server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
  print('Backend listening on http://localhost:${server.port}');
}

// Permissive CORS so a Flutter *web* build can call the API during the labs.
const _corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Origin, Content-Type, Authorization',
};

Handler _cors(Handler inner) => (Request request) async {
      if (request.method == 'OPTIONS') {
        return Response.ok('', headers: _corsHeaders);
      }
      final response = await inner(request);
      return response.change(headers: _corsHeaders);
    };
