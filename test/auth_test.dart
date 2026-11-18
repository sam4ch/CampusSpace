import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_space/data/api_message.dart';
import 'package:campus_space/data/auth_api.dart';
import 'package:campus_space/data/result.dart';
import 'package:campus_space/data/token_store.dart';
import 'package:campus_space/models/auth_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_fixture.dart';

void main() {
  test(
    'Study group comes from user JSON; older accounts keep an empty group',
    () {
      expect(AuthUser.fromJson(testUser).studyGroup, 'TI-235');
      expect(
        AuthUser.fromJson({...testUser}..remove('studyGroup')).studyGroup,
        '',
      );
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Register sends trimmed name/email and original password as UTF-8',
    () async {
      final client = MockClient((r) async {
        expect(r.url.path, '/auth/register');
        expect(r.method, 'POST');
        expect(jsonDecode(r.body), {
          'name': 'Самир',
          'email': 'student@utm.md',
          'password': ' secret123 ',
        });
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'token': 'jwt',
              'user': {...testUser, 'name': 'Самир'},
            }),
          ),
          201,
        );
      });
      addTearDown(client.close);
      final result = await AuthApi(
        'http://test.local/',
        client,
      ).register(' student@utm.md ', ' secret123 ', ' Самир ');
      expect((result as Ok<AuthSession>).value.user.name, 'Самир');
    },
  );

  for (final sample in [
    (401, 'UNAUTHORIZED', 'Неверный email или пароль'),
    (409, 'EMAIL_TAKEN', 'Аккаунт с этим email уже существует'),
    (400, 'VALIDATION_ERROR', 'Отправленные данные недействительны'),
  ]) {
    test('HTTP ${sample.$1} is translated by code, not raw message', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {
              'code': sample.$2,
              'message': 'Do not expose server details',
            },
          }),
          sample.$1,
        ),
      );
      addTearDown(client.close);
      final result = await AuthApi(
        'http://test.local',
        client,
      ).login('a@test.md', '123456');
      expect((result as Err).msg, sample.$3);
    });
  }

  for (final body in ['<html>bad gateway</html>', '[]', '{"error":null}']) {
    test('Non-contract error response falls back to HTTP status: $body', () {
      expect(apiMessage(http.Response(body, 502)), 'Ошибка сервера (502)');
    });
  }

  for (final body in [
    'not JSON',
    '[]',
    '{}',
    '{"token":"","user":{}}',
    '{"token":123,"user":{}}',
  ]) {
    test(
      'Invalid successful auth response cannot create a session: $body',
      () async {
        final client = MockClient((_) async => http.Response(body, 200));
        addTearDown(client.close);
        final result = await AuthApi(
          'http://test.local',
          client,
        ).login('a@test.md', '123456');
        expect((result as Err).msg, 'Ответ сервера имеет неверный формат');
      },
    );
  }

  for (final error in [
    const SocketException('offline'),
    http.ClientException('offline'),
  ]) {
    test(
      'Transport error maps to connection message: ${error.runtimeType}',
      () async {
        final client = MockClient((_) async => throw error);
        addTearDown(client.close);
        final result = await AuthApi(
          'http://test.local',
          client,
        ).login('a@test.md', '123456');
        expect((result as Err).msg, contains('Нет соединения'));
      },
    );
  }

  test('Timeout ends waiting without accepting a late response', () async {
    final pending = Completer<http.Response>();
    final client = MockClient((_) => pending.future);
    addTearDown(client.close);
    final api = AuthApi(
      'http://test.local',
      client,
      timeout: const Duration(milliseconds: 10),
    );
    final result = await api.login('a@test.md', '123456');
    expect((result as Err).msg, contains('Сервер не отвечает'));
    pending.complete(authResponse());
  });

  test('Preferences persist only auth_token, and logout removes it', () async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((_) async => authResponse());
    addTearDown(client.close);
    final store = TokenStore();
    final auth = AuthController(AuthApi('http://test.local', client), store);
    addTearDown(auth.dispose);
    await auth.restore();
    expect(
      await auth.login('student@utm.md', 'secret-password'),
      isA<Ok<void>>(),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'auth_token'});
    expect(await TokenStore().read(), 'test-token');
    await auth.logout();
    expect(await store.read(), isNull);
    expect(auth.user, isNull);
    expect(auth.token, isNull);
    expect(auth.status, AuthStatus.signedOut);
  });

  test('Startup restores user through authenticated GET /me', () async {
    final auth = await fixtureAuth(
      signedIn: true,
      client: MockClient((r) async {
        expect(r.headers['Authorization'], 'Bearer test-token');
        expect(r.url.path, '/me');
        return http.Response(jsonEncode(testUser), 200);
      }),
    );
    expect(auth.isAuthenticated, isTrue);
    expect(auth.user!.name, 'Samir');
  });

  test('Startup 401 deletes invalid token and signs out', () async {
    final store = MemoryTokens('expired');
    final auth = await fixtureAuth(
      storage: store,
      client: MockClient((_) async => http.Response('', 401)),
    );
    expect(store.value, isNull);
    expect(auth.status, AuthStatus.signedOut);
  });

  test('Startup outage preserves token; retry restores session', () async {
    var online = false;
    final store = MemoryTokens('saved');
    final auth = await fixtureAuth(
      storage: store,
      client: MockClient((_) async {
        if (!online) throw http.ClientException('offline');
        return http.Response(jsonEncode(testUser), 200);
      }),
    );
    expect(auth.status, AuthStatus.retry);
    expect(store.value, 'saved');
    online = true;
    await auth.restore();
    expect(auth.isAuthenticated, isTrue);
  });

  test('Storage write failure does not falsely sign in', () async {
    final store = MemoryTokens()..failSave = true;
    final auth = await fixtureAuth(storage: store);
    expect(
      (await auth.login('a@test.md', '123456') as Err).msg,
      AuthController.storageError,
    );
    expect(auth.isAuthenticated, isFalse);
    expect(store.value, isNull);
    expect(auth.isBusy, isFalse);
  });

  test('Failed logout reports storage failure and can be retried', () async {
    final store = MemoryTokens('saved');
    final auth = await fixtureAuth(storage: store);
    store.failClear = true;
    expect(await auth.logout(), isA<Err<void>>());
    expect(auth.isAuthenticated, isTrue);
    store.failClear = false;
    expect(await auth.logout(), isA<Ok<void>>());
    expect(auth.isAuthenticated, isFalse);
  });

  test(
    'Two submissions send one request; session version changes once',
    () async {
      var requests = 0;
      final pending = Completer<http.Response>();
      final auth = await fixtureAuth(
        client: MockClient((_) {
          requests++;
          return pending.future;
        }),
      );
      final before = auth.sessionVersion;
      final first = auth.login('a@test.md', '123456');
      expect(await auth.login('a@test.md', '123456'), isA<Err<void>>());
      pending.complete(authResponse());
      expect(await first, isA<Ok<void>>());
      expect(requests, 1);
      expect(auth.sessionVersion, before + 1);
    },
  );
}
