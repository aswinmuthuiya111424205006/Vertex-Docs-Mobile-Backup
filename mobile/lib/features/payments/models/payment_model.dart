class PaymentOrderModel {
  final String orderId;
  final int amount; // in paise
  final int amountRupees;
  final String currency;
  final String? keyId;
  final String planId;
  final String planName;
  final bool isGatewayConfigured;
  final String receipt;
  final Map<String, dynamic>? notes;

  const PaymentOrderModel({
    required this.orderId,
    required this.amount,
    required this.amountRupees,
    required this.currency,
    this.keyId,
    required this.planId,
    required this.planName,
    required this.isGatewayConfigured,
    required this.receipt,
    this.notes,
  });

  factory PaymentOrderModel.fromJson(Map<String, dynamic> json) {
    return PaymentOrderModel(
      orderId: json['orderId'] as String? ?? '',
      amount: (json['amount'] as num?)?.toInt() ?? 0,
      amountRupees: (json['amountRupees'] as num?)?.toInt() ??
          ((json['amount'] as num?)?.toInt() ?? 0) ~/ 100,
      currency: json['currency'] as String? ?? 'INR',
      keyId: json['keyId'] as String?,
      planId: json['planId'] as String? ?? '',
      planName: json['planName'] as String? ?? 'Vertex Docs Plan',
      isGatewayConfigured: json['isGatewayConfigured'] as bool? ?? false,
      receipt: json['receipt'] as String? ?? '',
      notes: json['notes'] as Map<String, dynamic>?,
    );
  }

  Map<String, dynamic> toJson() => {
        'orderId': orderId,
        'amount': amount,
        'amountRupees': amountRupees,
        'currency': currency,
        'keyId': keyId,
        'planId': planId,
        'planName': planName,
        'isGatewayConfigured': isGatewayConfigured,
        'receipt': receipt,
        'notes': notes,
      };
}

class PaymentTransactionModel {
  final String id;
  final String orderId;
  final String? paymentId;
  final int amount; // in paise
  final int amountRupees;
  final String currency;
  final String status; // PENDING, CAPTURED, FAILED, REFUNDED
  final String? planId;
  final String? planName;
  final String? billingCycle;
  final String? paymentMethod;
  final String? receipt;
  final String? errorMessage;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PaymentTransactionModel({
    required this.id,
    required this.orderId,
    this.paymentId,
    required this.amount,
    required this.amountRupees,
    required this.currency,
    required this.status,
    this.planId,
    this.planName,
    this.billingCycle,
    this.paymentMethod,
    this.receipt,
    this.errorMessage,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isCaptured => status.toUpperCase() == 'CAPTURED' || status.toUpperCase() == 'SUCCESS';
  bool get isPending => status.toUpperCase() == 'PENDING';
  bool get isFailed => status.toUpperCase() == 'FAILED';

  factory PaymentTransactionModel.fromJson(Map<String, dynamic> json) {
    final rawAmount = (json['amount'] as num?)?.toInt() ?? 0;
    final rawRupees = (json['amountRupees'] as num?)?.toInt() ?? (rawAmount ~/ 100);

    return PaymentTransactionModel(
      id: json['id'] as String? ?? '',
      orderId: json['orderId'] as String? ?? '',
      paymentId: json['paymentId'] as String?,
      amount: rawAmount,
      amountRupees: rawRupees > 0 ? rawRupees : rawAmount,
      currency: json['currency'] as String? ?? 'INR',
      status: json['status'] as String? ?? 'PENDING',
      planId: json['planId'] as String?,
      planName: json['planName'] as String?,
      billingCycle: json['billingCycle'] as String?,
      paymentMethod: json['paymentMethod'] as String?,
      receipt: json['receipt'] as String?,
      errorMessage: json['errorMessage'] as String?,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'orderId': orderId,
        'paymentId': paymentId,
        'amount': amount,
        'amountRupees': amountRupees,
        'currency': currency,
        'status': status,
        'planId': planId,
        'planName': planName,
        'billingCycle': billingCycle,
        'paymentMethod': paymentMethod,
        'receipt': receipt,
        'errorMessage': errorMessage,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };
}

class PaymentVerificationResultModel {
  final bool success;
  final String message;
  final PaymentTransactionModel? payment;
  final Map<String, dynamic>? subscription;

  const PaymentVerificationResultModel({
    required this.success,
    required this.message,
    this.payment,
    this.subscription,
  });

  factory PaymentVerificationResultModel.fromJson(Map<String, dynamic> json) {
    final data = json['data'] as Map<String, dynamic>? ?? json;
    final paymentMap = data['payment'] as Map<String, dynamic>?;

    return PaymentVerificationResultModel(
      success: json['success'] as bool? ?? false,
      message: json['message'] as String? ?? 'Payment processed',
      payment: paymentMap != null ? PaymentTransactionModel.fromJson(paymentMap) : null,
      subscription: data['subscription'] as Map<String, dynamic>?,
    );
  }
}
