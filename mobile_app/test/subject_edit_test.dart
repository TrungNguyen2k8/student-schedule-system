import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/models/reminder_pref.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/widgets/add_course_modal.dart';
import 'package:student_schedule_app/presentation/widgets/course_detail_modal.dart';
import 'package:student_schedule_app/presentation/widgets/edit_subject_modal.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/mybk_parser.dart';

UserSession _dummySession() {
  return const UserSession(
    id: 1,
    email: 'student@hcmut.edu.vn',
    username: 'student',
    role: 'student',
    token: 'test-token',
    hasHcmutLinked: false,
    scheduleVersion: 1,
    isOffline: true,
  );
}

class _InMemoryPrefLocalDb extends LocalDb {
  final List<ScheduleItem> items;
  final Map<String, SubjectReminderPref> prefs = {};

  _InMemoryPrefLocalDb(this.items);

  @override
  Future<List<ScheduleItem>> getSchedules(
    String userEmail, {
    bool includeDeleted = false,
  }) async =>
      List<ScheduleItem>.from(items);

  @override
  Future<Map<String, SubjectReminderPref>> getReminderPrefs(
    String userEmail,
  ) async =>
      Map<String, SubjectReminderPref>.from(prefs);

  @override
  Future<int> getScheduleVersion(String userEmail) async => 1;

  @override
  Future<int> getServerScheduleVersion(String userEmail) async => 1;

  @override
  Future<List<ScheduleItem>> getDirtySchedules(String userEmail) async =>
      const [];

  @override
  Future<void> updateSubjectSettings(
    String userEmail,
    SubjectReminderPref pref, {
    required bool isExam,
  }) async {
    prefs[pref.subjectKey] = pref;
  }

  @override
  Future<void> close() async {}
}

Widget _wrapModalHost({
  required ScheduleProvider provider,
  required Widget Function(BuildContext context) bodyBuilder,
}) {
  return ChangeNotifierProvider<ScheduleProvider>.value(
    value: provider,
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Builder(builder: bodyBuilder)),
    ),
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('Palette, Credits, LocalDb v4, and Escalation Delay', () {
    test('AppTheme.coursePalette has 20 unique non-red colors', () {
      expect(AppTheme.coursePalette.length, 20);
      final hexes = AppTheme.coursePalette.map(AppTheme.colorToHex).toList();
      expect(hexes.toSet().length, 20);
      expect(hexes.contains(AppTheme.examColorHex), isFalse);

      for (final c in AppTheme.coursePalette) {
        final r = (c.r * 255).round();
        final g = (c.g * 255).round();
        final b = (c.b * 255).round();
        expect(r > 180 && r > g * 1.6 && r > b * 1.4, isFalse);
      }
    });

    test(
        'MyBkParser.buildScheduleItems copies matching course credits onto Exam items by courseCode',
        () {
      const courses = [
        MyBkParsedCourse(
          semester: '20261',
          courseCode: 'CO2003',
          subjectName: 'Data Structures',
          credits: 4.0,
          groupSection: 'L01',
          isoWeekday: 1,
          periodRange: '4 - 5',
          startTime: '09:00',
          endTime: '10:50',
          room: 'H6-301',
          campus: 'BK-CS2',
          specificWeeks: [35, 36],
        ),
      ];
      const exams = [
        MyBkParsedExam(
          semester: '20261',
          courseCode: 'co2003',
          subjectName: 'Data Structures',
          groupSection: 'L01_Ktr',
          exactDate: '2026-10-12',
          examType: 'GK',
          campus: 'BK-CS2',
          room: 'H6-302',
          isoWeekday: 1,
          isoWeek: 42,
          startTime: '09:00',
          endTime: '10:00',
          durationMinutes: 60,
        ),
        MyBkParsedExam(
          semester: '20261',
          courseCode: 'EE9999',
          subjectName: 'Unmatched Exam',
          groupSection: 'CC01',
          exactDate: '2026-10-15',
          examType: 'CK',
          campus: 'BK-CS1',
          room: 'C5-401',
          isoWeekday: 4,
          isoWeek: 42,
          startTime: '13:00',
          endTime: '14:30',
          durationMinutes: 90,
        ),
      ];

      final items = MyBkParser.buildScheduleItems(
        courses: courses,
        exams: exams,
        now: DateTime(2026, 9, 1),
      );

      final matchedExam = items.firstWhere(
        (i) => i.isExam && i.courseCode.toUpperCase() == 'CO2003',
      );
      final unmatchedExam = items.firstWhere(
        (i) => i.isExam && i.courseCode == 'EE9999',
      );
      expect(matchedExam.credits, 4.0);
      expect(unmatchedExam.credits, 0.0);
    });

    test(
        'LocalDb v4 + updateSubjectSettings updates all sessions of same subjectKey and survives MyBK resync',
        () async {
      final localDb = LocalDb(
        databaseFactoryOverride: databaseFactoryFfi,
        dbPathOverride: inMemoryDatabasePath,
      );
      addTearDown(() => localDb.close());

      const userEmail = 'student@hcmut.edu.vn';
      final now = DateTime(2027, 1, 1);

      final db = await localDb.database;
      final versionRows = await db.rawQuery('PRAGMA user_version');
      expect(versionRows.first['user_version'], 5);

      final session1 = ScheduleItem(
        id: 'mybk_cls_s1',
        source: 'mybk',
        semester: '20261',
        courseCode: 'CO2003',
        subjectName: 'Data Structures',
        room: 'H6-301',
        campus: 'BK-CS2',
        groupSection: 'L01',
        isoWeekday: 1,
        startTime: '09:00',
        endTime: '10:50',
        specificWeeks: const [35, 36],
        colorHex: '#3B82F6',
        updatedAt: now,
      );
      final session2 = ScheduleItem(
        id: 'mybk_cls_s2',
        source: 'mybk',
        semester: '20261',
        courseCode: 'CO2003',
        subjectName: 'Data Structures',
        room: 'H6-302',
        campus: 'BK-CS2',
        groupSection: 'L01',
        isoWeekday: 3,
        startTime: '13:00',
        endTime: '14:50',
        specificWeeks: const [35, 36],
        colorHex: '#3B82F6',
        updatedAt: now,
      );
      final otherSubject = ScheduleItem(
        id: 'mybk_cls_other',
        source: 'mybk',
        semester: '20261',
        courseCode: 'MT1007',
        subjectName: 'Linear Algebra',
        room: 'B6-GDB6',
        isoWeekday: 2,
        startTime: '07:00',
        endTime: '08:50',
        specificWeeks: const [35],
        colorHex: '#10B981',
        updatedAt: now,
      );

      await localDb.replaceMyBkSchedulesPreservingManualAndPrefs(userEmail, [
        session1,
        session2,
        otherSubject,
      ]);

      final updatedPref = SubjectReminderPref(
        subjectKey: session1.subjectKey,
        enabled: false,
        leadMinutes: 45,
        escalationDelayMinutes: 20,
        instructor: 'Assoc. Prof. Tran',
        instructorEmail: 'tran@hcmut.edu.vn',
        colorHex: '#F59E0B',
        updatedAt: now.add(const Duration(minutes: 5)),
      );
      await localDb.updateSubjectSettings(
        userEmail,
        updatedPref,
        isExam: false,
      );

      final afterEdit = await localDb.getSchedules(userEmail);
      final editedCo =
          afterEdit.where((s) => s.courseCode == 'CO2003').toList();
      expect(editedCo.length, 2);
      for (final row in editedCo) {
        expect(row.instructor, 'Assoc. Prof. Tran');
        expect(row.instructorEmail, 'tran@hcmut.edu.vn');
        expect(row.colorHex, '#F59E0B');
        expect(row.reminderEnabled, isFalse);
        expect(row.reminderLeadMinutes, 45);
        expect(row.reminderEscalationMinutes, 20);
        expect(row.dirty, isTrue);
      }

      // Other subject remains untouched
      final untouchedMt = afterEdit.firstWhere((s) => s.courseCode == 'MT1007');
      expect(untouchedMt.colorHex, '#10B981');
      expect(untouchedMt.reminderEscalationMinutes, 10);

      // Fresh MyBK re-sync with changed room & blank instructor/default color
      final freshS1 = session1.copyWith(
        room: 'H6-401',
        instructor: '',
        instructorEmail: '',
        colorHex: '#3B82F6',
      );
      final freshS2 = session2.copyWith(
        room: 'H6-402',
        instructor: '',
        instructorEmail: '',
        colorHex: '#3B82F6',
      );
      await localDb.replaceMyBkSchedulesPreservingManualAndPrefs(userEmail, [
        freshS1,
        freshS2,
        otherSubject,
      ]);

      final afterResync = await localDb.getSchedules(userEmail);
      final resyncedCo =
          afterResync.where((s) => s.courseCode == 'CO2003').toList();
      expect(resyncedCo.length, 2);
      expect(
        resyncedCo.map((s) => s.room).toSet(),
        equals({'H6-401', 'H6-402'}),
      );
      for (final row in resyncedCo) {
        expect(row.instructor, 'Assoc. Prof. Tran');
        expect(row.instructorEmail, 'tran@hcmut.edu.vn');
        expect(row.colorHex, '#F59E0B');
        expect(row.reminderEnabled, isFalse);
        expect(row.reminderLeadMinutes, 45);
        expect(row.reminderEscalationMinutes, 20);
      }
    });

    test(
        'AlarmService.computePlannedAlarms emits escalationDelayMinutes (default 10, custom 20) in PlannedAlarm and toChannelArgs',
        () {
      final now = DateTime(2027, 1, 4, 7, 0);
      final defaultItem = ScheduleItem(
        id: 'cls-def',
        semester: '20261',
        courseCode: 'CO2003',
        subjectName: 'Data Structures',
        room: 'H6-301',
        isoWeekday: 1,
        startTime: '10:00',
        endTime: '11:50',
        specificWeeks: const [1],
        updatedAt: now,
      );
      final customItem = ScheduleItem(
        id: 'cls-custom',
        semester: '20261',
        courseCode: 'MT1007',
        subjectName: 'Linear Algebra',
        room: 'B6-GDB6',
        isoWeekday: 2,
        startTime: '09:00',
        endTime: '10:50',
        specificWeeks: const [1],
        updatedAt: now,
      );

      final prefs = <String, SubjectReminderPref>{
        customItem.subjectKey: SubjectReminderPref(
          subjectKey: customItem.subjectKey,
          enabled: true,
          leadMinutes: 30,
          escalationDelayMinutes: 20,
          updatedAt: now,
        ),
      };

      final planned = AlarmService.computePlannedAlarms(
        [defaultItem, customItem],
        prefs,
        now: now,
        horizonDays: 14,
      );
      expect(planned.length, 2);

      final defAlarm = planned.firstWhere((a) => a.scheduleId == 'cls-def');
      expect(defAlarm.escalationDelayMinutes, 10);
      expect(defAlarm.toChannelArgs()['escalationDelayMinutes'], 10);

      final customAlarm = planned.firstWhere(
        (a) => a.scheduleId == 'cls-custom',
      );
      expect(customAlarm.escalationDelayMinutes, 20);
      expect(customAlarm.toChannelArgs()['escalationDelayMinutes'], 20);
    });

    test(
        'LocalDb v5 persists exam_guard_enabled round-trip and migrates v4 -> v5 with default 1',
        () async {
      const userEmail = 'student@hcmut.edu.vn';
      final now = DateTime(2027, 1, 1);

      // 1. Simulate an existing v4 database file without exam_guard_enabled
      final tempDir = await databaseFactoryFfi.getDatabasesPath();
      final upgradePath =
          '$tempDir/test_v4_to_v5_${now.microsecondsSinceEpoch}.db';
      addTearDown(() async {
        await databaseFactoryFfi.deleteDatabase(upgradePath);
      });

      final fileV4 = await databaseFactoryFfi.openDatabase(
        upgradePath,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (db, version) async {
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
              CREATE TABLE subject_reminder_prefs (
                user_email TEXT NOT NULL,
                subject_key TEXT NOT NULL,
                enabled INTEGER NOT NULL DEFAULT 1,
                lead_minutes INTEGER NOT NULL DEFAULT 60,
                escalation_delay_minutes INTEGER NOT NULL DEFAULT 10,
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
          },
        ),
      );
      await fileV4.insert('subject_reminder_prefs', {
        'user_email': userEmail,
        'subject_key': 'EXAM::CO2003::GK',
        'enabled': 1,
        'lead_minutes': 60,
        'escalation_delay_minutes': 10,
        'updated_at': now.toIso8601String(),
      });
      await fileV4.close();

      final upgradedDb = LocalDb(
        databaseFactoryOverride: databaseFactoryFfi,
        dbPathOverride: upgradePath,
      );
      addTearDown(() => upgradedDb.close());

      final db = await upgradedDb.database;
      final versionRows = await db.rawQuery('PRAGMA user_version');
      expect(versionRows.first['user_version'], 5);

      final migratedPrefs = await upgradedDb.getReminderPrefs(userEmail);
      expect(migratedPrefs['EXAM::CO2003::GK']?.examGuardEnabled, isTrue);

      // 2. Round-trip examGuardEnabled = false via updateSubjectSettings
      await upgradedDb.updateSubjectSettings(
        userEmail,
        SubjectReminderPref(
          subjectKey: 'EXAM::CO2003::GK',
          enabled: true,
          leadMinutes: 60,
          escalationDelayMinutes: 10,
          examGuardEnabled: false,
          updatedAt: now.add(const Duration(minutes: 1)),
        ),
        isExam: true,
      );
      final afterOff = await upgradedDb.getReminderPrefs(userEmail);
      expect(afterOff['EXAM::CO2003::GK']?.examGuardEnabled, isFalse);

      // Toggle back ON
      await upgradedDb.updateSubjectSettings(
        userEmail,
        SubjectReminderPref(
          subjectKey: 'EXAM::CO2003::GK',
          enabled: true,
          leadMinutes: 60,
          escalationDelayMinutes: 10,
          examGuardEnabled: true,
          updatedAt: now.add(const Duration(minutes: 2)),
        ),
        isExam: true,
      );
      final afterOn = await upgradedDb.getReminderPrefs(userEmail);
      expect(afterOn['EXAM::CO2003::GK']?.examGuardEnabled, isTrue);
    });
  });

  group('Subject Edit & Detail Modal Widget Tests', () {
    testWidgets(
      'Demo modal hides Instructor, Email, Edit, Delete; shows Room above divider, Group, and plain weeks 1, 2, 3',
      (tester) async {
        final now = DateTime(2027, 1, 4, 8, 0);
        final demoItem = ScheduleItem(
          id: 'demo-1',
          source: 'demo',
          semester: '20262',
          courseCode: 'MI1003',
          subjectName: 'Giáo dục Quốc phòng',
          room: 'CS Dĩ An',
          groupSection: 'QS01',
          instructor: 'Hidden Demo Instructor',
          instructorEmail: 'hidden@example.com',
          credits: 0.0,
          isoWeekday: 1,
          startTime: '18:00',
          endTime: '19:50',
          specificWeeks: const [1, 2, 3],
          colorHex: '#10B981',
          reminderEnabled: false,
          updatedAt: now,
        );
        final session = demoItem.expandSessions().first;
        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: [demoItem],
          now: now,
          focusedDate: now,
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          _wrapModalHost(
            provider: provider,
            bodyBuilder: (context) => ElevatedButton(
              onPressed: () =>
                  CourseDetailModal.show(context, session: session),
              child: const Text('Open Demo'),
            ),
          ),
        );
        await tester.tap(find.text('Open Demo'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('course_detail_edit')), findsNothing);
        expect(find.byKey(const Key('course_detail_delete')), findsNothing);
        expect(find.text('Instructor'), findsNothing);
        expect(find.text('Email'), findsNothing);
        expect(find.byKey(const Key('subject_reminder_switch')), findsNothing);
        expect(
          find.byKey(const Key('course_detail_reminder_summary')),
          findsNothing,
        );

        final roomSection = find.byKey(const Key('course_detail_room_section'));
        final roomDivider = find.byKey(const Key('course_detail_room_divider'));
        expect(roomSection, findsOneWidget);
        expect(roomDivider, findsOneWidget);
        expect(
          tester.getTopLeft(roomSection).dy < tester.getTopLeft(roomDivider).dy,
          isTrue,
        );
        expect(
          find.descendant(of: roomSection, matching: find.text('CS Dĩ An')),
          findsOneWidget,
        );

        expect(find.text('Group'), findsOneWidget);
        expect(find.text('QS01'), findsOneWidget);
        expect(find.text('1, 2, 3'), findsOneWidget);
        expect(find.textContaining('(1, 2, 3)'), findsNothing);
      },
    );

    testWidgets(
      'Exam modal hides Instructor & Email, shows matched credits & single week 41, and EditSubjectModal updates reminder/lead/escalation',
      (tester) async {
        final now = DateTime(2026, 10, 5, 8, 0);
        final classItem = ScheduleItem(
          id: 'cls-co2003',
          source: 'mybk',
          semester: '20261',
          courseCode: 'CO2003',
          subjectName: 'Data Structures',
          room: 'H6-301',
          credits: 4.0,
          isoWeekday: 1,
          startTime: '09:00',
          endTime: '10:50',
          specificWeeks: const [35, 36],
          colorHex: '#3B82F6',
          updatedAt: now,
        );
        final examItem = ScheduleItem(
          id: 'exam-co2003',
          source: 'mybk',
          eventType: 'exam',
          examType: 'GK',
          exactDate: '2026-10-05',
          semester: '20261',
          courseCode: 'CO2003',
          subjectName: 'Data Structures',
          room: 'C5-401',
          campus: 'BK-CS1',
          groupSection: 'L01_Ktr',
          credits: 0.0,
          isoWeekday: 1,
          startTime: '09:00',
          endTime: '10:00',
          specificWeeks: const [41],
          colorHex: '#D32F2F',
          reminderEnabled: true,
          reminderLeadMinutes: 60,
          reminderEscalationMinutes: 10,
          updatedAt: now,
        );
        final examSession = examItem.expandSessions().first;
        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: [classItem, examItem],
          now: now,
          focusedDate: now,
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          _wrapModalHost(
            provider: provider,
            bodyBuilder: (context) => ElevatedButton(
              onPressed: () =>
                  CourseDetailModal.show(context, session: examSession),
              child: const Text('Open Exam'),
            ),
          ),
        );
        await tester.tap(find.text('Open Exam'));
        await tester.pumpAndSettle();

        expect(find.text('Instructor'), findsNothing);
        expect(find.text('Email'), findsNothing);
        expect(find.byKey(const Key('subject_reminder_switch')), findsNothing);

        final editBtn = find.byKey(const Key('course_detail_edit'));
        final deleteBtn = find.byKey(const Key('course_detail_delete'));
        expect(editBtn, findsOneWidget);
        expect(deleteBtn, findsOneWidget);
        expect(
          tester.getTopLeft(editBtn).dx < tester.getTopLeft(deleteBtn).dx,
          isTrue,
        );

        // Credits matched from class by courseCode
        expect(find.text('4.0'), findsOneWidget);
        // Single week without parentheses
        expect(find.text('41'), findsOneWidget);
        expect(find.textContaining('(41)'), findsNothing);
        // Read-only summary
        expect(
          find.byKey(const Key('course_detail_reminder_summary')),
          findsOneWidget,
        );
        expect(
          find.text('On • 60 min before (alarm after 10 min)'),
          findsOneWidget,
        );

        // Open EditSubjectModal for exam
        await tester.tap(editBtn);
        await tester.pumpAndSettle();
        expect(find.byType(EditSubjectModal), findsOneWidget);

        expect(find.byKey(const Key('edit_subject_instructor')), findsNothing);
        expect(find.byKey(const Key('edit_subject_email')), findsNothing);
        expect(find.byKey(const Key('edit_color_#3B82F6')), findsNothing);
        expect(
          find.byKey(const Key('edit_subject_reminder_switch')),
          findsOneWidget,
        );

        final lead90Chip = find.text('90 min before');
        await tester.ensureVisible(lead90Chip);
        await tester.tap(lead90Chip);
        await tester.pumpAndSettle();

        final customEscalation = find.byKey(
          const Key('edit_escalation_custom_field'),
        );
        await tester.ensureVisible(customEscalation);
        await tester.enterText(customEscalation, '25');
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const Key('edit_subject_save'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final updatedExam = provider.schedules.firstWhere(
          (s) => s.id == 'exam-co2003',
        );
        expect(updatedExam.reminderEnabled, isTrue);
        expect(updatedExam.reminderLeadMinutes, 90);
        expect(updatedExam.reminderEscalationMinutes, 25);
        expect(
          find.text('On • 90 min before (alarm after 25 min)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Regular class modal shows Room above divider, Group/Instructor/Email, plain weeks, summary, Edit left of Delete, and EditSubjectModal hides instructor/email, hides used colors & updates all sessions',
      (tester) async {
        final now = DateTime(2026, 9, 7, 8, 0);
        final clsSession1 = ScheduleItem(
          id: 'cls-1',
          source: 'mybk',
          semester: '20261',
          courseCode: 'CO2003',
          subjectName: 'Data Structures',
          room: 'H6-301',
          campus: 'BK-CS2',
          groupSection: 'L01',
          instructor: 'Dr. Nguyen',
          instructorEmail: 'nguyen@hcmut.edu.vn',
          credits: 4.0,
          isoWeekday: 1,
          startTime: '09:00',
          endTime: '10:50',
          specificWeeks: const [35, 36, 37],
          colorHex: '#3B82F6',
          reminderEnabled: true,
          reminderLeadMinutes: 60,
          reminderEscalationMinutes: 10,
          updatedAt: now,
        );
        final clsSession2 = ScheduleItem(
          id: 'cls-2',
          source: 'mybk',
          semester: '20261',
          courseCode: 'CO2003',
          subjectName: 'Data Structures',
          room: 'H6-302',
          campus: 'BK-CS2',
          groupSection: 'L01',
          instructor: 'Dr. Nguyen',
          instructorEmail: 'nguyen@hcmut.edu.vn',
          credits: 4.0,
          isoWeekday: 3,
          startTime: '13:00',
          endTime: '14:50',
          specificWeeks: const [35, 36, 37],
          colorHex: '#3B82F6',
          reminderEnabled: true,
          reminderLeadMinutes: 60,
          reminderEscalationMinutes: 10,
          updatedAt: now,
        );
        final otherSubject = ScheduleItem(
          id: 'cls-other',
          source: 'mybk',
          semester: '20261',
          courseCode: 'MT1007',
          subjectName: 'Linear Algebra',
          room: 'B6-GDB6',
          isoWeekday: 2,
          startTime: '07:00',
          endTime: '08:50',
          specificWeeks: const [35],
          colorHex: '#10B981', // Emerald used by MT1007
          updatedAt: now,
        );

        final session = clsSession1.expandSessions().first;
        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: [clsSession1, clsSession2, otherSubject],
          now: now,
          focusedDate: now,
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          _wrapModalHost(
            provider: provider,
            bodyBuilder: (context) => ElevatedButton(
              onPressed: () =>
                  CourseDetailModal.show(context, session: session),
              child: const Text('Open Class'),
            ),
          ),
        );
        await tester.tap(find.text('Open Class'));
        await tester.pumpAndSettle();

        final roomSection = find.byKey(const Key('course_detail_room_section'));
        final roomDivider = find.byKey(const Key('course_detail_room_divider'));
        expect(roomSection, findsOneWidget);
        expect(roomDivider, findsOneWidget);
        expect(
          tester.getTopLeft(roomSection).dy < tester.getTopLeft(roomDivider).dy,
          isTrue,
        );
        expect(
          find.descendant(of: roomSection, matching: find.text('H6-301')),
          findsOneWidget,
        );

        expect(find.text('Group'), findsOneWidget);
        expect(find.text('L01'), findsOneWidget);
        expect(find.text('Instructor'), findsOneWidget);
        expect(find.text('Dr. Nguyen'), findsOneWidget);
        expect(find.text('Email'), findsOneWidget);
        expect(find.text('nguyen@hcmut.edu.vn'), findsOneWidget);
        expect(find.text('35, 36, 37'), findsOneWidget);
        expect(find.textContaining('(35, 36, 37)'), findsNothing);

        expect(find.byKey(const Key('subject_reminder_switch')), findsNothing);
        expect(
          find.byKey(const Key('course_detail_reminder_summary')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('course_detail_exam_guard_summary')),
          findsNothing,
        );
        expect(
          find.text('On • 60 min before (alarm after 10 min)'),
          findsOneWidget,
        );

        final editBtn = find.byKey(const Key('course_detail_edit'));
        final deleteBtn = find.byKey(const Key('course_detail_delete'));
        expect(
          tester.getTopLeft(editBtn).dx < tester.getTopLeft(deleteBtn).dx,
          isTrue,
        );

        // Open EditSubjectModal
        await tester.tap(editBtn);
        await tester.pumpAndSettle();
        expect(find.byType(EditSubjectModal), findsOneWidget);
        expect(
          find.byKey(const Key('edit_exam_guard_switch')),
          findsNothing,
        );
        expect(find.byKey(const Key('edit_subject_instructor')), findsNothing);
        expect(find.byKey(const Key('edit_subject_email')), findsNothing);

        // Emerald (#10B981) used by MT1007 is hidden; own color (#3B82F6) & Amber (#F59E0B) are shown
        expect(find.byKey(const Key('edit_color_#10B981')), findsNothing);
        expect(find.byKey(const Key('edit_color_#3B82F6')), findsOneWidget);
        expect(find.byKey(const Key('edit_color_#F59E0B')), findsOneWidget);

        final amberSwatch = find.byKey(const Key('edit_color_#F59E0B'));
        await tester.ensureVisible(amberSwatch);
        await tester.tap(amberSwatch);
        await tester.pumpAndSettle();

        final esc15Chip = find.text('15 min');
        await tester.ensureVisible(esc15Chip);
        await tester.tap(esc15Chip);
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const Key('edit_subject_save'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        // Both sessions of CO2003 are updated; read-only MyBK instructor/email preserved
        final updatedSessions =
            provider.schedules.where((s) => s.courseCode == 'CO2003').toList();
        expect(updatedSessions.length, 2);
        for (final s in updatedSessions) {
          expect(s.instructor, 'Dr. Nguyen');
          expect(s.instructorEmail, 'nguyen@hcmut.edu.vn');
          expect(s.colorHex, '#F59E0B');
          expect(s.reminderEscalationMinutes, 15);
        }

        // CourseDetailModal reflects updated color/reminder & preserved MyBK instructor/email
        expect(find.text('Dr. Nguyen'), findsOneWidget);
        expect(find.text('nguyen@hcmut.edu.vn'), findsOneWidget);
        expect(
          find.text('On • 60 min before (alarm after 15 min)'),
          findsOneWidget,
        );
      },
    );

    testWidgets('AddCourseModal hides used colors and saves instructorEmail', (
      tester,
    ) async {
      final now = DateTime(2027, 1, 4, 8, 0);
      final existing = ScheduleItem(
        id: 'existing-1',
        source: 'manual',
        semester: '20261',
        courseCode: 'CO2003',
        subjectName: 'Data Structures',
        room: 'H6-301',
        isoWeekday: 1,
        startTime: '09:00',
        endTime: '10:50',
        specificWeeks: const [1],
        colorHex: '#3B82F6', // Blue is already in use
        updatedAt: now,
      );
      final provider = ScheduleProvider(
        session: _dummySession(),
        initialSchedules: [existing],
        now: now,
        focusedDate: now,
        enableClockTimer: false,
      );

      await tester.pumpWidget(
        _wrapModalHost(
          provider: provider,
          bodyBuilder: (context) => ElevatedButton(
            onPressed: () => AddCourseModal.show(context),
            child: const Text('Open Add'),
          ),
        ),
      );
      await tester.tap(find.text('Open Add'));
      await tester.pumpAndSettle();

      // #3B82F6 is hidden; next color #10B981 is available
      expect(find.byKey(const Key('add_color_#3B82F6')), findsNothing);
      expect(find.byKey(const Key('add_color_#10B981')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('add_subject_name_field')),
        'Operating Systems',
      );
      await tester.enterText(
        find.byKey(const Key('add_email_field')),
        'os.lecturer@hcmut.edu.vn',
      );
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(const Key('add_course_save_button'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      final added = provider.schedules.firstWhere(
        (s) => s.subjectName == 'Operating Systems',
      );
      expect(added.instructorEmail, 'os.lecturer@hcmut.edu.vn');
      expect(added.colorHex, '#10B981');
    });

    testWidgets(
      'Exam EditSubjectModal shows edit_exam_guard_switch, persists OFF toggle to LocalDb, and updates CourseDetailModal summary',
      (tester) async {
        final now = DateTime(2026, 10, 5, 8, 0);
        final examItem = ScheduleItem(
          id: 'exam-guard-1',
          source: 'mybk',
          eventType: 'exam',
          examType: 'CK',
          exactDate: '2026-10-05',
          semester: '20261',
          courseCode: 'CO2003',
          subjectName: 'Data Structures',
          room: 'C5-401',
          campus: 'BK-CS1',
          groupSection: 'L01_Ktr',
          isoWeekday: 1,
          periodRange: '90 + 15 min',
          startTime: '09:00',
          endTime: '10:45',
          specificWeeks: const [41],
          colorHex: '#D32F2F',
          reminderEnabled: true,
          reminderLeadMinutes: 60,
          reminderEscalationMinutes: 10,
          updatedAt: now,
        );

        final localDb = _InMemoryPrefLocalDb([examItem]);
        final provider = ScheduleProvider(
          localDb: localDb,
          now: now,
          focusedDate: now,
          enableClockTimer: false,
        );
        await provider.initializeForSession(_dummySession(), syncOnline: false);

        final examSession = provider.schedules.first.expandSessions().first;

        await tester.pumpWidget(
          _wrapModalHost(
            provider: provider,
            bodyBuilder: (context) => ElevatedButton(
              onPressed: () =>
                  CourseDetailModal.show(context, session: examSession),
              child: const Text('Open Exam Guard'),
            ),
          ),
        );
        await tester.tap(find.text('Open Exam Guard'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('course_detail_exam_guard_summary')),
          findsOneWidget,
        );
        expect(
          find.text('On (2m warning, 1m Total Silence & power-off prompt)'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('course_detail_edit')));
        await tester.pumpAndSettle();

        final guardSwitchFinder = find.byKey(
          const Key('edit_exam_guard_switch'),
        );
        expect(guardSwitchFinder, findsOneWidget);
        expect(
          tester.widget<SwitchListTile>(guardSwitchFinder).value,
          isTrue,
        );

        await tester.ensureVisible(guardSwitchFinder);
        await tester.tap(guardSwitchFinder);
        await tester.pumpAndSettle();
        expect(
          tester.widget<SwitchListTile>(guardSwitchFinder).value,
          isFalse,
        );

        final saveBtn = find.byKey(const Key('edit_subject_save'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(
          provider.prefForSchedule(examItem).examGuardEnabled,
          isFalse,
        );
        final persistedPrefs = await localDb.getReminderPrefs(
          _dummySession().email,
        );
        expect(
          persistedPrefs[examItem.subjectKey]?.examGuardEnabled,
          isFalse,
        );

        final summaryFinder = find.byKey(
          const Key('course_detail_exam_guard_summary'),
        );
        expect(summaryFinder, findsOneWidget);
        expect(
          find.descendant(of: summaryFinder, matching: find.text('Off')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Manual course Edit opens pre-populated AddCourseModal, persists all edited fields + dirty=true to provider & LocalDb, and updates CourseDetailModal',
      (tester) async {
        final now = DateTime(2026, 9, 7, 8, 0);
        final userEmail = _dummySession().email;
        final manualCourse = ScheduleItem(
          id: 'manual-course-1',
          source: 'manual',
          semester: '20261',
          courseCode: 'CO3001',
          subjectName: 'Software Engineering',
          room: 'H1-101',
          campus: 'BK-CS1',
          groupSection: 'L01',
          instructor: 'Dr. Le',
          instructorEmail: 'le@hcmut.edu.vn',
          credits: 3.0,
          isoWeekday: 2,
          startTime: '07:00',
          endTime: '08:50',
          specificWeeks: const [35, 36],
          colorHex: '#3B82F6',
          reminderEnabled: true,
          reminderLeadMinutes: 60,
          reminderEscalationMinutes: 10,
          dirty: false,
          updatedAt: now,
        );

        final localDb = LocalDb(
          databaseFactoryOverride: databaseFactoryFfi,
          dbPathOverride: inMemoryDatabasePath,
        );
        addTearDown(() async {
          await tester.runAsync(() => localDb.close());
        });

        late ScheduleProvider provider;
        await tester.runAsync(() async {
          await localDb.upsertSchedule(userEmail, manualCourse, dirty: false);
          provider = ScheduleProvider(
            localDb: localDb,
            now: now,
            focusedDate: now,
            enableClockTimer: false,
          );
          await provider.initializeForSession(
            _dummySession(),
            syncOnline: false,
          );
        });

        final session = provider.schedules.first.expandSessions().first;

        await tester.pumpWidget(
          _wrapModalHost(
            provider: provider,
            bodyBuilder: (context) => ElevatedButton(
              onPressed: () =>
                  CourseDetailModal.show(context, session: session),
              child: const Text('Open Manual'),
            ),
          ),
        );
        await tester.tap(find.text('Open Manual'));
        await tester.pumpAndSettle();

        expect(find.byType(CourseDetailModal), findsOneWidget);
        await tester.tap(find.byKey(const Key('course_detail_edit')));
        await tester.pumpAndSettle();

        // Opens AddCourseModal (not EditSubjectModal)
        expect(find.byType(AddCourseModal), findsOneWidget);
        expect(find.byType(EditSubjectModal), findsNothing);

        String fieldText(String key) =>
            tester.widget<TextFormField>(find.byKey(Key(key))).controller!.text;

        // Verify all fields are pre-populated
        expect(fieldText('add_subject_name_field'), 'Software Engineering');
        expect(fieldText('add_room_field'), 'H1-101');
        expect(fieldText('add_campus_field'), 'BK-CS1');
        expect(fieldText('add_course_code_field'), 'CO3001');
        expect(fieldText('add_group_field'), 'L01');
        expect(fieldText('add_credits_field'), '3.0');
        expect(fieldText('add_instructor_field'), 'Dr. Le');
        expect(fieldText('add_email_field'), 'le@hcmut.edu.vn');
        expect(fieldText('add_semester_field'), '20261');
        expect(fieldText('add_weeks_field'), '35, 36');
        expect(fieldText('edit_escalation_custom_field'), '10');
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('edit_subject_reminder_switch')),
              )
              .value,
          isTrue,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('add_color_#3B82F6')),
            matching: find.byIcon(Icons.check),
          ),
          findsOneWidget,
        );

        Future<void> enterField(String key, String text) async {
          final finder = find.byKey(Key(key));
          await tester.ensureVisible(finder);
          await tester.enterText(finder, text);
        }

        await enterField('add_subject_name_field', 'Distributed Systems');
        await enterField('add_room_field', 'H6-502');
        await enterField('add_campus_field', 'BK-CS2');
        await enterField('add_course_code_field', 'CO3093');
        await enterField('add_group_field', 'L02');
        await enterField('add_credits_field', '4.0');
        await enterField('add_instructor_field', 'Prof. Tran');
        await enterField('add_email_field', 'tran@hcmut.edu.vn');
        await enterField('add_semester_field', '20262');
        await enterField('add_weeks_field', '37, 38, 39');

        final amberSwatch = find.byKey(const Key('add_color_#F59E0B'));
        await tester.ensureVisible(amberSwatch);
        await tester.tap(amberSwatch);
        await tester.pumpAndSettle();

        // Toggle reminder switch off then back on, then update lead & escalation
        final reminderSwitch = find.byKey(
          const Key('edit_subject_reminder_switch'),
        );
        await tester.ensureVisible(reminderSwitch);
        await tester.tap(reminderSwitch);
        await tester.pumpAndSettle();
        expect(
          tester.widget<SwitchListTile>(reminderSwitch).value,
          isFalse,
        );
        await tester.tap(reminderSwitch);
        await tester.pumpAndSettle();
        expect(
          tester.widget<SwitchListTile>(reminderSwitch).value,
          isTrue,
        );

        final lead90Chip = find.text('90 min before');
        await tester.ensureVisible(lead90Chip);
        await tester.tap(lead90Chip);
        await tester.pumpAndSettle();

        await enterField('edit_escalation_custom_field', '25');
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const Key('add_course_save_button'));
        await tester.ensureVisible(saveBtn);
        await tester.runAsync(() async {
          await tester.tap(saveBtn);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        expect(find.byType(AddCourseModal), findsNothing);
        expect(find.byType(CourseDetailModal), findsOneWidget);

        // Verify provider.schedules
        final inProvider = provider.schedules.firstWhere(
          (s) => s.id == 'manual-course-1',
        );
        expect(inProvider.source, 'manual');
        expect(inProvider.subjectName, 'Distributed Systems');
        expect(inProvider.room, 'H6-502');
        expect(inProvider.campus, 'BK-CS2');
        expect(inProvider.courseCode, 'CO3093');
        expect(inProvider.groupSection, 'L02');
        expect(inProvider.credits, 4.0);
        expect(inProvider.instructor, 'Prof. Tran');
        expect(inProvider.instructorEmail, 'tran@hcmut.edu.vn');
        expect(inProvider.semester, '20262');
        expect(inProvider.specificWeeks, [37, 38, 39]);
        expect(inProvider.colorHex, '#F59E0B');
        expect(inProvider.reminderEnabled, isTrue);
        expect(inProvider.reminderLeadMinutes, 90);
        expect(inProvider.reminderEscalationMinutes, 25);
        expect(inProvider.dirty, isTrue);

        // Verify localDb.getSchedules
        final persistedList = await tester.runAsync(
          () => localDb.getSchedules(userEmail),
        );
        final persisted = persistedList!.firstWhere(
          (s) => s.id == 'manual-course-1',
        );
        expect(persisted.source, 'manual');
        expect(persisted.subjectName, 'Distributed Systems');
        expect(persisted.room, 'H6-502');
        expect(persisted.campus, 'BK-CS2');
        expect(persisted.courseCode, 'CO3093');
        expect(persisted.groupSection, 'L02');
        expect(persisted.credits, 4.0);
        expect(persisted.instructor, 'Prof. Tran');
        expect(persisted.instructorEmail, 'tran@hcmut.edu.vn');
        expect(persisted.semester, '20262');
        expect(persisted.specificWeeks, [37, 38, 39]);
        expect(persisted.colorHex, '#F59E0B');
        expect(persisted.reminderEnabled, isTrue);
        expect(persisted.reminderLeadMinutes, 90);
        expect(persisted.reminderEscalationMinutes, 25);
        expect(persisted.dirty, isTrue);

        // Verify CourseDetailModal displays the updated fields
        expect(find.text('Distributed Systems'), findsOneWidget);
        expect(find.text('CO3093'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('course_detail_room_section')),
            matching: find.text('H6-502'),
          ),
          findsOneWidget,
        );
        expect(find.text('BK-CS2'), findsOneWidget);
        expect(find.text('L02'), findsOneWidget);
        expect(find.text('4.0'), findsOneWidget);
        expect(find.text('Prof. Tran'), findsOneWidget);
        expect(find.text('tran@hcmut.edu.vn'), findsOneWidget);
        expect(find.text('20262'), findsOneWidget);
        expect(find.text('37, 38, 39'), findsOneWidget);
        expect(
          find.text('On • 90 min before (alarm after 25 min)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'CourseDetailModal shows copy buttons for non-empty Instructor and Email, copies to clipboard, and hides them when empty',
      (tester) async {
        final clipboardHistory = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<dynamic, dynamic>;
              clipboardHistory.add((args['text'] ?? '').toString());
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        final now = DateTime(2027, 1, 4, 8, 0);
        final itemWithInstructor = ScheduleItem(
          id: 'mybk-copy-1',
          source: 'mybk',
          semester: '20261',
          courseCode: 'CO2003',
          subjectName: 'Data Structures',
          room: 'H6-301',
          groupSection: 'L01',
          instructor: 'Nguyễn Văn An',
          instructorEmail: 'nvan@hcmut.edu.vn',
          isoWeekday: 1,
          startTime: '09:00',
          endTime: '10:50',
          specificWeeks: const [1],
          colorHex: '#3B82F6',
          updatedAt: now,
        );
        final itemEmptyInstructor = ScheduleItem(
          id: 'mybk-copy-2',
          source: 'mybk',
          semester: '20261',
          courseCode: 'MT1007',
          subjectName: 'Linear Algebra',
          room: 'B4-202',
          groupSection: 'L02',
          instructor: '',
          instructorEmail: '  ',
          isoWeekday: 2,
          startTime: '09:00',
          endTime: '10:50',
          specificWeeks: const [1],
          colorHex: '#10B981',
          updatedAt: now,
        );

        final provider = ScheduleProvider(
          localDb: _InMemoryPrefLocalDb([
            itemWithInstructor,
            itemEmptyInstructor,
          ]),
          session: _dummySession(),
          initialSchedules: [itemWithInstructor, itemEmptyInstructor],
          now: now,
          enableClockTimer: false,
        );

        final sessionWith = itemWithInstructor.expandSessions().first;
        await tester.pumpWidget(
          _wrapModalHost(
            provider: provider,
            bodyBuilder: (ctx) => ElevatedButton(
              onPressed: () =>
                  CourseDetailModal.show(ctx, session: sessionWith),
              child: const Text('Open'),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        final copyInstructorFinder =
            find.byKey(const Key('copy_instructor_button'));
        final copyEmailFinder = find.byKey(const Key('copy_email_button'));
        expect(copyInstructorFinder, findsOneWidget);
        expect(copyEmailFinder, findsOneWidget);

        await tester.tap(copyInstructorFinder);
        await tester.pump();
        expect(clipboardHistory, ['Nguyễn Văn An']);
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);
        expect(find.text('Copied to clipboard'), findsOneWidget);

        await tester.tap(copyEmailFinder);
        await tester.pump();
        expect(clipboardHistory, ['Nguyễn Văn An', 'nvan@hcmut.edu.vn']);

        // Let the 1500ms icon-reset timer complete before tearing down
        await tester.pump(const Duration(milliseconds: 1600));

        await tester.tap(find.byKey(const Key('course_detail_close')));
        await tester.pumpAndSettle();

        // Now open an item without instructor/email -> copy buttons must not render
        final sessionEmpty = itemEmptyInstructor.expandSessions().first;
        await tester.pumpWidget(
          _wrapModalHost(
            provider: provider,
            bodyBuilder: (ctx) => ElevatedButton(
              onPressed: () =>
                  CourseDetailModal.show(ctx, session: sessionEmpty),
              child: const Text('Open Empty'),
            ),
          ),
        );
        await tester.tap(find.text('Open Empty'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('copy_instructor_button')), findsNothing);
        expect(find.byKey(const Key('copy_email_button')), findsNothing);
      },
    );
  });
}
