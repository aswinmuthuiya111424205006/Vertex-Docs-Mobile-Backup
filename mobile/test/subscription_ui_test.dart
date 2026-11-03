import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/subscription/models/subscription_info_model.dart';
import 'package:vertexdoxs/features/subscription/models/subscription_plan_model.dart';
import 'package:vertexdoxs/features/subscription/models/subscription_transaction_model.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';
import 'package:vertexdoxs/features/subscription/screens/compare_plans_screen.dart';
import 'package:vertexdoxs/features/subscription/screens/upgrade_to_pro_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Subscription Models & Logic Tests', () {
    test('SubscriptionPlanModel parses JSON correctly', () {
      final json = {
        'id': 'PRO_MONTHLY',
        'name': 'Pro Monthly',
        'description': 'Full cloud vault sync',
        'price': 49,
        'pricePaise': 4900,
        'currency': 'INR',
        'billingCycle': 'MONTHLY',
        'durationDays': 30,
        'storageQuotaBytes': 5368709120,
        'storageQuotaLabel': '5 GB Cloud Vault',
        'popular': false,
        'features': ['5 GB Cloud Vault Storage', 'Multi-device access'],
      };

      final plan = SubscriptionPlanModel.fromJson(json);
      expect(plan.id, 'PRO_MONTHLY');
      expect(plan.price, 49);
      expect(plan.isMonthly, isTrue);
      expect(plan.isYearly, isFalse);
      expect(plan.isFree, isFalse);
      expect(plan.storageQuotaBytes, 5368709120);
      expect(plan.features.length, 2);
    });

    test('SubscriptionPlanModel parses PRO_YEARLY savings badge', () {
      final json = {
        'id': 'PRO_YEARLY',
        'name': 'Pro Yearly',
        'description': '12 months cloud storage',
        'price': 499,
        'pricePaise': 49900,
        'currency': 'INR',
        'billingCycle': 'YEARLY',
        'durationDays': 365,
        'storageQuotaBytes': 5368709120,
        'storageQuotaLabel': '5 GB Cloud Vault',
        'popular': true,
        'savingsBadge': 'Save 15%',
      };

      final plan = SubscriptionPlanModel.fromJson(json);
      expect(plan.id, 'PRO_YEARLY');
      expect(plan.price, 499);
      expect(plan.isYearly, isTrue);
      expect(plan.popular, isTrue);
      expect(plan.savingsBadge, 'Save 15%');
    });

    test('SubscriptionInfoModel parses active status and free fallback', () {
      final free = SubscriptionInfoModel.freeFallback();
      expect(free.subscriptionPlan, 'FREE');
      expect(free.hasCloudAccess, isFalse);
      expect(free.storageQuotaBytes, 0);

      final activeJson = {
        'subscriptionPlan': 'PRO_MONTHLY',
        'subscriptionStatus': 'ACTIVE',
        'storageQuotaBytes': 5368709120,
        'storageUsedBytes': 1048576,
        'storageRemainingBytes': 5367660544,
        'storageUsagePercentage': 0.02,
        'hasCloudAccess': true,
        'isExpired': false,
        'daysRemaining': 29,
        'documentCount': 3,
      };

      final active = SubscriptionInfoModel.fromJson(activeJson);
      expect(active.isActive, isTrue);
      expect(active.hasCloudAccess, isTrue);
      expect(active.storageQuotaBytes, 5368709120);
      expect(active.daysRemaining, 29);
      expect(active.documentCount, 3);
    });

    test('SubscriptionTransactionModel parses transaction records', () {
      final json = {
        'id': 'tx-123',
        'orderId': 'order_vtx_456',
        'planId': 'PRO_MONTHLY',
        'planName': 'Vertex Docs Pro',
        'billingCycle': 'MONTHLY',
        'amount': 49,
        'currency': 'INR',
        'status': 'SUCCESS',
        'paymentId': 'pay_789',
        'paymentProvider': 'RAZORPAY',
        'createdAt': '2026-11-02T10:00:00Z',
      };

      final tx = SubscriptionTransactionModel.fromJson(json);
      expect(tx.orderId, 'order_vtx_456');
      expect(tx.amount, 49);
      expect(tx.isSuccess, isTrue);
      expect(tx.isPending, isFalse);
    });
  });

  group('Subscription Screens UI Widget Tests', () {
    testWidgets('ComparePlansScreen renders comparison table correctly',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ComparePlansScreen(),
        ),
      );

      // Verify header and features in table
      expect(find.text('Compare Plans'), findsOneWidget);
      expect(find.text('Feature'), findsOneWidget);
      expect(find.text('Free (₹0)'), findsOneWidget);
      expect(find.text('Pro (₹49/mo)'), findsOneWidget);

      expect(find.text('Local Vault Storage'), findsOneWidget);
      expect(find.text('Cloud Vault Storage'), findsOneWidget);
      expect(find.text('Cloud Backup'), findsOneWidget);
      expect(find.text('Multi-Device Sync'), findsOneWidget);
      expect(find.text('5 GB'), findsOneWidget);
      expect(find.text('Upgrade to Vertex Pro'), findsOneWidget);
    });

    testWidgets('UpgradeToProScreen renders crown header and pricing',
        (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
          ],
          child: const MaterialApp(
            home: UpgradeToProScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Upgrade to Vertex Pro'), findsOneWidget);
      expect(find.text('5 GB Cloud Vault Storage'), findsOneWidget);
      expect(find.text('Automatic Cloud Backup & Sync'), findsOneWidget);
      expect(find.text('Multi-Device Access'), findsOneWidget);
      expect(find.text('Continue to Payment'), findsOneWidget);
      expect(find.text('Compare Plans'), findsOneWidget);
    });
  });
}
