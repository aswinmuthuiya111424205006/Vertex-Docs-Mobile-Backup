import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vertexdoxs/features/auth/models/user_model.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/auth/screens/authenticator_login_screen.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/profile/screens/account_security_screen.dart';

class _FakeMfaAuthProvider extends AuthProvider {
  String? lastMfaCode;
  bool shouldPassMfa = true;

  @override
  Future<bool> verifyMfaLogin(String code) async {
    lastMfaCode = code;
    if (!shouldPassMfa) {
      return false;
    }
    setCurrentUserForTesting(
      UserModel(
        id: 'u1',
        email: 'mfa@example.com',
        fullName: 'MFA User',
        role: 'USER',
        storagePlan: 'FREE',
        subscriptionStatus: 'FREE',
        storageQuotaBytes: 1000,
        storageUsedBytes: 0,
        hasCloudAccess: false,
      ),
    );
    return true;
  }
}

void main() {
  testWidgets(
    'AuthenticatorLoginScreen has no Resend button and verifies 6-digit TOTP',
    (tester) async {
      final auth = _FakeMfaAuthProvider();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<DocumentProvider>(
              create: (_) => DocumentProvider(),
            ),
          ],
          child: MaterialApp(
            home: const AuthenticatorLoginScreen(email: 'mfa@example.com'),
            routes: {
              '/dashboard': (_) => const Scaffold(body: Text('Dashboard Home')),
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Resend'), findsNothing);
      await tester.enterText(
        find.byKey(const Key('mfa_login_code_field')),
        '123456',
      );
      await tester.tap(find.byKey(const Key('mfa_login_verify_btn')));
      await tester.pumpAndSettle();

      expect(auth.lastMfaCode, '123456');
      expect(find.text('Dashboard Home'), findsOneWidget);
    },
  );

  testWidgets(
    'AccountSecurityScreen displays Authenticator status and Secure Logout',
    (tester) async {
      final auth = _FakeMfaAuthProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: auth,
          child: const MaterialApp(
            home: AccountSecurityScreen(
              initialSecurityStatus: {
                'email': 'mfa@example.com',
                'emailVerified': true,
                'mfaEnabled': false,
                'factors': <Map<String, dynamic>>[],
                'recentEvents': <Map<String, dynamic>>[],
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('security_mfa_status_chip')), findsOneWidget);
      expect(find.byKey(const Key('security_enable_mfa_btn')), findsOneWidget);
      expect(find.byKey(const Key('security_logout_btn')), findsOneWidget);
    },
  );
}
