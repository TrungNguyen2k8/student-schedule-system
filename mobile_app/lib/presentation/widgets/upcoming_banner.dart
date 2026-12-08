import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';

class UpcomingBanner extends StatelessWidget {
  final ValueChanged<SessionInstance>? onTapSession;

  const UpcomingBanner({super.key, this.onTapSession});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ScheduleProvider>();
    final upcoming = provider.nextUpcomingSessionWithinHour;
    if (upcoming == null) {
      return const SizedBox.shrink();
    }

    final minutes = upcoming.upcomingMinutesWithinHour(provider.now);
    if (minutes == null) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final highlightColor = isDark
        ? AppTheme.upcomingHighlightDark
        : AppTheme.upcomingHighlightLight;
    final countdownText = minutes == 1
        ? l10n.inOneMinute
        : l10n.inMinutes(minutes);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Material(
        key: const Key('upcoming_banner'),
        color: highlightColor.withValues(alpha: isDark ? 0.18 : 0.14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: highlightColor, width: 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTapSession == null ? null : () => onTapSession!(upcoming),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  Icons.notifications_active_outlined,
                  color: highlightColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        upcoming.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (upcoming.room.trim().isNotEmpty)
                        Text(
                          upcoming.room,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: highlightColor,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    countdownText,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
