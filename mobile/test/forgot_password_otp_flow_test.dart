import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vertexdoxs/core/network/api_client.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/auth/screens/forgot_password_screen.dart';
import 'package:vertexdoxs/features/auth/screens/login_screen.dart';
import 'package:vertexdoxs/features/auth/screens/reset_password_screen.dart';
import 'package:vertexdoxs/features/auth/screens/verify_reset_otp_screen.dart';

Widget _wrapWithAuth(Widget child) {
  return ChangeNotifierProvider<AuthProvider>(
    create: (_) => AuthProvider(),
    child: MaterialApp(home: child),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    ApiClient.resetHttpClientForTesting();
  });

  group('Forgot Password Email OTP Flow', () {
    testWidgets('1. LoginScreen navigates to ForgotPasswordScreen', (
      tester,
    ) async {
      await tester.pumpWidget(_wrapWithAuth(const LoginScreen()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Forgot Password?'));
      await tester.tap(find.text('Forgot Password?'));
      await tester.pumpAndSettle();

      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    });

    testWidgets('2. ForgotPasswordScreen validates email and navigates to VerifyResetOtpScreen', (
      tester,
    ) async {
      ApiClient.setHttpClientForTesting(
        MockClient((request) async {
          if (request.url.path.endsWith('/auth/forgot-password')) {
            return http.Response(
              jsonEncode({
                'message':
                    'If an account with this email address exists, a 6-digit verification code has been sent.',
                'emailDelivered': true,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{}', 404);
        }),
      );

      await tester.pumpWidget(_wrapWithAuth(const ForgotPasswordScreen()));
      await tester.pumpAndSettle();

      // Submit invalid empty email
      await tester.tap(find.text('Send Reset Code'));
      await tester.pumpAndSettle();
      expect(find.text('Email address is required'), findsOneWidget);

      // Enter valid email and submit
      await tester.enterText(
        find.byType(TextFormField).first,
        'user@example.com',
      );
      await tester.tap(find.text('Send Reset Code'));
      await tester.pumpAndSettle();

      expect(find.byType(VerifyResetOtpScreen), findsOneWidget);
      expect(find.textContaining('u**r@example.com'), findsOneWidget);
    });

    testWidgets('3. VerifyResetOtpScreen shows countdown, 60s resend cooldown, handles API error and success', (
      tester,
    ) async {
      int forgotCalls = 0;
      ApiClient.setHttpClientForTesting(
        MockClient((request) async {
          if (request.url.path.endsWith('/auth/verify-reset-otp')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            if (body['otp'] == '000000') {
              return http.Response(
                jsonEncode({'message': 'Invalid verification code.'}),
                400,
                headers: {'content-type': 'application/json'},
              );
            }
            return http.Response(
              jsonEncode({
                'message': 'Verification code verified successfully.',
                'resetToken': 'a' * 64,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/auth/forgot-password')) {
            forgotCalls++;
            return http.Response(
              jsonEncode({'message': 'Sent', 'emailDelivered': true}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{}', 404);
        }),
      );

      await tester.pumpWidget(
        _wrapWithAuth(const VerifyResetOtpScreen(email: 'user@example.com')),
      );
      await tester.pump();

      // Countdown and cooldown start at 05:00 and 60s
      expect(find.textContaining('Code expires in 05:00'), findsOneWidget);
      expect(find.text('Resend OTP in 60s'), findsOneWidget);

      // Advance 61 seconds -> resend becomes enabled
      await tester.pump(const Duration(seconds: 61));
      expect(find.text('Resend OTP'), findsOneWidget);

      await tester.tap(find.text('Resend OTP'));
      await tester.pumpAndSettle();
      expect(forgotCalls, equals(1));

      // Incorrect OTP displays API error
      await tester.enterText(find.byType(TextFormField).first, '000000');
      await tester.tap(find.text('Verify Code'));
      await tester.pumpAndSettle();
      expect(find.text('Invalid verification code.'), findsWidgets);

      // Valid OTP navigates to ResetPasswordScreen
      await tester.enterText(find.byType(TextFormField).first, '123456');
      await tester.tap(find.text('Verify Code'));
      await tester.pumpAndSettle();
      expect(find.byType(ResetPasswordScreen), findsOneWidget);
    });

    testWidgets('4. ResetPasswordScreen validates mismatch, calls resetPassword, and returns to LoginScreen', (
      tester,
    ) async {
      ApiClient.setHttpClientForTesting(
        MockClient((request) async {
          if (request.url.path.endsWith('/auth/reset-password')) {
            return http.Response(
              jsonEncode({
                'message': 'Password has been reset successfully.',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{}', 404);
        }),
      );

      await tester.pumpWidget(
        _wrapWithAuth(
          ResetPasswordScreen(
            email: 'user@example.com',
            resetToken: 'a' * 64,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'NewSecure123');
      await tester.enterText(fields.at(1), 'Mismatch123');
      await tester.ensureVisible(find.text('Reset Password'));
      await tester.tap(find.text('Reset Password'));
      await tester.pumpAndSettle();

      expect(find.text('Passwords do not match'), findsOneWidget);

      await tester.enterText(fields.at(1), 'NewSecure123');
      await tester.ensureVisible(find.text('Reset Password'));
      await tester.tap(find.text('Reset Password'));
      await tester.pumpAndSettle();

      expect(find.text('Password Updated'), findsOneWidget);
      await tester.tap(find.text('Return to Sign In'));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });
}
