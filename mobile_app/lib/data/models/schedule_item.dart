import 'dart:convert';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';

class ScheduleItem {
  final String id;
  final String source; // 'mybk' | 'manual' | 'admin_import' | 'demo'
  final String eventType; // 'class' | 'exam'
  final String? examType; // 'GK' | 'CK' | null
  final String? exactDate; // 'YYYY-MM-DD' | null
  final String semester;
  final String courseCode;
  final String subjectName;
  final String room;
  final String campus;
  final String groupSection;
  final String instructor;
  final String instructorEmail;
  final double credits;
  final int isoWeekday; // 1..7 (Mon..Sun)
  final String periodRange;
  final String startTime; // 'HH:MM'
  final String endTime; // 'HH:MM'
  final List<int> specificWeeks;
  final String colorHex;
  final bool reminderEnabled;
  final int reminderLeadMinutes;
  final int reminderEscalationMinutes;
  final bool isDeleted;
  final bool dirty;
  final DateTime updatedAt;

  const ScheduleItem({
    required this.id,
    this.source = 'manual',
    this.eventType = 'class',
    this.examType,
    this.exactDate,
    this.semester = '',
    this.courseCode = '',
    required this.subjectName,
    this.room = '',
    this.campus = '',
    this.groupSection = '',
    this.instructor = '',
    this.instructorEmail = '',
    this.credits = 0.0,
    required this.isoWeekday,
    this.periodRange = '',
    required this.startTime,
    required this.endTime,
    required this.specificWeeks,
    this.colorHex = '#3B82F6',
    this.reminderEnabled = true,
    this.reminderLeadMinutes = 60,
    this.reminderEscalationMinutes = 10,
    this.isDeleted = false,
    this.dirty = false,
    required this.updatedAt,
  });

  bool get isExam => eventType == 'exam';
  bool get isDemo => source == 'demo';

  String get displayTitle {
    final badge = examType?.trim().toUpperCase();
    if (isExam && badge != null && badge.isNotEmpty) {
      return '[$badge] $subjectName';
    }
    if (isDemo) {
      return '[Demo] $subjectName';
    }
    return subjectName;
  }

  String get effectiveColorHex => isExam ? AppTheme.examColorHex : colorHex;

  static String buildSubjectKey(String courseCode, String subjectName) {
    final code = courseCode.trim().toUpperCase();
    final name = subjectName.trim();
    if (code.isNotEmpty) {
      return '$code::$name';
    }
    return name;
  }

  String get subjectKey {
    final base = buildSubjectKey(courseCode, subjectName);
    if (isDemo) {
      return 'DEMO::$base';
    }
    return isExam ? 'EXAM::$base' : base;
  }

  ScheduleItem copyWith({
    String? id,
    String? source,
    String? eventType,
    String? examType,
    bool clearExamType = false,
    String? exactDate,
    bool clearExactDate = false,
    String? semester,
    String? courseCode,
    String? subjectName,
    String? room,
    String? campus,
    String? groupSection,
    String? instructor,
    String? instructorEmail,
    double? credits,
    int? isoWeekday,
    String? periodRange,
    String? startTime,
    String? endTime,
    List<int>? specificWeeks,
    String? colorHex,
    bool? reminderEnabled,
    int? reminderLeadMinutes,
    int? reminderEscalationMinutes,
    bool? isDeleted,
    bool? dirty,
    DateTime? updatedAt,
  }) {
    return ScheduleItem(
      id: id ?? this.id,
      source: source ?? this.source,
      eventType: eventType ?? this.eventType,
      examType: clearExamType ? null : (examType ?? this.examType),
      exactDate: clearExactDate ? null : (exactDate ?? this.exactDate),
      semester: semester ?? this.semester,
      courseCode: courseCode ?? this.courseCode,
      subjectName: subjectName ?? this.subjectName,
      room: room ?? this.room,
      campus: campus ?? this.campus,
      groupSection: groupSection ?? this.groupSection,
      instructor: instructor ?? this.instructor,
      instructorEmail: instructorEmail ?? this.instructorEmail,
      credits: credits ?? this.credits,
      isoWeekday: isoWeekday ?? this.isoWeekday,
      periodRange: periodRange ?? this.periodRange,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      specificWeeks: specificWeeks ?? List<int>.from(this.specificWeeks),
      colorHex: colorHex ?? this.colorHex,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminderLeadMinutes: reminderLeadMinutes ?? this.reminderLeadMinutes,
      reminderEscalationMinutes:
          reminderEscalationMinutes ?? this.reminderEscalationMinutes,
      isDeleted: isDeleted ?? this.isDeleted,
      dirty: dirty ?? this.dirty,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  List<SessionInstance> expandSessions() {
    if (isDeleted || specificWeeks.isEmpty) return const [];
    final startMin = IsoCalendar.parseMinutes(startTime);
    final endMin = IsoCalendar.parseMinutes(endTime);
    final startHour = startMin ~/ 60;
    final startMinute = startMin % 60;
    final endHour = endMin ~/ 60;
    final endMinute = endMin % 60;

    final rawExact = exactDate?.trim();
    if (rawExact != null && rawExact.isNotEmpty) {
      final parsedExact = DateTime.tryParse(rawExact);
      if (parsedExact != null) {
        final date = DateTime(
          parsedExact.year,
          parsedExact.month,
          parsedExact.day,
        );
        final isoDate = IsoCalendar.toIsoWeekDate(date);
        return [
          SessionInstance(
            schedule: this,
            week: specificWeeks.first,
            isoYear: isoDate.isoYear,
            date: date,
            startDateTime: DateTime(
              date.year,
              date.month,
              date.day,
              startHour,
              startMinute,
            ),
            endDateTime: DateTime(
              date.year,
              date.month,
              date.day,
              endHour,
              endMinute,
            ),
          ),
        ];
      }
    }

    final instances = <SessionInstance>[];
    for (final week in specificWeeks) {
      if (week < 1 || week > 53) continue;
      final isoYear = IsoCalendar.resolveIsoYear(semester, week);
      final date = IsoCalendar.fromIsoCalendar(isoYear, week, isoWeekday);
      final startDt = DateTime(
        date.year,
        date.month,
        date.day,
        startHour,
        startMinute,
      );
      final endDt = DateTime(
        date.year,
        date.month,
        date.day,
        endHour,
        endMinute,
      );
      instances.add(
        SessionInstance(
          schedule: this,
          week: week,
          isoYear: isoYear,
          date: date,
          startDateTime: startDt,
          endDateTime: endDt,
        ),
      );
    }
    return instances;
  }

  factory ScheduleItem.fromJson(Map<String, dynamic> json) {
    final rawWeeks = json['specific_weeks'];
    final weeks = <int>[];
    if (rawWeeks is List) {
      for (final w in rawWeeks) {
        final parsed = w is int ? w : int.tryParse(w.toString());
        if (parsed != null && parsed >= 1 && parsed <= 53) {
          weeks.add(parsed);
        }
      }
    }
    final source = (json['source'] ?? 'manual').toString();
    final eventType = (json['event_type'] ?? 'class').toString() == 'exam'
        ? 'exam'
        : 'class';
    final rawColor = (json['color_hex'] ?? '#3B82F6').toString();
    final rawEscalation = (json['reminder_escalation_minutes'] is int)
        ? json['reminder_escalation_minutes'] as int
        : int.tryParse(
                (json['reminder_escalation_minutes'] ?? '10').toString(),
              ) ??
              10;

    return ScheduleItem(
      id: (json['id'] ?? '').toString(),
      source: source,
      eventType: eventType,
      examType: json['exam_type']?.toString(),
      exactDate: json['exact_date']?.toString(),
      semester: (json['semester'] ?? '').toString(),
      courseCode: (json['course_code'] ?? '').toString(),
      subjectName: (json['subject_name'] ?? '').toString(),
      room: (json['room'] ?? '').toString(),
      campus: (json['campus'] ?? '').toString(),
      groupSection: (json['group_section'] ?? '').toString(),
      instructor: (json['instructor'] ?? '').toString(),
      instructorEmail: (json['instructor_email'] ?? '').toString(),
      credits: (json['credits'] is num)
          ? (json['credits'] as num).toDouble()
          : double.tryParse((json['credits'] ?? '0').toString()) ?? 0.0,
      isoWeekday: (json['iso_weekday'] is int)
          ? json['iso_weekday'] as int
          : int.tryParse((json['iso_weekday'] ?? '1').toString()) ?? 1,
      periodRange: (json['period_range'] ?? '').toString(),
      startTime: (json['start_time'] ?? '07:00').toString(),
      endTime: (json['end_time'] ?? '08:00').toString(),
      specificWeeks: weeks,
      colorHex: eventType == 'exam' ? AppTheme.examColorHex : rawColor,
      reminderEnabled: source == 'demo'
          ? false
          : (json['reminder_enabled'] == null
                ? true
                : (json['reminder_enabled'] == true ||
                      json['reminder_enabled'] == 1)),
      reminderLeadMinutes: (json['reminder_lead_minutes'] is int)
          ? json['reminder_lead_minutes'] as int
          : int.tryParse((json['reminder_lead_minutes'] ?? '60').toString()) ??
                60,
      reminderEscalationMinutes: rawEscalation < 1 ? 1 : rawEscalation,
      isDeleted: json['is_deleted'] == true || json['is_deleted'] == 1,
      dirty: json['dirty'] == true || json['dirty'] == 1,
      updatedAt: json['updated_at'] != null
          ? (DateTime.tryParse(json['updated_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toApiJson() {
    return {
      'id': id,
      'source': source,
      'event_type': eventType,
      'exam_type': examType,
      'exact_date': exactDate,
      'semester': semester,
      'course_code': courseCode,
      'subject_name': subjectName,
      'room': room,
      'campus': campus,
      'group_section': groupSection,
      'instructor': instructor,
      'instructor_email': instructorEmail,
      'credits': credits,
      'iso_weekday': isoWeekday,
      'period_range': periodRange,
      'start_time': startTime,
      'end_time': endTime,
      'specific_weeks': specificWeeks,
      'color_hex': effectiveColorHex,
      'reminder_enabled': reminderEnabled,
      'reminder_lead_minutes': reminderLeadMinutes,
      'reminder_escalation_minutes': reminderEscalationMinutes,
      'is_deleted': isDeleted,
    };
  }

  factory ScheduleItem.fromDbRow(Map<String, Object?> row) {
    final rawWeeks = (row['specific_weeks_json'] ?? '[]').toString();
    final List<dynamic> decoded = jsonDecode(rawWeeks) as List<dynamic>;
    final weeks = decoded
        .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 0)
        .where((w) => w >= 1 && w <= 53)
        .toList();
    final eventType = (row['event_type'] ?? 'class').toString() == 'exam'
        ? 'exam'
        : 'class';
    final rawColor = (row['color_hex'] ?? '#3B82F6').toString();
    final rawEscalation = (row['reminder_escalation_minutes'] as int?) ?? 10;

    return ScheduleItem(
      id: (row['id'] ?? '').toString(),
      source: (row['source'] ?? 'manual').toString(),
      eventType: eventType,
      examType: row['exam_type']?.toString(),
      exactDate: row['exact_date']?.toString(),
      semester: (row['semester'] ?? '').toString(),
      courseCode: (row['course_code'] ?? '').toString(),
      subjectName: (row['subject_name'] ?? '').toString(),
      room: (row['room'] ?? '').toString(),
      campus: (row['campus'] ?? '').toString(),
      groupSection: (row['group_section'] ?? '').toString(),
      instructor: (row['instructor'] ?? '').toString(),
      instructorEmail: (row['instructor_email'] ?? '').toString(),
      credits: (row['credits'] is num)
          ? (row['credits'] as num).toDouble()
          : 0.0,
      isoWeekday: (row['iso_weekday'] as int?) ?? 1,
      periodRange: (row['period_range'] ?? '').toString(),
      startTime: (row['start_time'] ?? '07:00').toString(),
      endTime: (row['end_time'] ?? '08:00').toString(),
      specificWeeks: weeks,
      colorHex: eventType == 'exam' ? AppTheme.examColorHex : rawColor,
      reminderEnabled: ((row['reminder_enabled'] as int?) ?? 1) == 1,
      reminderLeadMinutes: (row['reminder_lead_minutes'] as int?) ?? 60,
      reminderEscalationMinutes: rawEscalation < 1 ? 1 : rawEscalation,
      isDeleted: ((row['is_deleted'] as int?) ?? 0) == 1,
      dirty: ((row['dirty'] as int?) ?? 0) == 1,
      updatedAt:
          DateTime.tryParse((row['updated_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }

  Map<String, Object?> toDbRow(String userEmail) {
    return {
      'id': id,
      'user_email': userEmail.trim().toLowerCase(),
      'source': source,
      'event_type': eventType,
      'exam_type': examType,
      'exact_date': exactDate,
      'semester': semester,
      'course_code': courseCode,
      'subject_name': subjectName,
      'room': room,
      'campus': campus,
      'group_section': groupSection,
      'instructor': instructor,
      'instructor_email': instructorEmail,
      'credits': credits,
      'iso_weekday': isoWeekday,
      'period_range': periodRange,
      'start_time': startTime,
      'end_time': endTime,
      'specific_weeks_json': jsonEncode(specificWeeks),
      'color_hex': effectiveColorHex,
      'reminder_enabled': reminderEnabled ? 1 : 0,
      'reminder_lead_minutes': reminderLeadMinutes,
      'reminder_escalation_minutes': reminderEscalationMinutes,
      'is_deleted': isDeleted ? 1 : 0,
      'dirty': dirty ? 1 : 0,
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}

class SessionInstance {
  final ScheduleItem schedule;
  final int week;
  final int isoYear;
  final DateTime date;
  final DateTime startDateTime;
  final DateTime endDateTime;

  const SessionInstance({
    required this.schedule,
    required this.week,
    required this.isoYear,
    required this.date,
    required this.startDateTime,
    required this.endDateTime,
  });

  String get id => schedule.id;
  String get eventType => schedule.eventType;
  String? get examType => schedule.examType;
  String? get exactDate => schedule.exactDate;
  bool get isExam => schedule.isExam;
  bool get isDemo => schedule.isDemo;
  String get subjectName => schedule.subjectName;
  String get displayTitle => schedule.displayTitle;
  String get courseCode => schedule.courseCode;
  String get room => schedule.room;
  String get campus => schedule.campus;
  String get groupSection => schedule.groupSection;
  String get instructor => schedule.instructor;
  String get instructorEmail => schedule.instructorEmail;
  int get reminderEscalationMinutes => schedule.reminderEscalationMinutes;
  double get credits => schedule.credits;
  int get isoWeekday => schedule.isoWeekday;
  String get startTime => schedule.startTime;
  String get endTime => schedule.endTime;
  String get colorHex => schedule.effectiveColorHex;
  String get effectiveColorHex => schedule.effectiveColorHex;
  String get subjectKey => schedule.subjectKey;

  int get startMinutes => IsoCalendar.parseMinutes(schedule.startTime);
  int get endMinutes => IsoCalendar.parseMinutes(schedule.endTime);

  /// Returns positive whole minutes (1..60) if the session starts within the
  /// next hour (`0 < seconds <= 3600`), otherwise `null`.
  int? upcomingMinutesWithinHour(DateTime now) {
    final diffSeconds = startDateTime.difference(now).inSeconds;
    if (diffSeconds <= 0 || diffSeconds > 3600) {
      return null;
    }
    return (diffSeconds / 60).ceil();
  }

  bool isStartingWithinHour(DateTime now) =>
      upcomingMinutesWithinHour(now) != null;
}
