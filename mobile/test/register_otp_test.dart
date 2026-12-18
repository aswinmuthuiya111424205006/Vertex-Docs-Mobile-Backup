import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/auth/screens/register_screen.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';

class _FakeAuthProvider extends AuthProvider {
  bool sendOtpShouldSucceed = true;
  String? verifyTicketResult = 'a' * 64;
  bool registerShouldSucceed = true;

  String? lastSentEmail;
  String? lastVerifiedOtp;
  String? lastRegisteredTicket;

  @override
  Future<bool> sendRegistrationEmailOtp(String email) async {
    lastSentEmail = email;
    if (!sendOtpShouldSucceed) {
      return false;
    }
    return true;
  }

  @override
  Future<String?> verifyRegistrationEmailOtp({
    required String email,
    required String otp,
  }) async {
    lastVerifiedOtp = otp;
    return verifyTicketResult;
  }

  @override
  Future<bool> register({
    required String email,
    required String password,
    String? fullName,
    required String verificationTicket,
    required bool termsAccepted,
    required bool privacyNoticeAcknowledged,
    String? termsVersion,
    String? privacyPolicyVersion,
    bool cloudAiConsent = false,
    bool marketingOptIn = false,
  }) async {
    lastRegisteredTicket = verificationTicket;
    return registerShouldSucceed;
  }
}

void main() {
  Widget buildTestApp(_FakeAuthProvider auth) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<DocumentProvider>(
          create: (_) => DocumentProvider(),
        ),
      ],
      child: MaterialApp(
        home: const RegisterScreen(),
        routes: {
          '/dashboard': (_) => const Scaffold(body: Text('Dashboard Home')),
          '/legal/terms': (_) => const Scaffold(body: Text('Terms Page')),
          '/legal/privacy': (_) => const Scaffold(body: Text('Privacy Page')),
        },
      ),
    );
  }

  testWidgets(
    'removes Cloud AI and Marketing checkboxes and completes OTP registration flow',
    (tester) async {
      final auth = _FakeAuthProvider();
      await tester.pumpWidget(buildTestApp(auth));
      await tester.pumpAndSettle();

      // Verify optional Cloud AI & Marketing checkboxes are completely removed
      expect(find.textContaining('Enable Cloud AI'), findsNothing);
      expect(find.textContaining('Receive product updates'), findsNothing);

      // Create Account initially disabled
      final createBtnFinder = find.byKey(
        const Key('register_create_account_btn'),
      );
      expect(tester.widget<FilledButton>(createBtnFinder).onPressed, isNull);

      // Enter Full Name & Email
      await tester.enterText(
        find.byKey(const Key('register_fullname_field')),
        'Aswin Kumar',
      );
      await tester.enterText(
        find.byKey(const Key('register_email_field')),
        'aswin@example.com',
      );
      await tester.pumpAndSettle();

      // Tap Send OTP
      await tester.tap(find.byKey(const Key('register_send_otp_btn')));
      await tester.pumpAndSettle();
      expect(auth.lastSentEmail, 'aswin@example.com');

      // 6 OTP boxes & Verify OTP button appear
      expect(find.byKey(const Key('register_otp_box_0')), findsOneWidget);
      expect(find.byKey(const Key('register_otp_box_5')), findsOneWidget);
      expect(find.textContaining('Resend in'), findsOneWidget);

      // Paste 6-digit OTP into first box
      await tester.enterText(
        find.byKey(const Key('register_otp_box_0')),
        '482913',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('register_verify_otp_btn')));
      await tester.pumpAndSettle();
      expect(auth.lastVerifiedOtp, '482913');
      expect(
        find.byKey(const Key('register_email_verified_badge')),
        findsOneWidget,
      );
      expect(find.text('Email Verified'), findsOneWidget);

      // Enter Password & Confirm Password
      await tester.enterText(
        find.byKey(const Key('register_password_field')),
        'StrongPass123!',
      );
      await tester.enterText(
        find.byKey(const Key('register_confirm_password_field')),
        'StrongPass123!',
      );
      await tester.pumpAndSettle();

      // Accept Terms & Privacy Notice
      await tester.ensureVisible(
        find.byKey(const Key('register_terms_checkbox')),
      );
      await tester.tap(find.byKey(const Key('register_terms_checkbox')));
      await tester.tap(find.byKey(const Key('register_privacy_checkbox')));
      await tester.pumpAndSettle();

      // Create Account is now enabled
      expect(tester.widget<FilledButton>(createBtnFinder).onPressed, isNotNull);
      await tester.ensureVisible(createBtnFinder);
      await tester.tap(createBtnFinder);
      await tester.pumpAndSettle();

      expect(auth.lastRegisteredTicket, 'a' * 64);
      expect(find.text('Dashboard Home'), findsOneWidget);
    },
  );
}
