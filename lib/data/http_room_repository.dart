import 'dart:convert';

import '../models/room.dart';
import 'api_client.dart';
import 'result.dart';
import 'room_repository.dart';

class HttpRoomRepository implements RoomRepository {
  HttpRoomRepository(this.api);
  final ApiClient api;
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
