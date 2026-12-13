import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/reminder_pref.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/services/sync_service.dart';

class _TestSyncAuthStore extends SecureAuthStore {
  final String? token;
  final String serverUrl;
  final bool customOverride;

  _TestSyncAuthStore({
    this.token = 'admin-jwt-token',
    this.serverUrl = 'https://schedule.example.com',
    this.customOverride = true,
  });

  @override
  Future<String?> getToken() async => token;

  @override
  Future<String> getServerUrl() async => serverUrl;

  @override
  Future<bool> hasCustomServerOverride() async => customOverride;
}

ScheduleItem _makeItem({
  required String id,
  required String source,
  String courseCode = 'CO2003',
  String subjectName = 'Data Structures',
  int isoWeekday = 1,
  bool reminderEnabled = true,
  bool dirty = false,
  List<int> specificWeeks = const [1, 2],
}) {
  return ScheduleItem(
    id: id,
    source: source,
    semester: '20262',
    courseCode: courseCode,
    subjectName: subjectName,
    room: 'H6-301',
    campus: 'BK-CS2',
    groupSection: 'L01',
    instructor: '',
    credits: 3.0,
    isoWeekday: isoWeekday,
    periodRange: '4 - 5',
    startTime: '09:00',
    endTime: '10:50',
    specificWeeks: specificWeeks,
    colorHex: '#3B82F6',
    reminderEnabled: reminderEnabled,
    reminderLeadMinutes: 60,
    dirty: dirty,
    updatedAt: DateTime(2027, 1, 1),
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('ScheduleItem demo helpers', () {
    test(
      'isDemo, displayTitle, subjectKey, and fromJson enforce demo behavior',
      () {
        final demoItem = _makeItem(
          id: 'demo-abc123',
          source: 'demo',
          courseCode: 'PH1013',
          subjectName: 'Vật lý - nhiệt, lượng tử (Trùng bạn)',
          reminderEnabled: false,
        );
        expect(demoItem.isDemo, isTrue);
        expect(
          demoItem.displayTitle,
          '[Demo] Vật lý - nhiệt, lượng tử (Trùng bạn)',
        );
        expect(
          demoItem.subjectKey,
          'DEMO::PH1013::Vật lý - nhiệt, lượng tử (Trùng bạn)',
        );

        final sessions = demoItem.expandSessions();
        expect(sessions, isNotEmpty);
        expect(sessions.first.isDemo, isTrue);

        final mybkItem = _makeItem(
          id: 'mybk_cls_1',
          source: 'mybk',
          courseCode: 'PH1013',
          subjectName: 'Vật lý 1',
        );
        expect(mybkItem.isDemo, isFalse);
        expect(mybkItem.displayTitle, 'Vật lý 1');
        expect(mybkItem.subjectKey, 'PH1013::Vật lý 1');

        // Even if server payload somehow sends reminder_enabled=true for demo,
        // ScheduleItem.fromJson forces reminderEnabled=false.
        final parsedDemo = ScheduleItem.fromJson({
          'id': 'demo-xyz',
          'source': 'demo',
          'semester': '20262',
          'course_code': 'MT1021',
          'subject_name': 'Giải tích 2',
          'room': 'B1-202',
          'campus': '',
          'group_section': 'L01',
          'instructor': '',
          'credits': 0.0,
          'iso_weekday': 2,
          'period_range': '2 - 3',
          'start_time': '07:00',
          'end_time': '08:50',
          'specific_weeks': [1, 2, 3],
          'color_hex': '#10B981',
          'reminder_enabled': true,
          'reminder_lead_minutes': 60,
          'is_deleted': false,
          'updated_at': '2027-01-01T00:00:00Z',
        });
        expect(parsedDemo.isDemo, isTrue);
        expect(parsedDemo.reminderEnabled, isFalse);
        expect(parsedDemo.displayTitle, '[Demo] Giải tích 2');
      },
    );
  });

  group('LocalDb demo & dual-version sync isolation', () {
    late LocalDb localDb;
    const userEmail = 'admin@schedule.local';

    setUp(() {
      localDb = LocalDb(
        databaseFactoryOverride: databaseFactoryFfi,
        dbPathOverride: inMemoryDatabasePath,
      );
    });

    tearDown(() async {
      await localDb.close();
    });

    test('keeps schedule_version and server_schedule_version independent across updates', () async {
      expect(await localDb.getScheduleVersion(userEmail), 0);
      expect(await localDb.getServerScheduleVersion(userEmail), 0);

      await localDb.setScheduleVersion(userEmail, 5);
      expect(await localDb.getScheduleVersion(userEmail), 5);
      expect(await localDb.getServerScheduleVersion(userEmail), 0);

      await localDb.setServerScheduleVersion(userEmail, 2);
      expect(await localDb.getScheduleVersion(userEmail), 5);
      expect(await localDb.getServerScheduleVersion(userEmail), 2);

      await localDb.setScheduleVersion(userEmail, 9);
      expect(await localDb.getScheduleVersion(userEmail), 9);
      expect(await localDb.getServerScheduleVersion(userEmail), 2);

      await localDb.setServerScheduleVersion(userEmail, 4);
      expect(await localDb.getScheduleVersion(userEmail), 9);
      expect(await localDb.getServerScheduleVersion(userEmail), 4);
    });

    test('replaceServerSchedulesPreservingPrefs keeps local mybk rows when server sends demo rows and when server sends []', () async {
      final localMyBk = _makeItem(
        id: 'mybk_cls_co2003',
        source: 'mybk',
        courseCode: 'CO2003',
        subjectName: 'Data Structures',
        isoWeekday: 1,
        reminderEnabled: true,
      );
      await localDb.replaceMyBkSchedulesPreservingManualAndPrefs(userEmail, [
        localMyBk,
      ]);

      final demoRow = _makeItem(
        id: 'demo-111',
        source: 'demo',
        courseCode: 'MI1003',
        subjectName: 'Quân sự',
        isoWeekday: 7,
        reminderEnabled: false,
      );
      final serverMyBkDuplicate = _makeItem(
        id: 'server-mybk-should-ignore',
        source: 'mybk',
        courseCode: 'OLD101',
        subjectName: 'Stale Server MyBK',
      );
      final serverManual = _makeItem(
        id: 'manual-1',
        source: 'manual',
        courseCode: 'MAN101',
        subjectName: 'Club Meeting',
      );

      // Server sends demo + manual + stale mybk while preserveLocalMyBk=true
      await localDb.replaceServerSchedulesPreservingPrefs(userEmail, [
        demoRow,
        serverManual,
        serverMyBkDuplicate,
      ], preserveLocalMyBk: true);

      var rows = await localDb.getSchedules(userEmail);
      expect(rows.any((s) => s.id == 'mybk_cls_co2003'), isTrue);
      expect(rows.any((s) => s.id == 'demo-111'), isTrue);
      expect(rows.any((s) => s.id == 'manual-1'), isTrue);
      expect(rows.any((s) => s.id == 'server-mybk-should-ignore'), isFalse);

      // Demo toggled OFF on server -> server sends []
      await localDb.replaceServerSchedulesPreservingPrefs(
        userEmail,
        const [],
        preserveLocalMyBk: true,
      );

      rows = await localDb.getSchedules(userEmail);
      expect(rows.length, 1);
      expect(rows.single.id, 'mybk_cls_co2003');
      expect(rows.single.source, 'mybk');
    });

    test('demo items keep reminderEnabled=false even if real subject has reminderEnabled=true in subject_reminder_prefs', () async {
      // Seed real subject reminder preference with enabled=true, leadMinutes=30
      await localDb.upsertReminderPref(
        userEmail,
        SubjectReminderPref(
          subjectKey: ScheduleItem.buildSubjectKey('MT1021', 'Giải tích 2'),
          enabled: true,
          leadMinutes: 30,
          updatedAt: DateTime(2027, 1, 1),
        ),
      );

      final demoItem = _makeItem(
        id: 'demo-mt1021',
        source: 'demo',
        courseCode: 'MT1021',
        subjectName: 'Giải tích 2',
        reminderEnabled: true, // Even if passed true, LocalDb must force false
      );

      await localDb.replaceServerSchedulesPreservingPrefs(userEmail, [
        demoItem,
      ], preserveLocalMyBk: true);

      final rows = await localDb.getSchedules(userEmail);
      expect(rows.length, 1);
      expect(rows.single.isDemo, isTrue);
      expect(rows.single.reminderEnabled, isFalse);

      // Demo pref must not be written to subject_reminder_prefs
      final prefs = await localDb.getReminderPrefs(userEmail);
      expect(prefs.containsKey(demoItem.subjectKey), isFalse);
      expect(prefs['MT1021::Giải tích 2']?.enabled, isTrue);

      // Calling upsertReminderPref with DEMO:: key must be a no-op
      await localDb.upsertReminderPref(
        userEmail,
        SubjectReminderPref(
          subjectKey: demoItem.subjectKey,
          enabled: true,
          leadMinutes: 15,
          updatedAt: DateTime(2027, 1, 2),
        ),
      );
      final afterRows = await localDb.getSchedules(userEmail);
      expect(afterRows.single.reminderEnabled, isFalse);
      final afterPrefs = await localDb.getReminderPrefs(userEmail);
      expect(afterPrefs.containsKey(demoItem.subjectKey), isFalse);
    });
  });

  group('SyncService with demo & preserveLocalMyBk', () {
    late LocalDb localDb;
    const userEmail = 'admin@schedule.local';

    setUp(() {
      localDb = LocalDb(
        databaseFactoryOverride: databaseFactoryFfi,
        dbPathOverride: inMemoryDatabasePath,
      );
    });

    tearDown(() async {
      await localDb.close();
    });

    test('sends server_schedule_version, skips demo and local mybk dirty items, and updates server_schedule_version independently', () async {
      // Local MyBK sync bumped schedule_version to 12, while server_schedule_version is 3
      await localDb.setScheduleVersion(userEmail, 12);
      await localDb.setServerScheduleVersion(userEmail, 3);

      // Seed local mybk (preserved), dirty demo (must be skipped), and dirty manual (must be sent)
      await localDb.upsertSchedule(
        userEmail,
        _makeItem(
          id: 'mybk_cls_1',
          source: 'mybk',
          courseCode: 'CO2003',
          subjectName: 'Local MyBK',
          dirty: true,
        ),
      );
      await localDb.upsertSchedule(
        userEmail,
        _makeItem(
          id: 'demo-dirty-1',
          source: 'demo',
          courseCode: 'PE1033',
          subjectName: 'Cầu lông',
          reminderEnabled: false,
          dirty: true,
        ),
      );
      await localDb.upsertSchedule(
        userEmail,
        _makeItem(
          id: 'manual-dirty-1',
          source: 'manual',
          courseCode: 'MAN101',
          subjectName: 'Study Club',
          dirty: true,
        ),
      );

      Map<String, dynamic>? capturedRequest;
      final mockClient = MockClient((req) async {
        expect(req.url.path, '/api/schedules/sync');
        capturedRequest = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'schedule_version': 4,
            'changed': true,
            'mybk_changed': false,
            'mybk_error': null,
            'last_sync_at': '2027-01-02T08:00:00Z',
            'schedules': [
              {
                'id': 'demo-server-1',
                'source': 'demo',
                'event_type': 'class',
                'exam_type': null,
                'exact_date': null,
                'semester': '20262',
                'course_code': 'MI1003',
                'subject_name': 'Quân sự',
                'room': 'CS-DAn',
                'campus': '',
                'group_section': 'L01',
                'instructor': '',
                'credits': 0.0,
                'iso_weekday': 1,
                'period_range': '1 - 10',
                'start_time': '06:00',
                'end_time': '15:50',
                'specific_weeks': [1, 2],
                'color_hex': '#10B981',
                'reminder_enabled': false,
                'reminder_lead_minutes': 60,
                'is_deleted': false,
                'updated_at': '2027-01-02T08:00:00Z',
              },
              {
                'id': 'manual-dirty-1',
                'source': 'manual',
                'event_type': 'class',
                'exam_type': null,
                'exact_date': null,
                'semester': '20262',
                'course_code': 'MAN101',
                'subject_name': 'Study Club',
                'room': 'H6-301',
                'campus': 'BK-CS2',
                'group_section': 'L01',
                'instructor': '',
                'credits': 3.0,
                'iso_weekday': 1,
                'period_range': '4 - 5',
                'start_time': '09:00',
                'end_time': '10:50',
                'specific_weeks': [1, 2],
                'color_hex': '#3B82F6',
                'reminder_enabled': true,
                'reminder_lead_minutes': 60,
                'is_deleted': false,
                'updated_at': '2027-01-02T08:00:00Z',
              },
            ],
          }),
          200,
        );
      });

      final syncService = SyncService(
        localDb: localDb,
        apiClient: ApiClient(client: mockClient),
        authStore: _TestSyncAuthStore(),
      );

      final outcome = await syncService.syncWithServer(
        userEmail,
        runMybkScrape: false,
        preserveLocalMyBk: true,
      );

      expect(outcome.syncedOnline, isTrue);
      expect(outcome.changed, isTrue);
      expect(outcome.scheduleVersion, 4);

      // Must send server_schedule_version (3), NOT schedule_version (12)
      expect(capturedRequest, isNotNull);
      expect(capturedRequest!['client_schedule_version'], 3);
      expect(capturedRequest!['run_mybk_scrape'], isFalse);

      // dirty_changes must include ONLY manual-dirty-1 (skipping demo and local mybk)
      final dirtyChanges = (capturedRequest!['dirty_changes'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(dirtyChanges.length, 1);
      expect(dirtyChanges.single['id'], 'manual-dirty-1');

      // Versions updated independently
      expect(await localDb.getScheduleVersion(userEmail), 12);
      expect(await localDb.getServerScheduleVersion(userEmail), 4);

      // Local mybk preserved alongside server demo + manual
      expect(outcome.schedules.any((s) => s.id == 'mybk_cls_1'), isTrue);
      final demoResult = outcome.schedules.firstWhere(
        (s) => s.id == 'demo-server-1',
      );
      expect(demoResult.isDemo, isTrue);
      expect(demoResult.reminderEnabled, isFalse);
      expect(demoResult.displayTitle, '[Demo] Quân sự');
    });
  });
}
