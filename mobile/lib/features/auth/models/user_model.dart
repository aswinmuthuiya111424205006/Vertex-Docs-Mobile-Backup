class UserModel {
  final String id;
  final String email;
  final String? fullName;
  final String? phoneNumber;
  final String? avatarUrl;
  final String authProvider;
  final bool hasPassword;
  final bool googleLinked;
  final String role;
  final List<String> adminPermissions;
  final bool isActive;
  final String storagePlan;
  final String subscriptionStatus;
  final DateTime? subscriptionExpiresAt;
  final int storageQuotaBytes;
  final int storageUsedBytes;
  final bool hasCloudAccess;
  final DateTime? createdAt;
  final DateTime? termsAcceptedAt;
  final String? termsVersion;
  final DateTime? privacyNoticeAckAt;
  final String? privacyPolicyVersion;
  final bool cloudAiConsent;
  final DateTime? cloudAiConsentAt;
  final bool marketingOptIn;
  final DateTime? marketingOptInAt;

  UserModel({
    required this.id,
    required this.email,
    this.fullName,
    this.phoneNumber,
    this.avatarUrl,
    this.authProvider = 'EMAIL',
    this.hasPassword = true,
    this.googleLinked = false,
    this.role = 'USER',
    this.adminPermissions = const [],
    this.isActive = true,
    this.storagePlan = 'FREE',
    this.subscriptionStatus = 'FREE',
    this.subscriptionExpiresAt,
    this.storageQuotaBytes = 0,
    this.storageUsedBytes = 0,
    this.hasCloudAccess = false,
    this.createdAt,
    this.termsAcceptedAt,
    this.termsVersion,
    this.privacyNoticeAckAt,
    this.privacyPolicyVersion,
    this.cloudAiConsent = false,
    this.cloudAiConsentAt,
    this.marketingOptIn = false,
    this.marketingOptInAt,
  });

  bool get isSubscriptionActive =>
      (storagePlan.toUpperCase() == 'SUBSCRIPTION' ||
          storagePlan.toUpperCase() == 'PRO' ||
          storagePlan.toUpperCase().startsWith('PRO')) &&
      (subscriptionStatus.toUpperCase() == 'ACTIVE' ||
          subscriptionStatus.toUpperCase() == 'SUBSCRIPTION') &&
      !isSubscriptionExpired;

  bool get isSubscriptionExpired =>
      subscriptionStatus.toUpperCase() == 'EXPIRED' ||
      subscriptionStatus.toUpperCase() == 'CANCELLED' ||
      (subscriptionExpiresAt != null &&
          subscriptionExpiresAt!.isBefore(DateTime.now()));

  bool get isFreePlan => !hasCloudAccess && !isSubscriptionActive;

  bool get isAdmin {
    final upper = role.toUpperCase();
    return upper == 'SUPER_ADMIN' ||
        upper == 'OPERATIONS_ADMIN' ||
        upper == 'FINANCE_ADMIN' ||
        upper == 'SUPPORT_ADMIN' ||
        upper == 'MAIN_ADMIN' ||
        upper == 'TEAM_ADMIN' ||
        upper == 'ADMIN';
  }

  bool get isMainAdmin {
    final upper = role.toUpperCase();
    return upper == 'SUPER_ADMIN' || upper == 'MAIN_ADMIN';
  }

  bool get isSuperAdmin => isMainAdmin;

  bool hasAdminPermission(String permission) {
    if (!isAdmin) return false;
    if (isSuperAdmin) return true;
    return adminPermissions.contains(permission);
  }

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final plan =
        json['storagePlan']?.toString() ??
        json['storage_plan']?.toString() ??
        'FREE';
    final status =
        json['subscriptionStatus']?.toString() ??
        json['subscription_status']?.toString() ??
        'FREE';
    final expiresAt = json['subscriptionExpiresAt'] != null
        ? DateTime.tryParse(json['subscriptionExpiresAt'].toString())
        : (json['subscription_expires_at'] != null
              ? DateTime.tryParse(json['subscription_expires_at'].toString())
              : null);

    final explicitCloud =
        json['hasCloudAccess'] == true || json['has_cloud_access'] == true;

    final isSubActive =
        (plan.toUpperCase() == 'SUBSCRIPTION' ||
            plan.toUpperCase() == 'PRO' ||
            plan.toUpperCase().startsWith('PRO')) &&
        (status.toUpperCase() == 'ACTIVE' ||
            status.toUpperCase() == 'SUBSCRIPTION') &&
        !(expiresAt != null && expiresAt.isBefore(DateTime.now()));

    final prefs = json['preferences'] is Map
        ? json['preferences'] as Map
        : null;
    final rawPhone = json['phoneNumber'] ?? prefs?['phoneNumber'];
    final phone = rawPhone?.toString().trim();
    final provider = json['authProvider']?.toString() ?? 'EMAIL';

    return UserModel(
      id: json['id']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? json['full_name']?.toString(),
      phoneNumber: phone != null && phone.isNotEmpty ? phone : null,
      avatarUrl:
          json['avatarUrl']?.toString() ?? json['avatar_url']?.toString(),
      authProvider: provider,
      hasPassword:
          json['hasPassword'] as bool? ?? (provider.toUpperCase() != 'GOOGLE'),
      googleLinked:
          json['googleLinked'] as bool? ?? (provider.toUpperCase() == 'GOOGLE'),
      role: json['role']?.toString() ?? 'USER',
      adminPermissions:
          (json['adminPermissions'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      isActive: json['isActive'] ?? json['is_active'] ?? true,
      storagePlan: plan,
      subscriptionStatus: status,
      subscriptionExpiresAt: expiresAt,
      storageQuotaBytes:
          (json['storageQuotaBytes'] as num?)?.toInt() ??
          (json['storage_quota_bytes'] as num?)?.toInt() ??
          0,
      storageUsedBytes:
          (json['storageUsedBytes'] as num?)?.toInt() ??
          (json['storage_used_bytes'] as num?)?.toInt() ??
          0,
      hasCloudAccess: explicitCloud || isSubActive,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
      termsAcceptedAt: json['termsAcceptedAt'] != null
          ? DateTime.tryParse(json['termsAcceptedAt'].toString())
          : null,
      termsVersion: json['termsVersion']?.toString(),
      privacyNoticeAckAt: json['privacyNoticeAckAt'] != null
          ? DateTime.tryParse(json['privacyNoticeAckAt'].toString())
          : null,
      privacyPolicyVersion: json['privacyPolicyVersion']?.toString(),
      cloudAiConsent: json['cloudAiConsent'] == true,
      cloudAiConsentAt: json['cloudAiConsentAt'] != null
          ? DateTime.tryParse(json['cloudAiConsentAt'].toString())
          : null,
      marketingOptIn: json['marketingOptIn'] == true,
      marketingOptInAt: json['marketingOptInAt'] != null
          ? DateTime.tryParse(json['marketingOptInAt'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'fullName': fullName,
      'phoneNumber': phoneNumber,
      'avatarUrl': avatarUrl,
      'authProvider': authProvider,
      'hasPassword': hasPassword,
      'googleLinked': googleLinked,
      'role': role,
      if (adminPermissions.isNotEmpty) 'adminPermissions': adminPermissions,
      'isActive': isActive,
      'storagePlan': storagePlan,
      'subscriptionStatus': subscriptionStatus,
      'subscriptionExpiresAt': subscriptionExpiresAt?.toIso8601String(),
      'storageQuotaBytes': storageQuotaBytes,
      'storageUsedBytes': storageUsedBytes,
      'hasCloudAccess': hasCloudAccess,
      'createdAt': createdAt?.toIso8601String(),
      'termsAcceptedAt': termsAcceptedAt?.toIso8601String(),
      'termsVersion': termsVersion,
      'privacyNoticeAckAt': privacyNoticeAckAt?.toIso8601String(),
      'privacyPolicyVersion': privacyPolicyVersion,
      'cloudAiConsent': cloudAiConsent,
      'cloudAiConsentAt': cloudAiConsentAt?.toIso8601String(),
      'marketingOptIn': marketingOptIn,
      'marketingOptInAt': marketingOptInAt?.toIso8601String(),
    };
  }

  String get displayName => (fullName != null && fullName!.trim().isNotEmpty)
      ? fullName!.trim()
      : email.split('@').first;

  UserModel copyWith({
    String? id,
    String? email,
    String? fullName,
    String? phoneNumber,
    bool clearPhoneNumber = false,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    String? authProvider,
    bool? hasPassword,
    bool? googleLinked,
    String? role,
    List<String>? adminPermissions,
    bool? isActive,
    String? storagePlan,
    String? subscriptionStatus,
    DateTime? subscriptionExpiresAt,
    int? storageQuotaBytes,
    int? storageUsedBytes,
    bool? hasCloudAccess,
    DateTime? createdAt,
    DateTime? termsAcceptedAt,
    String? termsVersion,
    DateTime? privacyNoticeAckAt,
    String? privacyPolicyVersion,
    bool? cloudAiConsent,
    DateTime? cloudAiConsentAt,
    bool? marketingOptIn,
    DateTime? marketingOptInAt,
  }) {
    return UserModel(
      id: id ?? this.id,
      email: email ?? this.email,
      fullName: fullName ?? this.fullName,
      phoneNumber: clearPhoneNumber ? null : (phoneNumber ?? this.phoneNumber),
      avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
      authProvider: authProvider ?? this.authProvider,
      hasPassword: hasPassword ?? this.hasPassword,
      googleLinked: googleLinked ?? this.googleLinked,
      role: role ?? this.role,
      adminPermissions: adminPermissions ?? this.adminPermissions,
      isActive: isActive ?? this.isActive,
      storagePlan: storagePlan ?? this.storagePlan,
      subscriptionStatus: subscriptionStatus ?? this.subscriptionStatus,
      subscriptionExpiresAt:
          subscriptionExpiresAt ?? this.subscriptionExpiresAt,
      storageQuotaBytes: storageQuotaBytes ?? this.storageQuotaBytes,
      storageUsedBytes: storageUsedBytes ?? this.storageUsedBytes,
      hasCloudAccess: hasCloudAccess ?? this.hasCloudAccess,
      createdAt: createdAt ?? this.createdAt,
      termsAcceptedAt: termsAcceptedAt ?? this.termsAcceptedAt,
      termsVersion: termsVersion ?? this.termsVersion,
      privacyNoticeAckAt: privacyNoticeAckAt ?? this.privacyNoticeAckAt,
      privacyPolicyVersion: privacyPolicyVersion ?? this.privacyPolicyVersion,
      cloudAiConsent: cloudAiConsent ?? this.cloudAiConsent,
      cloudAiConsentAt: cloudAiConsentAt ?? this.cloudAiConsentAt,
      marketingOptIn: marketingOptIn ?? this.marketingOptIn,
      marketingOptInAt: marketingOptInAt ?? this.marketingOptInAt,
    );
  }
}
