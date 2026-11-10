class UserProfileModel {
  final String id;
  final String email;
  final String? fullName;
  final String role;
  final String? avatarUrl;
  final Map<String, dynamic> preferences;
  final String storagePlan;
  final String subscriptionStatus;
  final DateTime? subscriptionExpiresAt;
  final int storageQuotaBytes;
  final int storageUsedBytes;
  final bool hasCloudAccess;
  final int documentCount;
  final int teamCount;
  final int signatureCount;
  final int workflowCount;
  final DateTime createdAt;

  UserProfileModel({
    required this.id,
    required this.email,
    this.fullName,
    required this.role,
    this.avatarUrl,
    required this.preferences,
    required this.storagePlan,
    required this.subscriptionStatus,
    this.subscriptionExpiresAt,
    required this.storageQuotaBytes,
    required this.storageUsedBytes,
    required this.hasCloudAccess,
    this.documentCount = 0,
    this.teamCount = 0,
    this.signatureCount = 0,
    this.workflowCount = 0,
    required this.createdAt,
  });

  factory UserProfileModel.fromJson(Map<String, dynamic> json) {
    return UserProfileModel(
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      fullName: json['fullName'] as String?,
      role: json['role'] as String? ?? 'USER',
      avatarUrl: json['avatarUrl'] as String?,
      preferences: json['preferences'] is Map<String, dynamic>
          ? Map<String, dynamic>.from(json['preferences'] as Map)
          : <String, dynamic>{},
      storagePlan: json['storagePlan'] as String? ?? 'FREE',
      subscriptionStatus: json['subscriptionStatus'] as String? ?? 'FREE',
      subscriptionExpiresAt: json['subscriptionExpiresAt'] != null
          ? DateTime.tryParse(json['subscriptionExpiresAt'].toString())
          : null,
      storageQuotaBytes: (json['storageQuotaBytes'] as num?)?.toInt() ?? 104857600,
      storageUsedBytes: (json['storageUsedBytes'] as num?)?.toInt() ?? 0,
      hasCloudAccess: json['hasCloudAccess'] as bool? ?? false,
      documentCount: (json['documentCount'] as num?)?.toInt() ?? 0,
      teamCount: (json['teamCount'] as num?)?.toInt() ?? 0,
      signatureCount: (json['signatureCount'] as num?)?.toInt() ?? 0,
      workflowCount: (json['workflowCount'] as num?)?.toInt() ?? 0,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'fullName': fullName,
      'role': role,
      'avatarUrl': avatarUrl,
      'preferences': preferences,
      'storagePlan': storagePlan,
      'subscriptionStatus': subscriptionStatus,
      'subscriptionExpiresAt': subscriptionExpiresAt?.toIso8601String(),
      'storageQuotaBytes': storageQuotaBytes,
      'storageUsedBytes': storageUsedBytes,
      'hasCloudAccess': hasCloudAccess,
      'documentCount': documentCount,
      'teamCount': teamCount,
      'signatureCount': signatureCount,
      'workflowCount': workflowCount,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  UserProfileModel copyWith({
    String? fullName,
    String? avatarUrl,
    Map<String, dynamic>? preferences,
    String? storagePlan,
    String? subscriptionStatus,
    int? storageQuotaBytes,
    int? storageUsedBytes,
    bool? hasCloudAccess,
    int? documentCount,
    int? teamCount,
    int? signatureCount,
    int? workflowCount,
  }) {
    return UserProfileModel(
      id: id,
      email: email,
      fullName: fullName ?? this.fullName,
      role: role,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      preferences: preferences ?? this.preferences,
      storagePlan: storagePlan ?? this.storagePlan,
      subscriptionStatus: subscriptionStatus ?? this.subscriptionStatus,
      subscriptionExpiresAt: subscriptionExpiresAt,
      storageQuotaBytes: storageQuotaBytes ?? this.storageQuotaBytes,
      storageUsedBytes: storageUsedBytes ?? this.storageUsedBytes,
      hasCloudAccess: hasCloudAccess ?? this.hasCloudAccess,
      documentCount: documentCount ?? this.documentCount,
      teamCount: teamCount ?? this.teamCount,
      signatureCount: signatureCount ?? this.signatureCount,
      workflowCount: workflowCount ?? this.workflowCount,
      createdAt: createdAt,
    );
  }
}
