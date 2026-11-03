class SubscriptionInfoModel {
  final String subscriptionPlan;
  final String subscriptionStatus;
  final String? subscriptionStartDate;
  final String? subscriptionEndDate;
  final int storageQuotaBytes;
  final int storageUsedBytes;
  final int storageRemainingBytes;
  final double storageUsagePercentage;
  final String? paymentProvider;
  final String? paymentReference;
  final bool hasCloudAccess;
  final bool isExpired;
  final int daysRemaining;
  final int documentCount;

  const SubscriptionInfoModel({
    required this.subscriptionPlan,
    required this.subscriptionStatus,
    this.subscriptionStartDate,
    this.subscriptionEndDate,
    required this.storageQuotaBytes,
    required this.storageUsedBytes,
    required this.storageRemainingBytes,
    required this.storageUsagePercentage,
    this.paymentProvider,
    this.paymentReference,
    required this.hasCloudAccess,
    required this.isExpired,
    required this.daysRemaining,
    required this.documentCount,
  });

  factory SubscriptionInfoModel.fromJson(Map<String, dynamic> json) {
    return SubscriptionInfoModel(
      subscriptionPlan: json['subscriptionPlan'] as String? ?? 'FREE',
      subscriptionStatus: json['subscriptionStatus'] as String? ?? 'FREE',
      subscriptionStartDate: json['subscriptionStartDate'] as String?,
      subscriptionEndDate: json['subscriptionEndDate'] as String?,
      storageQuotaBytes: (json['storageQuotaBytes'] as num?)?.toInt() ?? 0,
      storageUsedBytes: (json['storageUsedBytes'] as num?)?.toInt() ?? 0,
      storageRemainingBytes:
          (json['storageRemainingBytes'] as num?)?.toInt() ?? 0,
      storageUsagePercentage:
          (json['storageUsagePercentage'] as num?)?.toDouble() ?? 0.0,
      paymentProvider: json['paymentProvider'] as String?,
      paymentReference: json['paymentReference'] as String?,
      hasCloudAccess: json['hasCloudAccess'] as bool? ?? false,
      isExpired: json['isExpired'] as bool? ?? false,
      daysRemaining: (json['daysRemaining'] as num?)?.toInt() ?? 0,
      documentCount: (json['documentCount'] as num?)?.toInt() ?? 0,
    );
  }

  factory SubscriptionInfoModel.freeFallback() {
    return const SubscriptionInfoModel(
      subscriptionPlan: 'FREE',
      subscriptionStatus: 'FREE',
      storageQuotaBytes: 0,
      storageUsedBytes: 0,
      storageRemainingBytes: 0,
      storageUsagePercentage: 0.0,
      hasCloudAccess: false,
      isExpired: false,
      daysRemaining: 0,
      documentCount: 0,
    );
  }

  bool get isActive => subscriptionStatus.toUpperCase() == 'ACTIVE';
  bool get isFree => subscriptionPlan.toUpperCase() == 'FREE';
  bool get isCancelled => subscriptionStatus.toUpperCase() == 'CANCELLED';
}
