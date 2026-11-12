import 'package:flutter/foundation.dart';

import '../data/room_page.dart';
import '../data/room_repository.dart';
import '../data/result.dart';
import 'room.dart';

/// Independent query results; full RoomModel remains the source for relations/counts.
class CatalogModel extends ChangeNotifier {
  CatalogModel(this.repository);
  final RoomRepository repository;
  List<Room> _items = [];
  List<Room> get items => List.unmodifiable(_items);
  String query = '';
  bool lab = false, small = false, projector = false;
  int total = 0;
  int _page = 0;
  int _generation = 0;
  bool busy = false;
  bool _disposed = false;
  String? error;
  bool get hasMore => _items.length < total;

  Future<void> search(String value) async {
    query = value.trim();
    _generation++;
    _page = 0;
    _items = [];
    total = 0;
    busy = false;
    await loadMore();
  }

  Future<void> loadMore() async {
    if (busy || _disposed || (_page > 0 && !hasMore)) return;
    final generation = _generation;
    final next = _page + 1;
    busy = true;
    error = null;
    notifyListeners();
    Result<RoomPage> result;
    if (repository is PagedRooms) {
      result = await (repository as PagedRooms).fetchPage(
        page: next,
        search: query,
        lab: lab,
        small: small,
        projector: projector,
      );
    } else {
      // Test fakes retain the L4 interface.
      result = switch (await repository.fetchAll()) {
        Err(:final msg) => Err(msg),
        Ok(:final value) => (() {
          final filtered = value
              .where(
                (r) =>
                    r.name.toLowerCase().contains(query.toLowerCase()) &&
                    (!lab || r.type == 'Лаборатория') &&
                    (!small || r.capacity <= 20) &&
                    (!projector || r.equipment.contains('Проектор')),
              )
              .toList();
          return Ok(
            RoomPage(
              filtered.skip((next - 1) * 20).take(20).toList(),
              filtered.length,
            ),
          );
        })(),
      };
    }
    if (_disposed || generation != _generation) return;
    switch (result) {
      case Err(:final msg):
        error = msg;
      case Ok(:final value):
        final seen = _items.map((r) => r.id).toSet();
        if (value.items.any((r) => !seen.add(r.id)) ||
            (value.items.isEmpty && _items.length < value.total)) {
          error = 'Список изменился. Обновите поиск';
        } else {
          _items = [..._items, ...value.items];
          total = value.total;
          _page = next;
        }
    }
    busy = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
