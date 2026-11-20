import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/dashboard/screens/dashboard_screen.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/payments/providers/payment_provider.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PreferenceStorage.resetForTesting();
  });

  group('ISSUE 1: Android Back Navigation & Exit Confirmation', () {
    testWidgets('Dashboard maintains tab navigation back stack to Home', (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
            ChangeNotifierProvider(create: (_) => AiAssistantProvider()),
            ChangeNotifierProvider(create: (_) => PaymentProvider()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const DashboardScreen(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Initially on Home (tab 0)
      expect(find.byType(DashboardScreen), findsOneWidget);

      // Tap on Tab 3 (Tools)
      final toolsTab = find.byIcon(Icons.auto_fix_normal_outlined);
      expect(toolsTab, findsOneWidget);
      await tester.tap(toolsTab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Trigger system back pop
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Should have returned to Home tab (tab 0) without exiting or showing exit dialog
      expect(find.text('Exit JM Doxs'), findsNothing);
    });

    testWidgets('Pressing back from root Home tab shows exit confirmation dialog', (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
            ChangeNotifierProvider(create: (_) => AiAssistantProvider()),
            ChangeNotifierProvider(create: (_) => PaymentProvider()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const DashboardScreen(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // On Tab 0 (Home) -> Trigger system back pop
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The Exit Confirmation dialog MUST appear
      expect(find.text('Exit JM Doxs'), findsOneWidget);
      expect(find.text('Are you sure you want to exit JM Doxs?'), findsOneWidget);
      expect(find.text('Stay'), findsOneWidget);
      expect(find.text('Exit'), findsOneWidget);

      // Tapping "Stay" dismisses dialog and stays on dashboard
      await tester.tap(find.text('Stay'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Exit JM Doxs'), findsNothing);
      expect(find.byType(DashboardScreen), findsOneWidget);
    });
  });

  group('ISSUE 2: Multi-Tenant New User Data Isolation', () {
    test('New user account initializes with exactly 0 documents and 0 bytes', () async {
      final docProvider = DocumentProvider();
      await docProvider.loadDocuments('user_new_99999');

      expect(docProvider.documents, isEmpty);
      expect(docProvider.totalDocumentCount, 0);
      expect(docProvider.pdfDocumentCount, 0);
      expect(docProvider.wordDocumentCount, 0);
      expect(docProvider.actualVaultUsageBytes, 0);
      expect(docProvider.recentDocuments, isEmpty);
    });

    test('User A local drafts are completely isolated from User B', () async {
      const userA = 'user_alpha_111';
      const userB = 'user_beta_222';

      final docA = {
        'id': 'doc_a_1',
        'title': 'Confidential Report User A',
        'fileName': 'Confidential_User_A.pdf',
        'mimeType': 'application/pdf',
        'fileSizeBytes': 102400,
        'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
        'isLocalDraft': true,
      };

      // Save draft under User A
      await PreferenceStorage.saveLocalDrafts([docA], userA);

      // Retrieve drafts for User A
      final draftsA = await PreferenceStorage.getLocalDrafts(userA);
      expect(draftsA.length, 1);
      expect(draftsA.first['title'], 'Confidential Report User A');

      // Retrieve drafts for User B -> MUST BE EMPTY
      final draftsB = await PreferenceStorage.getLocalDrafts(userB);
      expect(draftsB, isEmpty);

      // DocumentProvider for User B must not see User A's documents
      final providerB = DocumentProvider();
      await providerB.loadDocuments(userB);

      expect(providerB.documents, isEmpty);
      expect(providerB.totalDocumentCount, 0);
    });

    test('Provider clearing on logout resets all caches to clean initial state', () async {
      final docProvider = DocumentProvider();
      await docProvider.loadDocuments('user_a');
      final subProvider = SubscriptionProvider();
      final aiProvider = AiAssistantProvider();
      final paymentProvider = PaymentProvider();

      // Add a document to User A
      final sampleDoc = DocumentModel(
        id: 'test_doc_user_a',
        title: 'User A Financials',
        fileName: 'UserA_Financials.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 50000,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await docProvider.addDocument(sampleDoc);
      expect(docProvider.documents.length, 1);

      // Simulate logout: clear all providers
      docProvider.clear();
      subProvider.clear();
      aiProvider.clear();
      paymentProvider.clear();

      expect(docProvider.documents, isEmpty);
      expect(docProvider.currentUserId, isNull);
      expect(docProvider.actualVaultUsageBytes, 0);
      expect(docProvider.hasCloudAccess, isFalse);

      expect(subProvider.subscriptionInfo, isNull);
      expect(subProvider.transactions, isEmpty);

      expect(aiProvider.conversations, isEmpty);
      expect(aiProvider.messages, isEmpty);
      expect(aiProvider.usage, isNull);

      expect(paymentProvider.currentOrder, isNull);
      expect(paymentProvider.history, isEmpty);
    });
  });
}
