import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';

class AddCourseModal extends StatefulWidget {
  final ScheduleItem? initialItem;

  const AddCourseModal({super.key, this.initialItem});

  static Future<void> show(
    BuildContext context, {
    ScheduleItem? initialItem,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AddCourseModal(initialItem: initialItem),
    );
  }

  @override
  State<AddCourseModal> createState() => _AddCourseModalState();
}

class _AddCourseModalState extends State<AddCourseModal> {
  static const List<int> leadTimeOptions = [15, 30, 45, 60, 90, 120];
  static const List<int> escalationOptions = [5, 10, 15, 20, 30];

  final _formKey = GlobalKey<FormState>();
  final _subjectController = TextEditingController();
  final _roomController = TextEditingController();
  final _campusController = TextEditingController();
  final _codeController = TextEditingController();
  final _groupController = TextEditingController();
  final _instructorController = TextEditingController();
  final _emailController = TextEditingController();
  final _creditsController = TextEditingController(text: '3.0');
  final _semesterController = TextEditingController();
  final _weeksController = TextEditingController();
  late final TextEditingController _escalationController;

  late int _isoWeekday;
  TimeOfDay _startTime = const TimeOfDay(hour: 7, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 9, minute: 0);
  Color _selectedColor = AppTheme.coursePalette.first;
  late bool _reminderEnabled;
  late int _leadMinutes;
  late int _escalationMinutes;
  late bool _examGuardEnabled;
  String? _timeError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final provider = context.read<ScheduleProvider>();
    final item = widget.initialItem;

    if (item != null) {
      final pref = provider.prefForSchedule(item);
      _subjectController.text = item.subjectName;
      _roomController.text = item.room;
      _campusController.text = item.campus;
      _codeController.text = item.courseCode;
      _groupController.text = item.groupSection;
      _creditsController.text = item.credits.toString();
      _instructorController.text = item.instructor;
      _emailController.text = item.instructorEmail;
      _semesterController.text = item.semester;
      _isoWeekday = item.isoWeekday.clamp(1, 7);
      _startTime = _parseTime(
        item.startTime,
        const TimeOfDay(hour: 7, minute: 0),
      );
      _endTime = _parseTime(item.endTime, const TimeOfDay(hour: 9, minute: 0));
      _weeksController.text = item.specificWeeks.join(', ');
      _selectedColor = AppTheme.parseHexColor(item.effectiveColorHex);

      _reminderEnabled = pref.enabled;
      _leadMinutes = pref.leadMinutes;
      _escalationMinutes = pref.escalationDelayMinutes.clamp(1, 120);
      _escalationController = TextEditingController(
        text: '$_escalationMinutes',
      );
      _examGuardEnabled = pref.examGuardEnabled;
    } else {
      final focused = provider.focusedDate;
      final isoDate = IsoCalendar.toIsoWeekDate(focused);
      _isoWeekday = isoDate.isoWeekday;
      _weeksController.text = '${isoDate.isoWeek}';
      _semesterController.text = _defaultSemesterFor(isoDate);
      final usedHexes = provider.usedColorHexes();
      final freeColors = AppTheme.coursePalette
          .where((c) => !usedHexes.contains(AppTheme.colorToHex(c)))
          .toList();
      _selectedColor = freeColors.isNotEmpty
          ? freeColors.first
          : AppTheme.coursePalette.first;

      _reminderEnabled = true;
      _leadMinutes = 60;
      _escalationMinutes = 10;
      _escalationController = TextEditingController(text: '10');
      _examGuardEnabled = true;
    }
  }

  TimeOfDay _parseTime(String raw, TimeOfDay fallback) {
    final parts = raw.trim().split(':');
    if (parts.length != 2) return fallback;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return fallback;
    }
    return TimeOfDay(hour: h, minute: m);
  }

  String _defaultSemesterFor(IsoWeekDate wd) {
    if (wd.isoWeek >= 34) {
      return '${wd.isoYear}1';
    }
    if (wd.isoWeek < 20) {
      return '${wd.isoYear - 1}1';
    }
    return '${wd.isoYear - 1}2';
  }

  @override
  void dispose() {
    _subjectController.dispose();
    _roomController.dispose();
    _campusController.dispose();
    _codeController.dispose();
    _groupController.dispose();
    _instructorController.dispose();
    _emailController.dispose();
    _creditsController.dispose();
    _semesterController.dispose();
    _weeksController.dispose();
    _escalationController.dispose();
    super.dispose();
  }

  String _formatTime(TimeOfDay t) {
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  int _toMinutes(TimeOfDay t) => t.hour * 60 + t.minute;

  List<int>? _parseWeeks(String raw) {
    final tokens = raw
        .split(RegExp(r'[,|\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return null;
    final weeks = <int>{};
    for (final tok in tokens) {
      final w = int.tryParse(tok);
      if (w == null || w < 1 || w > 53) return null;
      weeks.add(w);
    }
    final sorted = weeks.toList()..sort();
    return sorted;
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _startTime,
    );
    if (picked != null && mounted) {
      setState(() {
        _startTime = picked;
        _timeError = null;
      });
    }
  }

  Future<void> _pickEndTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _endTime,
    );
    if (picked != null && mounted) {
      setState(() {
        _endTime = picked;
        _timeError = null;
      });
    }
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final validForm = _formKey.currentState!.validate();
    final validTime = _toMinutes(_endTime) > _toMinutes(_startTime);
    if (!validTime) {
      setState(() => _timeError = l10n.invalidTimeRange);
    } else {
      setState(() => _timeError = null);
    }
    if (!validForm || !validTime) return;

    final weeks = _parseWeeks(_weeksController.text)!;
    final credits = double.tryParse(_creditsController.text.trim()) ?? 0.0;
    final effectiveEscalation = _reminderEnabled
        ? (int.tryParse(_escalationController.text.trim()) ??
                _escalationMinutes)
            .clamp(1, 120)
        : _escalationMinutes.clamp(1, 120);

    setState(() => _saving = true);
    try {
      final provider = context.read<ScheduleProvider>();
      final editingItem = widget.initialItem;
      if (editingItem != null) {
        final updated = editingItem.copyWith(
          semester: _semesterController.text.trim(),
          courseCode: _codeController.text.trim(),
          subjectName: _subjectController.text.trim(),
          room: _roomController.text.trim(),
          campus: _campusController.text.trim(),
          groupSection: _groupController.text.trim(),
          instructor:
              editingItem.isExam ? null : _instructorController.text.trim(),
          instructorEmail:
              editingItem.isExam ? null : _emailController.text.trim(),
          credits: credits,
          isoWeekday: _isoWeekday,
          startTime: _formatTime(_startTime),
          endTime: _formatTime(_endTime),
          specificWeeks: weeks,
          colorHex: editingItem.isExam
              ? AppTheme.examColorHex
              : AppTheme.colorToHex(_selectedColor),
          reminderEnabled: _reminderEnabled,
          reminderLeadMinutes: _leadMinutes,
          reminderEscalationMinutes: effectiveEscalation,
          dirty: true,
          updatedAt: DateTime.now(),
        );
        await provider.updateManualSchedule(
          updated,
          examGuardEnabled: editingItem.isExam ? _examGuardEnabled : null,
        );
      } else {
        final item = ScheduleItem(
          id: const Uuid().v4(),
          source: 'manual',
          semester: _semesterController.text.trim(),
          courseCode: _codeController.text.trim(),
          subjectName: _subjectController.text.trim(),
          room: _roomController.text.trim(),
          campus: _campusController.text.trim(),
          groupSection: _groupController.text.trim(),
          instructor: _instructorController.text.trim(),
          instructorEmail: _emailController.text.trim(),
          credits: credits,
          isoWeekday: _isoWeekday,
          startTime: _formatTime(_startTime),
          endTime: _formatTime(_endTime),
          specificWeeks: weeks,
          colorHex: AppTheme.colorToHex(_selectedColor),
          reminderEnabled: _reminderEnabled,
          reminderLeadMinutes: _leadMinutes,
          reminderEscalationMinutes: effectiveEscalation,
          dirty: true,
          updatedAt: DateTime.now(),
        );
        await provider.addSchedule(item);
      }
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
    final lang = Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final provider = context.watch<ScheduleProvider>();

    final editingItem = widget.initialItem;
    final isEditing = editingItem != null;
    final isExam = editingItem?.isExam ?? false;

    final leadOptions = leadTimeOptions.contains(_leadMinutes)
        ? leadTimeOptions
        : ([...leadTimeOptions, _leadMinutes]..sort());

    final usedHexes = provider.usedColorHexes(
      excludeSubjectKey: editingItem?.subjectKey,
    );
    final freeColors = AppTheme.coursePalette
        .where((c) => !usedHexes.contains(AppTheme.colorToHex(c)))
        .toList();
    final allColorsUsed = freeColors.isEmpty;
    final selectedHex = AppTheme.colorToHex(_selectedColor);
    final displayedColors = allColorsUsed
        ? List<Color>.from(AppTheme.coursePalette)
        : AppTheme.coursePalette.where((c) {
            final hex = AppTheme.colorToHex(c);
            return !usedHexes.contains(hex) ||
                (isEditing && hex == selectedHex);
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
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  tooltip: l10n.close,
                  icon: const Icon(Icons.close),
                ),
                Text(
                  isEditing ? l10n.editSubjectTitle : l10n.addCourse,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                FilledButton(
                  key: const Key('add_course_save_button'),
                  onPressed: _saving ? null : _submit,
                  child: Text(l10n.save),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('add_subject_name_field'),
              controller: _subjectController,
              decoration: InputDecoration(labelText: l10n.subjectName),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? l10n.requiredField : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: const Key('add_room_field'),
                    controller: _roomController,
                    decoration: InputDecoration(labelText: l10n.room),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    key: const Key('add_campus_field'),
                    controller: _campusController,
                    decoration: InputDecoration(labelText: l10n.campus),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: const Key('add_course_code_field'),
                    controller: _codeController,
                    decoration: InputDecoration(labelText: l10n.courseCode),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    key: const Key('add_group_field'),
                    controller: _groupController,
                    decoration: InputDecoration(labelText: l10n.groupSection),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: const Key('add_credits_field'),
                    controller: _creditsController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: l10n.credits),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    key: const Key('add_semester_field'),
                    controller: _semesterController,
                    decoration: InputDecoration(labelText: l10n.semester),
                  ),
                ),
              ],
            ),
            if (!isExam) ...[
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('add_instructor_field'),
                controller: _instructorController,
                decoration: InputDecoration(labelText: l10n.instructor),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('add_email_field'),
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(labelText: l10n.email),
              ),
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: const Key('add_weekday_field'),
              initialValue: _isoWeekday,
              decoration: InputDecoration(labelText: l10n.dayOfWeek),
              items: List<DropdownMenuItem<int>>.generate(7, (i) {
                final day = i + 1;
                return DropdownMenuItem<int>(
                  value: day,
                  child: Text(IsoCalendar.weekdayName(day, lang)),
                );
              }),
              onChanged: (val) {
                if (val != null) {
                  setState(() => _isoWeekday = val);
                }
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('add_start_time_button'),
                    onPressed: _pickStartTime,
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      '${l10n.startTime}: ${_formatTime(_startTime)}',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('add_end_time_button'),
                    onPressed: _pickEndTime,
                    icon: const Icon(Icons.schedule),
                    label: Text('${l10n.endTime}: ${_formatTime(_endTime)}'),
                  ),
                ),
              ],
            ),
            if (_timeError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _timeError!,
                  style: TextStyle(color: scheme.error, fontSize: 12),
                ),
              ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('add_weeks_field'),
              controller: _weeksController,
              decoration: InputDecoration(
                labelText: l10n.specificWeeks,
                hintText: '35,36,37',
              ),
              validator: (v) {
                if (v == null || _parseWeeks(v) == null) {
                  return l10n.invalidWeeks;
                }
                return null;
              },
            ),
            if (!isExam) ...[
              const SizedBox(height: 14),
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
                  final isSelected = hex == selectedHex;
                  return GestureDetector(
                    key: Key('add_color_$hex'),
                    onTap: () => setState(() => _selectedColor = c),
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
            ],
            const Divider(height: 28),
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
            if (isExam) ...[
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
