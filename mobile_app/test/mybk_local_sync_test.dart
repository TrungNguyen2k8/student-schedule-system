import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/reminder_pref.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/screens/home_screen.dart';
import 'package:student_schedule_app/services/mybk_local_sync_service.dart';
import 'package:student_schedule_app/services/mybk_parser.dart';

class _InMemoryHcmutAuthStore extends SecureAuthStore {
  final Map<String, StoredHcmutCredentials> _hcmutCreds = {};
  final Map<String, String> _snapshotHashes = {};
  UserSession? _cachedUser;

  String _norm(String email) => email.trim().toLowerCase();

  @override
  Future<void> saveCachedUser(UserSession user) async {
    _cachedUser = user;
  }

  @override
  Future<UserSession?> getCachedUser() async => _cachedUser;

  @override
  Future<void> saveHcmutCredentials(
    String userEmail, {
    required String username,
    required String password,
    String? semester,
  }) async {
    final trimmedSem = semester?.trim();
    _hcmutCreds[_norm(userEmail)] = StoredHcmutCredentials(
      username: username.trim(),
      password: password,
      semester: (trimmedSem == null || trimmedSem.isEmpty) ? null : trimmedSem,
    );
  }

  @override
  Future<StoredHcmutCredentials?> getHcmutCredentials(String userEmail) async {
    return _hcmutCreds[_norm(userEmail)];
  }

  @override
  Future<void> clearHcmutCredentials(String userEmail) async {
    _hcmutCreds.remove(_norm(userEmail));
  }

  @override
  Future<String?> getMyBkSnapshotHash(String userEmail) async {
    return _snapshotHashes[_norm(userEmail)];
  }

  @override
  Future<void> saveMyBkSnapshotHash(String userEmail, String hash) async {
    _snapshotHashes[_norm(userEmail)] = hash.trim();
  }

  @override
  Future<void> clearMyBkSnapshotHash(String userEmail) async {
    _snapshotHashes.remove(_norm(userEmail));
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('MyBkParser', () {
    test(
        'parseClassRows handles ISO 8601 weeks, cross-year Semester 1, skips -- rows, Sunday tokens, and hyphen breaks',
        () {
      final rows = <List<dynamic>>[
        [
          '20261',
          'SA0001',
          'Sinh hoạt Sinh viên',
          '0',
          '0',
          'TT03',
          '--',
          '--',
          '--',
          'CS-LTK',
          'BK-CS1',
          '35|36|',
        ],
        [
          '20261',
          'PE1009',
          'Bóng đá (Học phần 1)',
          '0',
          '0',
          'CC02',
          '2',
          '4 - 6',
          '9:00 - 11:50',
          'B4-\n 305',
          'BK-\nCS1',
          '50|1|2|',
        ],
        [
          '20261',
          'CS9001',
          'Sunday Lab 8',
          '2',
          '2',
          'CC01',
          '8',
          '2 - 3',
          '7:00 - 8:50',
          'H1-101',
          'BK-CS2',
          '1|',
        ],
        [
          '20261',
          'CS9002',
          'Sunday Lab CN',
          '1',
          '1',
          'CC02',
          'CN',
          '4 - 5',
          '9:00 - 10:50',
          'H6-202',
          'BK-CS2',
          '2|',
        ],
        [
          '20261',
          'CS9003',
          'Sunday Lab Full',
          '1',
          '1',
          'CC03',
          'Chủ nhật',
          '7 - 8',
          '13:00 - 14:50',
          'H6-203',
          'BK-CS2',
          '2|',
        ],
      ];

      final courses = MyBkParser.parseClassRows(rows);
      expect(courses.length, 4);
      expect(courses.any((c) => c.courseCode == 'SA0001'), isFalse);

      final pe = courses.firstWhere((c) => c.courseCode == 'PE1009');
      expect(pe.isoWeekday, 1);
      expect(pe.startTime, '09:00');
      expect(pe.endTime, '11:50');
      expect(pe.room, 'B4-305');
      expect(pe.campus, 'BK-CS1');
      expect(pe.specificWeeks, [50, 1, 2]);
      expect(pe.instructor, '');

      // Cross-year Semester 1: week 50 -> 2026, weeks 1 & 2 (< 20) -> 2027
      expect(IsoCalendar.resolveIsoYear('20261', 50), 2026);
      expect(IsoCalendar.resolveIsoYear('20261', 1), 2027);
      expect(IsoCalendar.resolveIsoYear('20261', 2), 2027);

      // Sunday mappings: '8', 'CN', 'Chủ nhật' -> 7
      for (final code in ['CS9001', 'CS9002', 'CS9003']) {
        final sun = courses.firstWhere((c) => c.courseCode == code);
        expect(sun.isoWeekday, 7);
      }

      // Verify ScheduleItem expansion for cross-year Monday week 1 == 2027-01-04
      final items = MyBkParser.buildScheduleItems(
        courses: [pe],
        exams: const [],
      );
      expect(items.length, 1);
      final sessions = items.first.expandSessions();
      expect(sessions.map((s) => s.date).toList(), [
        DateTime(2026, 12, 7),
        DateTime(2027, 1, 4),
        DateTime(2027, 1, 11),
      ]);
    });

    test(
        'parseExamRows parses 11-column lich-thi, CODE - Subject, YYYY-MM-DD, 09g00/15g30, endTime = start + duration + 15m, and #D32F2F color',
        () {
      final examRows = <List<dynamic>>[
        [
          '20261',
          'CO2003 - Cấu trúc Dữ liệu và Giải thuật',
          'L01',
          '2027-01-04',
          'gk',
          'BK-\nCS2',
          'H6-\n301',
          '--',
          '09g00',
          '90',
          '2026-12-20',
        ],
        [
          '20261',
          'EE2407 - Nguyên lý Tự luận',
          'CC01_A_Ktr',
          '2027-01-12',
          'CK',
          'BK-CS1',
          'C5-401',
          '--',
          '15g30',
          '50',
          '2026-12-21',
        ],
      ];

      final exams = MyBkParser.parseExamRows(examRows);
      expect(exams.length, 2);

      final gk = exams[0];
      expect(gk.courseCode, 'CO2003');
      expect(gk.subjectName, 'Cấu trúc Dữ liệu và Giải thuật');
      expect(gk.exactDate, '2027-01-04');
      expect(gk.examType, 'GK');
      expect(gk.campus, 'BK-CS2');
      expect(gk.room, 'H6-301');
      expect(gk.isoWeekday, 1);
      expect(gk.isoWeek, 1);
      expect(gk.startTime, '09:00');
      expect(gk.endTime, '10:45');
      expect(gk.durationMinutes, 90);

      final ck = exams[1];
      expect(ck.courseCode, 'EE2407');
      expect(ck.subjectName, 'Nguyên lý Tự luận');
      expect(ck.examType, 'CK');
      expect(ck.isoWeekday, 2);
      expect(ck.isoWeek, 2);
      expect(ck.startTime, '15:30');
      expect(ck.endTime, '16:35');
      expect(ck.durationMinutes, 50);

      final items = MyBkParser.buildScheduleItems(
        courses: const [],
        exams: exams,
      );
      expect(items.length, 2);
      expect(items[0].periodRange, '90 + 15 min');
      expect(items[1].periodRange, '50 + 15 min');
      expect(
        items.every(
          (i) => i.eventType == 'exam' && i.colorHex == AppTheme.examColorHex,
        ),
        isTrue,
      );
      expect(AppTheme.examColorHex, '#D32F2F');
    });

    test(
        'parseExamRows clamps endTime at 23:59 when duration + 15m prep buffer crosses midnight',
        () {
      final examRows = <List<dynamic>>[
        [
          '20261',
          'CO3001 - Late Night Exam',
          'L01',
          '2027-01-15',
          'CK',
          'BK-CS1',
          'A4-101',
          '--',
          '23g00',
          '60',
          '2026-12-22',
        ],
      ];

      final exams = MyBkParser.parseExamRows(examRows);
      expect(exams.length, 1);
      expect(exams.single.exactDate, '2027-01-15');
      expect(exams.single.startTime, '23:00');
      expect(exams.single.endTime, '23:59');
      expect(exams.single.durationMinutes, 60);

      final items = MyBkParser.buildScheduleItems(
        courses: const [],
        exams: exams,
      );
      expect(items.single.periodRange, '60 + 15 min');
      expect(items.single.endTime, '23:59');
    });

    test(
        'computeSnapshotHash produces deterministic 64-char SHA-256 hex matching canonical JSON order',
        () {
      final json = MyBkParser.buildCanonicalSnapshotJson(
        semester: '20261',
        courses: const [],
        exams: const [],
      );
      expect(json, '{"courses":[],"exams":[],"semester":"20261"}');
      final hash = MyBkParser.computeSnapshotHash(json);
      expect(hash.length, 64);
      expect(
        hash,
        'f7a99404d05b7c62b6195fa7cbe4716be07acc7f893d85b1d6101705b3d6655d',
      );
    });
  });

  group('MyBkLocalSyncService & ScheduleProvider', () {
    late LocalDb localDb;
    late _InMemoryHcmutAuthStore authStore;
    const userEmail = 'student@hcmut.edu.vn';

    setUp(() {
      localDb = LocalDb(
        databaseFactoryOverride: databaseFactoryFfi,
        dbPathOverride: inMemoryDatabasePath,
      );
      authStore = _InMemoryHcmutAuthStore();
    });

    tearDown(() async {
      await localDb.close();
    });

    test(
        'snapshot diffing: first sync writes DB, identical second sync returns changed=false, changed sync preserves manual & reminder prefs',
        () async {
      // Seed a manual course and a custom reminder preference for CO2003
      await localDb.upsertSchedule(
        userEmail,
        ScheduleItem(
          id: 'manual-1',
          source: 'manual',
          semester: '20261',
          courseCode: 'MAN101',
          subjectName: 'Study Group',
          room: 'LIB-1',
          isoWeekday: 6,
          startTime: '10:00',
          endTime: '11:30',
          specificWeeks: const [1, 2],
          updatedAt: DateTime(2027, 1, 1),
        ),
      );
      await localDb.upsertReminderPref(
        userEmail,
        SubjectReminderPref(
          subjectKey: ScheduleItem.buildSubjectKey('CO2003', 'Data Structures'),
          enabled: false,
          leadMinutes: 25,
          updatedAt: DateTime(2027, 1, 1),
        ),
      );

      var room = 'H6-301';
      final service = MyBkLocalSyncService(
        localDb: localDb,
        authStore: authStore,
        scraperOverride: ({
          required String username,
          required String password,
          String? semester,
        }) async {
          return {
            'semester': '20261',
            'classRows': [
              [
                '20261',
                'CO2003',
                'Data Structures',
                '4',
                '4',
                'L01',
                '2',
                '4 - 5',
                '9:00 - 10:50',
                room,
                'BK-CS2',
                '1|2|',
              ],
            ],
            'examRows': [
              [
                '20261',
                'CO2003 - Data Structures',
                'L01',
                '2027-01-11',
                'GK',
                'BK-CS2',
                'C5-401',
                '--',
                '09g00',
                '90',
                '2026-12-20',
              ],
            ],
          };
        },
      );

      // 1. First sync -> changed == true
      final first = await service.linkAndSync(
        userEmail,
        username: '2410001',
        password: 'secret',
      );
      expect(first.synced, isTrue);
      expect(first.changed, isTrue);
      expect(first.coursesCount, 1);
      expect(first.examsCount, 1);
      expect(await localDb.getScheduleVersion(userEmail), 1);

      var schedules = await localDb.getSchedules(userEmail);
      expect(schedules.length, 3); // 1 manual + 1 mybk class + 1 mybk exam
      expect(schedules.any((s) => s.id == 'manual-1'), isTrue);

      final coClass = schedules.firstWhere(
        (s) => s.source == 'mybk' && s.eventType == 'class',
      );
      expect(coClass.room, 'H6-301');
      expect(coClass.reminderEnabled, isFalse);
      expect(coClass.reminderLeadMinutes, 25);

      // 2. Identical second sync -> changed == false, version stays 1
      final second = await service.syncForUser(userEmail);
      expect(second.synced, isTrue);
      expect(second.changed, isFalse);
      expect(await localDb.getScheduleVersion(userEmail), 1);

      // 3. Modified scrape -> changed == true, version bumps to 2, manual & prefs preserved
      room = 'H1-101';
      final third = await service.syncForUser(userEmail);
      expect(third.synced, isTrue);
      expect(third.changed, isTrue);
      expect(await localDb.getScheduleVersion(userEmail), 2);

      schedules = await localDb.getSchedules(userEmail);
      expect(schedules.length, 3);
      expect(schedules.any((s) => s.id == 'manual-1'), isTrue);
      final updatedCo = schedules.firstWhere(
        (s) => s.source == 'mybk' && s.eventType == 'class',
      );
      expect(updatedCo.room, 'H1-101');
      expect(updatedCo.reminderEnabled, isFalse);
      expect(updatedCo.reminderLeadMinutes, 25);
    });

    test(
        'ScheduleProvider.initializeForSession auto-syncs directly with MyBK on launch even when session.isOffline == true',
        () async {
      await authStore.saveHcmutCredentials(
        userEmail,
        username: '2410001',
        password: 'secret',
        semester: '20261',
      );

      var scrapeCalls = 0;
      final service = MyBkLocalSyncService(
        localDb: localDb,
        authStore: authStore,
        scraperOverride: ({
          required String username,
          required String password,
          String? semester,
        }) async {
          scrapeCalls += 1;
          return {
            'semester': '20261',
            'classRows': [
              [
                '20261',
                'MT1007',
                'Linear Algebra',
                '3',
                '3',
                'CC09',
                '5',
                '4 - 5',
                '9:00 - 10:50',
                'B6-GDB6',
                'BK-CS1',
                '1|2|',
              ],
            ],
            'examRows': [],
          };
        },
      );

      final provider = ScheduleProvider(
        localDb: localDb,
        mybkLocalSyncService: service,
        authStore: authStore,
        enableClockTimer: false,
      );

      const offlineSession = UserSession(
        id: 1,
        email: userEmail,
        username: 'student',
        role: 'student',
        token: '',
        hasHcmutLinked: false,
        scheduleVersion: 1,
        isOffline: true,
      );

      await provider.initializeForSession(offlineSession, syncOnline: false);
      // Allow the unawaited direct MyBK sync microtask/futures to finish
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(scrapeCalls, 1);
      expect(provider.session?.hasHcmutLinked, isTrue);
      expect(provider.session?.hcmutUsername, '2410001');
      expect(provider.schedules.length, 1);
      expect(provider.schedules.first.courseCode, 'MT1007');
    });

    test(
        'Guard 1: empty or placeholder TKB rows preserve existing MyBK classes, exams, and manual items',
        () async {
      await localDb.upsertSchedule(
        userEmail,
        ScheduleItem(
          id: 'manual-keep',
          source: 'manual',
          semester: '20261',
          courseCode: 'MAN200',
          subjectName: 'Manual Seminar',
          room: 'LIB-2',
          isoWeekday: 5,
          startTime: '14:00',
          endTime: '15:30',
          specificWeeks: const [1],
          updatedAt: DateTime(2027, 1, 1),
        ),
      );

      var returnPlaceholderOnly = false;
      final service = MyBkLocalSyncService(
        localDb: localDb,
        authStore: authStore,
        scraperOverride: ({
          required String username,
          required String password,
          String? semester,
        }) async {
          if (returnPlaceholderOnly) {
            return {
              'semester': '20261',
              'classRows': [
                ['Không có dữ liệu'],
                [
                  '20261',
                  'SA0001',
                  'Sinh hoạt Sinh viên',
                  '0',
                  '0',
                  'TT03',
                  '--',
                  '--',
                  '--',
                  'CS-LTK',
                  'BK-CS1',
                  '35|36|',
                ],
              ],
              'examRows': <List<dynamic>>[],
              'examsLoaded': true,
            };
          }
          return {
            'semester': '20261',
            'classRows': [
              [
                '20261',
                'CO2003',
                'Data Structures',
                '4',
                '4',
                'L01',
                '2',
                '4 - 5',
                '9:00 - 10:50',
                'H6-301',
                'BK-CS2',
                '1|2|',
              ],
            ],
            'examRows': [
              [
                '20261',
                'CO2003 - Data Structures',
                'L01',
                '2027-01-11',
                'GK',
                'BK-CS2',
                'C5-401',
                '--',
                '09g00',
                '90',
                '2026-12-20',
              ],
            ],
            'examsLoaded': true,
          };
        },
      );

      final first = await service.linkAndSync(
        userEmail,
        username: '2410001',
        password: 'secret',
      );
      expect(first.synced, isTrue);
      expect(await localDb.getScheduleVersion(userEmail), 1);
      expect((await localDb.getSchedules(userEmail)).length, 3);

      returnPlaceholderOnly = true;
      final second = await service.syncForUser(userEmail);
      expect(second.synced, isFalse);
      expect(second.changed, isFalse);
      expect(second.error, isNotNull);
      expect(await localDb.getScheduleVersion(userEmail), 1);

      final after = await localDb.getSchedules(userEmail);
      expect(after.length, 3);
      expect(after.any((s) => s.id == 'manual-keep'), isTrue);
      expect(
        after.any((s) => s.source == 'mybk' && s.eventType == 'class'),
        isTrue,
      );
      expect(
        after.any((s) => s.source == 'mybk' && s.eventType == 'exam'),
        isTrue,
      );
    });

    test(
        'Guard 1: first-time linkAndSync with 0 valid classes and 0 valid exams fails without saving credentials',
        () async {
      final service = MyBkLocalSyncService(
        localDb: localDb,
        authStore: authStore,
        scraperOverride: ({
          required String username,
          required String password,
          String? semester,
        }) async {
          return {
            'semester': '20261',
            'classRows': [
              ['Không có dữ liệu'],
            ],
            'examRows': <List<dynamic>>[],
            'examsLoaded': true,
          };
        },
      );

      final outcome = await service.linkAndSync(
        userEmail,
        username: '2410001',
        password: 'secret',
      );
      expect(outcome.synced, isFalse);
      expect(outcome.changed, isFalse);
      expect(await authStore.getHcmutCredentials(userEmail), isNull);
      expect(await localDb.getScheduleVersion(userEmail), 0);
      expect(await localDb.getSchedules(userEmail), isEmpty);
    });

    test(
        'Guard 2: examsLoaded=false preserves cached MyBK exams across unchanged and updated class syncs until recovery',
        () async {
      var room = 'H6-301';
      var examsLoaded = true;
      var examRows = <List<dynamic>>[
        [
          '20261',
          'CO2003 - Data Structures',
          'L01',
          '2027-01-11',
          'GK',
          'BK-CS2',
          'C5-401',
          '--',
          '09g00',
          '90',
          '2026-12-20',
        ],
      ];

      final service = MyBkLocalSyncService(
        localDb: localDb,
        authStore: authStore,
        scraperOverride: ({
          required String username,
          required String password,
          String? semester,
        }) async {
          return {
            'semester': '20261',
            'classRows': [
              [
                '20261',
                'CO2003',
                'Data Structures',
                '4',
                '4',
                'L01',
                '2',
                '4 - 5',
                '9:00 - 10:50',
                room,
                'BK-CS2',
                '1|2|',
              ],
            ],
            'examRows': examRows,
            'examsLoaded': examsLoaded,
          };
        },
      );

      // 1. Initial sync succeeds with 1 class (H6-301) and 1 exam
      final first = await service.linkAndSync(
        userEmail,
        username: '2410001',
        password: 'secret',
      );
      expect(first.synced, isTrue);
      expect(first.changed, isTrue);
      expect(first.examsPreserved, isFalse);
      expect(await localDb.getScheduleVersion(userEmail), 1);

      // 2. /lich-thi fails (examsLoaded=false, examRows=[]), same class -> no DB change, exam preserved
      examsLoaded = false;
      examRows = <List<dynamic>>[];
      final second = await service.syncForUser(userEmail);
      expect(second.synced, isTrue);
      expect(second.changed, isFalse);
      expect(second.examsPreserved, isTrue);
      expect(second.coursesCount, 1);
      expect(second.examsCount, 1);
      expect(await localDb.getScheduleVersion(userEmail), 1);

      var schedules = await localDb.getSchedules(userEmail);
      expect(schedules.length, 2);
      expect(schedules.any((s) => s.eventType == 'exam'), isTrue);

      // 3. /lich-thi still failing, class room updates to H1-101 -> class updated, version bumped, exam preserved
      room = 'H1-101';
      final third = await service.syncForUser(userEmail);
      expect(third.synced, isTrue);
      expect(third.changed, isTrue);
      expect(third.examsPreserved, isTrue);
      expect(third.coursesCount, 1);
      expect(third.examsCount, 1);
      expect(await localDb.getScheduleVersion(userEmail), 2);

      schedules = await localDb.getSchedules(userEmail);
      expect(schedules.length, 2);
      final updatedClass = schedules.firstWhere((s) => s.eventType == 'class');
      expect(updatedClass.room, 'H1-101');
      expect(schedules.any((s) => s.eventType == 'exam'), isTrue);

      // 4. Repeat with same H1-101 and examsLoaded=false -> changed=false (no duplicate rewrite)
      final fourth = await service.syncForUser(userEmail);
      expect(fourth.synced, isTrue);
      expect(fourth.changed, isFalse);
      expect(fourth.examsPreserved, isTrue);
      expect(await localDb.getScheduleVersion(userEmail), 2);

      // 5. /lich-thi recovers (examsLoaded=true) and genuinely has 0 exams -> old exam cleared cleanly
      examsLoaded = true;
      final fifth = await service.syncForUser(userEmail);
      expect(fifth.synced, isTrue);
      expect(fifth.changed, isTrue);
      expect(fifth.examsPreserved, isFalse);
      expect(fifth.coursesCount, 1);
      expect(fifth.examsCount, 0);
      expect(await localDb.getScheduleVersion(userEmail), 3);

      schedules = await localDb.getSchedules(userEmail);
      expect(schedules.length, 1);
      expect(schedules.single.eventType, 'class');
      expect(schedules.single.room, 'H1-101');
    });

    testWidgets(
      'Pull-to-refresh on HomeScreen forces immediate HCMUT sync bypassing cooldown and updates UI',
      (tester) async {
        await authStore.saveHcmutCredentials(
          userEmail,
          username: '2410001',
          password: 'secret',
          semester: '20261',
        );

        var scrapeCalls = 0;
        var currentRoom = 'B6-101';
        final service = MyBkLocalSyncService(
          localDb: localDb,
          authStore: authStore,
          scraperOverride: ({
            required String username,
            required String password,
            String? semester,
          }) async {
            scrapeCalls += 1;
            return {
              'semester': '20261',
              'classRows': [
                [
                  '20261',
                  'MT1007',
                  'Linear Algebra',
                  '3',
                  '3',
                  'CC09',
                  '5',
                  '4 - 5',
                  '9:00 - 10:50',
                  currentRoom,
                  'BK-CS1',
                  '1|2|',
                ],
              ],
              'examRows': <List<dynamic>>[],
              'examsLoaded': true,
            };
          },
        );

        final provider = ScheduleProvider(
          localDb: localDb,
          mybkLocalSyncService: service,
          authStore: authStore,
          now: DateTime(2027, 1, 4, 8, 0, 0),
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );

        const session = UserSession(
          id: 1,
          email: userEmail,
          username: 'student',
          role: 'student',
          token: 'test-token',
          hasHcmutLinked: true,
          scheduleVersion: 1,
          isOffline: false,
        );

        await tester.runAsync(() async {
          await provider.initializeForSession(session, syncOnline: false);
          for (var i = 0;
              i < 60 && (scrapeCalls < 1 || provider.isSyncing);
              i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });

        await tester.pumpWidget(
          ChangeNotifierProvider<ScheduleProvider>.value(
            value: provider,
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(scrapeCalls, 1);
        expect(find.text('B6-101'), findsOneWidget);

        // Next scrape returns updated room; pull down on main grid to force sync immediately
        currentRoom = 'B6-202';
        await tester.fling(
          find.byKey(const Key('day_week_page_view')),
          const Offset(0, 400),
          1000,
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        for (var i = 0;
            i < 80 && (scrapeCalls < 2 || provider.isSyncing);
            i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 25));
        }
        await tester.pumpAndSettle();

        expect(scrapeCalls, 2);
        expect(find.text('B6-202'), findsOneWidget);
        expect(find.text('Schedule synchronized'), findsOneWidget);
      },
    );

    testWidgets(
      'Pull-to-refresh on HomeScreen shows Not linked SnackBar when HCMUT credentials are missing',
      (tester) async {
        var scrapeCalls = 0;
        final service = MyBkLocalSyncService(
          localDb: localDb,
          authStore: authStore,
          scraperOverride: ({
            required String username,
            required String password,
            String? semester,
          }) async {
            scrapeCalls += 1;
            return const <String, dynamic>{};
          },
        );

        final provider = ScheduleProvider(
          localDb: localDb,
          mybkLocalSyncService: service,
          authStore: authStore,
          now: DateTime(2027, 1, 4, 8, 0, 0),
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );

        const session = UserSession(
          id: 1,
          email: userEmail,
          username: 'student',
          role: 'student',
          token: 'test-token',
          hasHcmutLinked: false,
          scheduleVersion: 1,
          isOffline: false,
        );

        await tester.runAsync(() async {
          await provider.initializeForSession(session, syncOnline: false);
          await Future<void>.delayed(const Duration(milliseconds: 40));
        });

        await tester.pumpWidget(
          ChangeNotifierProvider<ScheduleProvider>.value(
            value: provider,
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.fling(
          find.byKey(const Key('day_week_page_view')),
          const Offset(0, 400),
          1000,
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(scrapeCalls, 0);
        expect(find.text('Not linked'), findsOneWidget);
      },
    );
  });
}
