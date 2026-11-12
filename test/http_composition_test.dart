import 'package:campus_space/main.dart';
import 'package:campus_space/models/auth_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'auth_fixture.dart';
import 'http_repository_test.dart' as fixtures;

void main() {
  testWidgets('Catalogue loads next page and sends search to server', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = await fixtureAuth(signedIn: true);
    final searches = <String>[];
    final client = MockClient((r) async {
      final limit = int.parse(r.url.queryParameters['limit']!);
      final page = int.parse(r.url.queryParameters['page']!);
      final search = r.url.queryParameters['search'] ?? '';
      if (r.url.path == '/rooms') searches.add(search);
      final rows = r.url.path != '/rooms' || search.isNotEmpty
          ? <Object>[]
          : [
              for (
                var i = (page - 1) * limit + 1;
                i <= 21 && i <= page * limit;
                i++
              )
                fixtures.roomJson(id: i),
            ];
      return fixtures.reply({
        'items': rows,
        'page': page,
        'limit': limit,
        'total': r.url.path == '/rooms' && search.isEmpty ? 21 : 0,
      });
    });
    addTearDown(client.close);
    await tester.pumpWidget(CampusSpaceRoot(auth: auth, client: client));
    await tester.pumpAndSettle();
    expect(find.text('Загружено 20 из 21 · избранных 0'), findsOneWidget);
    await tester.tap(find.text('Загрузить ещё'));
    await tester.pumpAndSettle();
    expect(find.text('Загружено 21 из 21 · избранных 0'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'IoT');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(searches, contains('IoT'));
    expect(find.text('Помещения не найдены'), findsOneWidget);
  });
  testWidgets('Default composition loads HTTP data and 401 removes session', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = MemoryTokens('test-token');
    final auth = await fixtureAuth(storage: store);
    var expired = false;
    final paths = <String>[];
    final client = MockClient((r) async {
      paths.add(r.url.path);
      expect(r.headers['Authorization'], 'Bearer test-token');
      if (expired) return http.Response('', 401);
      return fixtures.reply({
        'items': r.url.path == '/rooms' ? [fixtures.roomJson()] : [],
        'page': 1,
        'limit': int.parse(r.url.queryParameters['limit']!),
        'total': r.url.path == '/rooms' ? 1 : 0,
      });
    });
    addTearDown(client.close);
    await tester.pumpWidget(CampusSpaceRoot(auth: auth, client: client));
    await tester.pumpAndSettle();
    expect(find.text('Аудитория 1'), findsOneWidget);
    expect(paths, contains('/rooms'));
    expect(find.text('Симулировать сбой сети'), findsNothing);
    expired = true;
    await tester.tap(find.byTooltip('Обновить каталог'));
    await tester.pumpAndSettle();
    expect(auth.status, AuthStatus.signedOut);
    expect(store.value, isNull);
    expect(find.text('Войти'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
