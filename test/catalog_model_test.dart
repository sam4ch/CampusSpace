import 'dart:async';

import 'package:campus_space/data/http_room_repository.dart';
import 'package:campus_space/models/catalog_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'http_repository_test.dart' as fixture;

void main() {
  test(
    'Load more retries same page/query and prevents duplicate submissions',
    () async {
      var fail = true;
      final visited = <int>[];
      final model = CatalogModel(
        HttpRoomRepository(
          fixture.transport((r) async {
            expect(r.url.queryParameters['search'], 'IoT');
            final page = int.parse(r.url.queryParameters['page']!);
            visited.add(page);
            if (page == 2 && fail) return http.Response('', 500);
            return fixture.reply({
              'items': page == 1
                  ? [for (var i = 1; i <= 20; i++) fixture.roomJson(id: i)]
                  : [fixture.roomJson(id: 21)],
              'page': page,
              'limit': 20,
              'total': 21,
            });
          }),
        ),
      );
      addTearDown(model.dispose);
      await model.search('IoT');
      final first = model.loadMore();
      await model.loadMore();
      await first;
      expect(model.items.length, 20);
      expect(model.error, isNotNull);
      fail = false;
      await model.loadMore();
      expect(model.items.length, 21);
      expect(model.hasMore, isFalse);
      expect(visited, [1, 2, 2]);
    },
  );
  test(
    'Old search response cannot overwrite newer search; filters sent to server',
    () async {
      final old = Completer<http.Response>();
      final model = CatalogModel(
        HttpRoomRepository(
          fixture.transport((r) async {
            if (r.url.queryParameters['search'] == 'old') return old.future;
            expect(r.url.queryParameters['type'], 'Лаборатория');
            expect(r.url.queryParameters['maxCapacity'], '20');
            expect(r.url.queryParameters['projector'], 'true');
            return fixture.reply({
              'items': [fixture.roomJson(id: 2)],
              'page': 1,
              'limit': 20,
              'total': 1,
            });
          }),
        ),
      );
      addTearDown(model.dispose);
      final pending = model.search('old');
      model.lab = true;
      model.small = true;
      model.projector = true;
      await model.search('new');
      old.complete(
        fixture.reply({
          'items': [fixture.roomJson(id: 1)],
          'page': 1,
          'limit': 20,
          'total': 1,
        }),
      );
      await pending;
      expect(model.items.single.id, '2');
      expect(model.query, 'new');
    },
  );
}
