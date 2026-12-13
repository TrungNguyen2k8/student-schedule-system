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

class AlarmService {
  static const String channelName = 'com.student.schedule/alarms';
  static const int maxScheduledAlarms = 50;

  final MethodChannel _channel;

  AlarmService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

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

      final pref =
          prefs[item.subjectKey] ??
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
    ).take(maxScheduledAlarms);

    await cancelAllAlarms();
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
  }

  Future<void> cancelAlarm(int alarmId) async {
    try {
      await _channel.invokeMethod<bool>('cancelAlarm', {'alarmId': alarmId});
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<void> cancelAllAlarms() async {
    try {
      await _channel.invokeMethod<bool>('cancelAllAlarms');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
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
          'allGranted': true,
        };
      }
      return {
        'notifications': raw['notifications'] == true,
        'exactAlarm': raw['exactAlarm'] == true,
        'fullScreenIntent': raw['fullScreenIntent'] == true,
        'allGranted': raw['allGranted'] == true,
      };
    } on MissingPluginException {
      return const {
        'notifications': true,
        'exactAlarm': true,
        'fullScreenIntent': true,
        'allGranted': true,
      };
    } on PlatformException {
      return const {
        'notifications': true,
        'exactAlarm': true,
        'fullScreenIntent': true,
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
        'allGranted': raw['allGranted'] == true,
      };
    } on MissingPluginException {
      return const {
        'notifications': true,
        'exactAlarm': true,
        'fullScreenIntent': true,
        'allGranted': true,
      };
    } on PlatformException {
      return await checkPermissions();
    }
  }
}
