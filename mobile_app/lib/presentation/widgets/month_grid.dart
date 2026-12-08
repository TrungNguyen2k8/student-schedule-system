import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';

class MonthGrid extends StatefulWidget {
  final ValueChanged<SessionInstance>? onSessionTap;

  const MonthGrid({super.key, this.onSessionTap});

  @override
  State<MonthGrid> createState() => _MonthGridState();
}

class _MonthGridState extends State<MonthGrid> {
  static const int _initialPage = 10000;

  late PageController _pageController;
  late DateTime _anchorMonth;
  int _currentPage = _initialPage;
  bool _initialized = false;
  bool _suppressPageChanged = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = Provider.of<ScheduleProvider>(context);
    final focused = provider.focusedDate;

    if (!_initialized) {
      _initialized = true;
      _anchorMonth = DateTime(focused.year, focused.month, 1);
      _currentPage = _initialPage;
      _pageController = PageController(initialPage: _initialPage);
      return;
    }

    final expectedPage = _pageForMonth(focused);
    if (expectedPage != _currentPage) {
      if ((expectedPage - _currentPage).abs() == 1 &&
          _pageController.hasClients) {
        _currentPage = expectedPage;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_pageController.hasClients) return;
          _suppressPageChanged = true;
          _pageController
              .animateToPage(
                expectedPage,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
              )
              .whenComplete(() {
                _suppressPageChanged = false;
              });
        });
      } else {
        _anchorMonth = DateTime(focused.year, focused.month, 1);
        _currentPage = _initialPage;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_pageController.hasClients) return;
          _suppressPageChanged = true;
          _pageController.jumpToPage(_initialPage);
          _suppressPageChanged = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  DateTime _monthForPage(int page) {
    final offset = page - _initialPage;
    return DateTime(_anchorMonth.year, _anchorMonth.month + offset, 1);
  }

  int _pageForMonth(DateTime date) {
    final diffMonths =
        (date.year - _anchorMonth.year) * 12 +
        (date.month - _anchorMonth.month);
    return _initialPage + diffMonths;
  }

  void _animateBy(int delta) {
    if (!_pageController.hasClients) {
      context.read<ScheduleProvider>().stepPeriod(delta);
      return;
    }
    _pageController.animateToPage(
      _currentPage + delta,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _onPageChanged(int page) {
    if (_suppressPageChanged) return;
    _currentPage = page;
    final provider = context.read<ScheduleProvider>();
    final targetMonth = _monthForPage(page);
    if (provider.focusedDate.year != targetMonth.year ||
        provider.focusedDate.month != targetMonth.month) {
      final lastDayOfMonth = DateTime(
        targetMonth.year,
        targetMonth.month + 1,
        0,
      ).day;
      final clampedDay = provider.focusedDate.day.clamp(1, lastDayOfMonth);
      provider.setFocusedDate(
        DateTime(targetMonth.year, targetMonth.month, clampedDay),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ScheduleProvider>();
    final l10n = AppLocalizations.of(context)!;
    final lang = Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);

    final focused = provider.focusedDate;
    final firstOfMonth = DateTime(focused.year, focused.month, 1);
    final monthTitle = DateFormat.yMMMM(lang).format(firstOfMonth);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              IconButton(
                onPressed: () => _animateBy(-1),
                icon: const Icon(Icons.chevron_left),
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: Text(
                  monthTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: provider.goToToday,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(l10n.today),
              ),
              IconButton(
                onPressed: () => _animateBy(1),
                icon: const Icon(Icons.chevron_right),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
        Expanded(
          child: PageView.builder(
            key: const Key('month_page_view'),
            controller: _pageController,
            onPageChanged: _onPageChanged,
            itemBuilder: (context, page) {
              return _buildMonthPage(
                context,
                provider: provider,
                firstOfMonth: _monthForPage(page),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMonthPage(
    BuildContext context, {
    required ScheduleProvider provider,
    required DateTime firstOfMonth,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final lang = Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final focused = provider.focusedDate;
    final now = provider.now;
    final gridStart = firstOfMonth.subtract(
      Duration(days: firstOfMonth.weekday - 1),
    );
    final days = List<DateTime>.generate(
      42,
      (i) => gridStart.add(Duration(days: i)),
    );

    final selectedDaySessions = provider.sessionsForDate(focused);
    final isDark = theme.brightness == Brightness.dark;
    final highlightColor = isDark
        ? AppTheme.upcomingHighlightDark
        : AppTheme.upcomingHighlightLight;

    return LayoutBuilder(
      builder: (context, pageConstraints) {
        final gridWidth = math.max(112.0, pageConstraints.maxWidth - 16.0);
        final cellWidth = gridWidth / 7.0;
        final naturalGridHeight = (cellWidth / 1.05) * 6.0;
        final maxGridHeight = math.max(
          120.0,
          math.min(pageConstraints.maxHeight * 0.58, naturalGridHeight),
        );
        final cellHeight = math.max(20.0, maxGridHeight / 6.0);
        final aspectRatio = cellWidth / cellHeight;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: List<Widget>.generate(7, (i) {
                  return Expanded(
                    child: Center(
                      child: Text(
                        IsoCalendar.shortWeekdayName(i + 1, lang),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  childAspectRatio: aspectRatio,
                ),
                itemCount: days.length,
                itemBuilder: (context, index) {
                  final day = days[index];
                  final isInMonth = day.month == firstOfMonth.month;
                  final isToday = _isSameDay(day, now);
                  final isSelected = _isSameDay(day, focused);
                  final daySessions = provider.sessionsForDate(day);

                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => provider.setFocusedDate(day),
                    child: Container(
                      margin: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: isSelected
                            ? scheme.primaryContainer
                            : Colors.transparent,
                        border: isToday
                            ? Border.all(color: scheme.primary, width: 1.5)
                            : null,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${day.day}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: (isToday || isSelected)
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: isSelected
                                    ? scheme.onPrimaryContainer
                                    : (isInMonth
                                          ? scheme.onSurface
                                          : scheme.onSurfaceVariant.withValues(
                                              alpha: 0.45,
                                            )),
                              ),
                            ),
                            if (daySessions.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: daySessions.take(3).map((s) {
                                  return Container(
                                    width: 5,
                                    height: 5,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: AppTheme.parseHexColor(
                                        s.effectiveColorHex,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 12),
            Expanded(
              child: selectedDaySessions.isEmpty
                  ? Center(
                      child: Text(
                        l10n.noClassesDay,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      itemCount: selectedDaySessions.length,
                      itemBuilder: (context, index) {
                        final s = selectedDaySessions[index];
                        final baseColor = AppTheme.parseHexColor(
                          s.effectiveColorHex,
                        );
                        final isUpcoming = s.isStartingWithinHour(now);
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: isUpcoming
                                  ? highlightColor
                                  : (s.isExam
                                        ? baseColor
                                        : scheme.outlineVariant),
                              width: isUpcoming ? 2.0 : (s.isExam ? 1.5 : 1.0),
                            ),
                          ),
                          child: ListTile(
                            onTap: widget.onSessionTap == null
                                ? null
                                : () => widget.onSessionTap!(s),
                            leading: Container(
                              width: 6,
                              height: 36,
                              decoration: BoxDecoration(
                                color: baseColor,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            title: Text(
                              s.displayTitle,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              s.room.trim().isNotEmpty
                                  ? '${s.startTime} - ${s.endTime} • ${s.room}'
                                  : '${s.startTime} - ${s.endTime}',
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
