class UserSession {
  final int id;
  final String email;
  final String username;
  final String fullName;
  final String avatarUrl;
  final String authProvider;
  final String role;
  final bool hasHcmutLinked;
  final String? hcmutUsername;
  final String? hcmutSemester;
  final int scheduleVersion;
  final DateTime? lastSyncAt;
  final String token;
  final bool isOffline;

  const UserSession({
    required this.id,
    required this.email,
    required this.username,
    this.fullName = '',
    this.avatarUrl = '',
    this.authProvider = 'sso',
    this.role = 'student',
    this.hasHcmutLinked = false,
    this.hcmutUsername,
    this.hcmutSemester,
    this.scheduleVersion = 1,
    this.lastSyncAt,
    this.token = '',
    this.isOffline = false,
  });

  String get displayName =>
      fullName.trim().isNotEmpty ? fullName.trim() : username;

  bool get canChangePassword => authProvider == 'sso';

  UserSession copyWith({
    int? id,
    String? email,
    String? username,
    String? fullName,
    String? avatarUrl,
    String? authProvider,
    String? role,
    bool? hasHcmutLinked,
    String? hcmutUsername,
    bool clearHcmutUsername = false,
    String? hcmutSemester,
    bool clearHcmutSemester = false,
    int? scheduleVersion,
    DateTime? lastSyncAt,
    String? token,
    bool? isOffline,
  }) {
    return UserSession(
      id: id ?? this.id,
      email: email ?? this.email,
      username: username ?? this.username,
      fullName: fullName ?? this.fullName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      authProvider: authProvider ?? this.authProvider,
      role: role ?? this.role,
      hasHcmutLinked: hasHcmutLinked ?? this.hasHcmutLinked,
      hcmutUsername: clearHcmutUsername
          ? null
          : (hcmutUsername ?? this.hcmutUsername),
      hcmutSemester: clearHcmutSemester
          ? null
          : (hcmutSemester ?? this.hcmutSemester),
      scheduleVersion: scheduleVersion ?? this.scheduleVersion,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      token: token ?? this.token,
      isOffline: isOffline ?? this.isOffline,
    );
  }

  factory UserSession.fromJson(
    Map<String, dynamic> json, {
    String? token,
    bool? isOffline,
  }) {
    final rawProvider = (json['auth_provider'] ?? '').toString().trim();
    return UserSession(
      id: (json['id'] as int?) ?? 0,
      email: (json['email'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      fullName: (json['full_name'] ?? '').toString(),
      avatarUrl: (json['avatar_url'] ?? '').toString(),
      authProvider: rawProvider.isNotEmpty ? rawProvider : 'sso',
      role: (json['role'] ?? 'student').toString(),
      hasHcmutLinked: json['has_hcmut_linked'] == true,
      hcmutUsername: json['hcmut_username']?.toString(),
      hcmutSemester: json['hcmut_semester']?.toString(),
      scheduleVersion: (json['schedule_version'] as int?) ?? 1,
      lastSyncAt: json['last_sync_at'] != null
          ? DateTime.tryParse(json['last_sync_at'].toString())
          : null,
      token: token ?? (json['token'] ?? '').toString(),
      isOffline: isOffline ?? (json['is_offline'] == true),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'username': username,
      'full_name': fullName,
      'avatar_url': avatarUrl,
      'auth_provider': authProvider,
      'role': role,
      'has_hcmut_linked': hasHcmutLinked,
      'hcmut_username': hcmutUsername,
      'hcmut_semester': hcmutSemester,
      'schedule_version': scheduleVersion,
      'last_sync_at': lastSyncAt?.toIso8601String(),
      'token': token,
      'is_offline': isOffline,
    };
  }
}
