import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';

class CourseDetailModal extends StatelessWidget {
  final SessionInstance session;
  final ScaffoldMessengerState? scaffoldMessenger;

  static const List<int> leadTimeOptions = [15, 30, 45, 60, 90, 120];

  const CourseDetailModal({
    super.key,
    required this.session,
    this.scaffoldMessenger,
  });

  static Future<void> show(
    BuildContext context, {
    required SessionInstance session,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          CourseDetailModal(session: session, scaffoldMessenger: messenger),
    );
  }

  Future<void> _handleDelete(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final provider = context.read<ScheduleProvider>();
    final messenger = scaffoldMessenger ?? ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.areYouSure),
        content: Text(l10n.deleteSessionConfirm),
        actions: [
          TextButton(
            key: const Key('delete_confirm_no'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.no),
          ),
          FilledButton(
            key: const Key('delete_confirm_yes'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.yes),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final snapshot = await provider.deleteSessionWeek(
      session.schedule,
      session.week,
    );

    if (navigator.canPop()) {
      navigator.pop();
    }

    if (snapshot != null && messenger != null) {
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text(l10n.sessionDeleted),
          action: SnackBarAction(
            label: l10n.undo,
            onPressed: () {
              provider.undoDelete(snapshot);
            },
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final lang = Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final provider = context.watch<ScheduleProvider>();

    // Look up latest schedule item if updated in provider
    final liveItem = provider.schedules.cast<ScheduleItem?>().firstWhere(
      (item) => item?.id == session.schedule.id,
      orElse: () => session.schedule,
    )!;
    final pref = provider.prefForSchedule(liveItem);
    final baseColor = AppTheme.parseHexColor(liveItem.effectiveColorHex);
    final sortedWeeks = List<int>.from(liveItem.specificWeeks)..sort();

    final leadOptions = leadTimeOptions.contains(pref.leadMinutes)
        ? leadTimeOptions
        : ([...leadTimeOptions, pref.leadMinutes]..sort());

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                key: const Key('course_detail_close'),
                onPressed: () => Navigator.of(context).maybePop(),
                tooltip: l10n.close,
                icon: const Icon(Icons.close),
              ),
              if (!liveItem.isDemo)
                TextButton.icon(
                  key: const Key('course_detail_delete'),
                  onPressed: () => _handleDelete(context),
                  icon: Icon(Icons.delete_outline, color: scheme.error),
                  label: Text(
                    l10n.delete,
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 8,
                height: 44,
                margin: const EdgeInsets.only(top: 2, right: 12),
                decoration: BoxDecoration(
                  color: baseColor,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            liveItem.displayTitle,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (liveItem.isDemo) ...[
                          const SizedBox(width: 8),
                          Container(
                            key: const Key('course_detail_demo_badge'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Text(
                              'Demo',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSecondaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (liveItem.courseCode.trim().isNotEmpty)
                      Text(
                        liveItem.courseCode,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (liveItem.isExam) ...[
            _DetailRow(
              icon: Icons.assignment_outlined,
              label: l10n.examTypeLabel,
              value: _formatExamType(l10n, liveItem.examType),
            ),
            if (liveItem.exactDate != null &&
                liveItem.exactDate!.trim().isNotEmpty)
              _DetailRow(
                icon: Icons.event_outlined,
                label: l10n.examDateLabel,
                value: _formatExamDate(liveItem.exactDate!),
              ),
          ],
          _DetailRow(
            icon: Icons.access_time,
            label: l10n.timeLabel,
            value:
                '${IsoCalendar.weekdayName(liveItem.isoWeekday, lang)}, ${liveItem.startTime} - ${liveItem.endTime}',
          ),
          _DetailRow(
            icon: Icons.meeting_room_outlined,
            label: l10n.room,
            value: liveItem.room.trim().isNotEmpty ? liveItem.room : '-',
          ),
          if (liveItem.campus.trim().isNotEmpty)
            _DetailRow(
              icon: Icons.location_city_outlined,
              label: l10n.campus,
              value: liveItem.campus,
            ),
          _DetailRow(
            icon: Icons.group_outlined,
            label: l10n.groupSection,
            value: liveItem.groupSection.trim().isNotEmpty
                ? liveItem.groupSection
                : '-',
          ),
          _DetailRow(
            icon: Icons.person_outline,
            label: l10n.instructor,
            value: liveItem.instructor.trim().isNotEmpty
                ? liveItem.instructor
                : '-',
          ),
          _DetailRow(
            icon: Icons.school_outlined,
            label: l10n.credits,
            value: liveItem.credits.toString(),
          ),
          if (liveItem.semester.trim().isNotEmpty)
            _DetailRow(
              icon: Icons.date_range_outlined,
              label: l10n.semester,
              value: liveItem.semester,
            ),
          _DetailRow(
            icon: Icons.calendar_view_week_outlined,
            label: l10n.weeksLabel,
            value: '${session.week} (${sortedWeeks.join(', ')})',
          ),
          if (!liveItem.isDemo) ...[
            const Divider(height: 24),
            SwitchListTile(
              key: const Key('subject_reminder_switch'),
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.alarm_outlined),
              title: Text(l10n.alarmReminder),
              value: pref.enabled,
              onChanged: (enabled) {
                provider.toggleSubjectReminder(
                  liveItem.subjectKey,
                  enabled,
                  pref.leadMinutes,
                );
              },
            ),
            if (pref.enabled) ...[
              const SizedBox(height: 8),
              Text(
                l10n.alarmLeadTime,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: leadOptions.map((minutes) {
                  final selected = pref.leadMinutes == minutes;
                  return ChoiceChip(
                    label: Text(l10n.minutesBefore(minutes)),
                    selected: selected,
                    onSelected: (_) {
                      provider.toggleSubjectReminder(
                        liveItem.subjectKey,
                        true,
                        minutes,
                      );
                    },
                  );
                }).toList(),
              ),
            ],
          ],
        ],
      ),
    );
  }

  static String _formatExamType(AppLocalizations l10n, String? rawType) {
    final code = (rawType ?? '').trim().toUpperCase();
    if (code == 'GK') return l10n.examMidterm;
    if (code == 'CK') return l10n.examFinal;
    return code.isEmpty ? '-' : code;
  }

  static String _formatExamDate(String rawDate) {
    final parsed = DateTime.tryParse(rawDate.trim());
    if (parsed == null) return rawDate;
    return IsoCalendar.formatDateDdMmYyyy(parsed);
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
