import 'dart:convert';

import '../models/room.dart';
import 'api_client.dart';
import 'result.dart';
import 'room_repository.dart';
import 'room_page.dart';

class HttpRoomRepository implements RoomRepository, PagedRooms {
  HttpRoomRepository(this.api);
  final ApiClient api;
  @override
  Future<Result<RoomPage>> fetchPage({
    int page = 1,
    int limit = 20,
    String search = '',
    bool lab = false,
    bool small = false,
    bool projector = false,
  }) => api.request(
    'GET',
    '/rooms',
    query: {
      'page': '$page',
      'limit': '$limit',
      'search': search,
      if (lab) 'type': 'Лаборатория',
      if (small) 'maxCapacity': '20',
      if (projector) 'projector': 'true',
    },
    decode: (value) {
      final json = value as Map<String, dynamic>;
      final rows = (json['items'] as List)
          .map((r) => Room.fromJson(r as Map<String, dynamic>))
          .toList();
      final total = json['total'] as int;
      if (json['page'] != page ||
          json['limit'] != limit ||
          total < 0 ||
          rows.length > limit) {
        throw const FormatException('Invalid page');
      }
      return RoomPage(rows, total);
    },
  );
  String _path(String id) => '/rooms/${Uri.encodeComponent(id)}';
  Room _decode(Object? value) => Room.fromJson(value as Map<String, dynamic>);

  @override
  Future<Result<List<Room>>> fetchAll() =>
      api.allPages('/rooms', Room.fromJson, (r) => r.id);
  @override
  Future<Result<Room>> fetchById(String id) =>
      api.request('GET', _path(id), decode: _decode);
  @override
  Future<Result<Room>> create(Room draft) => api.request(
    'POST',
    '/rooms',
    expectedStatus: 201,
    body: draft.toJson,
    decode: _decode,
  );
  @override
  Future<Result<void>> delete(String id) =>
      api.request('DELETE', _path(id), expectedStatus: 204, decode: (_) {});

  @override
  Future<Result<Room>> update(Room item) async {
    final token = api.tokenProvider();
    final result = await fetchById(item.id);
    if (result case Err(:final msg)) return Err(msg);
    if (api.tokenProvider() != token) {
      return const Err(ApiClient.sessionChanged);
    }
    final current = (result as Ok<Room>).value;
    bool metadataChanged;
    try {
      metadataChanged =
          jsonEncode(current.toJson()) != jsonEncode(item.toJson());
    } on FormatException {
      return const Err('Данные помещения имеют неверный формат');
    }
    final favoriteChanged = current.isFavorite != item.isFavorite;
    // Two independent resources cannot be atomically updated by this API.
    if (metadataChanged && favoriteChanged) {
      return const Err('Изменяйте помещение и избранное отдельными действиями');
    }
    if (metadataChanged) {
      return api.request(
        'PUT',
        _path(item.id),
        body: item.toJson,
        decode: _decode,
      );
    }
    if (!favoriteChanged) return Ok(current);
    final favoritePath = '/favorites/${Uri.encodeComponent(item.id)}';
    if (item.isFavorite) {
      return api.request('PUT', favoritePath, decode: _decode);
    }
    return api.request(
      'DELETE',
      favoritePath,
      expectedStatus: 204,
      decode: (_) => current.copyWith(isFavorite: false),
    );
  }
}
