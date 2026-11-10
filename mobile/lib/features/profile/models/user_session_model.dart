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
