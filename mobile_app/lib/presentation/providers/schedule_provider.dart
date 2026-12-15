import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/reminder_pref.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/mybk_local_sync_service.dart';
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
  static const Duration mybkSyncCooldown = Duration(minutes: 10);

  final LocalDb? _localDb;
  final SyncService? _syncService;
  final AlarmService? _alarmService;
  final AuthService? _authService;
  final MyBkLocalSyncService? _mybkLocalSyncService;
  final SecureAuthStore? _authStore;
  final Uuid _uuid;

  UserSession? _session;
  List<ScheduleItem> _schedules = [];
  List<SessionInstance> _cachedSessions = [];
  Map<int, List<SessionInstance>> _sessionsByDateKey = const {};
  Map<String, SubjectReminderPref> _reminderPrefs = {};
  CalendarViewMode _viewMode;
  DateTime _focusedDate;
  DateTime _now;
  late final ValueNotifier<DateTime> clockNotifier;
  bool _isSyncing = false;
  String? _lastSyncError;
  Timer? _clockTimer;
  DateTime? _lastMyBkSyncAttempt;
  int _mutationEpoch = 0;
  bool _disposed = false;

  static int _dateKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

  ScheduleProvider({
    LocalDb? localDb,
    SyncService? syncService,
    AlarmService? alarmService,
    AuthService? authService,
    MyBkLocalSyncService? mybkLocalSyncService,
    SecureAuthStore? authStore,
    Uuid? uuid,
    UserSession? session,
    List<ScheduleItem>? initialSchedules,
    Map<String, SubjectReminderPref>? initialPrefs,
    CalendarViewMode viewMode = CalendarViewMode.week,
    DateTime? focusedDate,
    DateTime? now,
    bool enableClockTimer = true,
  })  : _localDb = localDb,
        _syncService = syncService,
        _alarmService = alarmService,
        _authService = authService,
        _mybkLocalSyncService = mybkLocalSyncService,
        _authStore = authStore,
        _uuid = uuid ?? const Uuid(),
        _session = session,
        _viewMode = viewMode,
        _now = now ?? DateTime.now(),
        _focusedDate = focusedDate ?? (now ?? DateTime.now()) {
    clockNotifier = ValueNotifier<DateTime>(_now);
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
  bool get hasMyBkLocalSync => _mybkLocalSyncService != null;

  void startClockTimer() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      final nextNow = DateTime.now();
      final minuteChanged = nextNow.minute != _now.minute ||
          nextNow.hour != _now.hour ||
          nextNow.day != _now.day ||
          nextNow.month != _now.month ||
          nextNow.year != _now.year;
      _now = nextNow;
      clockNotifier.value = nextNow;
      if (minuteChanged) {
        notifyListeners();
      }
    });
  }

  void stopClockTimer() {
    _clockTimer?.cancel();
    _clockTimer = null;
  }

  void updateNow(DateTime newNow) {
    _now = newNow;
    clockNotifier.value = newNow;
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
          escalationDelayMinutes: item.reminderEscalationMinutes,
          examGuardEnabled: true,
          instructor: item.instructor,
          instructorEmail: item.instructorEmail,
          colorHex: item.colorHex,
          updatedAt: item.updatedAt,
        );
  }

  Set<String> usedColorHexes({String? excludeSubjectKey}) {
    final used = <String>{};
    for (final s in _schedules) {
      if (s.isDeleted || s.isExam) continue;
      if (excludeSubjectKey != null && s.subjectKey == excludeSubjectKey) {
        continue;
      }
      used.add(AppTheme.normalizeHex(s.colorHex));
    }
    return used;
  }

  double effectiveCreditsFor(ScheduleItem item) {
    if (!item.isExam || item.credits > 0) {
      return item.credits;
    }
    final code = item.courseCode.trim().toUpperCase();
    if (code.isEmpty) return 0.0;
    for (final s in _schedules) {
      if (s.isDeleted || s.isExam || s.isDemo) continue;
      if (s.courseCode.trim().toUpperCase() == code && s.credits > 0) {
        return s.credits;
      }
    }
    return 0.0;
  }

  SessionInstance? get nextUpcomingSessionWithinHour {
    SessionInstance? best;
    final todayKey = _dateKey(_now);
    final tomorrow = DateTime(_now.year, _now.month, _now.day + 1);
    final tomorrowKey = _dateKey(tomorrow);
    final candidates = <SessionInstance>[
      ...?_sessionsByDateKey[todayKey],
      if (_now.hour >= 23) ...?_sessionsByDateKey[tomorrowKey],
    ];
    for (final s in candidates) {
      final mins = s.upcomingMinutesWithinHour(_now);
      if (mins == null) continue;
      if (best == null || s.startDateTime.isBefore(best.startDateTime)) {
        best = s;
      }
    }
    return best;
  }

  List<SessionInstance> sessionsForDate(DateTime date) {
    return _sessionsByDateKey[_dateKey(date)] ?? const <SessionInstance>[];
  }

  List<SessionInstance> sessionsForIsoWeek(DateTime anyDateInWeek) {
    final monday = IsoCalendar.startOfIsoWeek(anyDateInWeek);
    final result = <SessionInstance>[];
    for (var i = 0; i < 7; i++) {
      final d = DateTime(monday.year, monday.month, monday.day + i);
      final daySessions = _sessionsByDateKey[_dateKey(d)];
      if (daySessions != null && daySessions.isNotEmpty) {
        result.addAll(daySessions);
      }
    }
    return result;
  }

  void _recomputeSessions() {
    final list = <SessionInstance>[];
    final grouped = <int, List<SessionInstance>>{};
    for (final item in _schedules) {
      if (item.isDeleted) continue;
      final expanded = item.expandSessions();
      list.addAll(expanded);
      for (final session in expanded) {
        final key = _dateKey(session.date);
        grouped.putIfAbsent(key, () => <SessionInstance>[]).add(session);
      }
    }
    list.sort((a, b) => a.startDateTime.compareTo(b.startDateTime));
    final immutableIndex = <int, List<SessionInstance>>{};
    grouped.forEach((key, dayList) {
      dayList.sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
      immutableIndex[key] = List<SessionInstance>.unmodifiable(dayList);
    });
    _cachedSessions = list;
    _sessionsByDateKey = immutableIndex;
  }

  Future<void> initializeForSession(
    UserSession session, {
    bool syncOnline = true,
  }) async {
    _session = session;
    _focusedDate = DateTime(_now.year, _now.month, _now.day);
    _lastSyncError = null;

    final mybkFuture = _mybkLocalSyncService != null
        ? _mybkLocalSyncService.getStoredCredentials(session.email)
        : Future<StoredHcmutCredentials?>.value(null);

    await loadFromLocalDb();
    if (_disposed || _session == null) return;
    unawaited(_rescheduleAlarms());

    final localCreds = await mybkFuture;
    if (localCreds != null && !_disposed && _session != null) {
      _session = _session!.copyWith(
        hasHcmutLinked: true,
        hcmutUsername: localCreds.username,
        hcmutSemester: localCreds.semester ?? _session!.hcmutSemester,
      );
      notifyListeners();
    }

    final shouldRunServerSync =
        syncOnline && !session.isOffline && _syncService != null;
    final shouldRunDirectMyBk = localCreds != null;

    if (shouldRunServerSync || shouldRunDirectMyBk) {
      unawaited(
        _runStartupSyncSequence(
          runServerSync: shouldRunServerSync,
          runServerMybkScrape:
              _mybkLocalSyncService == null ? session.hasHcmutLinked : false,
          runDirectMyBk: shouldRunDirectMyBk,
        ),
      );
    }
  }

  Future<void> _runStartupSyncSequence({
    required bool runServerSync,
    required bool runServerMybkScrape,
    required bool runDirectMyBk,
  }) async {
    if (runServerSync && !_disposed) {
      await syncWithServer(runMybkScrape: runServerMybkScrape);
    }
    if (runDirectMyBk && !_disposed) {
      await syncDirectlyWithMyBk(force: true);
    }
  }

  Future<void> applyVerifiedOnlineSession(UserSession verifiedSession) async {
    if (_disposed || _session == null) return;
    final current = _session!;
    final localCreds = await getLocalHcmutCredentials();
    if (_disposed || _session == null) return;

    _session = verifiedSession.copyWith(
      isOffline: false,
      hasHcmutLinked: localCreds != null || verifiedSession.hasHcmutLinked,
      hcmutUsername: localCreds?.username ?? verifiedSession.hcmutUsername,
      hcmutSemester: localCreds?.semester ??
          current.hcmutSemester ??
          verifiedSession.hcmutSemester,
    );
    notifyListeners();

    if (_syncService != null) {
      unawaited(
        syncWithServer(
          runMybkScrape: !hasMyBkLocalSync && verifiedSession.hasHcmutLinked,
        ),
      );
    }
  }

  Future<StoredHcmutCredentials?> getLocalHcmutCredentials() async {
    final user = _session;
    final mybkSync = _mybkLocalSyncService;
    if (user == null || mybkSync == null) return null;
    return mybkSync.getStoredCredentials(user.email);
  }

  Future<MyBkLocalSyncOutcome?> syncDirectlyWithMyBk({
    bool force = false,
  }) async {
    final mybkSync = _mybkLocalSyncService;
    final user = _session;
    if (mybkSync == null || user == null) return null;
    if (_isSyncing) return null;

    if (!force && _lastMyBkSyncAttempt != null) {
      final elapsed = DateTime.now().difference(_lastMyBkSyncAttempt!);
      if (elapsed < mybkSyncCooldown) return null;
    }

    _isSyncing = true;
    var notifiedStart = false;

    try {
      final creds = await mybkSync.getStoredCredentials(user.email);
      if (creds == null || _disposed || _session == null) {
        return null;
      }

      _lastMyBkSyncAttempt = DateTime.now();
      _lastSyncError = null;
      notifiedStart = true;
      notifyListeners();

      final outcome = await mybkSync.syncForUser(user.email);
      if (_disposed || _session == null) return outcome;

      if (outcome.synced) {
        final needsReload = outcome.changed || _schedules.isEmpty;
        if (needsReload) {
          await loadFromLocalDb();
        }
        _session = _session!.copyWith(
          hasHcmutLinked: true,
          hcmutUsername: creds.username,
          hcmutSemester:
              outcome.semester ?? creds.semester ?? _session!.hcmutSemester,
          lastSyncAt: DateTime.now(),
        );
        await _authStore?.saveCachedUser(_session!);
        if (needsReload) {
          await _rescheduleAlarms();
        }
      } else {
        _lastSyncError = outcome.error;
      }
      return outcome;
    } finally {
      _isSyncing = false;
      if (notifiedStart && !_disposed) notifyListeners();
    }
  }

  Future<MyBkLocalSyncOutcome> linkHcmutLocally({
    required String username,
    required String password,
    String? semester,
  }) async {
    final mybkSync = _mybkLocalSyncService;
    final user = _session;
    if (mybkSync == null || user == null) {
      return const MyBkLocalSyncOutcome(
        synced: false,
        changed: false,
        error: 'On-device MyBK sync is unavailable',
      );
    }
    if (_isSyncing) {
      return const MyBkLocalSyncOutcome(
        synced: false,
        changed: false,
        error: 'Sync already in progress',
      );
    }

    _isSyncing = true;
    _lastSyncError = null;
    if (!_disposed) notifyListeners();

    try {
      final outcome = await mybkSync.linkAndSync(
        user.email,
        username: username,
        password: password,
        semester: semester,
      );
      if (_disposed || _session == null) return outcome;

      if (outcome.synced) {
        _lastMyBkSyncAttempt = DateTime.now();
        await loadFromLocalDb();
        final trimmedSem = semester?.trim();
        _session = _session!.copyWith(
          hasHcmutLinked: true,
          hcmutUsername: username.trim(),
          hcmutSemester: (trimmedSem != null && trimmedSem.isNotEmpty)
              ? trimmedSem
              : (outcome.semester ?? _session!.hcmutSemester),
          lastSyncAt: DateTime.now(),
        );
        await _authStore?.saveCachedUser(_session!);
        await _rescheduleAlarms();
      } else {
        _lastSyncError = outcome.error;
      }
      return outcome;
    } finally {
      _isSyncing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> unlinkHcmutLocally() async {
    final user = _session;
    if (user == null) return;
    await _mybkLocalSyncService?.unlink(user.email);
    if (_disposed || _session == null) return;
    _session = _session!.copyWith(
      hasHcmutLinked: false,
      clearHcmutUsername: true,
      clearHcmutSemester: true,
    );
    await _authStore?.saveCachedUser(_session!);
    if (!_disposed) notifyListeners();
  }

  Future<void> updateSession(UserSession updated) async {
    _session = updated;
    notifyListeners();
  }

  Future<void> loadFromLocalDb() async {
    final db = _localDb;
    final user = _session;
    if (db == null || user == null) return;

    final results = await Future.wait<dynamic>([
      db.getSchedules(user.email, includeDeleted: false),
      db.getReminderPrefs(user.email),
    ]);
    _schedules = results[0] as List<ScheduleItem>;
    _reminderPrefs = results[1] as Map<String, SubjectReminderPref>;
    _recomputeSessions();
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> refreshOnResume() async {
    if (_disposed || _session == null) return;
    if (_syncService != null) {
      await syncWithServer(runMybkScrape: false);
    }
    if (_disposed || _session == null) return;
    if (_mybkLocalSyncService != null) {
      await syncDirectlyWithMyBk();
    }
  }

  Future<bool> syncWithServer({bool runMybkScrape = true}) async {
    final sync = _syncService;
    final user = _session;
    if (sync == null || user == null) return false;
    if (_isSyncing) return false;

    final epochAtStart = _mutationEpoch;
    _isSyncing = true;
    _lastSyncError = null;
    if (!_disposed) notifyListeners();

    try {
      final outcome = await sync.syncWithServer(
        user.email,
        runMybkScrape: runMybkScrape,
        preserveLocalMyBk: hasMyBkLocalSync,
      );

      if (_disposed || _session == null) return false;

      if (_mutationEpoch == epochAtStart) {
        final hadSchedules = _schedules.isNotEmpty;
        _schedules = outcome.schedules;
        if (_localDb != null && (outcome.changed || _reminderPrefs.isEmpty)) {
          _reminderPrefs = await _localDb.getReminderPrefs(user.email);
        }
        _recomputeSessions();
        _session = _session!.copyWith(
          scheduleVersion: outcome.scheduleVersion,
          isOffline: !outcome.syncedOnline,
          lastSyncAt:
              outcome.syncedOnline ? DateTime.now() : _session!.lastSyncAt,
        );
        _lastSyncError = outcome.mybkError ?? outcome.error;
        if (outcome.changed || !hadSchedules) {
          await _rescheduleAlarms();
        }
        return outcome.syncedOnline;
      } else {
        // Local mutations happened while sync was in flight; trigger follow-up sync.
        _isSyncing = false;
        if (!_disposed) notifyListeners();
        unawaited(syncWithServer(runMybkScrape: false));
        return outcome.syncedOnline;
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
        escalationDelayMinutes: effectiveItem.reminderEscalationMinutes,
        examGuardEnabled: true,
        instructor: effectiveItem.isExam ? null : effectiveItem.instructor,
        instructorEmail:
            effectiveItem.isExam ? null : effectiveItem.instructorEmail,
        colorHex: effectiveItem.isExam ? null : effectiveItem.colorHex,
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
    final remainingWeeks =
        current.specificWeeks.where((w) => w != week).toList();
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
    if (subjectKey.startsWith('DEMO::')) return;
    final hasDemoMatch = _schedules.any(
      (item) => item.isDemo && item.subjectKey == subjectKey,
    );
    final hasNonDemoMatch = _schedules.any(
      (item) => !item.isDemo && item.subjectKey == subjectKey,
    );
    if (hasDemoMatch && !hasNonDemoMatch) return;

    _mutationEpoch++;
    final nowTs = DateTime.now();
    final existing = _reminderPrefs[subjectKey];
    int? fallbackEscalation;
    if (existing == null) {
      for (final item in _schedules) {
        if (!item.isDemo && item.subjectKey == subjectKey) {
          fallbackEscalation = item.reminderEscalationMinutes;
          break;
        }
      }
    }
    final pref = (existing ??
            SubjectReminderPref(
              subjectKey: subjectKey,
              escalationDelayMinutes: fallbackEscalation ?? 10,
              updatedAt: nowTs,
            ))
        .copyWith(
      enabled: enabled,
      leadMinutes: leadMinutes,
      updatedAt: nowTs,
    );
    _reminderPrefs = Map<String, SubjectReminderPref>.from(_reminderPrefs)
      ..[subjectKey] = pref;

    _schedules = _schedules.map((item) {
      if (!item.isDemo && item.subjectKey == subjectKey) {
        return item.copyWith(
          reminderEnabled: enabled,
          reminderLeadMinutes: leadMinutes,
          reminderEscalationMinutes: pref.escalationDelayMinutes,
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

  Future<void> updateSubjectSettings({
    required ScheduleItem referenceItem,
    String? instructor,
    String? instructorEmail,
    String? colorHex,
    required bool reminderEnabled,
    required int reminderLeadMinutes,
    required int escalationDelayMinutes,
    bool? examGuardEnabled,
  }) async {
    if (referenceItem.isDemo) return;

    _mutationEpoch++;
    final clampedEscalation = escalationDelayMinutes.clamp(1, 120);
    final isExam = referenceItem.isExam;
    final effectiveInstructor = isExam ? null : instructor?.trim();
    final effectiveInstructorEmail = isExam ? null : instructorEmail?.trim();
    final effectiveColorHex =
        (isExam || colorHex == null || colorHex.trim().isEmpty)
            ? null
            : AppTheme.normalizeHex(colorHex);
    final subjectKey = referenceItem.subjectKey;
    final nowTs = DateTime.now();
    final effectiveExamGuardEnabled = examGuardEnabled ??
        _reminderPrefs[subjectKey]?.examGuardEnabled ??
        true;

    final pref = SubjectReminderPref(
      subjectKey: subjectKey,
      enabled: reminderEnabled,
      leadMinutes: reminderLeadMinutes,
      escalationDelayMinutes: clampedEscalation,
      examGuardEnabled: effectiveExamGuardEnabled,
      instructor: effectiveInstructor,
      instructorEmail: effectiveInstructorEmail,
      colorHex: effectiveColorHex,
      updatedAt: nowTs,
    );
    _reminderPrefs = Map<String, SubjectReminderPref>.from(_reminderPrefs)
      ..[subjectKey] = pref;

    _schedules = _schedules.map((item) {
      if (!item.isDemo && item.subjectKey == subjectKey) {
        return item.copyWith(
          instructor: (!isExam && effectiveInstructor != null)
              ? effectiveInstructor
              : item.instructor,
          instructorEmail: (!isExam && effectiveInstructorEmail != null)
              ? effectiveInstructorEmail
              : item.instructorEmail,
          colorHex: (!isExam && effectiveColorHex != null)
              ? effectiveColorHex
              : item.colorHex,
          reminderEnabled: reminderEnabled,
          reminderLeadMinutes: reminderLeadMinutes,
          reminderEscalationMinutes: clampedEscalation,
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
      await db.updateSubjectSettings(user.email, pref, isExam: isExam);
    }

    await _rescheduleAlarms();

    if (user != null && !user.isOffline && _syncService != null) {
      unawaited(syncWithServer(runMybkScrape: false));
    }
  }

  Future<void> updateManualSchedule(
    ScheduleItem updatedItem, {
    bool? examGuardEnabled,
  }) async {
    if (updatedItem.isDemo || updatedItem.source != 'manual') return;

    _mutationEpoch++;
    final nowTs = DateTime.now();
    final clampedEsc = updatedItem.reminderEscalationMinutes.clamp(1, 120);
    final normalizedColor = updatedItem.isExam
        ? AppTheme.examColorHex
        : AppTheme.normalizeHex(updatedItem.colorHex);
    final effectiveItem = updatedItem.copyWith(
      source: 'manual',
      dirty: true,
      isDeleted: false,
      colorHex: normalizedColor,
      reminderEscalationMinutes: clampedEsc,
      updatedAt: nowTs,
    );

    final updatedList = List<ScheduleItem>.from(_schedules);
    final idx = updatedList.indexWhere((s) => s.id == effectiveItem.id);
    if (idx >= 0) {
      updatedList[idx] = effectiveItem;
    } else {
      updatedList.add(effectiveItem);
    }
    _schedules = updatedList;

    final existingPref = _reminderPrefs[effectiveItem.subjectKey];
    final pref = SubjectReminderPref(
      subjectKey: effectiveItem.subjectKey,
      enabled: effectiveItem.reminderEnabled,
      leadMinutes: effectiveItem.reminderLeadMinutes,
      escalationDelayMinutes: clampedEsc,
      examGuardEnabled:
          examGuardEnabled ?? existingPref?.examGuardEnabled ?? true,
      instructor: effectiveItem.isExam
          ? null
          : (effectiveItem.instructor.trim().isEmpty
              ? null
              : effectiveItem.instructor.trim()),
      instructorEmail: effectiveItem.isExam
          ? null
          : (effectiveItem.instructorEmail.trim().isEmpty
              ? null
              : effectiveItem.instructorEmail.trim()),
      colorHex: effectiveItem.isExam ? null : effectiveItem.colorHex,
      updatedAt: nowTs,
    );
    _reminderPrefs = Map<String, SubjectReminderPref>.from(_reminderPrefs)
      ..[effectiveItem.subjectKey] = pref;

    _recomputeSessions();
    if (!_disposed) notifyListeners();

    final db = _localDb;
    final user = _session;
    if (db != null && user != null) {
      await db.upsertSchedule(user.email, effectiveItem, dirty: true);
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
    _mybkLocalSyncService?.clearSessionCache();
    _session = null;
    _schedules = [];
    _cachedSessions = [];
    _sessionsByDateKey = const {};
    _reminderPrefs = {};
    _lastSyncError = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> _rescheduleAlarms() async {
    final alarm = _alarmService;
    if (alarm == null) return;
    final alarmEligible = _schedules.where((s) => !s.isDemo).toList();
    await alarm.rescheduleUpcomingAlarms(
      alarmEligible,
      _reminderPrefs,
      now: _now,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _clockTimer?.cancel();
    clockNotifier.dispose();
    super.dispose();
  }
}
