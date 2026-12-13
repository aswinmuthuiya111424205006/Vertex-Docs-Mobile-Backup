class UserProfileModel {
  final String id;
  final String email;
  final String? fullName;
  final String? phoneNumber;
  final String role;
  final String? avatarUrl;
  final String authProvider;
  final bool hasPassword;
  final bool googleLinked;
  final bool twoFactorSupported;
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
    this.phoneNumber,
    required this.role,
    this.avatarUrl,
    this.authProvider = 'EMAIL',
    this.hasPassword = true,
    this.googleLinked = false,
    this.twoFactorSupported = false,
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

  bool get isProAccount {
    final plan = storagePlan.toUpperCase();
    final status = subscriptionStatus.toUpperCase();
    return hasCloudAccess ||
        (plan != 'FREE' && (status == 'ACTIVE' || status == 'SUBSCRIPTION'));
  }

  String get accountTypeBadge => isProAccount ? 'PRO' : 'FREE';

  factory UserProfileModel.fromJson(Map<String, dynamic> json) {
    final prefs = json['preferences'] is Map
        ? Map<String, dynamic>.from(json['preferences'] as Map)
        : <String, dynamic>{};
    final rawPhone = json['phoneNumber'] ?? prefs['phoneNumber'];
    final phone = rawPhone?.toString().trim();

    return UserProfileModel(
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      fullName: json['fullName'] as String?,
      phoneNumber: phone != null && phone.isNotEmpty ? phone : null,
      role: json['role'] as String? ?? 'USER',
      avatarUrl: json['avatarUrl'] as String?,
      authProvider: json['authProvider']?.toString() ?? 'EMAIL',
      hasPassword:
          json['hasPassword'] as bool? ??
          (json['authProvider']?.toString().toUpperCase() != 'GOOGLE'),
      googleLinked:
          json['googleLinked'] as bool? ??
          (json['authProvider']?.toString().toUpperCase() == 'GOOGLE'),
      twoFactorSupported: json['twoFactorSupported'] as bool? ?? false,
      preferences: prefs,
      storagePlan: json['storagePlan'] as String? ?? 'FREE',
      subscriptionStatus: json['subscriptionStatus'] as String? ?? 'FREE',
      subscriptionExpiresAt: json['subscriptionExpiresAt'] != null
          ? DateTime.tryParse(json['subscriptionExpiresAt'].toString())
          : null,
      storageQuotaBytes:
          (json['storageQuotaBytes'] as num?)?.toInt() ?? 104857600,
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
      'phoneNumber': phoneNumber,
      'role': role,
      'avatarUrl': avatarUrl,
      'authProvider': authProvider,
      'hasPassword': hasPassword,
      'googleLinked': googleLinked,
      'twoFactorSupported': twoFactorSupported,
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
    String? phoneNumber,
    bool clearPhoneNumber = false,
    String? avatarUrl,
    bool clearAvatar = false,
    String? authProvider,
    bool? hasPassword,
    bool? googleLinked,
    bool? twoFactorSupported,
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
      phoneNumber: clearPhoneNumber ? null : (phoneNumber ?? this.phoneNumber),
      role: role,
      avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
      authProvider: authProvider ?? this.authProvider,
      hasPassword: hasPassword ?? this.hasPassword,
      googleLinked: googleLinked ?? this.googleLinked,
      twoFactorSupported: twoFactorSupported ?? this.twoFactorSupported,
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
