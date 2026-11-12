// Optional, repeatable demo catalogue. Never deletes or overwrites existing data.
import 'dart:convert';
import 'dart:io';
import 'package:server/db.dart';

void main() {
  initDb(Platform.environment['DB_PATH'] ?? 'app.db');
  var inserted = 0;
  try {
    db.execute('BEGIN IMMEDIATE');
    final names = [
      'Аудитория 3-304',
      'Переговорная 3-501',
      'Лаборатория IoT 3-210',
      'Медиа-зал 3-402',
      'Семинарская 1-118',
      'Коворкинг 2-602',
      'Робототехника 2-214',
      'Конференц-зал 1-101'
    ];
    final buildings = [3, 3, 3, 3, 1, 2, 2, 1];
    final floors = [3, 5, 2, 4, 1, 6, 2, 1];
    final capacities = [30, 8, 16, 24, 20, 18, 12, 60];
    final types = [
      'Учебная аудитория',
      'Переговорная',
      'Лаборатория',
      'Медиа-зал',
      'Учебная аудитория',
      'Коворкинг',
      'Лаборатория',
      'Конференц-зал'
    ];
    for (var i = 0; i < 24; i++) {
      final name = i < 8 ? names[i] : 'Учебная аудитория 4-${101 + i - 8}';
      final building = 'Корпус ${i < 8 ? buildings[i] : 4}';
      if (db.select('SELECT id FROM rooms WHERE name = ? AND building = ?',
          [name, building]).isNotEmpty) {
        continue;
      }
      db.execute(
          'INSERT INTO rooms (name, building, floor, type, capacity, equipment, description, opens_at, closes_at, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            name,
            building,
            i < 8 ? floors[i] : 1,
            i < 8 ? types[i] : 'Учебная аудитория',
            i < 8 ? capacities[i] : 20 + i,
            jsonEncode(['Проектор', 'Wi-Fi', 'Доска']),
            'Демонстрационное помещение CampusSpace для занятий и командной работы.',
            '08:00',
            '20:00',
            nowIso(),
          ]);
      inserted++;
    }
    db.execute('COMMIT');
    stdout.writeln(
        'Added $inserted rooms. Total: ${db.select('SELECT COUNT(*) n FROM rooms').first['n']}.');
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  } finally {
    db.dispose();
  }
}
