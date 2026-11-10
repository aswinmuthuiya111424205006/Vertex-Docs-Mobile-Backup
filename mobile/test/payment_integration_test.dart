import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vertexdoxs/features/payments/models/payment_model.dart';
import 'package:vertexdoxs/features/payments/presentation/widgets/payment_button.dart';
import 'package:vertexdoxs/features/payments/providers/payment_provider.dart';

void main() {
  group('Razorpay Payment Model Serialization Tests', () {
    test('PaymentOrderModel parses JSON correctly', () {
      final json = {
        'orderId': 'order_rzp_12345',
        'amount': 4900,
        'amountRupees': 49,
        'currency': 'INR',
        'keyId': 'rzp_test_sampleKey123',
        'planId': 'PRO_MONTHLY',
        'planName': 'Pro Monthly',
        'isGatewayConfigured': true,
        'receipt': 'rcpt_001',
      };

      final order = PaymentOrderModel.fromJson(json);
      expect(order.orderId, 'order_rzp_12345');
      expect(order.amount, 4900);
      expect(order.amountRupees, 49);
      expect(order.currency, 'INR');
      expect(order.keyId, 'rzp_test_sampleKey123');
      expect(order.isGatewayConfigured, true);
    });

    test('PaymentTransactionModel parses status and amounts correctly', () {
      final json = {
        'id': 'pay-uuid-1',
        'orderId': 'order_1',
        'paymentId': 'pay_1',
        'amount': 49900,
        'amountRupees': 499,
        'currency': 'INR',
        'status': 'CAPTURED',
        'planId': 'PRO_YEARLY',
        'planName': 'Pro Yearly',
        'createdAt': '2026-11-07T12:00:00.000Z',
        'updatedAt': '2026-11-07T12:01:00.000Z',
      };

      final tx = PaymentTransactionModel.fromJson(json);
      expect(tx.id, 'pay-uuid-1');
      expect(tx.isCaptured, true);
      expect(tx.isPending, false);
      expect(tx.amountRupees, 499);
      expect(tx.currency, 'INR');
    });
  });

  group('PaymentProvider State Tests', () {
    test('PaymentProvider initializes with clean state', () {
      final provider = PaymentProvider();
      expect(provider.isLoading, false);
      expect(provider.errorMessage, isNull);
      expect(provider.currentOrder, isNull);
      expect(provider.history, isEmpty);
    });

    test('PaymentProvider handles errors properly', () {
      final provider = PaymentProvider();
      provider.setError('Network failure');
      expect(provider.errorMessage, 'Network failure');
      provider.clearError();
      expect(provider.errorMessage, isNull);
    });
  });

  group('Payment UI Widgets Tests', () {
    testWidgets('PaymentButton renders correctly in idle state', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaymentButton(
              text: 'Pay Securely',
              amountRupees: 49,
              isLoading: false,
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.text('Pay ₹49 Securely'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('PaymentButton shows spinner when loading', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaymentButton(
              text: 'Pay Securely',
              amountRupees: 49,
              isLoading: true,
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Pay ₹49 Securely'), findsNothing);
    });
  });
}
