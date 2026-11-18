import 'dart:async';
import 'dart:convert';

import 'support/mock_settings.dart';

import 'package:campus_space/main.dart';
import 'package:campus_space/models/auth_controller.dart';
import 'package:campus_space/models/room_model.dart';
import 'package:campus_space/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'auth_fixture.dart';

Future<GoRouter> mount(
  WidgetTester tester,
  AuthController auth, [
  String path = '/login',
]) async {
  tester.view.physicalSize = const Size(420, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = createRouter(auth: auth, initialLocation: path);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    testRoot(
      auth: auth,
      routerConfig: router,
      settings: MockSettings(latency: Duration.zero),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> credentials(WidgetTester tester, {bool register = false}) async {
  if (register) {
    await tester.enterText(
      find.byKey(const ValueKey('registrationName')),
      'Samir',
    );
  }
  final prefix = register ? 'registration' : 'login';
  await tester.enterText(
    find.byKey(ValueKey('${prefix}Email')),
    'student@utm.md',
  );
  await tester.enterText(find.byKey(ValueKey('${prefix}Password')), '123456');
}

void main() {
  testWidgets('Wrong password stays on login and preserves fields', (
    tester,
  ) async {
    final auth = await fixtureAuth(
      client: MockClient(
        (_) async => http.Response('{"error":{"code":"UNAUTHORIZED"}}', 401),
      ),
    );
    final router = await mount(tester, auth);
    await credentials(tester);
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Неверный email или пароль'), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/login');
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('loginEmail')))
          .controller!
          .text,
      'student@utm.md',
    );
    expect(auth.token, isNull);
  });

  testWidgets('Duplicate email stays on registration with localized error', (
    tester,
  ) async {
    final auth = await fixtureAuth(
      client: MockClient(
        (_) async => http.Response('{"error":{"code":"EMAIL_TAKEN"}}', 409),
      ),
    );
    final router = await mount(tester, auth, '/register');
    await credentials(tester, register: true);
    await tester.tap(find.widgetWithText(FilledButton, 'Создать аккаунт'));
    await tester.pumpAndSettle();
    expect(find.text('Аккаунт с этим email уже существует'), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/register');
    expect(find.text('Samir'), findsOneWidget);
  });

  testWidgets('Pending login disables submit and fields, then opens catalog', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    var requests = 0;
    final auth = await fixtureAuth(
      client: MockClient((_) {
        requests++;
        return pending.future;
      }),
    );
    final router = await mount(tester, auth);
    await credentials(tester);
    await tester.tap(find.text('Войти'));
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('loginEmail')))
          .enabled,
      isFalse,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.complete(authResponse());
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(router.routeInformationProvider.value.uri.path, '/rooms');
    expect(router.canPop(), isFalse);
  });

  testWidgets('Route guard blocks direct detail before login', (tester) async {
    final auth = await fixtureAuth();
    final router = await mount(tester, auth, '/rooms/r1');
    expect(router.routeInformationProvider.value.uri.path, '/login');
    router.go('/profile');
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/login');
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Restored session opens catalog and profile shows server user', (
    tester,
  ) async {
    final auth = await fixtureAuth(signedIn: true);
    final router = await mount(tester, auth);
    expect(router.routeInformationProvider.value.uri.path, '/rooms');
    router.go('/profile');
    await tester.pumpAndSettle();
    expect(find.text('Samir'), findsOneWidget);
    expect(find.text('student@utm.md'), findsOneWidget);
    expect(find.text('TI-235'), findsOneWidget);
  });

  testWidgets('Startup outage shows retry and recovers without losing token', (
    tester,
  ) async {
    var online = false;
    final store = MemoryTokens('saved');
    final auth = await fixtureAuth(
      storage: store,
      client: MockClient((_) async {
        if (!online) throw http.ClientException('offline');
        return http.Response(jsonEncode(testUser), 200);
      }),
    );
    final router = await mount(tester, auth);
    expect(find.text('Повторить подключение'), findsOneWidget);
    expect(store.value, 'saved');
    online = true;
    await tester.tap(find.text('Повторить подключение'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/rooms');
  });

  testWidgets(
    'Logout removes session data; next login gets a fresh collection',
    (tester) async {
      final auth = await fixtureAuth(signedIn: true);
      final router = await mount(tester, auth, '/rooms');
      final old = tester.element(find.byType(CampusSpaceApp)).read<RoomModel>();
      final update = old.update(old.byId('r5')!.copyWith(isFavorite: true));
      await tester.pumpAndSettle();
      await update;
      expect(old.favoriteCount, 7);
      await auth.logout();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/login');
      expect(
        tester.element(find.byType(CampusSpaceApp)).read<RoomModel>().rooms,
        isEmpty,
      );
      await credentials(tester);
      await tester.tap(find.text('Войти'));
      await tester.pumpAndSettle();
      final fresh = tester
          .element(find.byType(CampusSpaceApp))
          .read<RoomModel>();
      expect(identical(fresh, old), isFalse);
      expect(fresh.favoriteCount, 6);
    },
  );

  testWidgets('Leaving registration while request is pending does not crash', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final auth = await fixtureAuth(client: MockClient((_) => pending.future));
    final router = await mount(tester, auth, '/register');
    await credentials(tester, register: true);
    await tester.tap(find.widgetWithText(FilledButton, 'Создать аккаунт'));
    await tester.pump();
    router.go('/login');
    await tester.pump();
    pending.complete(authResponse(201));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(router.routeInformationProvider.value.uri.path, '/rooms');
  });
}
