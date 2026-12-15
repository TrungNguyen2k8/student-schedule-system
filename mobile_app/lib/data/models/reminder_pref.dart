class SubjectReminderPref {
  final String subjectKey;
  final bool enabled;
  final int leadMinutes;
  final int escalationDelayMinutes;
  final bool examGuardEnabled;
  final String? instructor;
  final String? instructorEmail;
  final String? colorHex;
  final DateTime updatedAt;

  const SubjectReminderPref({
    required this.subjectKey,
    this.enabled = true,
    this.leadMinutes = 60,
    this.escalationDelayMinutes = 10,
    this.examGuardEnabled = true,
    this.instructor,
    this.instructorEmail,
    this.colorHex,
    required this.updatedAt,
  });

  SubjectReminderPref copyWith({
    String? subjectKey,
    bool? enabled,
    int? leadMinutes,
    int? escalationDelayMinutes,
    bool? examGuardEnabled,
    String? instructor,
    bool clearInstructor = false,
    String? instructorEmail,
    bool clearInstructorEmail = false,
    String? colorHex,
    bool clearColorHex = false,
    DateTime? updatedAt,
  }) {
    return SubjectReminderPref(
      subjectKey: subjectKey ?? this.subjectKey,
      enabled: enabled ?? this.enabled,
      leadMinutes: leadMinutes ?? this.leadMinutes,
      escalationDelayMinutes:
          escalationDelayMinutes ?? this.escalationDelayMinutes,
      examGuardEnabled: examGuardEnabled ?? this.examGuardEnabled,
      instructor: clearInstructor ? null : (instructor ?? this.instructor),
      instructorEmail: clearInstructorEmail
          ? null
          : (instructorEmail ?? this.instructorEmail),
      colorHex: clearColorHex ? null : (colorHex ?? this.colorHex),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory SubjectReminderPref.fromDbRow(Map<String, Object?> row) {
    final rawEscalation = (row['escalation_delay_minutes'] as int?) ?? 10;
    return SubjectReminderPref(
      subjectKey: (row['subject_key'] ?? '').toString(),
      enabled: ((row['enabled'] as int?) ?? 1) == 1,
      leadMinutes: (row['lead_minutes'] as int?) ?? 60,
      escalationDelayMinutes: rawEscalation < 1 ? 1 : rawEscalation,
      examGuardEnabled: ((row['exam_guard_enabled'] as int?) ?? 1) == 1,
      instructor: row['instructor']?.toString(),
      instructorEmail: row['instructor_email']?.toString(),
      colorHex: row['color_hex']?.toString(),
      updatedAt: DateTime.tryParse((row['updated_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }

  Map<String, Object?> toDbRow(String userEmail) {
    return {
      'user_email': userEmail.trim().toLowerCase(),
      'subject_key': subjectKey,
      'enabled': enabled ? 1 : 0,
      'lead_minutes': leadMinutes,
      'escalation_delay_minutes': escalationDelayMinutes,
      'exam_guard_enabled': examGuardEnabled ? 1 : 0,
      'instructor': instructor,
      'instructor_email': instructorEmail,
      'color_hex': colorHex,
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}
