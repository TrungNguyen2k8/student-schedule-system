import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/screens/account_sheet.dart';
import 'package:student_schedule_app/presentation/widgets/add_course_modal.dart';
import 'package:student_schedule_app/presentation/widgets/course_detail_modal.dart';
import 'package:student_schedule_app/presentation/widgets/day_week_grid.dart';
import 'package:student_schedule_app/presentation/widgets/month_grid.dart';
import 'package:student_schedule_app/presentation/widgets/top_clock_header.dart';
import 'package:student_schedule_app/presentation/widgets/upcoming_banner.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';

class HomeScreen extends StatelessWidget {
  final AuthService? authService;
  final AlarmService? alarmService;
  final VoidCallback? onLoggedOut;

  const HomeScreen({
    super.key,
    this.authService,
    this.alarmService,
    this.onLoggedOut,
  });

  void _openCourseDetail(BuildContext context, SessionInstance session) {
    CourseDetailModal.show(context, session: session);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ScheduleProvider>();

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            TopClockHeader(
              onAccountPressed: () => AccountSheet.show(
                context,
                authService: authService,
                alarmService: alarmService,
                onLoggedOut: onLoggedOut ?? () {},
              ),
              onAddPressed: () => AddCourseModal.show(context),
            ),
            if (provider.isSyncing) const LinearProgressIndicator(minHeight: 2),
            UpcomingBanner(
              onTapSession: (session) => _openCourseDetail(context, session),
            ),
            Expanded(
              child: provider.viewMode == CalendarViewMode.month
                  ? MonthGrid(
                      onSessionTap: (session) =>
                          _openCourseDetail(context, session),
                    )
                  : DayWeekGrid(
                      onSessionTap: (session) =>
                          _openCourseDetail(context, session),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
