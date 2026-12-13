import 'dart:convert';

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../models/subscription_info_model.dart';
import '../models/subscription_plan_model.dart';
import '../models/subscription_transaction_model.dart';

class CheckoutResponse {
  final String orderId;
  final String planId;
  final String planName;
  final int amount;
  final int amountPaise;
  final String currency;
  final String paymentProvider;
  final String? keyId;
  final bool isGatewayConfigured;

  CheckoutResponse({
    required this.orderId,
    required this.planId,
    required this.planName,
    required this.amount,
    required this.amountPaise,
    required this.currency,
    required this.paymentProvider,
    this.keyId,
    required this.isGatewayConfigured,
  });

  factory CheckoutResponse.fromJson(Map<String, dynamic> json) {
    return CheckoutResponse(
      orderId: json['orderId'] as String? ?? '',
      planId: json['planId'] as String? ?? '',
      planName: json['planName'] as String? ?? 'Vertex Docs Pro',
      amount: (json['amount'] as num?)?.toInt() ?? 0,
      amountPaise: (json['amountPaise'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'INR',
      paymentProvider: json['paymentProvider'] as String? ?? 'RAZORPAY',
      keyId: json['keyId'] as String?,
      isGatewayConfigured: json['isGatewayConfigured'] as bool? ?? false,
    );
  }
}

class SubscriptionApiService {
  /// Retrieves all subscription plans from backend.
  static Future<List<SubscriptionPlanModel>> getPlans() async {
    try {
      final res = await ApiClient.get(
        ApiEndpoints.subscriptionPlans,
        requiresAuth: false,
      );

      final data = res['data'] as List<dynamic>?;
      if (data == null) return [];

      return data
          .map(
            (item) =>
                SubscriptionPlanModel.fromJson(item as Map<String, dynamic>),
          )
          .toList();
    } catch (_) {
      // Fallback local initial proposals if network fails
      return [
        const SubscriptionPlanModel(
          id: 'FREE',
          name: 'Free',
          description: 'Essential local device storage and document tools',
          price: 0,
          pricePaise: 0,
          currency: 'INR',
          billingCycle: 'FOREVER',
          durationDays: 0,
          storageQuotaBytes: 0,
          storageQuotaLabel: 'Local Only',
          features: [
            'Local Vault Storage only',
            'Documents stored securely on phone',
            'Create and edit Word documents',
            'Local PDF and document management',
            'No Cloud Vault access',
            'No cloud backup or synchronization',
          ],
        ),
        const SubscriptionPlanModel(
          id: 'PRO_MONTHLY',
          name: 'Pro Monthly',
          description: 'Full cloud vault sync and multi-device access',
          price: 49,
          pricePaise: 4900,
          currency: 'INR',
          billingCycle: 'MONTHLY',
          durationDays: 30,
          storageQuotaBytes: 5368709120,
          storageQuotaLabel: '5 GB Cloud Vault',
          popular: false,
          features: [
            '5 GB Cloud Vault Storage',
            'Cloud document upload and download',
            'Cloud backup and synchronization',
            'Access documents across multiple devices',
            'Local + Cloud dual storage',
            'Priority customer support',
          ],
        ),
        const SubscriptionPlanModel(
          id: 'PRO_YEARLY',
          name: 'Pro Yearly',
          description: 'Maximum savings with 12 months of cloud vault access',
          price: 499,
          pricePaise: 49900,
          currency: 'INR',
          billingCycle: 'YEARLY',
          durationDays: 365,
          storageQuotaBytes: 5368709120,
          storageQuotaLabel: '5 GB Cloud Vault',
          popular: true,
          savingsBadge: 'Save 15%',
          features: [
            '5 GB Cloud Vault Storage',
            'All Pro features included',
            'Annual billing (Best value)',
            'Cloud backup and synchronization',
            'Access documents across multiple devices',
            'Local + Cloud dual storage',
            'Priority customer support',
          ],
        ),
      ];
    }
  }

  /// Retrieves active subscription status for the current user.
  static Future<SubscriptionInfoModel> getSubscription() async {
    try {
      final res = await ApiClient.get(
        ApiEndpoints.subscription,
        requiresAuth: true,
      );

      final data = res['data'] as Map<String, dynamic>?;
      if (data != null) {
        return SubscriptionInfoModel.fromJson(data);
      }
      return SubscriptionInfoModel.freeFallback();
    } on ApiException catch (e) {
      if (e.statusCode == 403 || e.statusCode == 404) {
        return SubscriptionInfoModel.freeFallback();
      }
      rethrow;
    } catch (_) {
      return SubscriptionInfoModel.freeFallback();
    }
  }

  /// Creates a checkout order for a paid subscription plan.
  static Future<CheckoutResponse> createCheckout({
    required String planId,
    String paymentProvider = 'RAZORPAY',
  }) async {
    final res = await ApiClient.post(
      ApiEndpoints.subscriptionCheckout,
      body: jsonEncode({'planId': planId, 'paymentProvider': paymentProvider}),
      requiresAuth: true,
    );

    final data = res['data'] as Map<String, dynamic>;
    return CheckoutResponse.fromJson(data);
  }

  /// Verifies the payment signature and activates the subscription.
  static Future<SubscriptionInfoModel> verifyPayment({
    required String orderId,
    required String paymentId,
    required String signature,
    bool sandboxVerification = false,
  }) async {
    final res = await ApiClient.post(
      ApiEndpoints.subscriptionVerify,
      body: jsonEncode({
        'orderId': orderId,
        'paymentId': paymentId,
        'signature': signature,
        'sandboxVerification': sandboxVerification,
      }),
      requiresAuth: true,
    );

    final data = res['data'] as Map<String, dynamic>;
    return SubscriptionInfoModel.fromJson(data);
  }

  /// Cancels recurring subscription auto-renewal.
  static Future<SubscriptionInfoModel> cancelSubscription({
    String? reason,
  }) async {
    final bodyMap = <String, dynamic>{};
    if (reason != null) {
      bodyMap['reason'] = reason;
    }

    final res = await ApiClient.post(
      ApiEndpoints.subscriptionCancel,
      body: jsonEncode(bodyMap),
      requiresAuth: true,
    );

    final data = res['data'] as Map<String, dynamic>;
    return SubscriptionInfoModel.fromJson(data);
  }

  /// Retrieves transaction / payment history.
  static Future<List<SubscriptionTransactionModel>> getHistory() async {
    try {
      final res = await ApiClient.get(
        ApiEndpoints.subscriptionHistory,
        requiresAuth: true,
      );

      final data = res['data'] as List<dynamic>?;
      if (data == null) return [];

      return data
          .map(
            (item) => SubscriptionTransactionModel.fromJson(
              item as Map<String, dynamic>,
            ),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }
}
