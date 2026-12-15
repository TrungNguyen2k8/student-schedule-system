import 'dart:convert';
import 'dart:typed_data';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';

class MyBkParsedCourse {
  final String semester;
  final String courseCode;
  final String subjectName;
  final double credits;
  final String groupSection;
  final int isoWeekday;
  final String periodRange;
  final String startTime;
  final String endTime;
  final String room;
  final String campus;
  final List<int> specificWeeks;
  final String instructor;
  final String instructorEmail;

  const MyBkParsedCourse({
    required this.semester,
    required this.courseCode,
    required this.subjectName,
    required this.credits,
    required this.groupSection,
    required this.isoWeekday,
    required this.periodRange,
    required this.startTime,
    required this.endTime,
    required this.room,
    required this.campus,
    required this.specificWeeks,
    this.instructor = '',
    this.instructorEmail = '',
  });
}

class MyBkParsedExam {
  final String semester;
  final String courseCode;
  final String subjectName;
  final String groupSection;
  final String exactDate; // YYYY-MM-DD
  final String examType; // GK | CK
  final String campus;
  final String room;
  final int isoWeekday;
  final int isoWeek;
  final String startTime; // HH:MM
  final String endTime; // HH:MM
  final int durationMinutes;
  final String lastUpdated;
  final String instructor;
  final double credits;

  const MyBkParsedExam({
    required this.semester,
    required this.courseCode,
    required this.subjectName,
    required this.groupSection,
    required this.exactDate,
    required this.examType,
    required this.campus,
    required this.room,
    required this.isoWeekday,
    required this.isoWeek,
    required this.startTime,
    required this.endTime,
    required this.durationMinutes,
    this.lastUpdated = '',
    this.instructor = '',
    this.credits = 0.0,
  });
}

class MyBkParser {
  MyBkParser._();

  static const int examPrepBufferMinutes = 15;

  static final RegExp _timeRangeRegex = RegExp(
    r'^\s*(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})\s*$',
  );
  static final RegExp _examTimeRegex = RegExp(
    r'^\s*(\d{1,2})\s*[gG:]\s*(\d{2})\s*$',
  );
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _hyphenBreakRegex = RegExp(r'-\s+');
  static final RegExp _semesterPrefixRegex = RegExp(r'^\d{4}');
  static final RegExp _digitsOnlyRegex = RegExp(r'^\d+$');
  static final RegExp _isoDateRegex = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  static String cleanCellText(
    Object? value, {
    bool collapseHyphenBreaks = false,
  }) {
    var text =
        (value?.toString() ?? '').replaceAll(_whitespaceRegex, ' ').trim();
    if (collapseHyphenBreaks) {
      text = text.replaceAll(_hyphenBreakRegex, '-');
    }
    return text;
  }

  static bool _isBlankOrDash(Object? value) {
    final text = cleanCellText(value);
    return text.isEmpty || text == '--';
  }

  static double _parseCredits(Object? value) {
    final text = cleanCellText(value);
    if (text.isEmpty || text == '--') return 0.0;
    return double.tryParse(text) ?? 0.0;
  }

  /// Convert MyBK Vietnamese weekday token ('2'..'8', 'CN', 'Chủ nhật') to ISO weekday 1..7.
  static int? parseWeekdayToIso(String? value) {
    final token = (value ?? '').trim();
    if (token.isEmpty || token == '--') return null;
    if (token == '2' ||
        token == '3' ||
        token == '4' ||
        token == '5' ||
        token == '6' ||
        token == '7') {
      return int.parse(token) - 1;
    }
    final lower = token.toLowerCase();
    if (lower == '8' || lower == 'cn' || lower == 'chủ nhật') {
      return 7;
    }
    return null;
  }

  static ({String startTime, String endTime})? parseTimeRange(String value) {
    final normalized = cleanCellText(value);
    final match = _timeRangeRegex.firstMatch(normalized);
    if (match == null) return null;
    final sh = int.parse(match.group(1)!);
    final sm = int.parse(match.group(2)!);
    final eh = int.parse(match.group(3)!);
    final em = int.parse(match.group(4)!);
    if (sh < 0 ||
        sh > 23 ||
        sm < 0 ||
        sm > 59 ||
        eh < 0 ||
        eh > 23 ||
        em < 0 ||
        em > 59) {
      return null;
    }
    final start =
        '${sh.toString().padLeft(2, '0')}:${sm.toString().padLeft(2, '0')}';
    final end =
        '${eh.toString().padLeft(2, '0')}:${em.toString().padLeft(2, '0')}';
    return (startTime: start, endTime: end);
  }

  static ({int hour, int minute})? parseExamStartTime(String value) {
    final normalized = cleanCellText(value);
    final match = _examTimeRegex.firstMatch(normalized);
    if (match == null) return null;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return (hour: hour, minute: minute);
  }

  static ({String courseCode, String subjectName}) splitExamSubject(
    String rawSubject,
  ) {
    final cleaned = cleanCellText(rawSubject);
    final idx = cleaned.indexOf(' - ');
    if (idx >= 0) {
      return (
        courseCode: cleaned.substring(0, idx).trim(),
        subjectName: cleaned.substring(idx + 3).trim(),
      );
    }
    return (courseCode: '', subjectName: cleaned);
  }

  static DateTime? _parseStrictIsoDate(String dateStr) {
    final match = _isoDateRegex.firstMatch(dateStr);
    if (match == null) return null;
    final y = int.parse(match.group(1)!);
    final m = int.parse(match.group(2)!);
    final d = int.parse(match.group(3)!);
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final dt = DateTime(y, m, d);
    if (dt.year != y || dt.month != m || dt.day != d) return null;
    return dt;
  }

  /// Parse 12-column MyBK `tkb` schedule rows into validated [MyBkParsedCourse] objects.
  static List<MyBkParsedCourse> parseClassRows(List<List<dynamic>> rows) {
    final courses = <MyBkParsedCourse>[];

    for (final row in rows) {
      if (row.length < 12) continue;

      final semester = (row[0]?.toString() ?? '').trim();
      if (semester.length < 5 || !_semesterPrefixRegex.hasMatch(semester)) {
        continue;
      }

      // Skip placeholder/unscheduled rows where Day, Period, or Time is '--' or blank.
      if (_isBlankOrDash(row[6]) ||
          _isBlankOrDash(row[7]) ||
          _isBlankOrDash(row[8])) {
        continue;
      }

      final isoWeekday = parseWeekdayToIso(row[6]?.toString());
      if (isoWeekday == null) continue;

      final parsedTimes = parseTimeRange(row[8]?.toString() ?? '');
      if (parsedTimes == null) continue;

      final rawWeeks = (row.last?.toString() ?? '').split('|');
      final validWeeks = <int>[];
      final seenWeeks = <int>{};

      for (final token in rawWeeks) {
        final cleaned = token.trim();
        if (!_digitsOnlyRegex.hasMatch(cleaned)) continue;
        final weekNum = int.parse(cleaned);
        if (weekNum < 1 || weekNum > 53 || seenWeeks.contains(weekNum)) {
          continue;
        }
        final isoYear = IsoCalendar.resolveIsoYear(semester, weekNum);
        final resolvedDate = IsoCalendar.fromIsoCalendar(
          isoYear,
          weekNum,
          isoWeekday,
        );
        final roundTrip = IsoCalendar.toIsoWeekDate(resolvedDate);
        if (roundTrip.isoYear != isoYear || roundTrip.isoWeek != weekNum) {
          continue;
        }
        seenWeeks.add(weekNum);
        validWeeks.add(weekNum);
      }

      if (validWeeks.isEmpty) continue;

      courses.add(
        MyBkParsedCourse(
          semester: semester,
          courseCode: cleanCellText(row[1]),
          subjectName: cleanCellText(row[2]),
          credits: _parseCredits(row[3]),
          groupSection: cleanCellText(row[5]),
          isoWeekday: isoWeekday,
          periodRange: cleanCellText(row[7]),
          startTime: parsedTimes.startTime,
          endTime: parsedTimes.endTime,
          room: cleanCellText(row[9], collapseHyphenBreaks: true),
          campus: cleanCellText(row[10], collapseHyphenBreaks: true),
          specificWeeks: validWeeks,
          instructor: '',
        ),
      );
    }

    return courses;
  }

  /// Parse 11-column MyBK `lich-thi` exam rows into validated [MyBkParsedExam] objects.
  static List<MyBkParsedExam> parseExamRows(List<List<dynamic>> rows) {
    final exams = <MyBkParsedExam>[];

    for (final row in rows) {
      if (row.length < 10) continue;

      final semester = cleanCellText(row[0]);
      if (semester.isEmpty ||
          semester == '--' ||
          !_semesterPrefixRegex.hasMatch(semester)) {
        continue;
      }

      final dateStr = cleanCellText(row[3]);
      if (dateStr.isEmpty || dateStr == '--') continue;
      final examDate = _parseStrictIsoDate(dateStr);
      if (examDate == null) continue;

      final startHm = parseExamStartTime(row[8]?.toString() ?? '');
      if (startHm == null) continue;

      final durationRaw = cleanCellText(row[9]);
      if (!_digitsOnlyRegex.hasMatch(durationRaw)) continue;
      final durationMinutes = int.parse(durationRaw);
      if (durationMinutes <= 0) continue;

      final startDt = DateTime(
        examDate.year,
        examDate.month,
        examDate.day,
        startHm.hour,
        startHm.minute,
      );
      var endDt = startDt.add(
        Duration(minutes: durationMinutes + examPrepBufferMinutes),
      );
      if (endDt.day != examDate.day ||
          endDt.month != examDate.month ||
          endDt.year != examDate.year) {
        endDt = DateTime(examDate.year, examDate.month, examDate.day, 23, 59);
      }

      final split = splitExamSubject(row[1]?.toString() ?? '');
      if (split.subjectName.isEmpty) continue;

      final examType = cleanCellText(row[4]).toUpperCase();
      final isoCal = IsoCalendar.toIsoWeekDate(examDate);
      final lastUpdated = row.length > 10 ? cleanCellText(row[10]) : '';

      final startTime =
          '${startHm.hour.toString().padLeft(2, '0')}:${startHm.minute.toString().padLeft(2, '0')}';
      final endTime =
          '${endDt.hour.toString().padLeft(2, '0')}:${endDt.minute.toString().padLeft(2, '0')}';

      exams.add(
        MyBkParsedExam(
          semester: semester,
          courseCode: split.courseCode,
          subjectName: split.subjectName,
          groupSection: cleanCellText(row[2]),
          exactDate: dateStr,
          examType: examType,
          campus: cleanCellText(row[5], collapseHyphenBreaks: true),
          room: cleanCellText(row[6], collapseHyphenBreaks: true),
          isoWeekday: examDate.weekday,
          isoWeek: isoCal.isoWeek,
          startTime: startTime,
          endTime: endTime,
          durationMinutes: durationMinutes,
          lastUpdated: lastUpdated,
          instructor: '',
        ),
      );
    }

    return exams;
  }

  static List<int> _extractValidWeeks(
    String semester,
    int isoWeekday,
    String rawWeeksText,
  ) {
    final validWeeks = <int>[];
    final seenWeeks = <int>{};
    for (final token in rawWeeksText.split('|')) {
      final cleaned = token.trim();
      if (!_digitsOnlyRegex.hasMatch(cleaned)) continue;
      final weekNum = int.parse(cleaned);
      if (weekNum < 1 || weekNum > 53 || seenWeeks.contains(weekNum)) {
        continue;
      }
      final isoYear = IsoCalendar.resolveIsoYear(semester, weekNum);
      final resolvedDate = IsoCalendar.fromIsoCalendar(
        isoYear,
        weekNum,
        isoWeekday,
      );
      final roundTrip = IsoCalendar.toIsoWeekDate(resolvedDate);
      if (roundTrip.isoYear != isoYear || roundTrip.isoWeek != weekNum) {
        continue;
      }
      seenWeeks.add(weekNum);
      validWeeks.add(weekNum);
    }
    return validWeeks;
  }

  static String formatInstructorName(Object? lastName, Object? firstName) {
    final parts = [
      cleanCellText(lastName),
      cleanCellText(firstName),
    ].where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '';
    final joined = parts.join(' ');
    if (joined == joined.toUpperCase() && joined != joined.toLowerCase()) {
      return joined
          .split(' ')
          .where((w) => w.isNotEmpty)
          .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
          .join(' ');
    }
    return joined;
  }

  static dynamic unwrapJsonData(Object? payload) {
    if (payload is Map && payload.containsKey('data')) {
      return payload['data'];
    }
    return payload;
  }

  static String? resolveSemesterFromShortList(
    Object? payload, {
    String? requested,
  }) {
    final unwrapped = unwrapJsonData(payload);
    final items = unwrapped is List ? unwrapped : const <dynamic>[];
    final req = (requested ?? '').trim();

    if (req.isNotEmpty) {
      for (final raw in items) {
        if (raw is! Map) continue;
        final code = cleanCellText(raw['code']);
        final nameVi = cleanCellText(raw['nameVi']);
        final nameEn = cleanCellText(raw['nameEn']);
        if (code == req || nameVi.contains(req) || nameEn.contains(req)) {
          return code.isNotEmpty ? code : req;
        }
      }
      if (req.length >= 5 && _semesterPrefixRegex.hasMatch(req)) {
        return req;
      }
      return null;
    }

    for (final raw in items) {
      if (raw is! Map) continue;
      if (raw['isCurrent'] == true) {
        final code = cleanCellText(raw['code']);
        if (code.length >= 5 && _semesterPrefixRegex.hasMatch(code)) {
          return code;
        }
      }
    }

    final validCodes = <String>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final code = cleanCellText(raw['code']);
      if (code.length >= 5 && _digitsOnlyRegex.hasMatch(code)) {
        validCodes.add(code);
      }
    }
    if (validCodes.isEmpty) return null;
    validCodes.sort((a, b) => int.parse(b).compareTo(int.parse(a)));
    return validCodes.first;
  }

  static String? _parseSingleTime(Object? value) {
    final hm = parseExamStartTime(value?.toString() ?? '');
    if (hm == null) return null;
    return '${hm.hour.toString().padLeft(2, '0')}:${hm.minute.toString().padLeft(2, '0')}';
  }

  static bool _isTruthyFlag(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final low = value.trim().toLowerCase();
      return low == '1' || low == 'true' || low == 'yes' || low == 'y';
    }
    return false;
  }

  /// Parse JSON objects from `/api/v1/student/schedule`.
  static List<MyBkParsedCourse> parseClassJson(
    Object? payload, {
    String fallbackSemester = '',
  }) {
    final unwrapped = unwrapJsonData(payload);
    if (unwrapped is! List) return const [];

    final courses = <MyBkParsedCourse>[];
    for (final raw in unwrapped) {
      if (raw is! Map) continue;

      var semester = cleanCellText(raw['semesterYearCode'] ?? fallbackSemester);
      if (semester.isEmpty) {
        final acYear = cleanCellText(
          raw['academicYear'] ?? raw['calendarYear'],
        );
        final semNum = cleanCellText(raw['semester']);
        if (_digitsOnlyRegex.hasMatch(acYear) &&
            _digitsOnlyRegex.hasMatch(semNum)) {
          semester = '$acYear$semNum';
        }
      }
      if (semester.length < 5 || !_semesterPrefixRegex.hasMatch(semester)) {
        continue;
      }

      final dayRaw = raw['dayOfWeek'];
      if (dayRaw == null || _isBlankOrDash(dayRaw)) continue;
      final isoWeekday = parseWeekdayToIso(dayRaw.toString());
      if (isoWeekday == null) continue;

      final startTime = _parseSingleTime(raw['startTime']);
      final endTime = _parseSingleTime(raw['endTime']);
      if (startTime == null || endTime == null) continue;

      final weeksRaw = cleanCellText(raw['weekSeriesDisplay']);
      final validWeeks = _extractValidWeeks(semester, isoWeekday, weeksRaw);
      if (validWeeks.isEmpty) continue;

      final subject = raw['subject'] is Map ? raw['subject'] as Map : const {};
      final courseCode = cleanCellText(subject['code']);
      final subjectName = cleanCellText(subject['nameVi'] ?? subject['nameEn']);
      if (subjectName.isEmpty) continue;

      final credits = _parseCredits(
        subject['numOfCredits'] ?? subject['numOfCourseCredits'],
      );
      final groupObj = raw['subjectClassGroup'] is Map
          ? raw['subjectClassGroup'] as Map
          : const {};
      final groupSection = cleanCellText(groupObj['classGroup']);

      var periodRange = '';
      final sl = int.tryParse(cleanCellText(raw['startLesson']));
      final nl = int.tryParse(cleanCellText(raw['numOfLesson']));
      if (sl != null && nl != null && sl > 0 && nl > 0) {
        periodRange = '$sl - ${sl + nl - 1}';
      }

      final roomObj = raw['room'] is Map ? raw['room'] as Map : const {};
      final room = cleanCellText(roomObj['code'], collapseHyphenBreaks: true);
      final buildingObj =
          roomObj['building'] is Map ? roomObj['building'] as Map : const {};
      final campusObj = buildingObj['campus'] is Map
          ? buildingObj['campus'] as Map
          : const {};
      final campus = cleanCellText(
        campusObj['code'],
        collapseHyphenBreaks: true,
      );

      final empObj = raw['employee'] is Map ? raw['employee'] as Map : const {};
      final instructor = formatInstructorName(
        empObj['lastName'],
        empObj['firstName'],
      );
      final instructorEmail = cleanCellText(empObj['email']);

      courses.add(
        MyBkParsedCourse(
          semester: semester,
          courseCode: courseCode,
          subjectName: subjectName,
          credits: credits,
          groupSection: groupSection,
          isoWeekday: isoWeekday,
          periodRange: periodRange,
          startTime: startTime,
          endTime: endTime,
          room: room,
          campus: campus,
          specificWeeks: validWeeks,
          instructor: instructor,
          instructorEmail: instructorEmail,
        ),
      );
    }

    return courses;
  }

  /// Parse JSON objects from `/api/thoi-khoa-bieu/lich-thi-sinh-vien/v1` with +15m buffer.
  static List<MyBkParsedExam> parseExamJson(
    Object? payload, {
    String fallbackSemester = '',
  }) {
    final unwrapped = unwrapJsonData(payload);
    if (unwrapped is! List) return const [];

    final exams = <MyBkParsedExam>[];
    for (final raw in unwrapped) {
      if (raw is! Map) continue;
      if (_isTruthyFlag(raw['HIDDEN_FLAG'])) continue;

      var semester = cleanCellText(raw['MANAMHOCHOCKY'] ?? fallbackSemester);
      if (semester.isEmpty) {
        final namhoc = cleanCellText(raw['NAMHOC']);
        final hocky = cleanCellText(raw['HOCKY']);
        if (_digitsOnlyRegex.hasMatch(namhoc) &&
            _digitsOnlyRegex.hasMatch(hocky)) {
          semester = '$namhoc$hocky';
        }
      }
      if (semester.isEmpty ||
          semester == '--' ||
          !_semesterPrefixRegex.hasMatch(semester)) {
        continue;
      }

      var dateStr = cleanCellText(raw['NGAYTHI']);
      if (dateStr.length >= 10 && dateStr.contains('T')) {
        dateStr = dateStr.substring(0, 10);
      }
      if (dateStr.isEmpty || dateStr == '--') continue;
      final examDate = _parseStrictIsoDate(dateStr);
      if (examDate == null) continue;

      final startHm = parseExamStartTime(raw['GIOBD']?.toString() ?? '');
      if (startHm == null) continue;

      final durationRaw = cleanCellText(raw['GIO_SOPHUT']);
      if (!_digitsOnlyRegex.hasMatch(durationRaw)) continue;
      final durationMinutes = int.parse(durationRaw);
      if (durationMinutes <= 0) continue;

      final startDt = DateTime(
        examDate.year,
        examDate.month,
        examDate.day,
        startHm.hour,
        startHm.minute,
      );
      var endDt = startDt.add(
        Duration(minutes: durationMinutes + examPrepBufferMinutes),
      );
      if (endDt.day != examDate.day ||
          endDt.month != examDate.month ||
          endDt.year != examDate.year) {
        endDt = DateTime(examDate.year, examDate.month, examDate.day, 23, 59);
      }

      final courseCode = cleanCellText(raw['MAMONHOC']);
      final subjectName = cleanCellText(raw['TENMONHOC']);
      if (subjectName.isEmpty) continue;

      final examType = cleanCellText(raw['LOAITHI']).toUpperCase();
      final isoCal = IsoCalendar.toIsoWeekDate(examDate);

      final startTime =
          '${startHm.hour.toString().padLeft(2, '0')}:${startHm.minute.toString().padLeft(2, '0')}';
      final endTime =
          '${endDt.hour.toString().padLeft(2, '0')}:${endDt.minute.toString().padLeft(2, '0')}';

      exams.add(
        MyBkParsedExam(
          semester: semester,
          courseCode: courseCode,
          subjectName: subjectName,
          groupSection: cleanCellText(raw['NHOMLOP']),
          exactDate: dateStr,
          examType: examType,
          campus: cleanCellText(raw['MACOSO'], collapseHyphenBreaks: true),
          room: cleanCellText(raw['MAPHONG'], collapseHyphenBreaks: true),
          isoWeekday: examDate.weekday,
          isoWeek: isoCal.isoWeek,
          startTime: startTime,
          endTime: endTime,
          durationMinutes: durationMinutes,
          lastUpdated: cleanCellText(raw['LASTUPDATED_TIME']),
          instructor: '',
          credits: _parseCredits(raw['SOTC']),
        ),
      );
    }

    return exams;
  }

  static String subjectColorHex(
    String courseCode,
    String subjectName,
    Map<String, String> assigned,
  ) {
    final trimmedCode = courseCode.trim();
    final key = (trimmedCode.isNotEmpty ? trimmedCode : subjectName.trim())
        .toUpperCase();
    return assigned.putIfAbsent(key, () {
      final color = AppTheme
          .coursePalette[assigned.length % AppTheme.coursePalette.length];
      return AppTheme.colorToHex(color);
    });
  }

  /// Convert parsed MyBK classes and exams into [ScheduleItem] entries with deterministic IDs.
  static List<ScheduleItem> buildScheduleItems({
    required List<MyBkParsedCourse> courses,
    required List<MyBkParsedExam> exams,
    DateTime? now,
  }) {
    final timestamp = now ?? DateTime.now();
    final colorBySubject = <String, String>{};
    final creditsByCode = <String, double>{};
    final seenIds = <String, int>{};
    final items = <ScheduleItem>[];

    String uniqueId(String prefix, String rawKey) {
      final digest = computeSnapshotHash(rawKey).substring(0, 16);
      final base = '${prefix}_$digest';
      final count = (seenIds[base] ?? 0) + 1;
      seenIds[base] = count;
      return count == 1 ? base : '${base}_$count';
    }

    for (final course in courses) {
      final normalizedCode = course.courseCode.trim().toUpperCase();
      if (normalizedCode.isNotEmpty && course.credits > 0) {
        creditsByCode[normalizedCode] = course.credits;
      }
      final colorHex = subjectColorHex(
        course.courseCode,
        course.subjectName,
        colorBySubject,
      );
      final weeksSorted = List<int>.from(course.specificWeeks)..sort();
      final idKey = [
        course.semester,
        course.courseCode,
        course.subjectName,
        course.groupSection,
        course.isoWeekday.toString(),
        course.startTime,
        course.endTime,
        course.room,
        course.periodRange,
        weeksSorted.join(','),
      ].join('|');

      items.add(
        ScheduleItem(
          id: uniqueId('mybk_cls', idKey),
          source: 'mybk',
          eventType: 'class',
          examType: null,
          exactDate: null,
          semester: course.semester,
          courseCode: course.courseCode,
          subjectName: course.subjectName,
          room: course.room,
          campus: course.campus,
          groupSection: course.groupSection,
          instructor: course.instructor,
          instructorEmail: course.instructorEmail,
          credits: course.credits,
          isoWeekday: course.isoWeekday,
          periodRange: course.periodRange,
          startTime: course.startTime,
          endTime: course.endTime,
          specificWeeks: List<int>.from(course.specificWeeks),
          colorHex: colorHex,
          reminderEnabled: true,
          reminderLeadMinutes: 60,
          isDeleted: false,
          dirty: false,
          updatedAt: timestamp,
        ),
      );
    }

    for (final exam in exams) {
      final idKey = [
        exam.semester,
        exam.exactDate,
        exam.startTime,
        exam.endTime,
        exam.courseCode,
        exam.subjectName,
        exam.examType,
        exam.groupSection,
        exam.room,
      ].join('|');

      items.add(
        ScheduleItem(
          id: uniqueId('mybk_exm', idKey),
          source: 'mybk',
          eventType: 'exam',
          examType: exam.examType.isEmpty ? null : exam.examType,
          exactDate: exam.exactDate,
          semester: exam.semester,
          courseCode: exam.courseCode,
          subjectName: exam.subjectName,
          room: exam.room,
          campus: exam.campus,
          groupSection: exam.groupSection,
          instructor: exam.instructor,
          credits: exam.credits > 0
              ? exam.credits
              : (creditsByCode[exam.courseCode.trim().toUpperCase()] ?? 0.0),
          isoWeekday: exam.isoWeekday,
          periodRange: '${exam.durationMinutes} + $examPrepBufferMinutes min',
          startTime: exam.startTime,
          endTime: exam.endTime,
          specificWeeks: [exam.isoWeek],
          colorHex: AppTheme.examColorHex,
          reminderEnabled: true,
          reminderLeadMinutes: 60,
          isDeleted: false,
          dirty: false,
          updatedAt: timestamp,
        ),
      );
    }

    return items;
  }

  /// Build deterministically sorted canonical JSON identical to `backend/app/scraper/snapshot.py`.
  static String buildCanonicalSnapshotJson({
    required String semester,
    required List<MyBkParsedCourse> courses,
    List<MyBkParsedExam> exams = const [],
  }) {
    final normalizedCourses = courses.map((c) {
      final sortedWeeks = c.specificWeeks.toSet().toList()..sort();
      return <String, dynamic>{
        'campus': c.campus,
        'course_code': c.courseCode,
        'credits': c.credits.toDouble(),
        'end_time': c.endTime,
        'group_section': c.groupSection,
        'instructor': c.instructor,
        'instructor_email': c.instructorEmail,
        'iso_weekday': c.isoWeekday,
        'period_range': c.periodRange,
        'room': c.room,
        'semester': c.semester,
        'specific_weeks': sortedWeeks,
        'start_time': c.startTime,
        'subject_name': c.subjectName,
      };
    }).toList();

    normalizedCourses.sort((a, b) {
      int cmp = (a['semester'] as String).compareTo(b['semester'] as String);
      if (cmp != 0) return cmp;
      cmp = (a['course_code'] as String).compareTo(b['course_code'] as String);
      if (cmp != 0) return cmp;
      cmp = (a['group_section'] as String).compareTo(
        b['group_section'] as String,
      );
      if (cmp != 0) return cmp;
      cmp = (a['iso_weekday'] as int).compareTo(b['iso_weekday'] as int);
      if (cmp != 0) return cmp;
      cmp = (a['start_time'] as String).compareTo(b['start_time'] as String);
      if (cmp != 0) return cmp;
      cmp = (a['end_time'] as String).compareTo(b['end_time'] as String);
      if (cmp != 0) return cmp;
      cmp = (a['room'] as String).compareTo(b['room'] as String);
      if (cmp != 0) return cmp;
      cmp = (a['period_range'] as String).compareTo(
        b['period_range'] as String,
      );
      if (cmp != 0) return cmp;
      final aw = a['specific_weeks'] as List<int>;
      final bw = b['specific_weeks'] as List<int>;
      final minLen = aw.length < bw.length ? aw.length : bw.length;
      for (var i = 0; i < minLen; i++) {
        cmp = aw[i].compareTo(bw[i]);
        if (cmp != 0) return cmp;
      }
      return aw.length.compareTo(bw.length);
    });

    final normalizedExams = exams.map((e) {
      return <String, dynamic>{
        'campus': e.campus,
        'course_code': e.courseCode,
        'duration_minutes': e.durationMinutes,
        'end_time': e.endTime,
        'exact_date': e.exactDate,
        'exam_type': e.examType,
        'group_section': e.groupSection,
        'iso_week': e.isoWeek,
        'iso_weekday': e.isoWeekday,
        'last_updated': e.lastUpdated,
        'room': e.room,
        'semester': e.semester,
        'start_time': e.startTime,
        'subject_name': e.subjectName,
      };
    }).toList();

    normalizedExams.sort((a, b) {
      int cmp = (a['semester'] as String).compareTo(b['semester'] as String);
      if (cmp != 0) return cmp;
      cmp = (a['exact_date'] as String).compareTo(b['exact_date'] as String);
      if (cmp != 0) return cmp;
      cmp = (a['start_time'] as String).compareTo(b['start_time'] as String);
      if (cmp != 0) return cmp;
      cmp = (a['course_code'] as String).compareTo(b['course_code'] as String);
      if (cmp != 0) return cmp;
      cmp = (a['exam_type'] as String).compareTo(b['exam_type'] as String);
      if (cmp != 0) return cmp;
      cmp = (a['group_section'] as String).compareTo(
        b['group_section'] as String,
      );
      if (cmp != 0) return cmp;
      return (a['room'] as String).compareTo(b['room'] as String);
    });

    final root = <String, dynamic>{
      'courses': normalizedCourses,
      'exams': normalizedExams,
      'semester': semester,
    };
    return jsonEncode(root);
  }

  /// Pure-Dart FIPS 180-4 SHA-256 hash returning lowercase hex (matches Python `hashlib.sha256`).
  static String computeSnapshotHash(String canonicalJson) {
    final bytes = utf8.encode(canonicalJson);
    return _sha256Hex(bytes);
  }

  static String _sha256Hex(List<int> data) {
    const k = <int>[
      0x428a2f98,
      0x71374491,
      0xb5c0fbcf,
      0xe9b5dba5,
      0x3956c25b,
      0x59f111f1,
      0x923f82a4,
      0xab1c5ed5,
      0xd807aa98,
      0x12835b01,
      0x243185be,
      0x550c7dc3,
      0x72be5d74,
      0x80deb1fe,
      0x9bdc06a7,
      0xc19bf174,
      0xe49b69c1,
      0xefbe4786,
      0x0fc19dc6,
      0x240ca1cc,
      0x2de92c6f,
      0x4a7484aa,
      0x5cb0a9dc,
      0x76f988da,
      0x983e5152,
      0xa831c66d,
      0xb00327c8,
      0xbf597fc7,
      0xc6e00bf3,
      0xd5a79147,
      0x06ca6351,
      0x14292967,
      0x27b70a85,
      0x2e1b2138,
      0x4d2c6dfc,
      0x53380d13,
      0x650a7354,
      0x766a0abb,
      0x81c2c92e,
      0x92722c85,
      0xa2bfe8a1,
      0xa81a664b,
      0xc24b8b70,
      0xc76c51a3,
      0xd192e819,
      0xd6990624,
      0xf40e3585,
      0x106aa070,
      0x19a4c116,
      0x1e376c08,
      0x2748774c,
      0x34b0bcb5,
      0x391c0cb3,
      0x4ed8aa4a,
      0x5b9cca4f,
      0x682e6ff3,
      0x748f82ee,
      0x78a5636f,
      0x84c87814,
      0x8cc70208,
      0x90befffa,
      0xa4506ceb,
      0xbef9a3f7,
      0xc67178f2,
    ];

    int rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final bitLen = data.length * 8;
    final padLen = ((data.length + 8) ~/ 64 + 1) * 64;
    final padded = Uint8List(padLen);
    padded.setRange(0, data.length, data);
    padded[data.length] = 0x80;
    final bd = ByteData.sublistView(padded);
    bd.setUint32(padLen - 8, (bitLen ~/ 0x100000000) & 0xffffffff);
    bd.setUint32(padLen - 4, bitLen & 0xffffffff);

    final w = Uint32List(64);
    for (var offset = 0; offset < padLen; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var i = 0; i < 64; i++) {
        final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        final ch = (e & f) ^ ((~e) & g);
        final temp1 = (h + s1 + ch + k[i] + w[i]) & 0xffffffff;
        final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    final words = [h0, h1, h2, h3, h4, h5, h6, h7];
    final sb = StringBuffer();
    for (final word in words) {
      sb.write((word & 0xffffffff).toRadixString(16).padLeft(8, '0'));
    }
    return sb.toString();
  }
}
