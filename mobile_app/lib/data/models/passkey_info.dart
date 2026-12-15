class PasskeyInfo {
  final String id;
  final String credentialId;
  final String deviceName;
  final String deviceType;
  final bool backedUp;
  final DateTime? createdAt;
  final DateTime? lastUsedAt;

  const PasskeyInfo({
    required this.id,
    required this.credentialId,
    this.deviceName = 'Passkey',
    this.deviceType = 'multiDevice',
    this.backedUp = false,
    this.createdAt,
    this.lastUsedAt,
  });

  factory PasskeyInfo.fromJson(Map<String, dynamic> json) {
    final rawName = (json['device_name'] ?? json['deviceName'] ?? '')
        .toString()
        .trim();
    final rawType = (json['device_type'] ?? json['deviceType'] ?? '')
        .toString()
        .trim();
    final rawBackedUp = json['backed_up'] ?? json['backedUp'];
    final rawCreatedAt = json['created_at'] ?? json['createdAt'];
    final rawLastUsedAt = json['last_used_at'] ?? json['lastUsedAt'];

    return PasskeyInfo(
      id: (json['id'] ?? '').toString(),
      credentialId: (json['credential_id'] ?? json['credentialId'] ?? '')
          .toString(),
      deviceName: rawName.isNotEmpty ? rawName : 'Passkey',
      deviceType: rawType.isNotEmpty ? rawType : 'multiDevice',
      backedUp: rawBackedUp == true || rawBackedUp == 1,
      createdAt: rawCreatedAt != null && rawCreatedAt.toString().isNotEmpty
          ? DateTime.tryParse(rawCreatedAt.toString())
          : null,
      lastUsedAt: rawLastUsedAt != null && rawLastUsedAt.toString().isNotEmpty
          ? DateTime.tryParse(rawLastUsedAt.toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'credential_id': credentialId,
      'device_name': deviceName,
      'device_type': deviceType,
      'backed_up': backedUp,
      'created_at': createdAt?.toIso8601String(),
      'last_used_at': lastUsedAt?.toIso8601String(),
    };
  }
}
