import 'json_fields.dart';

class Room {
  const Room({
    required this.id,
    required this.name,
    required this.building,
    required this.floor,
    required this.type,
    required this.capacity,
    required List<String> equipment,
    required this.description,
    required this.hours,
    this.isFavorite = false,
    // Keep the public named argument while exposing equipment only read-only.
    // ignore: prefer_initializing_formals
  }) : _equipment = equipment;

  final String id;
  final String name;
  final String building;
  final int floor;
  final String type;
  final int capacity;
  final List<String> _equipment;
  List<String> get equipment => List.unmodifiable(_equipment);
  final String description;
  final String hours;
  final bool isFavorite;

  factory Room.fromJson(Map<String, dynamic> json) {
    final hours =
        '${JsonFields.time(json['opensAt'])}–${JsonFields.time(json['closesAt'])}';
    JsonFields.interval(hours);
    final capacity = json['capacity'] as int;
    if (capacity < 1) throw const FormatException('Invalid capacity');
    return Room(
      id: JsonFields.id(json['id']),
      name: json['name'] as String,
      building: json['building'] as String,
      floor: json['floor'] as int,
      type: json['type'] as String,
      capacity: capacity,
      equipment: (json['equipment'] as List).map((e) => e as String).toList(),
      description: json['description'] as String,
      hours: hours,
      isFavorite: json['isFavorite'] as bool,
    );
  }

  /// Server owns id, createdAt and the per-user isFavorite projection.
  Map<String, dynamic> toJson() {
    final interval = JsonFields.interval(hours);
    return {
      'name': name,
      'building': building,
      'floor': floor,
      'type': type,
      'capacity': capacity,
      'equipment': equipment,
      'description': description,
      'opensAt': interval[0],
      'closesAt': interval[1],
    };
  }

  Room copyWith({String? id, bool? isFavorite}) => Room(
    id: id ?? this.id,
    name: name,
    building: building,
    floor: floor,
    type: type,
    capacity: capacity,
    equipment: equipment,
    description: description,
    hours: hours,
    isFavorite: isFavorite ?? this.isFavorite,
  );
}
