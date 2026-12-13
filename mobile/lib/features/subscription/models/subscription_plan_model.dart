class SubscriptionPlanModel {
  final String id;
  final String name;
  final String description;
  final int price;
  final int pricePaise;
  final String currency;
  final String billingCycle;
  final int durationDays;
  final int storageQuotaBytes;
  final String storageQuotaLabel;
  final bool popular;
  final String? savingsBadge;
  final List<String> features;

  const SubscriptionPlanModel({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.pricePaise,
    required this.currency,
    required this.billingCycle,
    required this.durationDays,
    required this.storageQuotaBytes,
    required this.storageQuotaLabel,
    this.popular = false,
    this.savingsBadge,
    this.features = const [],
  });

  factory SubscriptionPlanModel.fromJson(Map<String, dynamic> json) {
    return SubscriptionPlanModel(
      id: json['id'] as String? ?? 'FREE',
      name: json['name'] as String? ?? 'Free Plan',
      description: json['description'] as String? ?? '',
      price: (json['price'] as num?)?.toInt() ?? 0,
      pricePaise: (json['pricePaise'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'INR',
      billingCycle: json['billingCycle'] as String? ?? 'FOREVER',
      durationDays: (json['durationDays'] as num?)?.toInt() ?? 0,
      storageQuotaBytes: (json['storageQuotaBytes'] as num?)?.toInt() ?? 0,
      storageQuotaLabel: json['storageQuotaLabel'] as String? ?? 'Local Only',
      popular: json['popular'] as bool? ?? false,
      savingsBadge: json['savingsBadge'] as String?,
      features:
          (json['features'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }

  bool get isFree => id.toUpperCase() == 'FREE';
  bool get isMonthly => billingCycle.toUpperCase() == 'MONTHLY';
  bool get isYearly => billingCycle.toUpperCase() == 'YEARLY';
  String get formattedPrice => price == 0 ? 'Free' : '₹$price';
}
