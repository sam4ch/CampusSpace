import 'dart:math';

import 'package:shelf/shelf.dart';

import 'auth.dart';
import 'db.dart';
import 'errors.dart';

bool isAdmin(Request request) => db.select(
      'SELECT user_id FROM admin_users WHERE user_id = ?',
      [currentUserId(request)],
    ).isNotEmpty;

Response forbidden() =>
    apiError(403, 'FORBIDDEN', 'Administrator access required');
Response conflict(String code, String message) => apiError(409, code, message);

// No awaits inside: validation and mutation share a SQLite write transaction.
Response atomic(Response Function() action) {
  db.execute('BEGIN IMMEDIATE');
  try {
    final response = action();
    db.execute('COMMIT');
    return response;
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
}

class PageQuery {
  PageQuery(Request request)
      : page = max(
            int.tryParse(request.url.queryParameters['page'] ?? '') ?? 1, 1),
        limit = (int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 20)
            .clamp(1, 100),
        search = request.url.queryParameters['search']?.trim() ?? '';
  final int page;
  final int limit;
  final String search;
  int get offset => (page - 1) * limit;
  // Literal substring search: escape SQL wildcards supplied by the caller.
  String get pattern =>
      '%${search.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_')}%';
  Map<String, Object> envelope(List<Object?> items, int total) => {
        'items': items,
        'page': page,
        'limit': limit,
        'total': total,
      };
}

int? timeMinutes(Object? value) {
  if (value is! String || !RegExp(r'^\d{2}:\d{2}$').hasMatch(value)) {
    return null;
  }
  final hour = int.parse(value.substring(0, 2));
  final minute = int.parse(value.substring(3));
  return hour < 24 && minute < 60 ? hour * 60 + minute : null;
}

DateTime? calendarDate(Object? value) {
  if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    return null;
  }
  final parts = value.split('-').map(int.parse).toList();
  if (parts[0] < 1) return null;
  final day = DateTime(parts[0], parts[1], parts[2]);
  return day.year == parts[0] && day.month == parts[1] && day.day == parts[2]
      ? day
      : null;
}
