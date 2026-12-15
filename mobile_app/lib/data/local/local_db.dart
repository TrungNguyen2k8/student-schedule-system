import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/data/models/reminder_pref.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';

class LocalDb {
  final DatabaseFactory? _databaseFactoryOverride;
  final String? _dbPathOverride;
  Database? _db;

  LocalDb({DatabaseFactory? databaseFactoryOverride, String? dbPathOverride})
      : _databaseFactoryOverride = databaseFactoryOverride,
        _dbPathOverride = dbPathOverride;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) {
      return _db!;
    }
    final factory = _databaseFactoryOverride ?? databaseFactory;
    final path = _dbPathOverride ??
        p.join(await getDatabasesPath(), 'student_schedule_v1.db');

    _db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 5,
        onConfigure: path == inMemoryDatabasePath ? null : _onConfigure,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
    return _db!;
  }

  Future<void> _onConfigure(Database db) async {
    try {
      await db.rawQuery('PRAGMA journal_mode = WAL');
      await db.rawQuery('PRAGMA synchronous = NORMAL');
    } catch (_) {
      // Ignore on platforms/in-memory drivers that do not support WAL PRAGMAs.
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE local_schedules (
        id TEXT NOT NULL,
        user_email TEXT NOT NULL,
        source TEXT NOT NULL,
        event_type TEXT NOT NULL DEFAULT 'class',
        exam_type TEXT,
        exact_date TEXT,
        semester TEXT NOT NULL,
        course_code TEXT NOT NULL,
        subject_name TEXT NOT NULL,
        room TEXT NOT NULL,
        campus TEXT NOT NULL,
        group_section TEXT NOT NULL,
        instructor TEXT NOT NULL,
        instructor_email TEXT NOT NULL DEFAULT '',
        credits REAL NOT NULL,
        iso_weekday INTEGER NOT NULL,
        period_range TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        specific_weeks_json TEXT NOT NULL,
        color_hex TEXT NOT NULL,
        reminder_enabled INTEGER NOT NULL DEFAULT 1,
        reminder_lead_minutes INTEGER NOT NULL DEFAULT 60,
        reminder_escalation_minutes INTEGER NOT NULL DEFAULT 10,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        dirty INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (user_email, id)
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_local_schedules_user
      ON local_schedules (user_email, is_deleted)
    ''');

    await db.execute('''
      CREATE TABLE subject_reminder_prefs (
        user_email TEXT NOT NULL,
        subject_key TEXT NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1,
        lead_minutes INTEGER NOT NULL DEFAULT 60,
        escalation_delay_minutes INTEGER NOT NULL DEFAULT 10,
        exam_guard_enabled INTEGER NOT NULL DEFAULT 1,
        instructor TEXT,
        instructor_email TEXT,
        color_hex TEXT,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (user_email, subject_key)
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_meta (
        user_email TEXT PRIMARY KEY,
        schedule_version INTEGER NOT NULL DEFAULT 0,
        server_schedule_version INTEGER NOT NULL DEFAULT 0,
        last_sync_at TEXT
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final colsInfo = await db.rawQuery('PRAGMA table_info(local_schedules)');
      final cols = colsInfo.map((r) => (r['name'] ?? '').toString()).toSet();
      if (!cols.contains('event_type')) {
        await db.execute(
          "ALTER TABLE local_schedules ADD COLUMN event_type TEXT NOT NULL DEFAULT 'class'",
        );
      }
      if (!cols.contains('exam_type')) {
        await db.execute(
          'ALTER TABLE local_schedules ADD COLUMN exam_type TEXT',
        );
      }
      if (!cols.contains('exact_date')) {
        await db.execute(
          'ALTER TABLE local_schedules ADD COLUMN exact_date TEXT',
        );
      }
    }
    if (oldVersion < 3) {
      final metaColsInfo = await db.rawQuery('PRAGMA table_info(sync_meta)');
      final metaCols =
          metaColsInfo.map((r) => (r['name'] ?? '').toString()).toSet();
      if (!metaCols.contains('server_schedule_version')) {
        await db.execute(
          'ALTER TABLE sync_meta ADD COLUMN server_schedule_version INTEGER NOT NULL DEFAULT 0',
        );
      }
    }
    if (oldVersion < 4) {
      final schedColsInfo = await db.rawQuery(
        'PRAGMA table_info(local_schedules)',
      );
      final schedCols =
          schedColsInfo.map((r) => (r['name'] ?? '').toString()).toSet();
      if (!schedCols.contains('instructor_email')) {
        await db.execute(
          "ALTER TABLE local_schedules ADD COLUMN instructor_email TEXT NOT NULL DEFAULT ''",
        );
      }
      if (!schedCols.contains('reminder_escalation_minutes')) {
        await db.execute(
          'ALTER TABLE local_schedules ADD COLUMN reminder_escalation_minutes INTEGER NOT NULL DEFAULT 10',
        );
      }

      final prefColsInfo = await db.rawQuery(
        'PRAGMA table_info(subject_reminder_prefs)',
      );
      final prefCols =
          prefColsInfo.map((r) => (r['name'] ?? '').toString()).toSet();
      if (!prefCols.contains('escalation_delay_minutes')) {
        await db.execute(
          'ALTER TABLE subject_reminder_prefs ADD COLUMN escalation_delay_minutes INTEGER NOT NULL DEFAULT 10',
        );
      }
      if (!prefCols.contains('instructor')) {
        await db.execute(
          'ALTER TABLE subject_reminder_prefs ADD COLUMN instructor TEXT',
        );
      }
      if (!prefCols.contains('instructor_email')) {
        await db.execute(
          'ALTER TABLE subject_reminder_prefs ADD COLUMN instructor_email TEXT',
        );
      }
      if (!prefCols.contains('color_hex')) {
        await db.execute(
          'ALTER TABLE subject_reminder_prefs ADD COLUMN color_hex TEXT',
        );
      }
    }
    if (oldVersion < 5) {
      final prefColsInfo = await db.rawQuery(
        'PRAGMA table_info(subject_reminder_prefs)',
      );
      final prefCols =
          prefColsInfo.map((r) => (r['name'] ?? '').toString()).toSet();
      if (!prefCols.contains('exam_guard_enabled')) {
        await db.execute(
          'ALTER TABLE subject_reminder_prefs ADD COLUMN exam_guard_enabled INTEGER NOT NULL DEFAULT 1',
        );
      }
    }
  }

  String _normEmail(String email) => email.trim().toLowerCase();

  Future<List<ScheduleItem>> getSchedules(
    String userEmail, {
    bool includeDeleted = false,
  }) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    final rows = await db.query(
      'local_schedules',
      where: includeDeleted
          ? 'user_email = ?'
          : 'user_email = ? AND is_deleted = 0',
      whereArgs: [norm],
      orderBy: 'iso_weekday ASC, start_time ASC, subject_name ASC',
    );
    return rows.map(ScheduleItem.fromDbRow).toList();
  }

  Future<ScheduleItem?> getScheduleById(String userEmail, String id) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    final rows = await db.query(
      'local_schedules',
      where: 'user_email = ? AND id = ?',
      whereArgs: [norm, id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ScheduleItem.fromDbRow(rows.first);
  }

  Future<void> upsertSchedule(
    String userEmail,
    ScheduleItem item, {
    bool? dirty,
  }) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    final effective = dirty == null ? item : item.copyWith(dirty: dirty);
    await db.insert(
      'local_schedules',
      effective.toDbRow(norm),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> markScheduleDeleted(
    String userEmail,
    String id, {
    bool dirty = true,
  }) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    await db.update(
      'local_schedules',
      {
        'is_deleted': 1,
        'dirty': dirty ? 1 : 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'user_email = ? AND id = ?',
      whereArgs: [norm, id],
    );
  }

  Future<void> hardDeleteSchedule(String userEmail, String id) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    await db.delete(
      'local_schedules',
      where: 'user_email = ? AND id = ?',
      whereArgs: [norm, id],
    );
  }

  Future<List<ScheduleItem>> getDirtySchedules(String userEmail) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    final rows = await db.query(
      'local_schedules',
      where: 'user_email = ? AND dirty = 1',
      whereArgs: [norm],
    );
    return rows.map(ScheduleItem.fromDbRow).toList();
  }

  Future<void> replaceServerSchedulesPreservingPrefs(
    String userEmail,
    List<ScheduleItem> serverSchedules, {
    bool preserveLocalMyBk = false,
  }) async {
    final deleteWhere = preserveLocalMyBk
        ? "user_email = ? AND source != 'mybk'"
        : 'user_email = ?';
    final filteredSchedules = preserveLocalMyBk
        ? serverSchedules.where((s) => s.source != 'mybk').toList()
        : serverSchedules;
    await _replaceSchedulesWithWhere(
      userEmail: userEmail,
      schedules: filteredSchedules,
      deleteWhere: deleteWhere,
    );
  }

  Future<void> replaceMyBkSchedulesPreservingManualAndPrefs(
    String userEmail,
    List<ScheduleItem> mybkSchedules, {
    bool preserveMyBkExams = false,
  }) async {
    final deleteWhere = preserveMyBkExams
        ? "user_email = ? AND source = 'mybk' AND event_type != 'exam'"
        : "user_email = ? AND source = 'mybk'";
    final itemsToInsert = preserveMyBkExams
        ? mybkSchedules.where((s) => s.eventType != 'exam').toList()
        : mybkSchedules;
    await _replaceSchedulesWithWhere(
      userEmail: userEmail,
      schedules: itemsToInsert,
      deleteWhere: deleteWhere,
      forceSource: 'mybk',
    );
  }

  Future<void> _replaceSchedulesWithWhere({
    required String userEmail,
    required List<ScheduleItem> schedules,
    required String deleteWhere,
    String? forceSource,
  }) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    final prefs = await getReminderPrefs(norm);

    await db.transaction((txn) async {
      await txn.delete(
        'local_schedules',
        where: deleteWhere,
        whereArgs: [norm],
      );

      for (final item in schedules) {
        final effectiveSource = forceSource ?? item.source;
        final isDemoItem = effectiveSource == 'demo';
        final effectiveItem = item.copyWith(source: effectiveSource);
        final pref = isDemoItem ? null : prefs[effectiveItem.subjectKey];
        final merged = effectiveItem.copyWith(
          reminderEnabled: isDemoItem
              ? false
              : (pref?.enabled ?? effectiveItem.reminderEnabled),
          reminderLeadMinutes: isDemoItem
              ? effectiveItem.reminderLeadMinutes
              : (pref?.leadMinutes ?? effectiveItem.reminderLeadMinutes),
          reminderEscalationMinutes: isDemoItem
              ? effectiveItem.reminderEscalationMinutes
              : (pref?.escalationDelayMinutes ??
                  effectiveItem.reminderEscalationMinutes),
          instructor: (!isDemoItem &&
                  !effectiveItem.isExam &&
                  pref?.instructor != null &&
                  pref!.instructor!.trim().isNotEmpty)
              ? pref.instructor!
              : effectiveItem.instructor,
          instructorEmail: (!isDemoItem &&
                  !effectiveItem.isExam &&
                  pref?.instructorEmail != null &&
                  pref!.instructorEmail!.trim().isNotEmpty)
              ? pref.instructorEmail!
              : effectiveItem.instructorEmail,
          colorHex: effectiveItem.isExam
              ? AppTheme.examColorHex
              : ((!isDemoItem &&
                      pref?.colorHex != null &&
                      pref!.colorHex!.isNotEmpty)
                  ? pref.colorHex!
                  : effectiveItem.colorHex),
          dirty: false,
        );

        await txn.insert(
          'local_schedules',
          merged.toDbRow(norm),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );

        if (!isDemoItem && pref == null) {
          await txn.insert(
            'subject_reminder_prefs',
            SubjectReminderPref(
              subjectKey: effectiveItem.subjectKey,
              enabled: effectiveItem.reminderEnabled,
              leadMinutes: effectiveItem.reminderLeadMinutes,
              escalationDelayMinutes: effectiveItem.reminderEscalationMinutes,
              updatedAt: DateTime.now(),
            ).toDbRow(norm),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
    });
  }

  Future<Map<String, SubjectReminderPref>> getReminderPrefs(
    String userEmail,
  ) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    final rows = await db.query(
      'subject_reminder_prefs',
      where: 'user_email = ?',
      whereArgs: [norm],
    );
    final map = <String, SubjectReminderPref>{};
    for (final row in rows) {
      final pref = SubjectReminderPref.fromDbRow(row);
      map[pref.subjectKey] = pref;
    }
    return map;
  }

  Future<void> upsertReminderPref(
    String userEmail,
    SubjectReminderPref pref,
  ) async {
    if (pref.subjectKey.startsWith('DEMO::')) return;
    final db = await database;
    final norm = _normEmail(userEmail);
    final nowIso = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      await txn.insert(
        'subject_reminder_prefs',
        pref.toDbRow(norm),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      final rows = await txn.query(
        'local_schedules',
        where: "user_email = ? AND is_deleted = 0 AND source != 'demo'",
        whereArgs: [norm],
      );
      for (final row in rows) {
        final item = ScheduleItem.fromDbRow(row);
        if (!item.isDemo && item.subjectKey == pref.subjectKey) {
          await txn.update(
            'local_schedules',
            {
              'reminder_enabled': pref.enabled ? 1 : 0,
              'reminder_lead_minutes': pref.leadMinutes,
              'reminder_escalation_minutes': pref.escalationDelayMinutes,
              'dirty': 1,
              'updated_at': nowIso,
            },
            where: 'user_email = ? AND id = ?',
            whereArgs: [norm, item.id],
          );
        }
      }
    });
  }

  Future<void> updateSubjectSettings(
    String userEmail,
    SubjectReminderPref pref, {
    required bool isExam,
  }) async {
    if (pref.subjectKey.startsWith('DEMO::')) return;
    final db = await database;
    final norm = _normEmail(userEmail);
    final nowIso = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      await txn.insert(
        'subject_reminder_prefs',
        pref.toDbRow(norm),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      final rows = await txn.query(
        'local_schedules',
        where: "user_email = ? AND is_deleted = 0 AND source != 'demo'",
        whereArgs: [norm],
      );
      for (final row in rows) {
        final item = ScheduleItem.fromDbRow(row);
        if (item.isDemo || item.subjectKey != pref.subjectKey) continue;
        final updates = <String, Object?>{
          'reminder_enabled': pref.enabled ? 1 : 0,
          'reminder_lead_minutes': pref.leadMinutes,
          'reminder_escalation_minutes': pref.escalationDelayMinutes,
          'dirty': 1,
          'updated_at': nowIso,
        };
        if (!isExam) {
          if (pref.instructor != null) {
            updates['instructor'] = pref.instructor;
          }
          if (pref.instructorEmail != null) {
            updates['instructor_email'] = pref.instructorEmail;
          }
          if (pref.colorHex != null && pref.colorHex!.isNotEmpty) {
            updates['color_hex'] = pref.colorHex;
          }
        }
        await txn.update(
          'local_schedules',
          updates,
          where: 'user_email = ? AND id = ?',
          whereArgs: [norm, item.id],
        );
      }
    });
  }

  Future<int> getScheduleVersion(String userEmail) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    final rows = await db.query(
      'sync_meta',
      where: 'user_email = ?',
      whereArgs: [norm],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return (rows.first['schedule_version'] as int?) ?? 0;
  }

  Future<void> setScheduleVersion(
    String userEmail,
    int version, {
    DateTime? lastSyncAt,
  }) async {
    await _upsertSyncMeta(
      userEmail,
      scheduleVersion: version,
      lastSyncAt: lastSyncAt,
    );
  }

  Future<int> getServerScheduleVersion(String userEmail) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    final rows = await db.query(
      'sync_meta',
      where: 'user_email = ?',
      whereArgs: [norm],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return (rows.first['server_schedule_version'] as int?) ?? 0;
  }

  Future<void> setServerScheduleVersion(
    String userEmail,
    int version, {
    DateTime? lastSyncAt,
  }) async {
    await _upsertSyncMeta(
      userEmail,
      serverScheduleVersion: version,
      lastSyncAt: lastSyncAt,
    );
  }

  Future<void> _upsertSyncMeta(
    String userEmail, {
    int? scheduleVersion,
    int? serverScheduleVersion,
    DateTime? lastSyncAt,
  }) async {
    final db = await database;
    final norm = _normEmail(userEmail);
    final existing = await db.query(
      'sync_meta',
      where: 'user_email = ?',
      whereArgs: [norm],
      limit: 1,
    );
    if (existing.isEmpty) {
      await db.insert('sync_meta', {
        'user_email': norm,
        'schedule_version': scheduleVersion ?? 0,
        'server_schedule_version': serverScheduleVersion ?? 0,
        'last_sync_at': lastSyncAt?.toIso8601String(),
      });
      return;
    }

    final updates = <String, Object?>{};
    if (scheduleVersion != null) {
      updates['schedule_version'] = scheduleVersion;
    }
    if (serverScheduleVersion != null) {
      updates['server_schedule_version'] = serverScheduleVersion;
    }
    if (lastSyncAt != null) {
      updates['last_sync_at'] = lastSyncAt.toIso8601String();
    }
    if (updates.isNotEmpty) {
      await db.update(
        'sync_meta',
        updates,
        where: 'user_email = ?',
        whereArgs: [norm],
      );
    }
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
