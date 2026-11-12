import '../models/booking.dart';
import 'api_client.dart';
import 'booking_repository.dart';
import 'result.dart';

class HttpBookingRepository implements BookingRepository {
  HttpBookingRepository(this.api);
  final ApiClient api;
  String _path(String id) => '/bookings/${Uri.encodeComponent(id)}';
  Booking _decode(Object? value) =>
      Booking.fromJson(value as Map<String, dynamic>);

  @override
  Future<Result<List<Booking>>> fetchAll() =>
      api.allPages('/bookings', Booking.fromJson, (b) => b.id);
  @override
  Future<Result<Booking>> fetchById(String id) =>
      api.request('GET', _path(id), decode: _decode);
  @override
  Future<Result<Booking>> create(Booking draft) => api.request(
    'POST',
    '/bookings',
    expectedStatus: 201,
    body: draft.toJson,
    decode: _decode,
  );
  @override
  Future<Result<Booking>> update(Booking item) => api.request(
    'PUT',
    _path(item.id),
    body: () => item.status == BookingStatus.cancelled
        ? {'status': 'cancelled'}
        : item.toJson(),
    decode: _decode,
  );
  @override
  Future<Result<void>> delete(String id) =>
      api.request('DELETE', _path(id), expectedStatus: 204, decode: (_) {});
}
