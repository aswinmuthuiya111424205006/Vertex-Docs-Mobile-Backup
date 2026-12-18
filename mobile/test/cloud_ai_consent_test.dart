import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/auth/models/user_model.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/legal/widgets/cloud_ai_consent_dialog.dart';
import 'package:vertexdoxs/features/payments/providers/payment_provider.dart';
import 'package:vertexdoxs/features/profile/screens/account_settings_screen.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';

// Test mock AuthProvider to control consent behavior without network
class FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  UserModel? _user;
  bool shouldSucceed = true;
  String? failErrorMessage;

  FakeAuthProvider(this._user);

  @override
  UserModel? get currentUser => _user;

  @override
  bool get isAuthenticated => _user != null;

  @override
  String? get errorMessage => failErrorMessage;

  @override
  bool get isLoading => false;

  @override
  Future<bool> updateCloudAiConsent(bool consent) async {
    if (!shouldSucceed) {
      failErrorMessage = 'Network connection failed during consent update';
      notifyListeners();
      return false;
    }
    _user = _user?.copyWith(
      cloudAiConsent: consent,
      cloudAiConsentAt: consent ? DateTime.now() : null,
    );
    notifyListeners();
    return true;
  }

  // Stubs for AuthProvider interface
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Cloud AI Consent Dialog Widget Tests', () {
    testWidgets('renders verified provider disclosure, data usage terms and transport security', (tester) async {
      bool? dialogResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  dialogResult = await CloudAiConsentDialog.show(
                    context,
                    documentTitle: 'Annual_Report.pdf',
                  );
                },
                child: const Text('Open Dialog'),
              ),
            ),
          ),
        ),
      );

      // Open dialog
      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      // Verify title & document context
      expect(find.text('Cloud AI Consent'), findsOneWidget);
      expect(
        find.textContaining('Annual_Report.pdf'),
        findsOneWidget,
      );

      Finder findTextInAny(String pattern) {
        return find.byWidgetPredicate((widget) {
          if (widget is Text && widget.data?.contains(pattern) == true) {
            return true;
          }
          if (widget is RichText && widget.text.toPlainText().contains(pattern)) {
            return true;
          }
          return false;
        });
      }

      // Verify Provider transparency (Google Gemini & OpenAI)
      expect(findTextInAny('Google Gemini API & OpenAI API services'), findsOneWidget);

      // Verify accurate Data Usage disclosure (not unverified enterprise claims)
      expect(findTextInAny('Data Usage: '), findsOneWidget);
      expect(
        findTextInAny('Handled according to applicable provider API data usage terms'),
        findsOneWidget,
      );

      // Verify accurate Transport Security (HTTPS/TLS, not unproven exclusive TLS 1.3)
      expect(findTextInAny('Transport Security: '), findsOneWidget);
      expect(findTextInAny('Encrypted in transit using standard HTTPS/TLS'), findsOneWidget);

      // Verify Ollama backend reality disclosure
      expect(findTextInAny('Self-Hosted AI: '), findsOneWidget);
      expect(findTextInAny('Ollama'), findsOneWidget);
      expect(findTextInAny('JM Doxs backend servers'), findsOneWidget);

      // Verify withdrawal rights notice
      expect(
        find.textContaining('withdraw this consent at any time in Account Settings'),
        findsOneWidget,
      );

      // Verify unsupported claims are ABSENT
      expect(
        findTextInAny('Never shared with third parties or public models'),
        findsNothing,
      );
      expect(
        findTextInAny('enterprise privacy terms'),
        findsNothing,
      );

      // Test Cancel button
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(dialogResult, false);
    });

    testWidgets('clicking Enable Cloud AI returns true', (tester) async {
      bool? dialogResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  dialogResult = await CloudAiConsentDialog.show(context);
                },
                child: const Text('Open Dialog'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      expect(find.text('Cloud AI Consent'), findsOneWidget);

      // Tap Enable Cloud AI
      await tester.tap(find.text('Enable Cloud AI'));
      await tester.pumpAndSettle();

      expect(dialogResult, true);
    });
  });

  group('Cloud AI Settings Screen Toggle & Withdrawal Tests', () {
    Widget buildSettingsScreen({
      required FakeAuthProvider authProvider,
    }) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider<DocumentProvider>(create: (_) => DocumentProvider()),
          ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
          ChangeNotifierProvider<LocaleProvider>(
            create: (_) => LocaleProvider(initialLocale: const Locale('en')),
          ),
          ChangeNotifierProvider<SubscriptionProvider>(create: (_) => SubscriptionProvider()),
          ChangeNotifierProvider<AiAssistantProvider>(create: (_) => AiAssistantProvider()),
          ChangeNotifierProvider<PaymentProvider>(create: (_) => PaymentProvider()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const AccountSettingsScreen(autoFetch: false),
        ),
      );
    }

    Future<void> openPrivacySettings(WidgetTester tester) async {
      final privacyTile = find.byKey(const ValueKey('account_settings_privacy_tile'));
      await tester.scrollUntilVisible(
        privacyTile,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(privacyTile);
      await tester.pumpAndSettle();
    }

    testWidgets('shows toggle reflecting disabled state and prompts disclosure on enable', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final user = UserModel(
        id: 'u1',
        email: 'user1@example.com',
        fullName: 'Test User',
        cloudAiConsent: false,
      );
      final fakeAuth = FakeAuthProvider(user);

      await tester.pumpWidget(buildSettingsScreen(authProvider: fakeAuth));
      await tester.pumpAndSettle();

      await openPrivacySettings(tester);

      expect(find.text('Cloud AI Processing Consent'), findsOneWidget);
      expect(find.text('Disabled (Tap to enable Cloud AI processing)'), findsOneWidget);

      // Tap switch to enable
      await tester.tap(find.text('Cloud AI Processing Consent'));
      await tester.pumpAndSettle();

      // CloudAiConsentDialog should appear
      expect(find.text('Cloud AI Consent'), findsOneWidget);

      // Cancel enablement
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Should still be false
      expect(fakeAuth.currentUser?.cloudAiConsent, isFalse);
    });

    testWidgets('withdrawal confirmation dialog appears when toggled OFF and cancel keeps consent enabled', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final user = UserModel(
        id: 'u2',
        email: 'user2@example.com',
        fullName: 'Consented User',
        cloudAiConsent: true,
      );
      final fakeAuth = FakeAuthProvider(user);

      await tester.pumpWidget(buildSettingsScreen(authProvider: fakeAuth));
      await tester.pumpAndSettle();

      await openPrivacySettings(tester);

      expect(find.text('Enabled (Google Gemini & OpenAI)'), findsOneWidget);

      // Tap switch to disable
      await tester.tap(find.text('Cloud AI Processing Consent'));
      await tester.pumpAndSettle();

      // Withdrawal warning dialog must be visible
      expect(find.text('Withdraw Cloud AI Consent'), findsOneWidget);
      expect(
        find.textContaining('Withdrawing Cloud AI consent stops all future transmission'),
        findsOneWidget,
      );

      // Tap Keep Enabled
      await tester.tap(find.text('Keep Enabled'));
      await tester.pumpAndSettle();

      // Consent must remain enabled
      expect(fakeAuth.currentUser?.cloudAiConsent, isTrue);
      expect(find.text('Enabled (Google Gemini & OpenAI)'), findsOneWidget);
    });

    testWidgets('withdrawal failure shows error SnackBar and does NOT report success', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final user = UserModel(
        id: 'u3',
        email: 'user3@example.com',
        fullName: 'Consented User',
        cloudAiConsent: true,
      );
      final fakeAuth = FakeAuthProvider(user)..shouldSucceed = false;

      await tester.pumpWidget(buildSettingsScreen(authProvider: fakeAuth));
      await tester.pumpAndSettle();

      await openPrivacySettings(tester);

      // Tap switch to disable
      await tester.tap(find.text('Cloud AI Processing Consent'));
      await tester.pumpAndSettle();

      // Confirm withdrawal
      await tester.tap(find.text('Disable Cloud AI'));
      await tester.pumpAndSettle();

      // Consent must NOT be revoked due to network failure
      expect(fakeAuth.currentUser?.cloudAiConsent, isTrue);

      // Error SnackBar must be displayed
      expect(
        find.textContaining('Network connection failed during consent update'),
        findsOneWidget,
      );

      // Must NOT show success message
      expect(
        find.textContaining('Cloud AI processing disabled. Future requests will not send data'),
        findsNothing,
      );
    });

    testWidgets('successful consent enablement updates UI state and shows success SnackBar', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final user = UserModel(
        id: 'u4',
        email: 'user4@example.com',
        fullName: 'New User',
        cloudAiConsent: false,
      );
      final fakeAuth = FakeAuthProvider(user)..shouldSucceed = true;

      await tester.pumpWidget(buildSettingsScreen(authProvider: fakeAuth));
      await tester.pumpAndSettle();

      await openPrivacySettings(tester);

      // Tap switch to enable
      await tester.tap(find.text('Cloud AI Processing Consent'));
      await tester.pumpAndSettle();

      // Consent dialog appears -> tap Enable Cloud AI
      await tester.tap(find.text('Enable Cloud AI'));
      await tester.pumpAndSettle();

      // Consent must now be true
      expect(fakeAuth.currentUser?.cloudAiConsent, isTrue);

      // Success SnackBar must be shown
      expect(find.text('Cloud AI processing enabled.'), findsOneWidget);
      expect(find.text('Enabled (Google Gemini & OpenAI)'), findsOneWidget);
    });
  });
}
