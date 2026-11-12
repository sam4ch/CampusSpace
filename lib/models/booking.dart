import 'json_fields.dart';

enum BookingStatus { pending, approved, rejected, cancelled, completed }

class Booking {
  const Booking({
    required this.id,
    required this.roomId,
    required this.date,
    required this.time,
    required this.participants,
    required this.purpose,
    required this.status,
  });

  final String id;
  final String roomId;
  final String date;
  final String time;
  final int participants;
  final String purpose;
  final BookingStatus status;

  factory Booking.fromJson(Map<String, dynamic> json) {
    final status = switch (json['status']) {
      'pending' => BookingStatus.pending,
      'approved' => BookingStatus.approved,
      'rejected' => BookingStatus.rejected,
      'cancelled' => BookingStatus.cancelled,
      'completed' => BookingStatus.completed,
      _ => throw const FormatException('Unknown booking status'),
    };
    final time =
        '${JsonFields.time(json['startTime'])}–${JsonFields.time(json['endTime'])}';
    JsonFields.interval(time);
    final participants = json['participants'] as int;
    if (participants < 1) throw const FormatException('Invalid participants');
    return Booking(
      id: JsonFields.id(json['id']),
      roomId: JsonFields.id(json['roomId']),
      date: JsonFields.displayDate(json['date']),
      time: time,
      participants: participants,
      purpose: json['purpose'] as String,
      status: status,
    );
  }

  Map<String, dynamic> toJson() {
    final interval = JsonFields.interval(time);
    return {
      'roomId': JsonFields.numericId(roomId),
      'date': JsonFields.apiDate(date),
      'startTime': interval[0],
      'endTime': interval[1],
      'participants': participants,
      'purpose': purpose,
      'status': status.name,
    };
  }

  bool get isActive =>
      status == BookingStatus.pending || status == BookingStatus.approved;

  Booking copyWith({String? id, BookingStatus? status, String? date}) =>
      Booking(
        id: id ?? this.id,
        roomId: roomId,
        date: date ?? this.date,
        time: time,
        participants: participants,
        purpose: purpose,
        status: status ?? this.status,
      );
}
