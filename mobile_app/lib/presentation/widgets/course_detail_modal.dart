import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/widgets/add_course_modal.dart';
import 'package:student_schedule_app/presentation/widgets/edit_subject_modal.dart';

class CourseDetailModal extends StatelessWidget {
  final SessionInstance session;
  final ScaffoldMessengerState? scaffoldMessenger;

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

    final live = provider.schedules.cast<ScheduleItem?>().firstWhere(
          (item) => item?.id == session.schedule.id,
          orElse: () => session.schedule,
        )!;
    final weekToDelete = live.specificWeeks.contains(session.week)
        ? session.week
        : (live.specificWeeks.isNotEmpty
            ? live.specificWeeks.first
            : session.week);

    final snapshot = await provider.deleteSessionWeek(
      live,
      weekToDelete,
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
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      key: const Key('course_detail_edit'),
                      onPressed: () => liveItem.source == 'manual'
                          ? AddCourseModal.show(context, initialItem: liveItem)
                          : EditSubjectModal.show(context, item: liveItem),
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(l10n.edit),
                    ),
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
          Container(
            key: const Key('course_detail_room_section'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: baseColor.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: baseColor.withValues(alpha: 0.30)),
            ),
            child: Row(
              children: [
                Icon(Icons.meeting_room_outlined, color: baseColor, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.room,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        liveItem.room.trim().isNotEmpty ? liveItem.room : '-',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(key: Key('course_detail_room_divider'), height: 24),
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
            value: (liveItem.isExam && liveItem.periodRange.contains('+ 15'))
                ? '${IsoCalendar.weekdayName(liveItem.isoWeekday, lang)}, ${liveItem.startTime} - ${liveItem.endTime} (${l10n.examPrepIncludedNote})'
                : '${IsoCalendar.weekdayName(liveItem.isoWeekday, lang)}, ${liveItem.startTime} - ${liveItem.endTime}',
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
          if (!liveItem.isDemo && !liveItem.isExam) ...[
            _DetailRow(
              icon: Icons.person_outline,
              label: l10n.instructor,
              value: liveItem.instructor.trim().isNotEmpty
                  ? liveItem.instructor
                  : '-',
              copyValue: liveItem.instructor.trim().isNotEmpty
                  ? liveItem.instructor.trim()
                  : null,
              copyButtonKey: const Key('copy_instructor_button'),
              scaffoldMessenger: scaffoldMessenger,
            ),
            _DetailRow(
              icon: Icons.email_outlined,
              label: l10n.email,
              value: liveItem.instructorEmail.trim().isNotEmpty
                  ? liveItem.instructorEmail
                  : '-',
              copyValue: liveItem.instructorEmail.trim().isNotEmpty
                  ? liveItem.instructorEmail.trim()
                  : null,
              copyButtonKey: const Key('copy_email_button'),
              scaffoldMessenger: scaffoldMessenger,
            ),
          ],
          _DetailRow(
            icon: Icons.school_outlined,
            label: l10n.credits,
            value: provider.effectiveCreditsFor(liveItem).toString(),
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
            value: liveItem.isExam
                ? '${session.week}'
                : (sortedWeeks.isNotEmpty
                    ? sortedWeeks.join(', ')
                    : '${session.week}'),
          ),
          if (!liveItem.isDemo) ...[
            const Divider(height: 24),
            _DetailRow(
              key: const Key('course_detail_reminder_summary'),
              icon: Icons.alarm_outlined,
              label: l10n.alarmReminder,
              value: pref.enabled
                  ? l10n.reminderSummaryOn(
                      pref.leadMinutes,
                      pref.escalationDelayMinutes,
                    )
                  : l10n.reminderSummaryOff,
            ),
            if (liveItem.isExam)
              _DetailRow(
                key: const Key('course_detail_exam_guard_summary'),
                icon: Icons.phonelink_lock_outlined,
                label: l10n.examGuardTitle,
                value: pref.examGuardEnabled
                    ? l10n.examGuardSummaryOn
                    : l10n.examGuardSummaryOff,
              ),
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
  final String? copyValue;
  final Key? copyButtonKey;
  final ScaffoldMessengerState? scaffoldMessenger;

  const _DetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.copyValue,
    this.copyButtonKey,
    this.scaffoldMessenger,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final trimmedCopy = copyValue?.trim();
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
          if (trimmedCopy != null && trimmedCopy.isNotEmpty) ...[
            const SizedBox(width: 4),
            _CopyValueButton(
              key: copyButtonKey,
              value: trimmedCopy,
              scaffoldMessenger: scaffoldMessenger,
            ),
          ],
        ],
      ),
    );
  }
}

class _CopyValueButton extends StatefulWidget {
  final String value;
  final ScaffoldMessengerState? scaffoldMessenger;

  const _CopyValueButton({
    super.key,
    required this.value,
    this.scaffoldMessenger,
  });

  @override
  State<_CopyValueButton> createState() => _CopyValueButtonState();
}

class _CopyValueButtonState extends State<_CopyValueButton> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.value));
    if (!mounted) return;
    _resetTimer?.cancel();
    setState(() => _copied = true);
    _resetTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });

    final l10n = AppLocalizations.of(context)!;
    final messenger =
        widget.scaffoldMessenger ?? ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(l10n.copiedToClipboard),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      onPressed: _copy,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: EdgeInsets.zero,
      iconSize: 18,
      tooltip: MaterialLocalizations.of(context).copyButtonLabel,
      icon: Icon(
        _copied ? Icons.check_rounded : Icons.copy_rounded,
        color: _copied ? scheme.primary : scheme.onSurfaceVariant,
      ),
    );
  }
}
