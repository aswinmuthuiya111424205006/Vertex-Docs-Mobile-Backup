import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vertexdoxs/core/config/api_config.dart';
import 'package:vertexdoxs/core/network/api_client.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/core/storage/token_storage.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/auth/screens/login_screen.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    PreferenceStorage.resetForTesting();
    ApiClient.resetHttpClientForTesting();
    ApiClient.retryDelays = [Duration.zero, Duration.zero];
  });

  tearDown(() {
    ApiClient.resetHttpClientForTesting();
  });

  Widget buildLoginApp(AuthProvider auth) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<DocumentProvider>(
          create: (_) => DocumentProvider(),
        ),
      ],
      child: MaterialApp(
        home: const LoginScreen(),
        routes: {
          '/dashboard': (_) => const Scaffold(body: Text('Dashboard Home')),
        },
      ),
    );
  }

  test('ApiClient uses 55s loginTimeout and Render default production URL', () {
    expect(ApiClient.loginTimeout, const Duration(seconds: 55));
    expect(
      ApiConfig.productionDefaultUrl,
      'https://vertex-docs-mobile-app-development.onrender.com/api',
    );
  });

  testWidgets(
    'Login handles SocketException, shows Retry, and succeeds on Retry',
    (tester) async {
      int loginCalls = 0;
      ApiClient.setHttpClientForTesting(
        MockClient((req) async {
          if (req.url.path.endsWith('/auth/login')) {
            loginCalls++;
            if (loginCalls == 1) {
              throw const SocketException('Connection refused');
            }
            return http.Response(
              jsonEncode({
                'accessToken': 'acc-123',
                'refreshToken': 'ref-456',
                'user': {
                  'id': 'u1',
                  'email': 'user@example.com',
                  'fullName': 'Test User',
                  'role': 'USER',
                  'storagePlan': 'FREE',
                  'subscriptionStatus': 'FREE',
                  'storageQuotaBytes': 104857600,
                  'storageUsedBytes': 0,
                  'hasCloudAccess': false,
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{"status":"healthy"}', 200);
        }),
      );

      final auth = AuthProvider();
      await tester.pumpWidget(buildLoginApp(auth));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'user@example.com',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Password123!',
      );

      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      // Retry banner appears on SocketException
      expect(find.byKey(const Key('login_retry_banner')), findsOneWidget);
      expect(find.byKey(const Key('login_retry_button')), findsOneWidget);

      // Tap Retry -> succeeds and navigates to /dashboard
      await tester.tap(find.byKey(const Key('login_retry_button')));
      await tester.pumpAndSettle();

      expect(loginCalls, 2);
      expect(find.text('Dashboard Home'), findsOneWidget);
      expect(await TokenStorage.getAccessToken(), 'acc-123');

      await auth.logout();
      expect(await TokenStorage.getAccessToken(), isNull);
    },
  );

  testWidgets(
    'Invalid credentials (401) shows actual error instead of Retry banner',
    (tester) async {
      ApiClient.setHttpClientForTesting(
        MockClient((req) async {
          return http.Response(
            jsonEncode({
              'error': 'Unauthorized',
              'message': 'Invalid email or password.',
            }),
            401,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final auth = AuthProvider();
      await tester.pumpWidget(buildLoginApp(auth));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'user@example.com',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'WrongPass123!',
      );

      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('login_retry_banner')), findsNothing);
      expect(find.text('Invalid email or password.'), findsOneWidget);
    },
  );
}
