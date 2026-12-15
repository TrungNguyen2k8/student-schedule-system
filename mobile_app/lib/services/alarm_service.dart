import 'package:flutter/services.dart';

import 'package:student_schedule_app/data/models/reminder_pref.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';

class PlannedAlarm {
  final int alarmId;
  final String scheduleId;
  final int week;
  final String subjectName;
  final String courseCode;
  final String room;
  final String classTimeText;
  final DateTime classStart;
  final DateTime triggerAt;
  final int leadMinutes;
  final int escalationDelayMinutes;

  const PlannedAlarm({
    required this.alarmId,
    required this.scheduleId,
    required this.week,
    required this.subjectName,
    required this.courseCode,
    required this.room,
    required this.classTimeText,
    required this.classStart,
    required this.triggerAt,
    required this.leadMinutes,
    this.escalationDelayMinutes = 10,
  });

  Map<String, dynamic> toChannelArgs({int? escalationDelayMinutes}) {
    return {
      'alarmId': alarmId,
      'scheduleId': scheduleId,
      'week': week,
      'subjectName': subjectName,
      'courseCode': courseCode,
      'room': room,
      'classTimeText': classTimeText,
      'triggerAtMillis': triggerAt.millisecondsSinceEpoch,
      'classStartMillis': classStart.millisecondsSinceEpoch,
      'escalationDelayMinutes':
          escalationDelayMinutes ?? this.escalationDelayMinutes,
    };
  }
}

class PlannedExamGuard {
  final int guardId;
  final String scheduleId;
  final int week;
  final String subjectName;
  final String courseCode;
  final String room;
  final String examTimeText;
  final DateTime examStart;
  final DateTime examEnd;
  final DateTime warnAt;
  final DateTime enforceAt;

  const PlannedExamGuard({
    required this.guardId,
    required this.scheduleId,
    required this.week,
    required this.subjectName,
    required this.courseCode,
    required this.room,
    required this.examTimeText,
    required this.examStart,
    required this.examEnd,
    required this.warnAt,
    required this.enforceAt,
  });

  Map<String, dynamic> toChannelArgs() {
    return {
      'guardId': guardId,
      'scheduleId': scheduleId,
      'week': week,
      'subjectName': subjectName,
      'courseCode': courseCode,
      'room': room,
      'examTimeText': examTimeText,
      'warnAtMillis': warnAt.millisecondsSinceEpoch,
      'enforceAtMillis': enforceAt.millisecondsSinceEpoch,
      'examStartMillis': examStart.millisecondsSinceEpoch,
      'examEndMillis': examEnd.millisecondsSinceEpoch,
    };
  }
}

class AlarmService {
  static const String channelName = 'com.student.schedule/alarms';
  static const int maxScheduledAlarms = 50;

  final MethodChannel _channel;
  String? _lastScheduledSignature;

  AlarmService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static String _buildBatchSignature(
    List<PlannedAlarm> alarms,
    List<PlannedExamGuard> guards,
  ) {
    final buf = StringBuffer();
    for (final a in alarms) {
      buf.write(
        'A:${a.alarmId}|${a.triggerAt.millisecondsSinceEpoch}|'
        '${a.classStart.millisecondsSinceEpoch}|${a.escalationDelayMinutes}|'
        '${a.subjectName}|${a.room};',
      );
    }
    for (final g in guards) {
      buf.write(
        'G:${g.guardId}|${g.warnAt.millisecondsSinceEpoch}|'
        '${g.enforceAt.millisecondsSinceEpoch}|'
        '${g.examEnd.millisecondsSinceEpoch}|${g.subjectName}|${g.room};',
      );
    }
    return buf.toString();
  }

  /// Generates a deterministic positive integer ID in [1, 100_000_000]
  /// from (scheduleId, week) so Tier 1/Tier 2/Ack request codes never overflow.
  static int deterministicAlarmId(String scheduleId, int week) {
    final key = '$scheduleId::$week';
    var hash = 0x811c9dc5;
    for (final codeUnit in key.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return (hash % 100000000) + 1;
  }

  /// Generates a deterministic positive integer ID in [1, 40_000_000]
  /// from (scheduleId, week) for exam room protection schedules.
  static int deterministicExamGuardId(String scheduleId, int week) {
    final key = 'exam_guard::$scheduleId::$week';
    var hash = 0x811c9dc5;
    for (final codeUnit in key.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return (hash % 40000000) + 1;
  }

  /// Pure, testable planner for upcoming two-tier alarms within [horizonDays].
  static List<PlannedAlarm> computePlannedAlarms(
    List<ScheduleItem> schedules,
    Map<String, SubjectReminderPref> prefs, {
    DateTime? now,
    int horizonDays = 14,
  }) {
    final effectiveNow = now ?? DateTime.now();
    final horizonEnd = effectiveNow.add(Duration(days: horizonDays));
    final planned = <PlannedAlarm>[];

    for (final item in schedules) {
      if (item.isDeleted) continue;

      final pref = prefs[item.subjectKey] ??
          prefs[item.courseCode] ??
          prefs[item.subjectName];
      final enabled = pref?.enabled ?? item.reminderEnabled;
      if (!enabled) continue;

      final leadMinutes = pref?.leadMinutes ?? item.reminderLeadMinutes;
      final escalationDelayMinutes =
          pref?.escalationDelayMinutes ?? item.reminderEscalationMinutes;
      final sessions = item.expandSessions();

      for (final session in sessions) {
        if (!session.startDateTime.isAfter(effectiveNow)) {
          continue;
        }
        if (session.startDateTime.isAfter(horizonEnd)) {
          continue;
        }

        final triggerAt = session.startDateTime.subtract(
          Duration(minutes: leadMinutes),
        );
        if (!triggerAt.isAfter(effectiveNow)) {
          continue;
        }

        planned.add(
          PlannedAlarm(
            alarmId: deterministicAlarmId(item.id, session.week),
            scheduleId: item.id,
            week: session.week,
            subjectName: session.displayTitle,
            courseCode: item.courseCode,
            room: item.room,
            classTimeText: '${item.startTime} - ${item.endTime}',
            classStart: session.startDateTime,
            triggerAt: triggerAt,
            leadMinutes: leadMinutes,
            escalationDelayMinutes: escalationDelayMinutes,
          ),
        );
      }
    }

    planned.sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
    return planned;
  }

  /// Pure, testable planner for upcoming exam room protection guards within [horizonDays].
  /// Exam guard is independent of `reminderEnabled` and defaults to ON.
  static List<PlannedExamGuard> computePlannedExamGuards(
    List<ScheduleItem> schedules,
    Map<String, SubjectReminderPref> prefs, {
    DateTime? now,
    int horizonDays = 14,
  }) {
    final effectiveNow = now ?? DateTime.now();
    final horizonEnd = effectiveNow.add(Duration(days: horizonDays));
    final planned = <PlannedExamGuard>[];

    for (final item in schedules) {
      if (!item.isExam || item.isDemo || item.isDeleted) continue;

      final pref = prefs[item.subjectKey] ??
          prefs[item.courseCode] ??
          prefs[item.subjectName];
      final examGuardEnabled = pref?.examGuardEnabled ?? true;
      if (!examGuardEnabled) continue;

      final sessions = item.expandSessions();
      for (final session in sessions) {
        if (session.startDateTime.isAfter(horizonEnd)) {
          continue;
        }

        final warnAt = session.startDateTime.subtract(
          const Duration(minutes: 2),
        );
        final enforceAt = session.startDateTime.subtract(
          const Duration(minutes: 1),
        );
        if (!enforceAt.isAfter(effectiveNow)) {
          continue;
        }

        planned.add(
          PlannedExamGuard(
            guardId: deterministicExamGuardId(item.id, session.week),
            scheduleId: item.id,
            week: session.week,
            subjectName: session.displayTitle,
            courseCode: item.courseCode,
            room: item.room,
            examTimeText: '${item.startTime} - ${item.endTime}',
            examStart: session.startDateTime,
            examEnd: session.endDateTime,
            warnAt: warnAt,
            enforceAt: enforceAt,
          ),
        );
      }
    }

    planned.sort((a, b) => a.enforceAt.compareTo(b.enforceAt));
    return planned;
  }

  Future<void> rescheduleUpcomingAlarms(
    List<ScheduleItem> schedules,
    Map<String, SubjectReminderPref> prefs, {
    DateTime? now,
    int horizonDays = 14,
  }) async {
    final planned = computePlannedAlarms(
      schedules,
      prefs,
      now: now,
      horizonDays: horizonDays,
    ).take(maxScheduledAlarms).toList(growable: false);
    final plannedGuards = computePlannedExamGuards(
      schedules,
      prefs,
      now: now,
      horizonDays: horizonDays,
    ).take(maxScheduledAlarms).toList(growable: false);

    final signature = _buildBatchSignature(planned, plannedGuards);
    if (signature == _lastScheduledSignature) {
      return;
    }

    try {
      await _channel.invokeMethod<bool>(
        'replaceAllAlarmsAndGuards',
        <String, dynamic>{
          'alarms': planned.map((a) => a.toChannelArgs()).toList(),
          'examGuards': plannedGuards.map((g) => g.toChannelArgs()).toList(),
        },
      );
      _lastScheduledSignature = signature;
      return;
    } on MissingPluginException {
      // Fall back below for hosts implementing legacy individual channel calls
    } on PlatformException {
      // Fall back below if batch call rejects an individual record
    }

    try {
      await _channel.invokeMethod<bool>('cancelAllAlarms');
    } on MissingPluginException {
      return;
    } on PlatformException {
      // Continue trying to schedule alarms below
    }

    for (final alarm in planned) {
      try {
        await _channel.invokeMethod<bool>(
          'scheduleTwoTierAlarm',
          alarm.toChannelArgs(),
        );
      } on MissingPluginException {
        return;
      } on PlatformException {
        // Ignore platform scheduling error per item so remaining alarms still schedule
      }
    }

    for (final guard in plannedGuards) {
      try {
        await _channel.invokeMethod<bool>(
          'scheduleExamGuard',
          guard.toChannelArgs(),
        );
      } on MissingPluginException {
        return;
      } on PlatformException {
        // Ignore platform scheduling error per item so remaining guards still schedule
      }
    }
    _lastScheduledSignature = signature;
  }

  Future<void> cancelAlarm(int alarmId) async {
    _lastScheduledSignature = null;
    try {
      await _channel.invokeMethod<bool>('cancelAlarm', {'alarmId': alarmId});
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<void> cancelAllAlarms() async {
    _lastScheduledSignature = null;
    try {
      await _channel.invokeMethod<bool>('cancelAllAlarms');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    await cancelAllExamGuards();
  }

  Future<void> cancelExamGuard(int guardId) async {
    _lastScheduledSignature = null;
    try {
      await _channel.invokeMethod<bool>('cancelExamGuard', {
        'guardId': guardId,
      });
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<void> cancelAllExamGuards() async {
    _lastScheduledSignature = null;
    try {
      await _channel.invokeMethod<bool>('cancelAllExamGuards');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<bool> openDndSettings() async {
    try {
      final result = await _channel.invokeMethod<bool>('openDndSettings');
      return result == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openAccessibilitySettings() async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'openAccessibilitySettings',
      );
      return result == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openPowerMenuNow() async {
    try {
      final result = await _channel.invokeMethod<bool>('openPowerMenuNow');
      return result == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<Map<String, bool>> checkPermissions() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'checkPermissions',
      );
      if (raw == null) {
        return const {
          'notifications': true,
          'exactAlarm': true,
          'fullScreenIntent': true,
          'dndAccess': false,
          'powerMenuAccessibility': false,
          'allGranted': true,
        };
      }
      return {
        'notifications': raw['notifications'] == true,
        'exactAlarm': raw['exactAlarm'] == true,
        'fullScreenIntent': raw['fullScreenIntent'] == true,
        'dndAccess': raw['dndAccess'] == true,
        'powerMenuAccessibility': raw['powerMenuAccessibility'] == true,
        'allGranted': raw['allGranted'] == true,
      };
    } on MissingPluginException {
      return const {
        'notifications': true,
        'exactAlarm': true,
        'fullScreenIntent': true,
        'dndAccess': false,
        'powerMenuAccessibility': false,
        'allGranted': true,
      };
    } on PlatformException {
      return const {
        'notifications': true,
        'exactAlarm': true,
        'fullScreenIntent': true,
        'dndAccess': false,
        'powerMenuAccessibility': false,
        'allGranted': true,
      };
    }
  }

  Future<Map<String, bool>> requestPermissions() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'requestPermissions',
      );
      if (raw == null) {
        return await checkPermissions();
      }
      return {
        'notifications': raw['notifications'] == true,
        'exactAlarm': raw['exactAlarm'] == true,
        'fullScreenIntent': raw['fullScreenIntent'] == true,
        'dndAccess': raw['dndAccess'] == true,
        'powerMenuAccessibility': raw['powerMenuAccessibility'] == true,
        'allGranted': raw['allGranted'] == true,
      };
    } on MissingPluginException {
      return const {
        'notifications': true,
        'exactAlarm': true,
        'fullScreenIntent': true,
        'dndAccess': false,
        'powerMenuAccessibility': false,
        'allGranted': true,
      };
    } on PlatformException {
      return await checkPermissions();
    }
  }
}
