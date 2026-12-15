import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';

class EditSubjectModal extends StatefulWidget {
  final ScheduleItem item;

  const EditSubjectModal({super.key, required this.item});

  static Future<void> show(BuildContext context, {required ScheduleItem item}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => EditSubjectModal(item: item),
    );
  }

  @override
  State<EditSubjectModal> createState() => _EditSubjectModalState();
}

class _EditSubjectModalState extends State<EditSubjectModal> {
  static const List<int> leadTimeOptions = [15, 30, 45, 60, 90, 120];
  static const List<int> escalationOptions = [5, 10, 15, 20, 30];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _instructorController;
  late final TextEditingController _emailController;
  late final TextEditingController _escalationController;

  late String _selectedColorHex;
  late bool _reminderEnabled;
  late int _leadMinutes;
  late int _escalationMinutes;
  late bool _examGuardEnabled;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final provider = context.read<ScheduleProvider>();
    final pref = provider.prefForSchedule(widget.item);

    _instructorController = TextEditingController(
      text: pref.instructor ?? widget.item.instructor,
    );
    _emailController = TextEditingController(
      text: pref.instructorEmail ?? widget.item.instructorEmail,
    );

    final rawColor = (pref.colorHex != null && pref.colorHex!.trim().isNotEmpty)
        ? pref.colorHex!
        : widget.item.colorHex;
    _selectedColorHex = AppTheme.normalizeHex(rawColor);

    _reminderEnabled = pref.enabled;
    _leadMinutes = pref.leadMinutes;
    _escalationMinutes = pref.escalationDelayMinutes.clamp(1, 120);
    _escalationController = TextEditingController(text: '$_escalationMinutes');
    _examGuardEnabled = pref.examGuardEnabled;
  }

  @override
  void dispose() {
    _instructorController.dispose();
    _emailController.dispose();
    _escalationController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final effectiveEscalation = _reminderEnabled
        ? (int.tryParse(_escalationController.text.trim()) ??
                _escalationMinutes)
            .clamp(1, 120)
        : _escalationMinutes.clamp(1, 120);

    setState(() => _saving = true);
    try {
      final provider = context.read<ScheduleProvider>();
      await provider.updateSubjectSettings(
        referenceItem: widget.item,
        instructor:
            widget.item.isExam ? null : _instructorController.text.trim(),
        instructorEmail:
            widget.item.isExam ? null : _emailController.text.trim(),
        colorHex: widget.item.isExam ? null : _selectedColorHex,
        reminderEnabled: _reminderEnabled,
        reminderLeadMinutes: _leadMinutes,
        escalationDelayMinutes: effectiveEscalation,
        examGuardEnabled: widget.item.isExam ? _examGuardEnabled : null,
      );
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final provider = context.watch<ScheduleProvider>();

    final leadOptions = leadTimeOptions.contains(_leadMinutes)
        ? leadTimeOptions
        : ([...leadTimeOptions, _leadMinutes]..sort());

    final usedHexes = provider.usedColorHexes(
      excludeSubjectKey: widget.item.subjectKey,
    );
    final freeColors = AppTheme.coursePalette
        .where((c) => !usedHexes.contains(AppTheme.colorToHex(c)))
        .toList();
    final allColorsUsed = freeColors.isEmpty;
    final displayedColors = allColorsUsed
        ? List<Color>.from(AppTheme.coursePalette)
        : AppTheme.coursePalette.where((c) {
            final hex = AppTheme.colorToHex(c);
            return !usedHexes.contains(hex) || hex == _selectedColorHex;
          }).toList();

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  key: const Key('edit_subject_close'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  tooltip: l10n.close,
                  icon: const Icon(Icons.close),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.editSubjectTitle,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        l10n.editAppliesAllSessions,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('edit_subject_save'),
                  onPressed: _saving ? null : _save,
                  child: Text(l10n.save),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (!widget.item.isExam) ...[
              TextFormField(
                key: const Key('edit_subject_instructor'),
                controller: _instructorController,
                decoration: InputDecoration(labelText: l10n.instructor),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('edit_subject_email'),
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(labelText: l10n.email),
              ),
              const SizedBox(height: 16),
              Text(l10n.color, style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              if (allColorsUsed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l10n.noUnusedColorsHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: displayedColors.map((c) {
                  final hex = AppTheme.colorToHex(c);
                  final isSelected = hex == _selectedColorHex;
                  return GestureDetector(
                    key: Key('edit_color_$hex'),
                    onTap: () => setState(() => _selectedColorHex = hex),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: isSelected
                            ? Border.all(color: scheme.onSurface, width: 3)
                            : null,
                      ),
                      child: isSelected
                          ? const Icon(
                              Icons.check,
                              color: Colors.white,
                              size: 18,
                            )
                          : null,
                    ),
                  );
                }).toList(),
              ),
              const Divider(height: 28),
            ],
            SwitchListTile(
              key: const Key('edit_subject_reminder_switch'),
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.alarm_outlined),
              title: Text(l10n.alarmReminder),
              value: _reminderEnabled,
              onChanged: (enabled) {
                setState(() => _reminderEnabled = enabled);
              },
            ),
            if (_reminderEnabled) ...[
              const SizedBox(height: 10),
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
                  final selected = _leadMinutes == minutes;
                  return ChoiceChip(
                    label: Text(l10n.minutesBefore(minutes)),
                    selected: selected,
                    onSelected: (_) {
                      setState(() => _leadMinutes = minutes);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Text(
                l10n.alarmEscalationDelay,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: escalationOptions.map((minutes) {
                  final selected = _escalationMinutes == minutes;
                  return ChoiceChip(
                    label: Text(l10n.minutesShort(minutes)),
                    selected: selected,
                    onSelected: (_) {
                      setState(() {
                        _escalationMinutes = minutes;
                        _escalationController.text = '$minutes';
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('edit_escalation_custom_field'),
                controller: _escalationController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: l10n.customMinutesLabel),
                onChanged: (value) {
                  final parsed = int.tryParse(value.trim());
                  if (parsed != null && parsed >= 1 && parsed <= 120) {
                    setState(() => _escalationMinutes = parsed);
                  }
                },
                validator: (value) {
                  if (!_reminderEnabled) return null;
                  final parsed = int.tryParse((value ?? '').trim());
                  if (parsed == null || parsed < 1 || parsed > 120) {
                    return l10n.invalidMinutesRange;
                  }
                  return null;
                },
              ),
            ],
            if (widget.item.isExam) ...[
              const Divider(height: 24),
              SwitchListTile(
                key: const Key('edit_exam_guard_switch'),
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.phonelink_lock_outlined),
                title: Text(l10n.examGuardTitle),
                subtitle: Text(l10n.examGuardSubtitle),
                value: _examGuardEnabled,
                onChanged: (enabled) =>
                    setState(() => _examGuardEnabled = enabled),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
