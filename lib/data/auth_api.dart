import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'api_message.dart';
import 'result.dart';

class AuthUser {
  const AuthUser({
    required this.id,
    required this.email,
    required this.name,
    this.studyGroup = '',
  });
  final int id;
  final String email;
  final String name;
  final String studyGroup;

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final user = AuthUser(
      id: json['id'] as int,
      email: json['email'] as String,
      name: json['name'] as String,
      studyGroup: json['studyGroup'] as String? ?? '',
    );
    if (user.id < 1 || user.email.isEmpty || user.name.isEmpty) {
      throw const FormatException('Invalid user');
    }
    return user;
  }
}

class AuthSession {
  const AuthSession(this.token, this.user);
  final String token;
  final AuthUser user;
}

/// HTTP only. Storage and UI session state are handled by AuthController.
class AuthApi {
  AuthApi(
    String baseUrl,
    this.client, {
    this.timeout = const Duration(seconds: 8),
  }) : baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), '');
  final String baseUrl;
  final http.Client client;
  final Duration timeout;

  Future<Result<AuthSession>> login(String email, String password) =>
      _post('/auth/login', {'email': email.trim(), 'password': password}, 200);

  Future<Result<AuthSession>> register(
    String email,
    String password,
    String name, {
    String studyGroup = '',
  }) => _post('/auth/register', {
    'email': email.trim(),
    'password': password,
    'name': name.trim(),
    if (studyGroup.trim().isNotEmpty) 'studyGroup': studyGroup.trim(),
  }, 201);

  Future<Result<AuthSession>> _post(
    String path,
    Map<String, String> body,
    int expected,
  ) => _guard(() async {
    final response = await client
        .post(
          Uri.parse('$baseUrl$path'),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
          body: jsonEncode(body),
        )
        .timeout(timeout);
    if (response.statusCode != expected) {
      return Err(apiMessage(response, signingIn: path == '/auth/login'));
    }
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final token = data['token'] as String;
    if (token.trim().isEmpty) throw const FormatException('Empty token');
    final user = AuthUser.fromJson(data['user'] as Map<String, dynamic>);
    return Ok(AuthSession(token, user));
  });

  /// Ok(null) is specifically HTTP 401, not a network/JSON failure.
  Future<Result<AuthUser?>> me(String token) => _guard(() async {
    final response = await client
        .get(
          Uri.parse('$baseUrl/me'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(timeout);
    if (response.statusCode == 401) return const Ok(null);
    if (response.statusCode != 200) return Err(apiMessage(response));
    return Ok(
      AuthUser.fromJson(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      ),
    );
  });

  Future<Result<T>> _guard<T>(Future<Result<T>> Function() action) async {
    try {
      return await action();
    } on TimeoutException {
      return const Err('Сервер не отвечает. Повторите попытку');
    } on SocketException {
      return const Err('Нет соединения с сервером. Проверьте подключение');
    } on http.ClientException {
      return const Err('Нет соединения с сервером. Проверьте подключение');
    } on FormatException {
      return const Err('Ответ сервера имеет неверный формат');
    } on TypeError {
      return const Err('Ответ сервера имеет неверный формат');
    }
  }
}
