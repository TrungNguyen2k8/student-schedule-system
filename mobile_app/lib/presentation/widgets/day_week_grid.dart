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

  static const double _pxPerMinute = 1.0;
  static const double _gutterWidth = 88.0;
  static const double _topPad = 10.0;
  static const double _bottomPad = 14.0;

  const DayWeekGrid({super.key, this.onSessionTap});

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

    const timelineMinutes =
        IsoCalendar.timelineEndMinutes - IsoCalendar.timelineStartMinutes;
    const timelineHeight = timelineMinutes * _pxPerMinute;
    const totalCanvasHeight = timelineHeight + _topPad + _bottomPad;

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
          child: SingleChildScrollView(
            key: const Key('day_week_grid_scroll'),
            child: SizedBox(
              height: totalCanvasHeight,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final columnsAreaWidth = math.max(
                    100.0,
                    constraints.maxWidth - _gutterWidth,
                  );
                  final colWidth = columnsAreaWidth / days.length;

                  return Stack(
                    children: [
                      // Hour grid lines & time/period labels (05:00 .. 22:00)
                      for (int hour = 5; hour <= 22; hour++)
                        _buildHourRow(
                          context,
                          hour: hour,
                          width: constraints.maxWidth,
                        ),

                      // Vertical day column separators
                      for (int i = 0; i <= days.length; i++)
                        Positioned(
                          left: _gutterWidth + i * colWidth,
                          top: _topPad,
                          bottom: _bottomPad,
                          width: 1,
                          child: ColoredBox(
                            color: scheme.outlineVariant.withValues(
                              alpha: 0.45,
                            ),
                          ),
                        ),

                      // Current time line if within 05:00..22:10 and today is visible
                      ..._buildCurrentTimeIndicator(
                        context,
                        days: days,
                        now: now,
                        colWidth: colWidth,
                      ),

                      // Class cards per day column
                      for (int dayIdx = 0; dayIdx < days.length; dayIdx++)
                        ..._buildDayCards(
                          context,
                          sessions: provider.sessionsForDate(days[dayIdx]),
                          dayIndex: dayIdx,
                          colWidth: colWidth,
                          now: now,
                          isCompactWeek: isWeek,
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHourRow(
    BuildContext context, {
    required int hour,
    required double width,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final y =
        _topPad + (hour * 60 - IsoCalendar.timelineStartMinutes) * _pxPerMinute;
    final timeStr = '${hour.toString().padLeft(2, '0')}:00';
    final period = IsoCalendar.periodLabelForHour(hour);

    return Positioned(
      left: 0,
      top: y - 9,
      width: width,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: _gutterWidth - 4,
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
          const SizedBox(width: 4),
          Expanded(
            child: Container(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildCurrentTimeIndicator(
    BuildContext context, {
    required List<DateTime> days,
    required DateTime now,
    required double colWidth,
  }) {
    final nowMinutes = now.hour * 60 + now.minute;
    if (nowMinutes < IsoCalendar.timelineStartMinutes ||
        nowMinutes > IsoCalendar.timelineEndMinutes) {
      return const [];
    }
    final todayIdx = days.indexWhere((d) => _isSameDay(d, now));
    if (todayIdx < 0) return const [];

    final y =
        _topPad +
        (nowMinutes - IsoCalendar.timelineStartMinutes) * _pxPerMinute;
    final color = Theme.of(context).colorScheme.error;

    return [
      Positioned(
        left: _gutterWidth + todayIdx * colWidth,
        top: y - 1,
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
        IsoCalendar.timelineStartMinutes,
        IsoCalendar.timelineEndMinutes,
      );
      final clampedEnd = rawEnd.clamp(
        IsoCalendar.timelineStartMinutes,
        IsoCalendar.timelineEndMinutes,
      );
      if (clampedEnd <= clampedStart) continue;

      final top =
          _topPad +
          (clampedStart - IsoCalendar.timelineStartMinutes) * _pxPerMinute;
      final height = math.max(24.0, (clampedEnd - clampedStart) * _pxPerMinute);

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
  final VoidCallback? onTap;

  const _SessionGridCard({
    super.key,
    required this.session,
    required this.baseColor,
    required this.isUpcoming,
    required this.highlightColor,
    required this.isCompactWeek,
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
              horizontal: isCompactWeek ? 3 : 8,
              vertical: 3,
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    session.displayTitle,
                    maxLines: isCompactWeek ? 2 : 3,
                    overflow: TextOverflow.ellipsis,
                    style:
                        (isCompactWeek
                                ? theme.textTheme.labelSmall
                                : theme.textTheme.bodySmall)
                            ?.copyWith(
                              fontWeight: FontWeight.bold,
                              height: 1.15,
                            ),
                  ),
                ),
                if (session.room.trim().isNotEmpty)
                  Flexible(
                    child: Text(
                      session.room,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.normal,
                        fontSize: isCompactWeek ? 10 : 11,
                        color: theme.colorScheme.onSurfaceVariant,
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
