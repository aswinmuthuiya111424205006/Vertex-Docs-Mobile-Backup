class UserModel {
  final String id;
  final String email;
  final String? fullName;
  final String role;
  final bool isActive;
  final String storagePlan;
  final String subscriptionStatus;
  final DateTime? subscriptionExpiresAt;
  final int storageQuotaBytes;
  final int storageUsedBytes;
  final bool hasCloudAccess;
  final DateTime? createdAt;

  UserModel({
    required this.id,
    required this.email,
    this.fullName,
    this.role = 'USER',
    this.isActive = true,
    this.storagePlan = 'FREE',
    this.subscriptionStatus = 'FREE',
    this.subscriptionExpiresAt,
    this.storageQuotaBytes = 0,
    this.storageUsedBytes = 0,
    this.hasCloudAccess = false,
    this.createdAt,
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

  bool get isAdmin =>
      role.toUpperCase() == 'MAIN_ADMIN' ||
      role.toUpperCase() == 'TEAM_ADMIN' ||
      role.toUpperCase() == 'ADMIN';

  bool get isMainAdmin => role.toUpperCase() == 'MAIN_ADMIN';

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final plan = json['storagePlan']?.toString() ??
        json['storage_plan']?.toString() ??
        'FREE';
    final status = json['subscriptionStatus']?.toString() ??
        json['subscription_status']?.toString() ??
        'FREE';
    final expiresAt = json['subscriptionExpiresAt'] != null
        ? DateTime.tryParse(json['subscriptionExpiresAt'].toString())
        : (json['subscription_expires_at'] != null
            ? DateTime.tryParse(json['subscription_expires_at'].toString())
            : null);

    final explicitCloud = json['hasCloudAccess'] == true ||
        json['has_cloud_access'] == true;

    final isSubActive = (plan.toUpperCase() == 'SUBSCRIPTION' ||
            plan.toUpperCase() == 'PRO' ||
            plan.toUpperCase().startsWith('PRO')) &&
        (status.toUpperCase() == 'ACTIVE' ||
            status.toUpperCase() == 'SUBSCRIPTION') &&
        !(expiresAt != null && expiresAt.isBefore(DateTime.now()));

    return UserModel(
      id: json['id']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? json['full_name']?.toString(),
      role: json['role']?.toString() ?? 'USER',
      isActive: json['isActive'] ?? json['is_active'] ?? true,
      storagePlan: plan,
      subscriptionStatus: status,
      subscriptionExpiresAt: expiresAt,
      storageQuotaBytes: (json['storageQuotaBytes'] as num?)?.toInt() ??
          (json['storage_quota_bytes'] as num?)?.toInt() ??
          0,
      storageUsedBytes: (json['storageUsedBytes'] as num?)?.toInt() ??
          (json['storage_used_bytes'] as num?)?.toInt() ??
          0,
      hasCloudAccess: explicitCloud || isSubActive,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'fullName': fullName,
      'role': role,
      'isActive': isActive,
      'storagePlan': storagePlan,
      'subscriptionStatus': subscriptionStatus,
      'subscriptionExpiresAt': subscriptionExpiresAt?.toIso8601String(),
      'hasCloudAccess': hasCloudAccess,
      'createdAt': createdAt?.toIso8601String(),
    };
  }

  String get displayName => (fullName != null && fullName!.trim().isNotEmpty)
      ? fullName!.trim()
      : email.split('@').first;
}
