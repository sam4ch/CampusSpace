/// Strict wire-format conversions; no widgets, network or locale dependency.
abstract final class JsonFields {
  static String id(Object? value) {
    final id = value as int;
    if (id < 1) throw const FormatException('Invalid ID');
    return '$id';
  }

  static int numericId(String value) {
    final id = int.parse(value);
    if (id < 1) throw const FormatException('Invalid ID');
    return id;
  }

  static String time(Object? value) {
    final text = value as String;
    if (!RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(text)) {
      throw const FormatException('Invalid time');
    }
    return text;
  }

  static List<String> interval(String value) {
    final parts = value.split('–');
    if (parts.length != 2) throw const FormatException('Invalid interval');
    final start = time(parts[0]);
    final end = time(parts[1]);
    if (start.compareTo(end) >= 0) {
      throw const FormatException('Invalid interval');
    }
    return [start, end];
  }

  static DateTime _date(int year, int month, int day) {
    final date = DateTime(year, month, day);
    if (year < 1 ||
        date.year != year ||
        date.month != month ||
        date.day != day) {
      throw const FormatException('Invalid date');
    }
    return date;
  }

  static String displayDate(Object? value) {
    final text = value as String;
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
      throw const FormatException('Invalid ISO date');
    }
    final parts = text.split('-');
    _date(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
    return '${parts[2]}.${parts[1]}.${parts[0]}';
  }

  static String apiDate(String value) {
    if (!RegExp(r'^\d{2}\.\d{2}\.\d{4}$').hasMatch(value)) {
      throw const FormatException('Invalid display date');
    }
    final parts = value.split('.');
    _date(int.parse(parts[2]), int.parse(parts[1]), int.parse(parts[0]));
    return '${parts[2]}-${parts[1]}-${parts[0]}';
  }
}
