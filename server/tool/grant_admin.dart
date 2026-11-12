// Local operator command. Registration never accepts a client-supplied role.
import 'dart:io';
import 'package:server/db.dart';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('Usage: dart tool/grant_admin.dart registered-email');
    exitCode = 64;
    return;
  }
  initDb(Platform.environment['DB_PATH'] ?? 'app.db');
  try {
    final users =
        db.select('SELECT id FROM users WHERE email = ?', [args.single.trim()]);
    if (users.isEmpty) {
      stderr.writeln('Register this account through /auth/register first.');
      exitCode = 1;
      return;
    }
    db.execute('INSERT OR IGNORE INTO admin_users(user_id) VALUES (?)',
        [users.first['id']]);
    stdout.writeln('Administrator access granted to ${args.single}.');
  } finally {
    db.dispose();
  }
}
