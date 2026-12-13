import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/payment_model.dart';

class PaymentApiService {
  /// Calls POST /api/payments/create-order to create an order on the backend.
  static Future<PaymentOrderModel> createOrder({
    required String planId,
    Map<String, String>? notes,
  }) async {
    final body = <String, dynamic>{'planId': planId};
    if (notes != null) {
      body['notes'] = notes;
    }

    final res = await ApiClient.post(
      ApiEndpoints.paymentCreateOrder,
      body: body,
      requiresAuth: true,
    );

    final data = res['data'] as Map<String, dynamic>;
    return PaymentOrderModel.fromJson(data);
  }

  /// Calls POST /api/payments/verify to verify payment signature and activate access.
  static Future<PaymentVerificationResultModel> verifyPayment({
    required String orderId,
    required String paymentId,
    required String signature,
    bool sandboxVerification = false,
  }) async {
    final res = await ApiClient.post(
      ApiEndpoints.paymentVerify,
      body: {
        'orderId': orderId,
        'paymentId': paymentId,
        'signature': signature,
        'sandboxVerification': sandboxVerification,
      },
      requiresAuth: true,
    );

    return PaymentVerificationResultModel.fromJson(res);
  }

  /// Calls GET /api/payments/history to retrieve only the authenticated user's payment records.
  static Future<List<PaymentTransactionModel>> getHistory() async {
    try {
      final res = await ApiClient.get(
        ApiEndpoints.paymentHistory,
        requiresAuth: true,
      );

      final data = res['data'] as List<dynamic>?;
      if (data == null) return [];

      return data
          .map(
            (item) =>
                PaymentTransactionModel.fromJson(item as Map<String, dynamic>),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Calls GET /api/payments/:id to retrieve single payment record for the owner.
  static Future<PaymentTransactionModel> getPaymentById(String id) async {
    final res = await ApiClient.get(
      ApiEndpoints.paymentDetail(id),
      requiresAuth: true,
    );

    final data = res['data'] as Map<String, dynamic>;
    return PaymentTransactionModel.fromJson(data);
  }
}
