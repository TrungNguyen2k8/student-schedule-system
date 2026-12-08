import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';

class DayWeekGrid extends StatelessWidget {
  final ValueChanged<SessionInstance>? onSessionTap;

  static const int defaultEmptyStartMinutes = 6 * 60; // 06:00
  static const int defaultEmptyEndMinutes = 18 * 60; // 18:00
  static const int startBufferMinutes = 80; // 1h 20m before earliest event
  static const int endBufferMinutes = 30; // 30m after latest event

  static const double _gutterWidth = 88.0;
  static const double _topPad = 10.0;
  static const double _bottomPad = 12.0;

  const DayWeekGrid({super.key, this.onSessionTap});

  /// Computes the dynamic `[startMinutes, endMinutes]` vertical bounds for the
  /// currently visible sessions (clamped to `05:00`..`22:10`), or defaults to
  /// `06:00`..`18:00` when no sessions are visible.
  static ({int startMinutes, int endMinutes}) computeDisplayRange(
    List<SessionInstance> visibleSessions,
  ) {
    if (visibleSessions.isEmpty) {
      return (
        startMinutes: defaultEmptyStartMinutes,
        endMinutes: defaultEmptyEndMinutes,
      );
    }

    int earliestStart = visibleSessions.first.startMinutes;
    int latestEnd = visibleSessions.first.endMinutes;
    for (final s in visibleSessions.skip(1)) {
      if (s.startMinutes < earliestStart) earliestStart = s.startMinutes;
      if (s.endMinutes > latestEnd) latestEnd = s.endMinutes;
    }

    final displayStart = (earliestStart - startBufferMinutes).clamp(
      IsoCalendar.timelineStartMinutes,
      IsoCalendar.timelineEndMinutes,
    );
    final displayEnd = (latestEnd + endBufferMinutes).clamp(
      IsoCalendar.timelineStartMinutes,
      IsoCalendar.timelineEndMinutes,
    );

    if (displayEnd <= displayStart) {
      return (
        startMinutes: defaultEmptyStartMinutes,
        endMinutes: defaultEmptyEndMinutes,
      );
    }

    return (startMinutes: displayStart, endMinutes: displayEnd);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ScheduleProvider>();
    final l10n = AppLocalizations.of(context)!;
    final lang = Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final isWeek = provider.viewMode != CalendarViewMode.day;
    final focused = provider.focusedDate;
    final now = provider.now;
    final monday = IsoCalendar.startOfIsoWeek(focused);
    final days = isWeek
        ? List<DateTime>.generate(7, (i) => monday.add(Duration(days: i)))
        : [DateTime(focused.year, focused.month, focused.day)];

    final rangeLabel = isWeek
        ? '${IsoCalendar.formatDateDdMmYyyy(days.first)} - ${IsoCalendar.formatDateDdMmYyyy(days.last)}'
        : '${IsoCalendar.weekdayName(focused.weekday, lang)}, ${IsoCalendar.formatDateDdMmYyyy(focused)}';

    final daySessionsList = [
      for (final day in days) provider.sessionsForDate(day),
    ];
    final visibleSessions = [for (final list in daySessionsList) ...list];
    final displayRange = computeDisplayRange(visibleSessions);

    return Column(
      children: [
        _PeriodNavBar(
          label: rangeLabel,
          todayLabel: l10n.today,
          onPrev: () => provider.stepPeriod(-1),
          onToday: provider.goToToday,
          onNext: () => provider.stepPeriod(1),
        ),
        if (isWeek)
          Container(
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
            ),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                const SizedBox(width: _gutterWidth),
                ...days.map((day) {
                  final isToday = _isSameDay(day, now);
                  final isSelected = _isSameDay(day, focused);
                  return Expanded(
                    child: InkWell(
                      onTap: () => provider.setFocusedDate(day),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            IsoCalendar.shortWeekdayName(day.weekday, lang),
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: isToday
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                              color: isToday
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isToday
                                  ? scheme.primary
                                  : (isSelected
                                        ? scheme.primaryContainer
                                        : Colors.transparent),
                            ),
                            child: Text(
                              '${day.day}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: isToday
                                    ? scheme.onPrimary
                                    : (isSelected
                                          ? scheme.onPrimaryContainer
                                          : scheme.onSurface),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            key: const Key('day_week_grid_viewport'),
            builder: (context, constraints) {
              final availableHeight = constraints.maxHeight;
              if (availableHeight <= 0) {
                return const SizedBox.shrink();
              }
              final topPad = math.min(_topPad, availableHeight * 0.05);
              final bottomPad = math.min(_bottomPad, availableHeight * 0.05);
              final usableHeight = math.max(
                24.0,
                availableHeight - topPad - bottomPad,
              );
              final totalMinutes = math.max(
                1,
                displayRange.endMinutes - displayRange.startMinutes,
              );
              final pixelsPerMinute = usableHeight / totalMinutes;

              final columnsAreaWidth = math.max(
                100.0,
                constraints.maxWidth - _gutterWidth,
              );
              final colWidth = columnsAreaWidth / days.length;

              return SizedBox(
                width: constraints.maxWidth,
                height: availableHeight,
                child: Stack(
                  children: [
                    // Dynamic hour divider lines & time/period labels within [displayStart, displayEnd]
                    for (int hour = 5; hour <= 22; hour++)
                      if (hour * 60 >= displayRange.startMinutes &&
                          hour * 60 <= displayRange.endMinutes)
                        ..._buildHourRow(
                          context,
                          hour: hour,
                          displayStartMinutes: displayRange.startMinutes,
                          pixelsPerMinute: pixelsPerMinute,
                          topPad: topPad,
                          availableHeight: availableHeight,
                        ),

                    // Vertical day column separators
                    for (int i = 0; i <= days.length; i++)
                      Positioned(
                        left: _gutterWidth + i * colWidth,
                        top: topPad,
                        bottom: bottomPad,
                        width: 1,
                        child: ColoredBox(
                          color: scheme.outlineVariant.withValues(alpha: 0.45),
                        ),
                      ),

                    // Current time line if within [displayStart, displayEnd] and today is visible
                    ..._buildCurrentTimeIndicator(
                      context,
                      days: days,
                      now: now,
                      colWidth: colWidth,
                      displayStartMinutes: displayRange.startMinutes,
                      displayEndMinutes: displayRange.endMinutes,
                      pixelsPerMinute: pixelsPerMinute,
                      topPad: topPad,
                    ),

                    // Class & Exam cards per day column
                    for (int dayIdx = 0; dayIdx < days.length; dayIdx++)
                      ..._buildDayCards(
                        context,
                        sessions: daySessionsList[dayIdx],
                        dayIndex: dayIdx,
                        colWidth: colWidth,
                        now: now,
                        isCompactWeek: isWeek,
                        displayStartMinutes: displayRange.startMinutes,
                        displayEndMinutes: displayRange.endMinutes,
                        pixelsPerMinute: pixelsPerMinute,
                        topPad: topPad,
                        availableHeight: availableHeight,
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  List<Widget> _buildHourRow(
    BuildContext context, {
    required int hour,
    required int displayStartMinutes,
    required double pixelsPerMinute,
    required double topPad,
    required double availableHeight,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final y = topPad + (hour * 60 - displayStartMinutes) * pixelsPerMinute;
    final labelTop = (y - 9)
        .clamp(0.0, math.max(0.0, availableHeight - 18.0))
        .toDouble();
    final timeStr = '${hour.toString().padLeft(2, '0')}:00';
    final period = IsoCalendar.periodLabelForHour(hour);

    return [
      Positioned(
        left: 0,
        top: labelTop,
        width: _gutterWidth - 4,
        height: 18,
        child: Align(
          alignment: Alignment.centerRight,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  timeStr,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (period != null) ...[
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 30,
                    child: Text(
                      period,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ] else
                  const SizedBox(width: 34),
              ],
            ),
          ),
        ),
      ),
      Positioned(
        left: _gutterWidth,
        right: 0,
        top: y.clamp(0.0, math.max(0.0, availableHeight - 1.0)).toDouble(),
        height: 1,
        child: ColoredBox(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
    ];
  }

  List<Widget> _buildCurrentTimeIndicator(
    BuildContext context, {
    required List<DateTime> days,
    required DateTime now,
    required double colWidth,
    required int displayStartMinutes,
    required int displayEndMinutes,
    required double pixelsPerMinute,
    required double topPad,
  }) {
    final nowMinutes = now.hour * 60 + now.minute;
    if (nowMinutes < displayStartMinutes || nowMinutes > displayEndMinutes) {
      return const [];
    }
    final todayIdx = days.indexWhere((d) => _isSameDay(d, now));
    if (todayIdx < 0) return const [];

    final y = topPad + (nowMinutes - displayStartMinutes) * pixelsPerMinute;
    final color = Theme.of(context).colorScheme.error;

    return [
      Positioned(
        left: _gutterWidth + todayIdx * colWidth,
        top: y - 3,
        width: colWidth,
        child: Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            Expanded(child: Container(height: 1.5, color: color)),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildDayCards(
    BuildContext context, {
    required List<SessionInstance> sessions,
    required int dayIndex,
    required double colWidth,
    required DateTime now,
    required bool isCompactWeek,
    required int displayStartMinutes,
    required int displayEndMinutes,
    required double pixelsPerMinute,
    required double topPad,
    required double availableHeight,
  }) {
    final placed = _layoutOverlappingSessions(sessions);
    final widgets = <Widget>[];
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final highlightColor = isDark
        ? AppTheme.upcomingHighlightDark
        : AppTheme.upcomingHighlightLight;

    for (final p in placed) {
      final rawStart = p.session.startMinutes;
      final rawEnd = p.session.endMinutes;
      final clampedStart = rawStart.clamp(
        displayStartMinutes,
        displayEndMinutes,
      );
      final clampedEnd = rawEnd.clamp(displayStartMinutes, displayEndMinutes);
      if (clampedEnd <= clampedStart) continue;

      final top =
          topPad + (clampedStart - displayStartMinutes) * pixelsPerMinute;
      final rawHeight = (clampedEnd - clampedStart) * pixelsPerMinute;
      final maxBottomSpace = math.max(16.0, availableHeight - top);
      final height = math.max(16.0, math.min(maxBottomSpace, rawHeight));

      final subColWidth = colWidth / p.totalColumns;
      final left =
          _gutterWidth + dayIndex * colWidth + p.column * subColWidth + 1.5;
      final cardWidth = math.max(16.0, subColWidth - 3.0);

      final baseColor = AppTheme.parseHexColor(p.session.effectiveColorHex);
      final isUpcoming = p.session.isStartingWithinHour(now);

      widgets.add(
        Positioned(
          left: left,
          top: top,
          width: cardWidth,
          height: height,
          child: _SessionGridCard(
            key: ValueKey('session_card_${p.session.id}_${p.session.week}'),
            session: p.session,
            baseColor: baseColor,
            isUpcoming: isUpcoming,
            highlightColor: highlightColor,
            isCompactWeek: isCompactWeek,
            cardHeight: height,
            onTap: onSessionTap == null ? null : () => onSessionTap!(p.session),
          ),
        ),
      );
    }
    return widgets;
  }

  static List<_PlacedSession> _layoutOverlappingSessions(
    List<SessionInstance> sessions,
  ) {
    if (sessions.isEmpty) return const [];
    final sorted = List<SessionInstance>.from(sessions)
      ..sort((a, b) {
        final cmp = a.startMinutes.compareTo(b.startMinutes);
        if (cmp != 0) return cmp;
        return a.endMinutes.compareTo(b.endMinutes);
      });

    final result = <_PlacedSession>[];
    var cluster = <SessionInstance>[];
    var clusterMaxEnd = -1;

    void flushCluster() {
      if (cluster.isEmpty) return;
      final colEnds = <int>[];
      final assignedCols = <int>[];

      for (final s in cluster) {
        var placedCol = -1;
        for (int c = 0; c < colEnds.length; c++) {
          if (colEnds[c] <= s.startMinutes) {
            placedCol = c;
            colEnds[c] = s.endMinutes;
            break;
          }
        }
        if (placedCol == -1) {
          placedCol = colEnds.length;
          colEnds.add(s.endMinutes);
        }
        assignedCols.add(placedCol);
      }

      final totalCols = colEnds.length;
      for (int i = 0; i < cluster.length; i++) {
        result.add(
          _PlacedSession(
            session: cluster[i],
            column: assignedCols[i],
            totalColumns: totalCols,
          ),
        );
      }
      cluster = [];
      clusterMaxEnd = -1;
    }

    for (final s in sorted) {
      if (cluster.isEmpty || s.startMinutes < clusterMaxEnd) {
        cluster.add(s);
        if (s.endMinutes > clusterMaxEnd) {
          clusterMaxEnd = s.endMinutes;
        }
      } else {
        flushCluster();
        cluster.add(s);
        clusterMaxEnd = s.endMinutes;
      }
    }
    flushCluster();
    return result;
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

class _PlacedSession {
  final SessionInstance session;
  final int column;
  final int totalColumns;

  const _PlacedSession({
    required this.session,
    required this.column,
    required this.totalColumns,
  });
}

class _SessionGridCard extends StatelessWidget {
  final SessionInstance session;
  final Color baseColor;
  final bool isUpcoming;
  final Color highlightColor;
  final bool isCompactWeek;
  final double cardHeight;
  final VoidCallback? onTap;

  const _SessionGridCard({
    super.key,
    required this.session,
    required this.baseColor,
    required this.isUpcoming,
    required this.highlightColor,
    required this.isCompactWeek,
    required this.cardHeight,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bgColor = baseColor.withValues(
      alpha: session.isExam ? (isDark ? 0.42 : 0.24) : (isDark ? 0.30 : 0.18),
    );
    final borderColor = isUpcoming ? highlightColor : baseColor;
    final hasRoom = session.room.trim().isNotEmpty;
    final titleStyle =
        (isCompactWeek ? theme.textTheme.labelSmall : theme.textTheme.bodySmall)
            ?.copyWith(fontWeight: FontWeight.bold, height: 1.12);
    final roomStyle = theme.textTheme.labelSmall?.copyWith(
      fontWeight: FontWeight.normal,
      fontSize: isCompactWeek ? 10 : 11,
      height: 1.1,
      color: theme.colorScheme.onSurfaceVariant,
    );

    final Widget content;
    if (cardHeight < 30) {
      content = Align(
        alignment: Alignment.centerLeft,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: session.displayTitle, style: titleStyle),
              if (hasRoom) TextSpan(text: ' ${session.room}', style: roomStyle),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              session.displayTitle,
              maxLines: cardHeight < 48 ? 1 : (isCompactWeek ? 2 : 3),
              overflow: TextOverflow.ellipsis,
              style: titleStyle,
            ),
          ),
          if (hasRoom)
            Flexible(
              child: Text(
                session.room,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: roomStyle,
              ),
            ),
        ],
      );
    }

    return Semantics(
      label: isUpcoming
          ? 'upcoming_${session.displayTitle}'
          : session.displayTitle,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: borderColor,
            width: isUpcoming ? 2.5 : (session.isExam ? 1.5 : 1.0),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: isCompactWeek ? (cardHeight < 30 ? 2 : 3) : 8,
              vertical: cardHeight < 30 ? 1 : (cardHeight < 44 ? 2 : 3),
            ),
            decoration: isUpcoming
                ? BoxDecoration(
                    boxShadow: [
                      BoxShadow(
                        color: highlightColor.withValues(alpha: 0.25),
                        blurRadius: 4,
                      ),
                    ],
                  )
                : null,
            child: content,
          ),
        ),
      ),
    );
  }
}

class _PeriodNavBar extends StatelessWidget {
  final String label;
  final String todayLabel;
  final VoidCallback onPrev;
  final VoidCallback onToday;
  final VoidCallback onNext;

  const _PeriodNavBar({
    required this.label,
    required this.todayLabel,
    required this.onPrev,
    required this.onToday,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconButton(
            onPressed: onPrev,
            icon: const Icon(Icons.chevron_left),
            visualDensity: VisualDensity.compact,
          ),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: onToday,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(todayLabel),
          ),
          IconButton(
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}
