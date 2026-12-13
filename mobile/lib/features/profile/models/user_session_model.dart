class UserSessionModel {
  final String id;
  final String deviceInfo;
  final String? ipAddress;
  final DateTime createdAt;
  final DateTime lastActiveAt;
  final bool isCurrent;

  UserSessionModel({
    required this.id,
    required this.deviceInfo,
    this.ipAddress,
    required this.createdAt,
    required this.lastActiveAt,
    this.isCurrent = false,
  });

  String get deviceName {
    final trimmed = deviceInfo.trim();
    return trimmed.isNotEmpty ? trimmed : 'Mobile Session';
  }

  String get deviceType {
    final lower = deviceName.toLowerCase();
    if (lower.contains('android') ||
        lower.contains('pixel') ||
        lower.contains('samsung') ||
        lower.contains('oneplus') ||
        lower.contains('xiaomi') ||
        lower.contains('mobile') ||
        lower.contains('flutter')) {
      return 'Mobile';
    }
    if (lower.contains('ipad') || lower.contains('tablet')) {
      return 'Tablet';
    }
    if (lower.contains('chrome') ||
        lower.contains('safari') ||
        lower.contains('firefox') ||
        lower.contains('edge') ||
        lower.contains('web') ||
        lower.contains('macos') ||
        lower.contains('windows')) {
      return 'Web / Desktop';
    }
    return 'App Session';
  }

  factory UserSessionModel.fromJson(Map<String, dynamic> json) {
    return UserSessionModel(
      id: json['id'] as String? ?? '',
      deviceInfo: json['deviceInfo'] as String? ?? 'Mobile Session',
      ipAddress: json['ipAddress'] as String?,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      lastActiveAt: json['lastActiveAt'] != null
          ? DateTime.tryParse(json['lastActiveAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      isCurrent: json['isCurrent'] as bool? ?? false,
    );
  }
}
