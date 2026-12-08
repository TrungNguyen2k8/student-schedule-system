import 'package:flutter_test/flutter_test.dart';
import 'package:student_schedule_app/data/models/reminder_pref.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/services/alarm_service.dart';

void main() {
  group('AlarmService.computePlannedAlarms', () {
    // 2027-01-04 is Monday of ISO Week 1, 2027 (semester 20261, week 1 -> 2027).
    // 2027-01-05 is Tuesday of ISO Week 1, 2027.
    final now = DateTime(2027, 1, 4, 8, 0);

    final pastMondayItem = ScheduleItem(
      id: 'sched-past',
      semester: '20261',
      courseCode: 'PH1011',
      subjectName: 'Physics I',
      room: 'B8-304',
      isoWeekday: 1, // Monday 2027-01-04 07:00 (already past relative to 08:00)
      startTime: '07:00',
      endTime: '08:50',
      specificWeeks: const [1],
      updatedAt: now,
    );

    final upcomingMondayItem = ScheduleItem(
      id: 'sched-default',
      semester: '20261',
      courseCode: 'CO2003',
      subjectName: 'Data Structures',
      room: 'H6-301',
      isoWeekday: 1, // Monday 2027-01-04 10:00 (2h ahead)
      startTime: '10:00',
      endTime: '11:50',
      specificWeeks: const [1, 2, 5], // week 5 is > 14 days away
      updatedAt: now,
    );

    final customLeadTuesdayItem = ScheduleItem(
      id: 'sched-custom',
      semester: '20261',
      courseCode: 'MT1007',
      subjectName: 'Linear Algebra',
      room: 'B6-GDB6',
      isoWeekday: 2, // Tuesday 2027-01-05 09:00
      startTime: '09:00',
      endTime: '10:50',
      specificWeeks: const [1],
      updatedAt: now,
    );

    final disabledSubjectItem = ScheduleItem(
      id: 'sched-disabled',
      semester: '20261',
      courseCode: 'EE1025',
      subjectName: 'Intro Engineering',
      room: 'B4-303',
      isoWeekday: 2, // Tuesday 2027-01-05 14:00
      startTime: '14:00',
      endTime: '15:50',
      specificWeeks: const [1],
      updatedAt: now,
    );

    test('uses default 60m, respects custom lead time, enabled toggle, and skips past/out-of-horizon', () {
      final prefs = <String, SubjectReminderPref>{
        customLeadTuesdayItem.subjectKey: SubjectReminderPref(
          subjectKey: customLeadTuesdayItem.subjectKey,
          enabled: true,
          leadMinutes: 30,
          updatedAt: now,
        ),
        disabledSubjectItem.subjectKey: SubjectReminderPref(
          subjectKey: disabledSubjectItem.subjectKey,
          enabled: false,
          leadMinutes: 60,
          updatedAt: now,
        ),
      };

      final planned = AlarmService.computePlannedAlarms(
        [
          pastMondayItem,
          upcomingMondayItem,
          customLeadTuesdayItem,
          disabledSubjectItem,
        ],
        prefs,
        now: now,
        horizonDays: 14,
      );

      // Expected:
      // - pastMondayItem: skipped (in the past)
      // - disabledSubjectItem: skipped (enabled == false)
      // - upcomingMondayItem: week 1 (2027-01-04 10:00 -> trigger 09:00) & week 2 (2027-01-11 10:00 -> trigger 09:00); week 5 skipped (>14 days)
      // - customLeadTuesdayItem: week 1 (2027-01-05 09:00 -> trigger 08:30, leadMinutes == 30)
      expect(planned.length, 3);
      expect(planned.any((a) => a.scheduleId == 'sched-past'), isFalse);
      expect(planned.any((a) => a.scheduleId == 'sched-disabled'), isFalse);

      final coWeek1 = planned.firstWhere(
        (a) => a.scheduleId == 'sched-default' && a.week == 1,
      );
      expect(coWeek1.leadMinutes, 60);
      expect(coWeek1.classStart, DateTime(2027, 1, 4, 10, 0));
      expect(coWeek1.triggerAt, DateTime(2027, 1, 4, 9, 0));

      final mtWeek1 = planned.firstWhere(
        (a) => a.scheduleId == 'sched-custom' && a.week == 1,
      );
      expect(mtWeek1.leadMinutes, 30);
      expect(mtWeek1.classStart, DateTime(2027, 1, 5, 9, 0));
      expect(mtWeek1.triggerAt, DateTime(2027, 1, 5, 8, 30));

      // Verify chronological sorting
      expect(planned[0].triggerAt.isBefore(planned[1].triggerAt), isTrue);
      expect(planned[1].triggerAt.isBefore(planned[2].triggerAt), isTrue);
    });

    test(
      'schedules two-tier exam alarm using exactDate and [GK] title prefix',
      () {
        final examItem = ScheduleItem(
          id: 'exam-1',
          source: 'mybk',
          eventType: 'exam',
          examType: 'GK',
          exactDate: '2027-01-05',
          semester: '20261',
          courseCode: 'EE2407',
          subjectName: 'Nguyên lý Tự luận',
          room: 'C5-401',
          isoWeekday: 2,
          startTime: '09:00',
          endTime: '09:50',
          specificWeeks: const [1],
          colorHex: '#D32F2F',
          updatedAt: now,
        );

        final planned = AlarmService.computePlannedAlarms(
          [examItem],
          const {},
          now: now,
          horizonDays: 14,
        );

        expect(planned.length, 1);
        expect(planned.first.subjectName, '[GK] Nguyên lý Tự luận');
        expect(planned.first.room, 'C5-401');
        expect(planned.first.classStart, DateTime(2027, 1, 5, 9, 0));
        expect(planned.first.triggerAt, DateTime(2027, 1, 5, 8, 0));
        expect(planned.first.leadMinutes, 60);
      },
    );
  });
}
