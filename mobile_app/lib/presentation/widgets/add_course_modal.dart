import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/core/utils/iso_calendar.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';

class AddCourseModal extends StatefulWidget {
  const AddCourseModal({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const AddCourseModal(),
    );
  }

  @override
  State<AddCourseModal> createState() => _AddCourseModalState();
}

class _AddCourseModalState extends State<AddCourseModal> {
  final _formKey = GlobalKey<FormState>();
  final _subjectController = TextEditingController();
  final _roomController = TextEditingController();
  final _codeController = TextEditingController();
  final _groupController = TextEditingController();
  final _instructorController = TextEditingController();
  final _emailController = TextEditingController();
  final _creditsController = TextEditingController(text: '3.0');
  final _semesterController = TextEditingController();
  final _weeksController = TextEditingController();

  late int _isoWeekday;
  TimeOfDay _startTime = const TimeOfDay(hour: 7, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 9, minute: 0);
  Color _selectedColor = AppTheme.coursePalette.first;
  String? _timeError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final provider = context.read<ScheduleProvider>();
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
    _codeController.dispose();
    _groupController.dispose();
    _instructorController.dispose();
    _emailController.dispose();
    _creditsController.dispose();
    _semesterController.dispose();
    _weeksController.dispose();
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

    setState(() => _saving = true);
    try {
      final provider = context.read<ScheduleProvider>();
      final item = ScheduleItem(
        id: const Uuid().v4(),
        source: 'manual',
        semester: _semesterController.text.trim(),
        courseCode: _codeController.text.trim(),
        subjectName: _subjectController.text.trim(),
        room: _roomController.text.trim(),
        groupSection: _groupController.text.trim(),
        instructor: _instructorController.text.trim(),
        instructorEmail: _emailController.text.trim(),
        credits: credits,
        isoWeekday: _isoWeekday,
        startTime: _formatTime(_startTime),
        endTime: _formatTime(_endTime),
        specificWeeks: weeks,
        colorHex: AppTheme.colorToHex(_selectedColor),
        dirty: true,
        updatedAt: DateTime.now(),
      );
      await provider.addSchedule(item);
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
    final provider = context.watch<ScheduleProvider>();
    final usedHexes = provider.usedColorHexes();
    final freeColors = AppTheme.coursePalette
        .where((c) => !usedHexes.contains(AppTheme.colorToHex(c)))
        .toList();
    final allColorsUsed = freeColors.isEmpty;
    final displayedColors = allColorsUsed ? AppTheme.coursePalette : freeColors;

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
                  l10n.addCourse,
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
                    key: const Key('add_course_code_field'),
                    controller: _codeController,
                    decoration: InputDecoration(labelText: l10n.courseCode),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _groupController,
                    decoration: InputDecoration(labelText: l10n.groupSection),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _creditsController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: l10n.credits),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _instructorController,
                    decoration: InputDecoration(labelText: l10n.instructor),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _semesterController,
                    decoration: InputDecoration(labelText: l10n.semester),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('add_email_field'),
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(labelText: l10n.email),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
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
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontSize: 12,
                  ),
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
            const SizedBox(height: 14),
            Text(l10n.color, style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            if (allColorsUsed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  l10n.noUnusedColorsHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: displayedColors.map((c) {
                final hex = AppTheme.colorToHex(c);
                final isSelected = c.toARGB32() == _selectedColor.toARGB32();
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
                          ? Border.all(
                              color: theme.colorScheme.onSurface,
                              width: 3,
                            )
                          : null,
                    ),
                    child: isSelected
                        ? const Icon(Icons.check, color: Colors.white, size: 18)
                        : null,
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
