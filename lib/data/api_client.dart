import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'api_message.dart';
import 'result.dart';

/// Shared transport for authenticated repositories. UI/session ownership stays outside.
class ApiClient {
  ApiClient(
    String baseUrl,
    this.client, {
    required this.tokenProvider,
    required this.onUnauthorized,
    this.timeout = const Duration(seconds: 8),
  }) : baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), '');
  final String baseUrl;
  final http.Client client;
  final String? Function() tokenProvider;
  // In the composition root: clear the rejected session and refresh the router.
  final Future<void> Function(String rejectedToken) onUnauthorized;
  final Duration timeout;
  static const sessionChanged = 'Сессия изменилась. Повторите действие';
  static const expired = 'Сессия истекла. Войдите снова';

  Future<Result<T>> request<T>(
    String method,
    String path, {
    int expectedStatus = 200,
    Map<String, String>? query,
    Object? Function()? body,
    required T Function(Object? json) decode,
  }) async {
    final token = tokenProvider();
    if (token == null || token.isEmpty) return const Err(expired);
    try {
      final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
      final request = http.Request(method, uri)
        ..headers['Authorization'] = 'Bearer $token';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.bodyBytes = utf8.encode(jsonEncode(body()));
      }
      final response = await (() async => http.Response.fromStream(
        await client.send(request),
      ))().timeout(timeout);
      // A late response from the previous account must not update the new session.
      if (tokenProvider() != token) return const Err(sessionChanged);
      if (response.statusCode == 401) {
        try {
          await onUnauthorized(token);
        } catch (_) {
          return const Err(
            'Сессия истекла. Не удалось сбросить сохранённый вход',
          );
        }
        return const Err(expired);
      }
      if (response.statusCode != expectedStatus) {
        return Err(apiMessage(response));
      }
      if (expectedStatus == 204) {
        return Ok(decode(null)); // Never JSON-decode DELETE.
      }
      return Ok(decode(jsonDecode(utf8.decode(response.bodyBytes))));
    } on TimeoutException {
      return const Err('Сервер не отвечает. Повторите попытку');
    } on SocketException {
      return const Err('Нет соединения с сервером. Проверьте подключение');
    } on http.ClientException {
      return const Err('Нет соединения с сервером. Проверьте подключение');
    } on FormatException {
      return const Err(
        'Данные запроса или ответ сервера имеют неверный формат',
      );
    } on TypeError {
      return const Err(
        'Данные запроса или ответ сервера имеют неверный формат',
      );
    }
  }

  /// L4 fetchAll promises the entire collection. UI pagination is a later task.
  Future<Result<List<T>>> allPages<T>(
    String path,
    T Function(Map<String, dynamic>) fromJson,
    String Function(T) idOf,
  ) async {
    const limit = 100;
    final token = tokenProvider();
    final items = <T>[];
    final ids = <String>{};
    int? total;
    for (var page = 1; ; page++) {
      if (tokenProvider() != token) return const Err(sessionChanged);
      final result = await request<_Page<T>>(
        'GET',
        path,
        query: {'page': '$page', 'limit': '$limit'},
        decode: (value) {
          final json = value as Map<String, dynamic>;
          final count = json['total'] as int;
          final rows = json['items'] as List;
          if (json['page'] as int != page ||
              json['limit'] as int != limit ||
              count < 0 ||
              rows.length > limit) {
            throw const FormatException('Invalid page envelope');
          }
          return _Page(
            count,
            rows.map((r) => fromJson(r as Map<String, dynamic>)).toList(),
          );
        },
      );
      switch (result) {
        case Err(:final msg):
          return Err(msg);
        case Ok(:final value):
          total ??= value.total;
          if (value.total != total ||
              value.items.any((item) => !ids.add(idOf(item)))) {
            return const Err(
              'Список изменился во время загрузки. Повторите попытку',
            );
          }
          items.addAll(value.items);
          if (items.length == total) return Ok(items);
          if (items.length > total || value.items.isEmpty) {
            return const Err('Ответ сервера содержит неполный список');
          }
      }
    }
  }
}

class _Page<T> {
  _Page(this.total, this.items);
  final int total;
  final List<T> items;
}
