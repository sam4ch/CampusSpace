import 'dart:convert';

import 'package:campus_space/data/auth_api.dart';
import 'package:campus_space/data/token_store.dart';
import 'package:campus_space/models/auth_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class MemoryTokens implements TokenStorage {
  MemoryTokens([this.value]);
  String? value;
  bool failSave = false;
  bool failClear = false;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> save(String token) async {
    if (failSave) throw StateError('Test storage error');
    value = token;
  }

  @override
  Future<void> clear() async {
    if (failClear) throw StateError('Test storage error');
    value = null;
  }
}

const testUser = {'id': 1, 'email': 'student@utm.md', 'name': 'Samir'};
http.Response authResponse([int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode({'token': 'test-token', 'user': testUser})),
  status,
  headers: {'content-type': 'application/json'},
);

Future<AuthController> fixtureAuth({
  bool signedIn = false,
  http.Client? client,
  MemoryTokens? storage,
}) async {
  final transport =
      client ??
      MockClient(
        (request) async => request.url.path == '/me'
            ? http.Response(jsonEncode(testUser), 200)
            : authResponse(request.url.path == '/auth/register' ? 201 : 200),
      );
  final auth = AuthController(
    AuthApi('http://test.local', transport),
    storage ?? MemoryTokens(signedIn ? 'test-token' : null),
  );
  addTearDown(transport.close);
  addTearDown(auth.dispose);
  await auth.restore();
  return auth;
}
