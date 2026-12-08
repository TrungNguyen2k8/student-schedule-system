import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/models/reminder_pref.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/sync_service.dart';

enum CalendarViewMode { day, week, month }

class UndoDeleteSnapshot {
  final ScheduleItem previousItem;
  final int deletedWeek;
  final bool wasEntireCourseDeleted;

  const UndoDeleteSnapshot({
    required this.previousItem,
    required this.deletedWeek,
    required this.wasEntireCourseDeleted,
  });
}

class ScheduleProvider extends ChangeNotifier {
  final LocalDb? _localDb;
  final SyncService? _syncService;
  final AlarmService? _alarmService;
  final AuthService? _authService;
  final Uuid _uuid;

  UserSession? _session;
  List<ScheduleItem> _schedules = [];
  List<SessionInstance> _cachedSessions = [];
  Map<String, SubjectReminderPref> _reminderPrefs = {};
  CalendarViewMode _viewMode;
  DateTime _focusedDate;
  DateTime _now;
  bool _isSyncing = false;
  String? _lastSyncError;
  Timer? _clockTimer;
  int _mutationEpoch = 0;
  bool _disposed = false;

  ScheduleProvider({
    LocalDb? localDb,
    SyncService? syncService,
    AlarmService? alarmService,
    AuthService? authService,
    Uuid? uuid,
    UserSession? session,
    List<ScheduleItem>? initialSchedules,
    Map<String, SubjectReminderPref>? initialPrefs,
    CalendarViewMode viewMode = CalendarViewMode.week,
    DateTime? focusedDate,
    DateTime? now,
    bool enableClockTimer = true,
  }) : _localDb = localDb,
       _syncService = syncService,
       _alarmService = alarmService,
       _authService = authService,
       _uuid = uuid ?? const Uuid(),
       _session = session,
       _viewMode = viewMode,
       _now = now ?? DateTime.now(),
       _focusedDate = focusedDate ?? (now ?? DateTime.now()) {
    if (initialSchedules != null) {
      _schedules = List<ScheduleItem>.from(initialSchedules);
    }
    if (initialPrefs != null) {
      _reminderPrefs = Map<String, SubjectReminderPref>.from(initialPrefs);
    }
    _recomputeSessions();
    if (enableClockTimer) {
      startClockTimer();
    }
  }

  UserSession? get session => _session;
  List<ScheduleItem> get schedules => List.unmodifiable(_schedules);
  List<SessionInstance> get allSessions => List.unmodifiable(_cachedSessions);
  Map<String, SubjectReminderPref> get reminderPrefs =>
      Map.unmodifiable(_reminderPrefs);
  CalendarViewMode get viewMode => _viewMode;
  DateTime get focusedDate => _focusedDate;
  DateTime get now => _now;
  bool get isSyncing => _isSyncing;
  String? get lastSyncError => _lastSyncError;
  bool get isOffline => _session?.isOffline ?? false;

  void startClockTimer() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      _now = DateTime.now();
      notifyListeners();
    });
  }

  void stopClockTimer() {
    _clockTimer?.cancel();
    _clockTimer = null;
  }

  void updateNow(DateTime newNow) {
    _now = newNow;
    notifyListeners();
  }

  void setViewMode(CalendarViewMode mode) {
    if (_viewMode == mode) return;
    _viewMode = mode;
    notifyListeners();
  }

  void setFocusedDate(DateTime date) {
    _focusedDate = DateTime(date.year, date.month, date.day);
    notifyListeners();
  }

  void goToToday() {
    _focusedDate = DateTime(_now.year, _now.month, _now.day);
    notifyListeners();
  }

  void stepPeriod(int delta) {
    switch (_viewMode) {
      case CalendarViewMode.day:
        _focusedDate = _focusedDate.add(Duration(days: delta));
        break;
      case CalendarViewMode.week:
        _focusedDate = _focusedDate.add(Duration(days: delta * 7));
        break;
      case CalendarViewMode.month:
        final targetMonth = DateTime(
          _focusedDate.year,
          _focusedDate.month + delta,
          1,
        );
        final lastDayOfMonth = DateTime(
          targetMonth.year,
          targetMonth.month + 1,
          0,
        ).day;
        final day = _focusedDate.day.clamp(1, lastDayOfMonth);
        _focusedDate = DateTime(targetMonth.year, targetMonth.month, day);
        break;
    }
    notifyListeners();
  }

  SubjectReminderPref prefForSchedule(ScheduleItem item) {
    return _reminderPrefs[item.subjectKey] ??
        _reminderPrefs[item.courseCode] ??
        _reminderPrefs[item.subjectName] ??
        SubjectReminderPref(
          subjectKey: item.subjectKey,
          enabled: item.reminderEnabled,
          leadMinutes: item.reminderLeadMinutes,
          updatedAt: item.updatedAt,
        );
  }

  SessionInstance? get nextUpcomingSessionWithinHour {
    SessionInstance? best;
    for (final s in _cachedSessions) {
      final mins = s.upcomingMinutesWithinHour(_now);
      if (mins == null) continue;
      if (best == null || s.startDateTime.isBefore(best.startDateTime)) {
        best = s;
      }
    }
    return best;
  }

  List<SessionInstance> sessionsForDate(DateTime date) {
    final matches = _cachedSessions
        .where(
          (s) =>
              s.date.year == date.year &&
              s.date.month == date.month &&
              s.date.day == date.day,
        )
        .toList();
    matches.sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    return matches;
  }

  List<SessionInstance> sessionsForIsoWeek(DateTime anyDateInWeek) {
    final monday = IsoCalendar.startOfIsoWeek(anyDateInWeek);
    final sunday = monday.add(const Duration(days: 6));
    return _cachedSessions.where((s) {
      return !s.date.isBefore(monday) && !s.date.isAfter(sunday);
    }).toList();
  }

  void _recomputeSessions() {
    final list = <SessionInstance>[];
    for (final item in _schedules) {
      if (item.isDeleted) continue;
      list.addAll(item.expandSessions());
    }
    list.sort((a, b) => a.startDateTime.compareTo(b.startDateTime));
    _cachedSessions = list;
  }

  Future<void> initializeForSession(
    UserSession session, {
    bool syncOnline = true,
  }) async {
    _session = session;
    _focusedDate = DateTime(_now.year, _now.month, _now.day);
    _lastSyncError = null;
    await loadFromLocalDb();
    await _rescheduleAlarms();

    if (syncOnline && !session.isOffline && _syncService != null) {
      unawaited(syncWithServer(runMybkScrape: session.hasHcmutLinked));
    }
  }

  Future<void> updateSession(UserSession updated) async {
    _session = updated;
    notifyListeners();
  }

  Future<void> loadFromLocalDb() async {
    final db = _localDb;
    final user = _session;
    if (db == null || user == null) return;

    _schedules = await db.getSchedules(user.email, includeDeleted: false);
    _reminderPrefs = await db.getReminderPrefs(user.email);
    _recomputeSessions();
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> syncWithServer({bool runMybkScrape = true}) async {
    final sync = _syncService;
    final user = _session;
    if (sync == null || user == null) return;
    if (_isSyncing) return;

    final epochAtStart = _mutationEpoch;
    _isSyncing = true;
    _lastSyncError = null;
    if (!_disposed) notifyListeners();

    try {
      final outcome = await sync.syncWithServer(
        user.email,
        runMybkScrape: runMybkScrape,
      );

      if (_disposed || _session == null) return;

      if (_mutationEpoch == epochAtStart) {
        _schedules = outcome.schedules;
        if (_localDb != null) {
          _reminderPrefs = await _localDb.getReminderPrefs(user.email);
        }
        _recomputeSessions();
        _session = _session!.copyWith(
          scheduleVersion: outcome.scheduleVersion,
          isOffline: !outcome.syncedOnline,
          lastSyncAt: outcome.syncedOnline
              ? DateTime.now()
              : _session!.lastSyncAt,
        );
        _lastSyncError = outcome.mybkError ?? outcome.error;
        await _rescheduleAlarms();
      } else {
        // Local mutations happened while sync was in flight; trigger follow-up sync.
        _isSyncing = false;
        if (!_disposed) notifyListeners();
        unawaited(syncWithServer(runMybkScrape: false));
        return;
      }
    } finally {
      _isSyncing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> addSchedule(ScheduleItem item) async {
    _mutationEpoch++;
    final effectiveItem = item.copyWith(
      id: item.id.trim().isEmpty ? _uuid.v4() : item.id,
      dirty: true,
      isDeleted: false,
      updatedAt: DateTime.now(),
    );

    _schedules = [..._schedules, effectiveItem];
    if (!_reminderPrefs.containsKey(effectiveItem.subjectKey)) {
      _reminderPrefs[effectiveItem.subjectKey] = SubjectReminderPref(
        subjectKey: effectiveItem.subjectKey,
        enabled: effectiveItem.reminderEnabled,
        leadMinutes: effectiveItem.reminderLeadMinutes,
        updatedAt: DateTime.now(),
      );
    }
    _recomputeSessions();
    if (!_disposed) notifyListeners();

    final db = _localDb;
    final user = _session;
    if (db != null && user != null) {
      await db.upsertSchedule(user.email, effectiveItem, dirty: true);
    }

    await _rescheduleAlarms();

    if (user != null && !user.isOffline && _syncService != null) {
      unawaited(syncWithServer(runMybkScrape: false));
    }
  }

  Future<UndoDeleteSnapshot?> deleteSessionWeek(
    ScheduleItem item,
    int week,
  ) async {
    _mutationEpoch++;
    final idx = _schedules.indexWhere((s) => s.id == item.id);
    final current = idx >= 0 ? _schedules[idx] : item;
    final previousItem = current.copyWith(
      specificWeeks: List<int>.from(current.specificWeeks),
    );
    final remainingWeeks = current.specificWeeks
        .where((w) => w != week)
        .toList();
    final wasEntireCourseDeleted = remainingWeeks.isEmpty;

    final updatedList = List<ScheduleItem>.from(_schedules);
    if (wasEntireCourseDeleted) {
      if (idx >= 0) {
        updatedList.removeAt(idx);
      }
    } else {
      final updated = current.copyWith(
        specificWeeks: remainingWeeks,
        dirty: true,
        updatedAt: DateTime.now(),
      );
      if (idx >= 0) {
        updatedList[idx] = updated;
      } else {
        updatedList.add(updated);
      }
    }

    _schedules = updatedList;
    _recomputeSessions();
    if (!_disposed) notifyListeners();

    final db = _localDb;
    final user = _session;
    if (db != null && user != null) {
      if (wasEntireCourseDeleted) {
        await db.markScheduleDeleted(user.email, current.id, dirty: true);
      } else {
        await db.upsertSchedule(
          user.email,
          current.copyWith(
            specificWeeks: remainingWeeks,
            dirty: true,
            updatedAt: DateTime.now(),
          ),
          dirty: true,
        );
      }
    }

    await _rescheduleAlarms();

    if (user != null && !user.isOffline && _syncService != null) {
      unawaited(syncWithServer(runMybkScrape: false));
    }

    return UndoDeleteSnapshot(
      previousItem: previousItem,
      deletedWeek: week,
      wasEntireCourseDeleted: wasEntireCourseDeleted,
    );
  }

  Future<void> undoDelete(UndoDeleteSnapshot snapshot) async {
    _mutationEpoch++;
    final restored = snapshot.previousItem.copyWith(
      isDeleted: false,
      dirty: true,
      updatedAt: DateTime.now(),
    );

    final updatedList = List<ScheduleItem>.from(_schedules);
    final idx = updatedList.indexWhere((s) => s.id == restored.id);
    if (idx >= 0) {
      updatedList[idx] = restored;
    } else {
      updatedList.add(restored);
    }

    _schedules = updatedList;
    _recomputeSessions();
    if (!_disposed) notifyListeners();

    final db = _localDb;
    final user = _session;
    if (db != null && user != null) {
      await db.upsertSchedule(user.email, restored, dirty: true);
    }

    await _rescheduleAlarms();

    if (user != null && !user.isOffline && _syncService != null) {
      unawaited(syncWithServer(runMybkScrape: false));
    }
  }

  Future<void> toggleSubjectReminder(
    String subjectKey,
    bool enabled,
    int leadMinutes,
  ) async {
    _mutationEpoch++;
    final nowTs = DateTime.now();
    final pref = SubjectReminderPref(
      subjectKey: subjectKey,
      enabled: enabled,
      leadMinutes: leadMinutes,
      updatedAt: nowTs,
    );
    _reminderPrefs = Map<String, SubjectReminderPref>.from(_reminderPrefs)
      ..[subjectKey] = pref;

    _schedules = _schedules.map((item) {
      if (item.subjectKey == subjectKey) {
        return item.copyWith(
          reminderEnabled: enabled,
          reminderLeadMinutes: leadMinutes,
          dirty: true,
          updatedAt: nowTs,
        );
      }
      return item;
    }).toList();
    _recomputeSessions();
    if (!_disposed) notifyListeners();

    final db = _localDb;
    final user = _session;
    if (db != null && user != null) {
      await db.upsertReminderPref(user.email, pref);
    }

    await _rescheduleAlarms();

    if (user != null && !user.isOffline && _syncService != null) {
      unawaited(syncWithServer(runMybkScrape: false));
    }
  }

  Future<void> logout() async {
    _mutationEpoch++;
    await _authService?.logout();
    await _alarmService?.cancelAllAlarms();
    _session = null;
    _schedules = [];
    _cachedSessions = [];
    _reminderPrefs = {};
    _lastSyncError = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> _rescheduleAlarms() async {
    final alarm = _alarmService;
    if (alarm == null) return;
    await alarm.rescheduleUpcomingAlarms(_schedules, _reminderPrefs, now: _now);
  }

  @override
  void dispose() {
    _disposed = true;
    _clockTimer?.cancel();
    super.dispose();
  }
}
