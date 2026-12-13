class UserLoginHistoryModel {
  final String id;
  final bool success;
  final String? failureReason;
  final String? ipAddress;
  final String? userAgent;
  final DateTime createdAt;

  const UserLoginHistoryModel({
    required this.id,
    required this.success,
    this.failureReason,
    this.ipAddress,
    this.userAgent,
    required this.createdAt,
  });

  factory UserLoginHistoryModel.fromJson(Map<String, dynamic> json) {
    return UserLoginHistoryModel(
      id: json['id']?.toString() ?? '',
      success: json['success'] == true,
      failureReason: json['failureReason']?.toString(),
      ipAddress: json['ipAddress']?.toString(),
      userAgent: json['userAgent']?.toString(),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  String get eventLabel {
    final reason = failureReason?.trim().toUpperCase();
    if (reason == 'LOGOUT') return 'Signed Out';
    if (success) return 'Signed In';
    if (reason == 'WRONG_PASSWORD') return 'Failed Attempt (Wrong Password)';
    if (reason == 'ACCOUNT_DISABLED') return 'Blocked (Account Suspended)';
    if (reason == 'INVALID_CREDENTIALS') return 'Failed Sign-In';
    return reason != null && reason.isNotEmpty
        ? 'Failed Sign-In ($reason)'
        : 'Failed Sign-In';
  }

  String get deviceSummary {
    final ua = userAgent?.trim() ?? '';
    if (ua.isEmpty) return 'Vertex Docs Client';
    final lower = ua.toLowerCase();
    if (lower.contains('android')) return 'Android Device';
    if (lower.contains('iphone') ||
        lower.contains('ipad') ||
        lower.contains('ios')) {
      return 'iOS Device';
    }
    if (lower.contains('windows')) return 'Windows Browser';
    if (lower.contains('macintosh') || lower.contains('mac os'))
      return 'macOS Browser';
    if (lower.contains('dart') || lower.contains('flutter'))
      return 'Vertex Docs Mobile App';
    return ua.length > 42 ? '${ua.substring(0, 42)}...' : ua;
  }
}
