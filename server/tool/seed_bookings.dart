// Local demonstration data for an existing account. Never overwrites bookings.
import 'dart:io';
import 'package:server/db.dart';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('Usage: dart tool/seed_bookings.dart registered-email');
    exitCode = 64;
    return;
  }
  initDb(Platform.environment['DB_PATH'] ?? 'app.db');
  var transaction = false;
  try {
    final users = db.select('SELECT id FROM users WHERE email=?', [args.single.trim()]);
    if (users.length != 1) throw StateError('Register this email first');
    final userId = users.single['id'];
    final rooms = db.select("SELECT id,capacity FROM rooms WHERE opens_at <= '10:00' AND closes_at >= '11:00' ORDER BY id LIMIT 6");
    if (rooms.isEmpty) throw StateError('Run tool/seed.dart first');
    const samples = [
      ('pending', 1, '[Демо] Подготовка проекта PAM'),
      ('pending', 2, '[Демо] Встреча учебной команды'),
      ('approved', 3, '[Демо] Репетиция защиты проекта'),
      ('completed', -1, '[Демо] Консультация по Flutter'),
      ('rejected', -2, '[Демо] Заявка на семинар'),
      ('cancelled', -3, '[Демо] Отменённая встреча команды'),
    ];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    String date(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    var added = 0;
    db.execute('BEGIN IMMEDIATE');
    transaction = true;
    for (var i = 0; i < samples.length; i++) {
      final (status, offset, purpose) = samples[i];
      if (db.select('SELECT id FROM bookings WHERE user_id=? AND purpose=?', [userId, purpose]).isNotEmpty) continue;
      final room = rooms[i % rooms.length];
      var day = today.add(Duration(days: offset));
      if (status == 'pending' || status == 'approved') {
        var attempts = 0;
        while (db.select("SELECT id FROM bookings WHERE room_id=? AND date=? AND status IN ('pending','approved') AND start_time < '11:00' AND end_time > '10:00'", [room['id'], date(day)]).isNotEmpty) {
          if (++attempts > 365) throw StateError('No free demo interval found');
          day = day.add(const Duration(days: 1));
        }
      }
      final capacity = room['capacity'] as int;
      db.execute('INSERT INTO bookings(user_id,room_id,date,start_time,end_time,participants,purpose,status,created_at) VALUES (?,?,?,?,?,?,?,?,?)', [userId, room['id'], date(day), '10:00', '11:00', capacity < 6 ? capacity : 6, purpose, status, nowIso()]);
      added++;
    }
    db.execute('COMMIT');
    transaction = false;
    final counts = db.select("SELECT COUNT(*) total, COALESCE(SUM(status IN ('pending','approved')),0) active FROM bookings WHERE user_id=?", [userId]).single;
    stdout.writeln('Added $added demo bookings for ${args.single}. Total: ${counts['total']}; active: ${counts['active']}.');
  } catch (error) {
    if (transaction) db.execute('ROLLBACK');
    stderr.writeln(error);
    exitCode = 1;
  } finally {
    db.dispose();
  }
}
