import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/config/api_config.dart';
import 'package:vertexdoxs/core/constants/api_endpoints.dart';
import 'package:vertexdoxs/core/network/api_exceptions.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/auth/screens/login_screen.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/shared/widgets/google_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Vertex Docs Mobile — Google Sign-In Architecture & UI Tests', () {
    test('1. ApiConfig & ApiEndpoints Google OAuth contract verification', () {
      expect(ApiEndpoints.googleAuth, equals('/auth/google'));
      expect(ApiConfig.googleWebClientId, isA<String>());
      // Default compile-time should be unconfigured unless passed via --dart-define
      expect(
        ApiConfig.isGoogleSignInConfigured,
        equals(ApiConfig.googleWebClientId.trim().isNotEmpty),
      );
    });

    testWidgets(
      '2. LoginScreen displays Email/Password form, OR divider, and Continue with Google button',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: const MaterialApp(home: LoginScreen()),
          ),
        );

        await tester.pumpAndSettle();

        // Verify Brand & Headers
        expect(find.text('Welcome to Vertex Docs'), findsOneWidget);
        expect(find.text('Email Address'), findsOneWidget);
        expect(find.text('Password'), findsOneWidget);
        expect(find.text('Forgot Password?'), findsOneWidget);
        expect(find.text('Sign In'), findsOneWidget);

        // Verify OR divider
        expect(find.text('OR'), findsOneWidget);

        // Verify Continue with Google button and Google logo
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.byType(GoogleLogo), findsOneWidget);
      },
    );

    testWidgets(
      '3. Tapping Continue with Google displays clear feedback when build-time Client ID is unset',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: const MaterialApp(home: LoginScreen()),
          ),
        );

        await tester.pumpAndSettle();

        // Tap the Continue with Google button
        await tester.tap(find.text('Continue with Google'));
        await tester.pumpAndSettle();

        // Verify clean error snackbar instructing build-time configuration
        expect(
          find.textContaining('Google Sign-In is not configured'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '4. GoogleLogo widget paints standard 4-color arcs without error',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: Center(child: GoogleLogo(size: 32))),
          ),
        );

        await tester.pumpAndSettle();
        expect(find.byType(GoogleLogo), findsOneWidget);
      },
    );

    testWidgets('5. Capture LoginScreen with Google Sign-In screenshot', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final repaintKey = GlobalKey();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: RepaintBoundary(key: repaintKey, child: const LoginScreen()),
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        final boundary =
            repaintKey.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        final bytes = byteData!.buffer.asUint8List();
        final outDir = Directory(
          r'C:\Users\aswin\.gemini\antigravity\brain\0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe',
        );
        if (!outDir.existsSync()) outDir.createSync(recursive: true);
        final file = File(
          '${outDir.path}\\vertex_docs_login_screen_with_google.png',
        );
        await file.writeAsBytes(bytes);
      });
    });
  });

  group(
    'AuthProvider.signInWithGoogle — Success, Cancellation & Error Handling',
    () {
      tearDown(() {
        AuthProvider.isGoogleConfiguredOverride = null;
        AuthProvider.googleIdTokenFetcherOverride = null;
        AuthProvider.googleAuthApiCallerOverride = null;
      });

      test(
        '6. Successful Google Sign-In updates currentUser and clears errors',
        () async {
          AuthProvider.isGoogleConfiguredOverride = true;
          AuthProvider.googleIdTokenFetcherOverride = () async =>
              'mock-google-id-token-12345';
          AuthProvider.googleAuthApiCallerOverride = (idToken) async {
            expect(idToken, equals('mock-google-id-token-12345'));
            return {
              'accessToken': 'jwt-access-token',
              'refreshToken': 'jwt-refresh-token',
              'user': {
                'id': 'user-google-1',
                'email': 'google.user@example.com',
                'fullName': 'Google User',
                'role': 'USER',
                'storagePlan': 'FREE',
                'subscriptionStatus': 'FREE',
                'hasCloudAccess': false,
              },
            };
          };

          final provider = AuthProvider();
          final ok = await provider.signInWithGoogle();

          expect(ok, isTrue);
          expect(provider.isAuthenticated, isTrue);
          expect(
            provider.currentUser?.email,
            equals('google.user@example.com'),
          );
          expect(provider.errorMessage, isNull);
          provider.dispose();
        },
      );

      test('7. User cancellation (null account or sign_in_canceled) returns false without error banner', () async {
        AuthProvider.isGoogleConfiguredOverride = true;
        AuthProvider.googleIdTokenFetcherOverride = () async => null;

        final provider = AuthProvider();
        final cancelledNull = await provider.signInWithGoogle();
        expect(cancelledNull, isFalse);
        expect(provider.errorMessage, isNull);

        AuthProvider.googleIdTokenFetcherOverride = () async {
          throw PlatformException(
            code: 'sign_in_canceled',
            message: 'User cancelled',
          );
        };
        final cancelledPlatform = await provider.signInWithGoogle();
        expect(cancelledPlatform, isFalse);
        expect(provider.errorMessage, isNull);
      });

      test(
        '8. Network failure surfaces clear offline/network error message',
        () async {
          AuthProvider.isGoogleConfiguredOverride = true;
          AuthProvider.googleIdTokenFetcherOverride = () async {
            throw PlatformException(
              code: 'network_error',
              message: 'ApiException: 7',
            );
          };

          final provider = AuthProvider();
          expect(await provider.signInWithGoogle(), isFalse);
          expect(
            provider.errorMessage,
            contains('Network error during Google Sign-In'),
          );

          AuthProvider.googleIdTokenFetcherOverride = () async =>
              'mock-google-id-token';
          AuthProvider.googleAuthApiCallerOverride = (_) async {
            throw NetworkException(
              'No internet connection. Please check your network.',
            );
          };
          expect(await provider.signInWithGoogle(), isFalse);
          expect(provider.errorMessage, contains('No internet connection'));
        },
      );

      test(
        '9. Invalid Google ID token from backend surfaces 401 message',
        () async {
          AuthProvider.isGoogleConfiguredOverride = true;
          AuthProvider.googleIdTokenFetcherOverride = () async =>
              'invalid-token';
          AuthProvider.googleAuthApiCallerOverride = (_) async {
            throw ApiException(
              statusCode: 401,
              errorType: 'Unauthorized',
              message: 'Invalid or expired Google ID token',
            );
          };

          final provider = AuthProvider();
          expect(await provider.signInWithGoogle(), isFalse);
          expect(
            provider.errorMessage,
            contains('Invalid or expired Google ID token'),
          );
        },
      );

      test('10. Android OAuth DEVELOPER_ERROR (ApiException: 10) surfaces actionable message', () async {
        AuthProvider.isGoogleConfiguredOverride = true;
        AuthProvider.googleIdTokenFetcherOverride = () async {
          throw PlatformException(
            code: 'sign_in_failed',
            message: 'com.google.android.gms.common.api.ApiException: 10: ',
          );
        };

        final provider = AuthProvider();
        expect(await provider.signInWithGoogle(), isFalse);
        expect(provider.errorMessage, contains('Code 10'));
        expect(provider.errorMessage, contains('SHA-1'));
      });

      test('11. R8-obfuscated Play Services errors (g6: 10 / g6: 7) surface actionable messages', () async {
        AuthProvider.isGoogleConfiguredOverride = true;
        AuthProvider.googleIdTokenFetcherOverride = () async {
          throw PlatformException(
            code: 'sign_in_failed',
            message: 'g6: 10:',
          );
        };

        final provider = AuthProvider();
        expect(await provider.signInWithGoogle(), isFalse);
        expect(provider.errorMessage, contains('Code 10'));
        expect(provider.errorMessage, contains('com.jmvertex.vertexdoxs'));

        AuthProvider.googleIdTokenFetcherOverride = () async {
          throw PlatformException(
            code: 'sign_in_failed',
            message: 'g6: 7:',
          );
        };
        expect(await provider.signInWithGoogle(), isFalse);
        expect(provider.errorMessage, contains('Network error'));
      });
    },
  );
}
