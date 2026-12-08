class IsoWeekDate {
  final int isoYear;
  final int isoWeek;
  final int isoWeekday; // 1 (Monday) .. 7 (Sunday)

  const IsoWeekDate({
    required this.isoYear,
    required this.isoWeek,
    required this.isoWeekday,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IsoWeekDate &&
          isoYear == other.isoYear &&
          isoWeek == other.isoWeek &&
          isoWeekday == other.isoWeekday;

  @override
  int get hashCode => Object.hash(isoYear, isoWeek, isoWeekday);

  @override
  String toString() =>
      'IsoWeekDate(year: $isoYear, week: $isoWeek, weekday: $isoWeekday)';
}

class IsoCalendar {
  IsoCalendar._();

  /// Timeline vertical boundaries in minutes since midnight:
  /// 05:00 = 300 minutes, 22:10 = 1330 minutes.
  static const int timelineStartMinutes = 300;
  static const int timelineEndMinutes = 1330;

  static const List<String> _enWeekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static const List<String> _viWeekdays = [
    'Thứ Hai',
    'Thứ Ba',
    'Thứ Tư',
    'Thứ Năm',
    'Thứ Sáu',
    'Thứ Bảy',
    'Chủ Nhật',
  ];

  static const List<String> _enShortWeekdays = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static const List<String> _viShortWeekdays = [
    'T2',
    'T3',
    'T4',
    'T5',
    'T6',
    'T7',
    'CN',
  ];

  /// Converts a local [DateTime] into ISO 8601 week date where Week 1 is the
  /// week containing January 4th (and the first Thursday of the ISO year).
  static IsoWeekDate toIsoWeekDate(DateTime date) {
    final d = DateTime.utc(date.year, date.month, date.day);
    final thursday = d.add(Duration(days: DateTime.thursday - d.weekday));
    final isoYear = thursday.year;
    final jan4 = DateTime.utc(isoYear, 1, 4);
    final week1Monday = jan4.subtract(Duration(days: jan4.weekday - 1));
    final isoWeek = (d.difference(week1Monday).inDays ~/ 7) + 1;
    return IsoWeekDate(
      isoYear: isoYear,
      isoWeek: isoWeek,
      isoWeekday: d.weekday,
    );
  }

  /// Converts ISO 8601 (isoYear, isoWeek, isoWeekday 1..7) into a local
  /// [DateTime] at midnight.
  /// Example: `fromIsoCalendar(2027, 1, 1) == DateTime(2027, 1, 4)`.
  static DateTime fromIsoCalendar(int isoYear, int isoWeek, int isoWeekday) {
    final jan4 = DateTime.utc(isoYear, 1, 4);
    final week1Monday = jan4.subtract(Duration(days: jan4.weekday - 1));
    final target = week1Monday.add(
      Duration(days: (isoWeek - 1) * 7 + (isoWeekday - 1)),
    );
    return DateTime(target.year, target.month, target.day);
  }

  /// Resolves the ISO year for a semester string (e.g. "20261", "20262")
  /// and an ISO week number, handling cross-year Semester 1 (weeks < 20 roll
  /// into baseYear + 1).
  static int resolveIsoYear(String semester, int week) {
    final trimmed = semester.trim();
    final baseYear = trimmed.length >= 4
        ? (int.tryParse(trimmed.substring(0, 4)) ?? DateTime.now().year)
        : DateTime.now().year;

    if (trimmed.endsWith('1') && week < 20) {
      return baseYear + 1;
    }
    if (trimmed.endsWith('2') || trimmed.endsWith('3')) {
      return baseYear + 1;
    }
    return baseYear;
  }

  static String weekdayName(int isoWeekday, String lang) {
    final idx = (isoWeekday - 1).clamp(0, 6);
    if (lang.toLowerCase().startsWith('vi')) {
      return _viWeekdays[idx];
    }
    return _enWeekdays[idx];
  }

  static String shortWeekdayName(int isoWeekday, String lang) {
    final idx = (isoWeekday - 1).clamp(0, 6);
    if (lang.toLowerCase().startsWith('vi')) {
      return _viShortWeekdays[idx];
    }
    return _enShortWeekdays[idx];
  }

  /// Formats e.g. `"Week 1, Monday"` (EN) or `"Tuần 1, Thứ Hai"` (VI).
  static String formatHeaderWeekDay(DateTime date, String lang) {
    final wd = toIsoWeekDate(date);
    final dayLabel = weekdayName(wd.isoWeekday, lang);
    if (lang.toLowerCase().startsWith('vi')) {
      return 'Tuần ${wd.isoWeek}, $dayLabel';
    }
    return 'Week ${wd.isoWeek}, $dayLabel';
  }

  /// Formats date as `dd/MM/yyyy` (e.g. `"04/01/2027"`).
  static String formatDateDdMmYyyy(DateTime date) {
    final d = date.day.toString().padLeft(2, '0');
    final m = date.month.toString().padLeft(2, '0');
    final y = date.year.toString().padLeft(4, '0');
    return '$d/$m/$y';
  }

  /// Formats 24-hour clock as `HH:mm:ss` (e.g. `"14:05:09"`).
  static String formatClock24h(DateTime date) {
    final h = date.hour.toString().padLeft(2, '0');
    final m = date.minute.toString().padLeft(2, '0');
    final s = date.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  /// Period label starting at 06:00 (`'(1)'`) up to 22:00 (`'(17)'`).
  /// Returns `null` for hours outside 6..22 (such as 5).
  static String? periodLabelForHour(int hour) {
    if (hour >= 6 && hour <= 22) {
      return '(${hour - 5})';
    }
    return null;
  }

  /// Parses `"HH:MM"` into minutes since midnight.
  static int parseMinutes(String hhmm) {
    final parts = hhmm.trim().split(':');
    if (parts.length < 2) return 0;
    final h = int.tryParse(parts[0].trim()) ?? 0;
    final m = int.tryParse(parts[1].trim()) ?? 0;
    return h * 60 + m;
  }

  /// Returns the Monday of the ISO week containing [date].
  static DateTime startOfIsoWeek(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return d.subtract(Duration(days: d.weekday - 1));
  }
}
