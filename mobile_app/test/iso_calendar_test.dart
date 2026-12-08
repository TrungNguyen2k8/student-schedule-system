import 'package:flutter_test/flutter_test.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';

void main() {
  group('IsoCalendar', () {
    test('fromIsoCalendar handles ISO 8601 week 1 correctly', () {
      expect(IsoCalendar.fromIsoCalendar(2027, 1, 1), DateTime(2027, 1, 4));
      expect(IsoCalendar.fromIsoCalendar(2026, 50, 7), DateTime(2026, 12, 13));
    });

    test('formatHeaderWeekDay supports English and Vietnamese', () {
      final mondayWeek1 = DateTime(2027, 1, 4);
      expect(
        IsoCalendar.formatHeaderWeekDay(mondayWeek1, 'en'),
        'Week 1, Monday',
      );
      expect(
        IsoCalendar.formatHeaderWeekDay(mondayWeek1, 'vi'),
        'Tuần 1, Thứ Hai',
      );

      final sundayWeek50 = DateTime(2026, 12, 13);
      expect(
        IsoCalendar.formatHeaderWeekDay(sundayWeek50, 'en'),
        'Week 50, Sunday',
      );
      expect(
        IsoCalendar.formatHeaderWeekDay(sundayWeek50, 'vi'),
        'Tuần 50, Chủ Nhật',
      );
    });

    test('resolveIsoYear handles cross-year semesters', () {
      expect(IsoCalendar.resolveIsoYear('20261', 50), 2026);
      expect(IsoCalendar.resolveIsoYear('20261', 1), 2027);
      expect(IsoCalendar.resolveIsoYear('20261', 2), 2027);
      expect(IsoCalendar.resolveIsoYear('20261', 19), 2027);
      expect(IsoCalendar.resolveIsoYear('20262', 5), 2027);
    });

    test(
      'periodLabelForHour maps 06:00..22:00 to (1)..(17) and 05:00 to null',
      () {
        expect(IsoCalendar.periodLabelForHour(5), isNull);
        expect(IsoCalendar.periodLabelForHour(6), '(1)');
        expect(IsoCalendar.periodLabelForHour(7), '(2)');
        expect(IsoCalendar.periodLabelForHour(22), '(17)');
        expect(IsoCalendar.periodLabelForHour(23), isNull);
      },
    );

    test('formatDateDdMmYyyy formats padded day and month', () {
      expect(
        IsoCalendar.formatDateDdMmYyyy(DateTime(2027, 1, 4)),
        '04/01/2027',
      );
    });
  });
}
