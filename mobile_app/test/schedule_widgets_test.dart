import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/screens/home_screen.dart';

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
  group('Schedule UI Widgets', () {
    testWidgets(
      'EN locale: live header, UpcomingBanner threshold, 05:00-22:10 grid with T1 & highlight, detail modal, delete & Undo',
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

        // Live header displays clock, Week 1, Monday + , 04/01/2027
        expect(find.text('07:30:05'), findsOneWidget);
        expect(find.text('Week 1, Monday'), findsOneWidget);
        expect(find.text(', 04/01/2027'), findsOneWidget);

        // UpcomingBanner hidden when > 60 minutes away
        expect(find.byKey(const Key('upcoming_banner')), findsNothing);

        // Grid bounds: 05:00..22:00 with T1 at 06:00 and T17 at 22:00, no 04:00 or 23:00
        expect(find.text('05:00'), findsOneWidget);
        expect(find.text('06:00'), findsOneWidget);
        expect(find.text('T1'), findsOneWidget);
        expect(find.text('22:00'), findsOneWidget);
        expect(find.text('T17'), findsOneWidget);
        expect(find.text('04:00'), findsNothing);
        expect(find.text('23:00'), findsNothing);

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
        expect(find.text('Tuần 1, Thứ Hai'), findsOneWidget);
        expect(find.text(', 04/01/2027'), findsOneWidget);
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
  });
}
