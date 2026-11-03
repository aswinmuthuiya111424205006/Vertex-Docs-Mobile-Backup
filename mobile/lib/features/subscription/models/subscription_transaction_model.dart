class SubscriptionTransactionModel {
  final String id;
  final String orderId;
  final String planId;
  final String planName;
  final String billingCycle;
  final int amount;
  final String currency;
  final String status;
  final String? paymentId;
  final String paymentProvider;
  final String createdAt;

  const SubscriptionTransactionModel({
    required this.id,
    required this.orderId,
    required this.planId,
    required this.planName,
    required this.billingCycle,
    required this.amount,
    required this.currency,
    required this.status,
    this.paymentId,
    required this.paymentProvider,
    required this.createdAt,
  });

  factory SubscriptionTransactionModel.fromJson(Map<String, dynamic> json) {
    return SubscriptionTransactionModel(
      id: json['id'] as String? ?? '',
      orderId: json['orderId'] as String? ?? '',
      planId: json['planId'] as String? ?? '',
      planName: json['planName'] as String? ?? 'Vertex Docs Pro',
      billingCycle: json['billingCycle'] as String? ?? 'MONTHLY',
      amount: (json['amount'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'INR',
      status: json['status'] as String? ?? 'PENDING',
      paymentId: json['paymentId'] as String?,
      paymentProvider: json['paymentProvider'] as String? ?? 'RAZORPAY',
      createdAt: json['createdAt'] as String? ?? '',
    );
  }

  bool get isSuccess => status.toUpperCase() == 'SUCCESS';
  bool get isPending => status.toUpperCase() == 'PENDING';
  bool get isFailed => status.toUpperCase() == 'FAILED';
}
