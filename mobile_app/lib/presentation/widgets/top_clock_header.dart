import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';

class TopClockHeader extends StatelessWidget {
  final VoidCallback? onAccountPressed;
  final VoidCallback? onAddPressed;

  const TopClockHeader({super.key, this.onAccountPressed, this.onAddPressed});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final lang = Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final provider = context.watch<ScheduleProvider>();
    final now = provider.now;

    final clockText = IsoCalendar.formatClock24h(now);
    final weekDayText = IsoCalendar.formatHeaderWeekDay(now, lang);
    final dateText = IsoCalendar.formatDateDdMmYyyy(now);

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          IconButton(
            key: const Key('account_button'),
            onPressed: onAccountPressed,
            tooltip: l10n.accountTitle,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.account_circle_outlined, size: 28),
                if (provider.isOffline)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: Colors.amber.shade700,
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.surface, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    clockText,
                    key: const Key('live_clock_text'),
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        weekDayText,
                        key: const Key('header_week_day_text'),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: scheme.primary,
                        ),
                      ),
                      Text(
                        ', $dateText',
                        key: const Key('header_date_text'),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.normal,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('add_course_button'),
            onPressed: onAddPressed,
            tooltip: l10n.addCourse,
            icon: const Icon(Icons.add, size: 28),
          ),
        ],
      ),
    );
  }
}
