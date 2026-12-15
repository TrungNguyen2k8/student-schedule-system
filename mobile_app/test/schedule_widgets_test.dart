import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:student_schedule_app/app.dart';
import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/screens/change_password_screen.dart';
import 'package:student_schedule_app/presentation/screens/hcmut_account_screen.dart';
import 'package:student_schedule_app/presentation/screens/home_screen.dart';
import 'package:student_schedule_app/presentation/screens/permissions_screen.dart';
import 'package:student_schedule_app/presentation/widgets/account_drawer.dart';
import 'package:student_schedule_app/presentation/widgets/course_detail_modal.dart';
import 'package:student_schedule_app/presentation/widgets/day_week_grid.dart';
import 'package:student_schedule_app/presentation/widgets/update_dialog.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/sync_service.dart';
import 'package:student_schedule_app/services/update_service.dart';

class _TestAuthStore extends SecureAuthStore {
  @override
  Future<String> getServerUrl() async => 'https://example.trycloudflare.com';

  @override
  Future<StoredCredentials?> getCredentials() async => null;

  @override
  Future<UserSession?> getCachedUser() async => null;

  @override
  Future<void> saveCachedUser(UserSession user) async {}
}

class _FakeAuthService extends AuthService {
  bool prompted;
  bool markedCalled = false;
  bool isOnline;
  int healthCheckCalls = 0;
  String? lastChangedCurrentPassword;
  String? lastChangedNewPassword;
  bool failChangePassword = false;

  _FakeAuthService({this.prompted = false, this.isOnline = true})
      : super(authStore: _TestAuthStore(), apiClient: ApiClient());

  @override
  Future<UserSession?> getInstantCachedSession() async => null;

  @override
  Future<AutoLoginResult> tryAutoLogin() async =>
      const AutoLoginResult(status: AutoLoginStatus.noCredentials);

  @override
  Future<bool> checkServerOnline() async {
    healthCheckCalls += 1;
    return isOnline;
  }

  @override
  Future<UserSession> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (failChangePassword) {
      throw const ApiException(
        statusCode: 400,
        message: 'Current password is incorrect',
      );
    }
    lastChangedCurrentPassword = currentPassword;
    lastChangedNewPassword = newPassword;
    return _dummySession();
  }

  @override
  Future<bool> hasPromptedPermissions() async => prompted;

  @override
  Future<void> markPermissionsPrompted() async {
    prompted = true;
    markedCalled = true;
  }
}

class _FakeAlarmService extends AlarmService {
  bool allGranted;
  bool dndAccess;
  bool powerMenuAccessibility;
  bool requestCalled = false;
  int openDndSettingsCalls = 0;
  int openAccessibilitySettingsCalls = 0;

  _FakeAlarmService({
    this.allGranted = false,
    this.dndAccess = false,
    this.powerMenuAccessibility = false,
  });

  @override
  Future<Map<String, bool>> checkPermissions() async => {
        'notifications': allGranted,
        'exactAlarm': allGranted,
        'fullScreenIntent': allGranted,
        'dndAccess': dndAccess,
        'powerMenuAccessibility': powerMenuAccessibility,
        'allGranted': allGranted,
      };

  @override
  Future<Map<String, bool>> requestPermissions() async {
    requestCalled = true;
    allGranted = true;
    return checkPermissions();
  }

  @override
  Future<bool> openDndSettings() async {
    openDndSettingsCalls += 1;
    return true;
  }

  @override
  Future<bool> openAccessibilitySettings() async {
    openAccessibilitySettingsCalls += 1;
    return true;
  }
}

Widget _buildTestHarness({
  required ScheduleProvider provider,
  required Locale locale,
}) {
  return ChangeNotifierProvider<ScheduleProvider>.value(
    value: provider,
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const HomeScreen(),
    ),
  );
}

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

ScheduleItem _sampleMondayCourse(DateTime now) {
  return ScheduleItem(
    id: 'course-1',
    source: 'manual',
    semester: '20261',
    courseCode: 'CO2003',
    subjectName: 'Data Structures',
    room: 'H6-301',
    campus: 'BK-CS2',
    groupSection: 'L01',
    instructor: 'Dr. Nguyen',
    credits: 4.0,
    isoWeekday: 1, // Monday
    periodRange: '4 - 5',
    startTime: '09:00',
    endTime: '10:50',
    specificWeeks: const [1],
    colorHex: '#3B82F6',
    reminderEnabled: true,
    reminderLeadMinutes: 60,
    updatedAt: now,
  );
}

void main() {
  group('DayWeekGrid.computeDisplayRange', () {
    final baseDate = DateTime(2027, 1, 4);

    SessionInstance makeSession({
      required String id,
      required String startTime,
      required String endTime,
      String eventType = 'class',
      String? examType,
    }) {
      final item = ScheduleItem(
        id: id,
        source: 'mybk',
        eventType: eventType,
        examType: examType,
        exactDate: eventType == 'exam' ? '2027-01-04' : null,
        semester: '20261',
        courseCode: id.toUpperCase(),
        subjectName: 'Subject $id',
        isoWeekday: 1,
        startTime: startTime,
        endTime: endTime,
        specificWeeks: const [1],
        updatedAt: baseDate,
      );
      return item.expandSessions().first;
    }

    test('falls back to 06:00-18:00 when there are no visible sessions', () {
      final range = DayWeekGrid.computeDisplayRange(const []);
      expect(range.startMinutes, 6 * 60);
      expect(range.endMinutes, 18 * 60);
    });

    test('computes earliest - 80m and latest + 30m for 09:00..17:50', () {
      final range = DayWeekGrid.computeDisplayRange([
        makeSession(id: 'a', startTime: '09:00', endTime: '10:50'),
        makeSession(id: 'b', startTime: '15:00', endTime: '17:50'),
      ]);
      expect(range.startMinutes, 7 * 60 + 40); // 07:40
      expect(range.endMinutes, 18 * 60 + 20); // 18:20
    });

    test('clamps earliest to 05:00 and latest to 22:10', () {
      final range = DayWeekGrid.computeDisplayRange([
        makeSession(id: 'early', startTime: '05:30', endTime: '07:00'),
        makeSession(id: 'late', startTime: '20:00', endTime: '22:00'),
      ]);
      expect(range.startMinutes, 5 * 60); // 05:00
      expect(range.endMinutes, 22 * 60 + 10); // 22:10
    });

    test('includes both classes and exams in visible bounds', () {
      final range = DayWeekGrid.computeDisplayRange([
        makeSession(id: 'cls', startTime: '13:00', endTime: '14:50'),
        makeSession(
          id: 'ex',
          startTime: '08:00',
          endTime: '09:30',
          eventType: 'exam',
          examType: 'GK',
        ),
      ]);
      expect(range.startMinutes, 6 * 60 + 40); // 06:40
      expect(range.endMinutes, 15 * 60 + 20); // 15:20
    });
  });

  group('Schedule UI Widgets', () {
    testWidgets(
      'EN locale: live header, UpcomingBanner threshold, dynamic fit-to-screen grid, detail modal, delete & Undo',
      (tester) async {
        // 2027-01-04 07:30 -> 90 minutes before 09:00 (banner must be hidden)
        final initialNow = DateTime(2027, 1, 4, 7, 30, 5);
        final course = _sampleMondayCourse(initialNow);

        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: [course],
          now: initialNow,
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          _buildTestHarness(provider: provider, locale: const Locale('en')),
        );
        await tester.pumpAndSettle();

        // Live header displays clock, Monday + bold , 04/01/2027; Week 1 sits in corner left of Mon
        expect(find.text('07:30:05'), findsOneWidget);
        expect(find.text('Monday'), findsOneWidget);
        expect(find.text('Week 1, Monday'), findsNothing);
        expect(find.text(', 04/01/2027'), findsOneWidget);
        final enDateWidget = tester.widget<Text>(
          find.byKey(const Key('header_date_text')),
        );
        expect(enDateWidget.style?.fontWeight, FontWeight.bold);
        expect(find.byKey(const Key('week_corner_badge')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('week_corner_badge')),
            matching: find.text('Week'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('week_corner_number')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('week_corner_badge')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );

        // UpcomingBanner hidden when > 60 minutes away
        expect(find.byKey(const Key('upcoming_banner')), findsNothing);

        // No vertical SingleChildScrollView inside DayWeekGrid (fit-to-screen)
        expect(
          find.descendant(
            of: find.byType(DayWeekGrid),
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );

        // Dynamic bounds for 09:00..10:50 -> 07:40..11:20 (shows 08:00/(3)..11:00/(6), hides 06:00 & 22:00)
        expect(find.text('08:00'), findsOneWidget);
        expect(find.text('(3)'), findsOneWidget);
        expect(find.text('09:00'), findsOneWidget);
        expect(find.text('(4)'), findsOneWidget);
        expect(find.text('10:00'), findsOneWidget);
        expect(find.text('(5)'), findsOneWidget);
        expect(find.text('11:00'), findsOneWidget);
        expect(find.text('(6)'), findsOneWidget);
        expect(find.text('06:00'), findsNothing);
        expect(find.text('22:00'), findsNothing);

        // Advance time to 08:30 (30 minutes before 09:00) -> UpcomingBanner visible & card highlighted
        provider.updateNow(DateTime(2027, 1, 4, 8, 30, 0));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('upcoming_banner')), findsOneWidget);
        expect(find.text('in 30 minutes'), findsOneWidget);

        // Verify grid card has highlighted border (width 2.5)
        final cardFinder = find.byKey(
          const ValueKey('session_card_course-1_1'),
        );
        expect(cardFinder, findsOneWidget);
        final cardMaterial = tester.widget<Material>(
          find
              .descendant(of: cardFinder, matching: find.byType(Material))
              .first,
        );
        final shape = cardMaterial.shape as RoundedRectangleBorder;
        expect(shape.side.width, 2.5);

        // Tap class card -> opens DetailModal with X top-left & Delete top-right
        await tester.ensureVisible(cardFinder);
        await tester.tap(cardFinder);
        await tester.pumpAndSettle();

        final closeBtn = find.byKey(const Key('course_detail_close'));
        final deleteBtn = find.byKey(const Key('course_detail_delete'));
        expect(closeBtn, findsOneWidget);
        expect(deleteBtn, findsOneWidget);
        expect(
          tester.getTopLeft(closeBtn).dx < tester.getTopLeft(deleteBtn).dx,
          isTrue,
        );

        // Tap Delete -> shows "Are you sure?"
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        expect(find.text('Are you sure?'), findsOneWidget);

        // Tap Yes -> deletes class & shows 5-second Undo Snackbar
        await tester.tap(find.byKey(const Key('delete_confirm_yes')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('session_card_course-1_1')),
          findsNothing,
        );
        final snackBarFinder = find.byType(SnackBar);
        expect(snackBarFinder, findsOneWidget);
        expect(
          tester.widget<SnackBar>(snackBarFinder).duration,
          const Duration(seconds: 5),
        );
        expect(find.text('Undo'), findsOneWidget);

        // Tap Undo -> restores class immediately
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('session_card_course-1_1')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'VI locale: live header displays Tuần 1, Thứ Hai and UpcomingBanner shows trong 20 phút',
      (tester) async {
        final now = DateTime(2027, 1, 4, 8, 40, 0);
        final course = _sampleMondayCourse(now);

        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: [course],
          now: now,
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          _buildTestHarness(provider: provider, locale: const Locale('vi')),
        );
        await tester.pumpAndSettle();

        expect(find.text('08:40:00'), findsOneWidget);
        expect(find.text('Thứ Hai'), findsOneWidget);
        expect(find.text('Tuần 1, Thứ Hai'), findsNothing);
        expect(find.text(', 04/01/2027'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('week_corner_badge')),
            matching: find.text('Tuần'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('week_corner_badge')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('upcoming_banner')), findsOneWidget);
        expect(find.text('trong 20 phút'), findsOneWidget);
      },
    );

    testWidgets(
      'Exam events: red #D32F2F color, [GK] prefix, non-red class palette, detail modal, delete & 5s Undo',
      (tester) async {
        expect(AppTheme.examColorHex, '#D32F2F');
        for (final color in AppTheme.coursePalette) {
          final argb = color.toARGB32();
          final r = (argb >> 16) & 0xFF;
          final g = (argb >> 8) & 0xFF;
          final b = argb & 0xFF;
          expect(r > 180 && r > g * 1.6 && r > b * 1.4, isFalse);
        }

        final now = DateTime(2027, 1, 4, 8, 30, 0);
        final exam = ScheduleItem(
          id: 'exam-1',
          source: 'mybk',
          eventType: 'exam',
          examType: 'GK',
          exactDate: '2027-01-04',
          semester: '20261',
          courseCode: 'EE2407',
          subjectName: 'Nguyên lý Tự luận',
          room: 'C5-401',
          campus: 'BK-CS1',
          groupSection: 'CC01_A_Ktr',
          isoWeekday: 1,
          periodRange: '50 min',
          startTime: '09:00',
          endTime: '09:50',
          specificWeeks: const [1],
          colorHex: '#D32F2F',
          updatedAt: now,
        );

        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: [exam],
          now: now,
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          _buildTestHarness(provider: provider, locale: const Locale('en')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('upcoming_banner')), findsOneWidget);
        expect(find.text('[GK] Nguyên lý Tự luận'), findsNWidgets(2));
        expect(find.text('C5-401'), findsNWidgets(2));
        expect(find.text('in 30 minutes'), findsOneWidget);

        final cardFinder = find.byKey(const ValueKey('session_card_exam-1_1'));
        expect(cardFinder, findsOneWidget);
        await tester.ensureVisible(cardFinder);
        await tester.tap(cardFinder);
        await tester.pumpAndSettle();

        expect(find.text('Midterm (GK)'), findsOneWidget);
        expect(find.text('04/01/2027'), findsOneWidget);

        await tester.tap(find.byKey(const Key('course_detail_delete')));
        await tester.pumpAndSettle();
        expect(find.text('Are you sure?'), findsOneWidget);
        await tester.tap(find.byKey(const Key('delete_confirm_yes')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('session_card_exam-1_1')),
          findsNothing,
        );
        expect(find.text('Undo'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('session_card_exam-1_1')),
          findsOneWidget,
        );
      },
    );

    testWidgets('Empty week falls back to 06:00-18:00 fit-to-screen timeline', (
      tester,
    ) async {
      final now = DateTime(2027, 1, 4, 10, 0, 0);
      final provider = ScheduleProvider(
        session: _dummySession(),
        initialSchedules: const [],
        now: now,
        focusedDate: DateTime(2027, 1, 4),
        enableClockTimer: false,
      );

      await tester.pumpWidget(
        _buildTestHarness(provider: provider, locale: const Locale('en')),
      );
      await tester.pumpAndSettle();

      expect(find.text('06:00'), findsOneWidget);
      expect(find.text('(1)'), findsOneWidget);
      expect(find.text('18:00'), findsOneWidget);
      expect(find.text('(13)'), findsOneWidget);
      expect(find.text('05:00'), findsNothing);
      expect(find.text('19:00'), findsNothing);
    });

    testWidgets(
      'Compact 360x640 phone screen fits long 07:00-20:50 day without overflow or scroll',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime(2027, 1, 4, 6, 30, 0);
        final morning = ScheduleItem(
          id: 'm1',
          source: 'mybk',
          semester: '20261',
          courseCode: 'CO1001',
          subjectName: 'Discrete Mathematics',
          room: 'B4-301',
          isoWeekday: 1,
          startTime: '07:00',
          endTime: '08:50',
          specificWeeks: const [1],
          colorHex: '#3B82F6',
          updatedAt: now,
        );
        final shortMidday = ScheduleItem(
          id: 'm2',
          source: 'mybk',
          eventType: 'exam',
          examType: 'CK',
          exactDate: '2027-01-04',
          semester: '20261',
          courseCode: 'MT1007',
          subjectName: 'Linear Algebra',
          room: 'C5-401',
          isoWeekday: 1,
          startTime: '13:00',
          endTime: '13:50',
          specificWeeks: const [1],
          colorHex: '#D32F2F',
          updatedAt: now,
        );
        final evening = ScheduleItem(
          id: 'm3',
          source: 'mybk',
          semester: '20261',
          courseCode: 'EE2001',
          subjectName: 'Circuits Lab',
          room: 'C2-101',
          isoWeekday: 1,
          startTime: '19:00',
          endTime: '20:50',
          specificWeeks: const [1],
          colorHex: '#10B981',
          updatedAt: now,
        );

        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: [morning, shortMidday, evening],
          now: now,
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          _buildTestHarness(provider: provider, locale: const Locale('en')),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(DayWeekGrid),
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('session_card_m1_1')), findsOneWidget);
        expect(find.byKey(const ValueKey('session_card_m2_1')), findsOneWidget);
        expect(find.byKey(const ValueKey('session_card_m3_1')), findsOneWidget);
      },
    );
  });

  group('AccountDrawer, Header & First-Launch Permissions', () {
    testWidgets(
      'Header hides segmented buttons, Drawer orders items top-to-bottom and opens full-screen pages',
      (tester) async {
        final now = DateTime(2027, 1, 4, 8, 30, 0);
        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: const [],
          now: now,
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );
        final fakeAuth = _FakeAuthService(prompted: true);
        final fakeAlarm = _FakeAlarmService(allGranted: false);

        await tester.pumpWidget(
          ChangeNotifierProvider<ScheduleProvider>.value(
            value: provider,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HomeScreen(authService: fakeAuth, alarmService: fakeAlarm),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // View mode switcher removed from TopClockHeader
        expect(find.byKey(const Key('view_mode_switcher')), findsNothing);
        expect(find.byKey(const Key('live_clock_text')), findsOneWidget);

        // Open drawer from top-left account button
        await tester.tap(find.byKey(const Key('account_button')));
        await tester.pumpAndSettle();
        expect(find.byType(AccountDrawer), findsOneWidget);

        // Verify strict top-to-bottom order of drawer sections
        final headerY = tester
            .getTopLeft(find.byKey(const Key('drawer_account_header')))
            .dy;
        final dayY =
            tester.getTopLeft(find.byKey(const Key('drawer_view_day'))).dy;
        final weekY =
            tester.getTopLeft(find.byKey(const Key('drawer_view_week'))).dy;
        final monthY =
            tester.getTopLeft(find.byKey(const Key('drawer_view_month'))).dy;
        final hcmutY =
            tester.getTopLeft(find.byKey(const Key('drawer_hcmut_account'))).dy;
        final permY =
            tester.getTopLeft(find.byKey(const Key('drawer_permissions'))).dy;
        final updateY =
            tester.getTopLeft(find.byKey(const Key('drawer_update'))).dy;
        final changePasswordY = tester
            .getTopLeft(find.byKey(const Key('drawer_change_password')))
            .dy;
        final logoutY =
            tester.getTopLeft(find.byKey(const Key('drawer_logout'))).dy;

        expect(headerY < dayY, isTrue);
        expect(dayY < weekY, isTrue);
        expect(weekY < monthY, isTrue);
        expect(monthY < hcmutY, isTrue);
        expect(hcmutY < permY, isTrue);
        expect(permY < updateY, isTrue);
        expect(updateY < changePasswordY, isTrue);
        expect(changePasswordY < logoutY, isTrue);
        expect(find.textContaining('v1.16.0'), findsOneWidget);

        // Online/offline icons & status labels must not appear anywhere in header or drawer
        expect(find.byIcon(Icons.cloud_off), findsNothing);
        expect(find.byIcon(Icons.cloud_done_outlined), findsNothing);
        expect(find.text('Online'), findsNothing);
        expect(find.text('Offline Mode'), findsNothing);

        // Tap Day -> switches view mode & closes drawer
        await tester.tap(find.byKey(const Key('drawer_view_day')));
        await tester.pumpAndSettle();
        expect(provider.viewMode, CalendarViewMode.day);
        expect(find.byType(AccountDrawer), findsNothing);

        // Open drawer -> tap HCMUT Account -> pushes full-screen HcmutAccountScreen with generic labels
        await tester.tap(find.byKey(const Key('account_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('drawer_hcmut_account')));
        await tester.pumpAndSettle();
        expect(find.byType(HcmutAccountScreen), findsOneWidget);
        expect(find.text('Username'), findsOneWidget);
        expect(find.text('Password'), findsOneWidget);
        expect(find.text('Semester (optional)'), findsOneWidget);
        final semField = tester.widget<TextField>(
          find.byKey(const Key('hcmut_semester_field')),
        );
        expect(semField.controller?.text, '');
        expect(find.text('Save & Sync'), findsOneWidget);
        expect(find.text('HCMUT Username'), findsNothing);
        expect(find.text('Save & Sync HCMUT'), findsNothing);

        // Navigate back -> open drawer -> tap Permission -> pushes full-screen PermissionsScreen
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('account_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('drawer_permissions')));
        await tester.pumpAndSettle();
        expect(find.byType(PermissionsScreen), findsOneWidget);
        expect(
          find.byKey(const Key('permissions_grant_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'First launch prompts user for alarm & notification permissions once',
      (tester) async {
        final fakeAuth = _FakeAuthService(prompted: false);
        final fakeAlarm = _FakeAlarmService(allGranted: false);
        final authStore = _TestAuthStore();
        final apiClient = ApiClient();
        final localDb = LocalDb();
        final syncService = SyncService(
          localDb: localDb,
          apiClient: apiClient,
          authStore: authStore,
        );
        final provider = ScheduleProvider(
          now: DateTime(2027, 1, 4, 8, 30, 0),
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          StudentScheduleApp(
            authService: fakeAuth,
            syncService: syncService,
            alarmService: fakeAlarm,
            localDb: localDb,
            scheduleProviderOverride: provider,
            updateServiceOverride: AppUpdateService(),
            localeOverride: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('first_launch_permissions_dialog')),
          findsOneWidget,
        );
        expect(fakeAuth.markedCalled, isTrue);

        await tester.tap(
          find.byKey(const Key('first_launch_grant_permissions_button')),
        );
        await tester.pumpAndSettle();

        expect(fakeAlarm.requestCalled, isTrue);
        expect(
          find.byKey(const Key('first_launch_permissions_dialog')),
          findsNothing,
        );
      },
    );

    testWidgets('Logout requires Yes/No confirmation before logging out', (
      tester,
    ) async {
      final now = DateTime(2027, 1, 4, 8, 30, 0);
      final provider = ScheduleProvider(
        session: _dummySession(),
        initialSchedules: const [],
        now: now,
        focusedDate: DateTime(2027, 1, 4),
        enableClockTimer: false,
      );
      var loggedOutCalls = 0;

      await tester.pumpWidget(
        ChangeNotifierProvider<ScheduleProvider>.value(
          value: provider,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: HomeScreen(
              authService: _FakeAuthService(prompted: true),
              alarmService: _FakeAlarmService(allGranted: true),
              onLoggedOut: () => loggedOutCalls += 1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Log Out -> No cancels
      await tester.tap(find.byKey(const Key('account_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawer_logout')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('logout_confirm_dialog')), findsOneWidget);

      await tester.tap(find.byKey(const Key('logout_confirm_no')));
      await tester.pumpAndSettle();
      expect(loggedOutCalls, 0);
      expect(find.byType(AccountDrawer), findsOneWidget);

      // Tap Log Out -> Yes confirms logout
      await tester.tap(find.byKey(const Key('drawer_logout')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('logout_confirm_yes')));
      await tester.pumpAndSettle();
      expect(loggedOutCalls, 1);
    });

    testWidgets(
      'Checks server status only when Log Out is tapped and blocks logout while offline',
      (tester) async {
        final now = DateTime(2027, 1, 4, 8, 30, 0);
        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: const [],
          now: now,
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );
        final fakeAuth = _FakeAuthService(prompted: true, isOnline: false);
        var loggedOutCalls = 0;

        await tester.pumpWidget(
          ChangeNotifierProvider<ScheduleProvider>.value(
            value: provider,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HomeScreen(
                authService: fakeAuth,
                alarmService: _FakeAlarmService(allGranted: true),
                onLoggedOut: () => loggedOutCalls += 1,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // No background polling while idle or opening drawer
        expect(fakeAuth.healthCheckCalls, 0);
        expect(find.byIcon(Icons.cloud_off), findsNothing);
        expect(find.byIcon(Icons.cloud_done_outlined), findsNothing);
        expect(find.text('Online'), findsNothing);
        expect(find.text('Offline Mode'), findsNothing);

        await tester.tap(find.byKey(const Key('account_button')));
        await tester.pumpAndSettle();
        expect(fakeAuth.healthCheckCalls, 0);
        expect(find.byIcon(Icons.cloud_off), findsNothing);
        expect(find.byIcon(Icons.cloud_done_outlined), findsNothing);
        expect(find.text('Online'), findsNothing);
        expect(find.text('Offline Mode'), findsNothing);

        // Tap Log Out while offline -> triggers 1 on-demand check, shows blocked dialog
        await tester.tap(find.byKey(const Key('drawer_logout')));
        await tester.pumpAndSettle();
        expect(fakeAuth.healthCheckCalls, 1);
        expect(find.byKey(const Key('logout_offline_dialog')), findsOneWidget);
        expect(find.byKey(const Key('logout_confirm_dialog')), findsNothing);
        expect(loggedOutCalls, 0);

        await tester.tap(find.byKey(const Key('logout_offline_close')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('logout_offline_dialog')), findsNothing);

        // Reconnect and tap Log Out -> checks once more, allows Yes/No confirm & logout
        fakeAuth.isOnline = true;
        await tester.tap(find.byKey(const Key('drawer_logout')));
        await tester.pumpAndSettle();
        expect(fakeAuth.healthCheckCalls, 2);
        expect(find.byKey(const Key('logout_confirm_dialog')), findsOneWidget);

        await tester.tap(find.byKey(const Key('logout_confirm_yes')));
        await tester.pumpAndSettle();
        expect(loggedOutCalls, 1);
      },
    );
  });

  group('Conditional Sunday, Horizontal Swipe & Full Card Wrapping', () {
    testWidgets(
      'Hides Sunday column when empty in Week view, shows Sunday when scheduled, and supports smooth horizontal swipe across Day/Week/Month',
      (tester) async {
        final monday = DateTime(2027, 1, 4, 8, 0, 0);
        final monCourse = _sampleMondayCourse(monday);
        final sunCourse = ScheduleItem(
          id: 'sun-1',
          source: 'manual',
          semester: '20261',
          courseCode: 'PH1003',
          subjectName: 'General Physics',
          room: 'B1-202',
          isoWeekday: 7,
          startTime: '09:00',
          endTime: '10:50',
          specificWeeks: const [2], // Only in Week 2
          colorHex: '#10B981',
          updatedAt: monday,
        );

        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: [monCourse, sunCourse],
          now: monday,
          focusedDate: DateTime(2027, 1, 4), // Week 1
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          _buildTestHarness(provider: provider, locale: const Locale('en')),
        );
        await tester.pumpAndSettle();

        // Week 1 has no Sunday events -> Mon..Sat visible, Sun hidden, corner shows Week 1
        expect(
          find.descendant(
            of: find.byKey(const Key('week_corner_badge')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(find.text('Mon'), findsOneWidget);
        expect(find.text('Sat'), findsOneWidget);
        expect(find.text('Sun'), findsNothing);

        // Smooth swipe left on Week PageView -> Week 2 (2027-01-11), corner updates to 2
        await tester.fling(
          find.byKey(const Key('day_week_page_view')),
          const Offset(-400, 0),
          1000,
        );
        await tester.pumpAndSettle();
        expect(provider.focusedDate, DateTime(2027, 1, 11));
        expect(find.text('Sun'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('week_corner_badge')),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );

        // Switch to Day mode -> swipe left advances +1 day
        provider.setViewMode(CalendarViewMode.day);
        await tester.pumpAndSettle();
        await tester.fling(
          find.byKey(const Key('day_week_page_view')),
          const Offset(-400, 0),
          1000,
        );
        await tester.pumpAndSettle();
        expect(provider.focusedDate, DateTime(2027, 1, 12));

        // Switch to Month mode -> swipe left advances +1 month (February 2027)
        provider.setViewMode(CalendarViewMode.month);
        await tester.pumpAndSettle();
        await tester.fling(
          find.byKey(const Key('month_page_view')),
          const Offset(-400, 0),
          1000,
        );
        await tester.pumpAndSettle();
        expect(provider.focusedDate.month, 2);
      },
    );

    testWidgets(
      'Renders full wrapped room name without ellipsis and up to 1-6 title lines on compact screen without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime(2027, 1, 4, 8, 0, 0);
        const longRoom = 'BK-CS2 H6-304 Amphitheater';
        const longTitle =
            'Advanced Embedded Systems & Real-Time Signal Processing Architecture';
        final course = ScheduleItem(
          id: 'wrap-1',
          source: 'manual',
          semester: '20261',
          courseCode: 'EE3001',
          subjectName: longTitle,
          room: longRoom,
          isoWeekday: 1,
          startTime: '09:00',
          endTime: '12:50',
          specificWeeks: const [1],
          colorHex: '#3B82F6',
          updatedAt: now,
        );

        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: [course],
          now: now,
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          _buildTestHarness(provider: provider, locale: const Locale('en')),
        );
        await tester.pumpAndSettle();

        final cardFinder = find.byKey(const ValueKey('session_card_wrap-1_1'));
        expect(cardFinder, findsOneWidget);

        final roomFinder = find.descendant(
          of: cardFinder,
          matching: find.text(longRoom),
        );
        expect(roomFinder, findsOneWidget);
        final roomTextWidget = tester.widget<Text>(roomFinder);
        expect(roomTextWidget.maxLines, isNull);
        expect(roomTextWidget.overflow, isNull);

        final titleTextWidget = tester.widget<Text>(
          find.descendant(of: cardFinder, matching: find.text(longTitle)),
        );
        expect(titleTextWidget.maxLines, inInclusiveRange(1, 6));
      },
    );

    testWidgets(
      'Tapping Update in AccountDrawer keeps UpdateDialog open for fresh updates and after Later',
      (tester) async {
        var serveNewVersion = false;
        final mockClient = MockClient((request) async {
          if (!serveNewVersion) {
            return http.Response('not found', 404);
          }
          return http.Response(
            jsonEncode({
              'tag_name': 'v9.9.9',
              'name': 'Student Schedule v9.9.9',
              'body': 'Critical update test',
              'html_url':
                  'https://github.com/TrungNguyen2k8/student-schedule-system/releases/tag/v9.9.9',
              'published_at': '2026-12-08T18:00:00Z',
              'draft': false,
              'prerelease': false,
              'assets': [
                {
                  'name': 'app-release.apk',
                  'browser_download_url':
                      'https://github.com/TrungNguyen2k8/student-schedule-system/releases/download/v9.9.9/app-release.apk',
                  'size': 58000000,
                },
              ],
            }),
            200,
          );
        });

        final updateService = AppUpdateService(
          httpClient: mockClient,
          currentVersionOverride: '1.7.0',
        );
        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: const [],
          now: DateTime(2027, 1, 4, 8, 30, 0),
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ScheduleProvider>.value(value: provider),
              ChangeNotifierProvider<AppUpdateService>.value(
                value: updateService,
              ),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HomeScreen(
                authService: _FakeAuthService(prompted: true),
                alarmService: _FakeAlarmService(allGranted: true),
              ),
            ),
          ),
        );
        // Let startup init() + silent check finish before opening drawer
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();

        serveNewVersion = true;

        // Open drawer and tap Update -> finds v9.9.9, closes drawer, and keeps UpdateDialog open
        await tester.tap(find.byKey(const Key('account_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('drawer_update')));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();

        expect(updateService.state.availableRelease?.versionName, '9.9.9');
        expect(updateService.state.dialogVisible, isTrue);
        expect(find.byType(AccountDrawer), findsNothing);
        expect(find.byType(UpdateDialog), findsOneWidget);
        expect(find.text('Update Now'), findsOneWidget);

        // Tap Later -> dismisses UpdateDialog
        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
        expect(find.byType(UpdateDialog), findsNothing);

        // Re-open drawer and tap Update again -> re-opens UpdateDialog and keeps it open
        await tester.tap(find.byKey(const Key('account_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('drawer_update')));
        await tester.pumpAndSettle();

        expect(find.byType(AccountDrawer), findsNothing);
        expect(find.byType(UpdateDialog), findsOneWidget);
        expect(find.text('Update Now'), findsOneWidget);
      },
    );

    testWidgets(
      'HcmutAccountScreen leaves Semester empty by default and shows current semester in label',
      (tester) async {
        const linkedSession = UserSession(
          id: 1,
          email: 'student@hcmut.edu.vn',
          username: 'student',
          role: 'student',
          token: 'test-token',
          hasHcmutLinked: true,
          hcmutUsername: 'sv.bk',
          hcmutSemester: '20261',
          scheduleVersion: 1,
          isOffline: false,
        );
        final provider = ScheduleProvider(
          session: linkedSession,
          initialSchedules: const [],
          now: DateTime(2027, 1, 4, 8, 30, 0),
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<ScheduleProvider>.value(
            value: provider,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HcmutAccountScreen(
                authService: _FakeAuthService(prompted: true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final semField = tester.widget<TextField>(
          find.byKey(const Key('hcmut_semester_field')),
        );
        expect(semField.controller?.text, '');
        expect(
          find.text('Semester (optional, current: 20261)'),
          findsOneWidget,
        );
        expect(find.textContaining('e.g. 20261'), findsNothing);
      },
    );

    testWidgets(
      'ChangePasswordScreen opens from drawer above Log Out, validates mismatch, and saves new password',
      (tester) async {
        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: const [],
          now: DateTime(2027, 1, 4, 8, 30, 0),
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );
        final fakeAuth = _FakeAuthService(prompted: true);

        await tester.pumpWidget(
          ChangeNotifierProvider<ScheduleProvider>.value(
            value: provider,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HomeScreen(
                authService: fakeAuth,
                alarmService: _FakeAlarmService(allGranted: true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('account_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('drawer_change_password')));
        await tester.pumpAndSettle();

        expect(find.byType(ChangePasswordScreen), findsOneWidget);

        // Mismatch validation
        await tester.enterText(
          find.byKey(const Key('current_password_field')),
          'OldPass123',
        );
        await tester.enterText(
          find.byKey(const Key('new_password_field')),
          'NewPass456',
        );
        await tester.enterText(
          find.byKey(const Key('confirm_password_field')),
          'Mismatch789',
        );
        await tester.tap(
          find.byKey(const Key('change_password_submit_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Passwords do not match'), findsOneWidget);
        expect(fakeAuth.lastChangedNewPassword, isNull);

        // Valid change -> calls changePassword, pops screen with true, and shows SnackBar on HomeScreen
        await tester.enterText(
          find.byKey(const Key('confirm_password_field')),
          'NewPass456',
        );
        await tester.tap(
          find.byKey(const Key('change_password_submit_button')),
        );
        await tester.pumpAndSettle();

        expect(fakeAuth.lastChangedCurrentPassword, 'OldPass123');
        expect(fakeAuth.lastChangedNewPassword, 'NewPass456');
        expect(find.byType(ChangePasswordScreen), findsNothing);
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.text('Password changed successfully.'), findsOneWidget);
      },
    );
  });

  group('v1.13.0 Exam Room Protection UI & PermissionsScreen', () {
    testWidgets(
      'PermissionsScreen renders DND & optional Accessibility tiles, reflects refreshed status, and triggers settings actions',
      (tester) async {
        final fakeAlarm = _FakeAlarmService(
          allGranted: true,
          dndAccess: false,
          powerMenuAccessibility: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: PermissionsScreen(alarmService: fakeAlarm),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Exam Room Protection Permissions'), findsOneWidget);
        final dndTile = find.byKey(const Key('perm_dnd_tile'));
        final accTile = find.byKey(const Key('perm_accessibility_tile'));
        expect(dndTile, findsOneWidget);
        expect(accTile, findsOneWidget);

        expect(
          find.descendant(of: dndTile, matching: find.text('Not granted')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: accTile, matching: find.text('Optional')),
          findsOneWidget,
        );

        final dndBtn = find.byKey(const Key('perm_dnd_button'));
        await tester.ensureVisible(dndBtn);
        await tester.tap(dndBtn);
        await tester.pumpAndSettle();
        expect(fakeAlarm.openDndSettingsCalls, 1);

        final accBtn = find.byKey(const Key('perm_accessibility_button'));
        await tester.ensureVisible(accBtn);
        await tester.tap(accBtn);
        await tester.pumpAndSettle();
        expect(fakeAlarm.openAccessibilitySettingsCalls, 1);

        // Grant DND & Accessibility and tap Refresh Status -> chips update to Granted
        fakeAlarm.dndAccess = true;
        fakeAlarm.powerMenuAccessibility = true;
        final refreshBtn = find.byKey(const Key('permissions_refresh_button'));
        await tester.ensureVisible(refreshBtn);
        await tester.tap(refreshBtn);
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: dndTile, matching: find.text('Granted')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: accTile, matching: find.text('Granted')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'CourseDetailModal displays +15m prep included note in Time row when exam periodRange contains + 15',
      (tester) async {
        final now = DateTime(2027, 1, 4, 8, 0);
        final examWithPrep = ScheduleItem(
          id: 'exam-prep',
          source: 'mybk',
          eventType: 'exam',
          examType: 'CK',
          exactDate: '2027-01-04',
          semester: '20261',
          courseCode: 'CO2003',
          subjectName: 'Data Structures',
          room: 'C5-401',
          isoWeekday: 1,
          periodRange: '90 + 15 min',
          startTime: '09:00',
          endTime: '10:45',
          specificWeeks: const [1],
          colorHex: '#D32F2F',
          updatedAt: now,
        );
        final provider = ScheduleProvider(
          session: _dummySession(),
          initialSchedules: [examWithPrep],
          now: now,
          focusedDate: now,
          enableClockTimer: false,
        );
        final session = examWithPrep.expandSessions().first;

        await tester.pumpWidget(
          ChangeNotifierProvider<ScheduleProvider>.value(
            value: provider,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () =>
                        CourseDetailModal.show(context, session: session),
                    child: const Text('Open Exam'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Exam'));
        await tester.pumpAndSettle();

        expect(
          find.text('Monday, 09:00 - 10:45 (+15m prep included)'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('course_detail_exam_guard_summary')),
          findsOneWidget,
        );
      },
    );
  });
}
