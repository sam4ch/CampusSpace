import '../models/room.dart';
import 'result.dart';

class RoomPage {
  const RoomPage(this.items, this.total);
  final List<Room> items;
  final int total;
}

abstract interface class PagedRooms {
  Future<Result<RoomPage>> fetchPage({
    int page = 1,
    int limit = 20,
    String search = '',
    bool lab = false,
    bool small = false,
    bool projector = false,
  });
}
