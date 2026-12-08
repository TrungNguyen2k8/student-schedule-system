class SubjectReminderPref {
  final String subjectKey;
  final bool enabled;
  final int leadMinutes;
  final DateTime updatedAt;

  const SubjectReminderPref({
    required this.subjectKey,
    this.enabled = true,
    this.leadMinutes = 60,
    required this.updatedAt,
  });

  SubjectReminderPref copyWith({
    String? subjectKey,
    bool? enabled,
    int? leadMinutes,
    DateTime? updatedAt,
  }) {
    return SubjectReminderPref(
      subjectKey: subjectKey ?? this.subjectKey,
      enabled: enabled ?? this.enabled,
      leadMinutes: leadMinutes ?? this.leadMinutes,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory SubjectReminderPref.fromDbRow(Map<String, Object?> row) {
    return SubjectReminderPref(
      subjectKey: (row['subject_key'] ?? '').toString(),
      enabled: ((row['enabled'] as int?) ?? 1) == 1,
      leadMinutes: (row['lead_minutes'] as int?) ?? 60,
      updatedAt:
          DateTime.tryParse((row['updated_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }

  Map<String, Object?> toDbRow(String userEmail) {
    return {
      'user_email': userEmail.trim().toLowerCase(),
      'subject_key': subjectKey,
      'enabled': enabled ? 1 : 0,
      'lead_minutes': leadMinutes,
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}
