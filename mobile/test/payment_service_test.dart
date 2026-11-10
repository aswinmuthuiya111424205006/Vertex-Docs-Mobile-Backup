import 'package:flutter_test/flutter_test.dart';
import 'package:vertexdoxs/features/payments/models/payment_model.dart';
import 'package:vertexdoxs/features/payments/providers/payment_provider.dart';

void main() {
  group('Payment Models & Provider Unit Tests', () {
    test('PaymentOrderModel parses server response correctly', () {
      final json = {
        'orderId': 'order_test_12345',
        'amount': 49900,
        'amountRupees': 499,
        'currency': 'INR',
        'keyId': 'rzp_test_sample',
        'planId': 'PRO_YEARLY',
        'planName': 'Pro Yearly',
        'isGatewayConfigured': true,
        'receipt': 'rcpt_123',
      };

      final order = PaymentOrderModel.fromJson(json);
      expect(order.orderId, 'order_test_12345');
      expect(order.amount, 49900);
      expect(order.amountRupees, 499);
      expect(order.currency, 'INR');
      expect(order.keyId, 'rzp_test_sample');
      expect(order.planId, 'PRO_YEARLY');
      expect(order.planName, 'Pro Yearly');
      expect(order.isGatewayConfigured, true);
      expect(order.receipt, 'rcpt_123');
    });

    test('PaymentTransactionModel parses transaction detail correctly', () {
      final json = {
        'id': 'pay_123',
        'orderId': 'order_123',
        'paymentId': 'pay_id_123',
        'amount': 49900,
        'currency': 'INR',
        'status': 'CAPTURED',
        'planId': 'PRO_YEARLY',
        'planName': 'Pro Yearly',
        'billingCycle': 'YEARLY',
        'createdAt': '2026-11-07T12:00:00.000Z',
        'updatedAt': '2026-11-07T12:01:00.000Z',
      };

      final tx = PaymentTransactionModel.fromJson(json);
      expect(tx.id, 'pay_123');
      expect(tx.amountRupees, 499.0);
      expect(tx.isCaptured, true);
    });

    test('PaymentProvider initial state and error handling', () {
      final provider = PaymentProvider();
      expect(provider.isLoading, false);
      expect(provider.errorMessage, isNull);
      expect(provider.currentOrder, isNull);

      provider.setError('Test error message');
      expect(provider.errorMessage, 'Test error message');

      provider.clearError();
      expect(provider.errorMessage, isNull);
    });
  });
}
