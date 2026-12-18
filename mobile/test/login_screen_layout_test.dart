import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/network/api_client.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/auth/screens/login_screen.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/shared/widgets/google_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('LoginScreen Google Button Responsive & Visibility Tests', () {
    testWidgets(
      '1. Google Button is visible on 360x640 screen without scrolling',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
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

        final googleButton = find.text('Continue with Google');
        expect(googleButton, findsOneWidget);

        final RenderBox box = tester.renderObject(googleButton);
        final position = box.localToGlobal(Offset.zero);

        // Button must be within screen boundary (top Y + height < 640)
        expect(position.dy, lessThan(600.0));
        expect(position.dy + box.size.height, lessThan(640.0));
        expect(find.byType(GoogleLogo), findsOneWidget);
      },
    );

    testWidgets('2. Google Button is visible on 393x800 standard screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 800);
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

      final googleButton = find.text('Continue with Google');
      expect(googleButton, findsOneWidget);

      final RenderBox box = tester.renderObject(googleButton);
      final position = box.localToGlobal(Offset.zero);
      expect(position.dy, lessThan(700.0));
    });

    testWidgets(
      '3. Unconfigured Google OAuth triggers clean error message on tap',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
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

        await tester.tap(find.text('Continue with Google'));
        await tester.pumpAndSettle();

        // Clear, actionable error snackbar shown
        expect(
          find.textContaining('Google Sign-In is not configured'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '4. Capture small screen (360x640) screenshot showing Google button',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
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
              home: RepaintBoundary(
                key: repaintKey,
                child: const LoginScreen(),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        await tester.runAsync(() async {
          final boundary =
              repaintKey.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1.0);
          final byteData = await image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final bytes = byteData!.buffer.asUint8List();
          final outDir = Directory(
            r'C:\Users\aswin\.gemini\antigravity\brain\0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe',
          );
          if (!outDir.existsSync()) outDir.createSync(recursive: true);
          final file = File(
            '${outDir.path}\\vertex_docs_login_screen_small_device_360x640.png',
          );
          await file.writeAsBytes(bytes);
        });
      },
    );

    testWidgets(
      '5. Slow login renders wake-up notice after 3s and shows clear timeout message',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        ApiClient.setHttpClientForTesting(
          MockClient((request) async {
            if (request.url.path.endsWith('/auth/login')) {
              await Future.delayed(const Duration(seconds: 35));
              return http.Response(jsonEncode({'status': 'late'}), 200);
            }
            return http.Response(jsonEncode({'status': 'ok'}), 200);
          }),
        );

        final authProvider = AuthProvider();
        final docProvider = _CountingDocumentProvider();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<DocumentProvider>.value(
                value: docProvider,
              ),
            ],
            child: const MaterialApp(home: LoginScreen()),
          ),
        );

        await tester.enterText(
          find.byType(TextFormField).at(0),
          'user@example.com',
        );
        await tester.enterText(
          find.byType(TextFormField).at(1),
          'Password123!',
        );
        final signInFinder = find.text('Sign In');
        await tester.ensureVisible(signInFinder);
        await tester.tap(signInFinder);
        await tester.pump();

        expect(find.byKey(const Key('login_wakeup_notice')), findsNothing);

        // Advance past 3s wake-up notice threshold while still waiting on server.
        await tester.pump(const Duration(seconds: 4));
        expect(find.byKey(const Key('login_wakeup_notice')), findsOneWidget);

        // Advance past initial + cold-start retry 30s timeouts and consume delayed mock timers cleanly.
        await tester.pump(const Duration(seconds: 27));
        await tester.pump(const Duration(seconds: 30));
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('login_wakeup_notice')), findsNothing);
        expect(find.textContaining('timed out'), findsOneWidget);
        expect(find.textContaining('Invalid email or password'), findsNothing);

        authProvider.dispose();
      },
    );

    testWidgets(
      '6. Successful login calls setUserId and loadDocuments only once',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        ApiClient.setHttpClientForTesting(
          MockClient((request) async {
            if (request.url.path.endsWith('/auth/login')) {
              return http.Response(
                jsonEncode({
                  'accessToken': 'jwt_access_single_load',
                  'refreshToken': 'jwt_refresh_single_load',
                  'user': {
                    'id': 'user_single_1',
                    'email': 'user@example.com',
                    'fullName': 'Single Load User',
                    'role': 'USER',
                    'storagePlan': 'SUBSCRIPTION',
                    'subscriptionStatus': 'ACTIVE',
                    'hasCloudAccess': true,
                  },
                }),
                200,
              );
            }
            return http.Response(jsonEncode({'status': 'ok'}), 200);
          }),
        );

        final authProvider = AuthProvider();
        final docProvider = _CountingDocumentProvider();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<DocumentProvider>.value(
                value: docProvider,
              ),
            ],
            child: MaterialApp(
              home: const LoginScreen(),
              routes: {
                '/dashboard': (_) => const Scaffold(body: Text('Dashboard')),
              },
            ),
          ),
        );

        await tester.enterText(
          find.byType(TextFormField).at(0),
          'user@example.com',
        );
        await tester.enterText(
          find.byType(TextFormField).at(1),
          'Password123!',
        );
        final signInFinder = find.text('Sign In');
        await tester.ensureVisible(signInFinder);
        await tester.tap(signInFinder);
        await tester.pumpAndSettle();

        expect(docProvider.setUserIdCalls, 1);
        expect(docProvider.loadDocumentsCalls, 1);
        expect(docProvider.lastCloudAccess, isTrue);
        expect(docProvider.lastStoragePlan, 'SUBSCRIPTION');
        expect(find.text('Dashboard'), findsOneWidget);

        authProvider.dispose();
      },
    );

    testWidgets(
      '7. Recoverable cold-start failure stops spinner, shows Retry banner, preserves inputs, and recovers on retry',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        int loginCalls = 0;
        int healthCalls = 0;
        ApiClient.setHttpClientForTesting(
          MockClient((request) async {
            if (request.url.path.endsWith('/health')) {
              healthCalls++;
              return http.Response('{"status":"healthy"}', 200);
            }
            if (request.url.path.endsWith('/auth/login')) {
              loginCalls++;
              if (loginCalls <= 2) {
                return http.Response(
                  jsonEncode({
                    'error': 'ServiceUnavailable',
                    'message': 'Backend server is waking up (503).',
                  }),
                  503,
                );
              }
              return http.Response(
                jsonEncode({
                  'accessToken': 'jwt_access_retry',
                  'refreshToken': 'jwt_refresh_retry',
                  'user': {
                    'id': 'user_retry_1',
                    'email': 'retry.user@example.com',
                    'fullName': 'Retry User',
                    'role': 'USER',
                    'storagePlan': 'FREE',
                    'subscriptionStatus': 'FREE',
                    'hasCloudAccess': false,
                  },
                }),
                200,
              );
            }
            return http.Response('{}', 404);
          }),
        );

        final authProvider = AuthProvider();
        final docProvider = _CountingDocumentProvider();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<DocumentProvider>.value(
                value: docProvider,
              ),
            ],
            child: MaterialApp(
              home: const LoginScreen(),
              routes: {
                '/dashboard': (_) => const Scaffold(body: Text('Dashboard')),
              },
            ),
          ),
        );

        await tester.enterText(
          find.byType(TextFormField).at(0),
          'retry.user@example.com',
        );
        await tester.enterText(
          find.byType(TextFormField).at(1),
          'StrongPass123!',
        );
        final signInFinder = find.text('Sign In');
        await tester.ensureVisible(signInFinder);
        await tester.tap(signInFinder);
        await tester.pumpAndSettle();

        // First two attempts (initial + cold-start auto-wake retry) failed with 503
        expect(loginCalls, 2);
        expect(healthCalls, 1);
        expect(authProvider.isLoading, isFalse);
        expect(find.byKey(const Key('login_retry_banner')), findsOneWidget);
        expect(find.byKey(const Key('login_retry_button')), findsOneWidget);

        // Entered email & password are preserved
        expect(find.text('retry.user@example.com'), findsOneWidget);
        expect(find.text('StrongPass123!'), findsOneWidget);

        // Tap Retry -> succeeds on 3rd attempt
        await tester.ensureVisible(find.byKey(const Key('login_retry_button')));
        await tester.tap(find.byKey(const Key('login_retry_button')));
        await tester.pumpAndSettle();

        expect(loginCalls, 3);
        expect(find.text('Dashboard'), findsOneWidget);
        authProvider.dispose();
      },
    );
  });
}

class _CountingDocumentProvider extends DocumentProvider {
  int setUserIdCalls = 0;
  int loadDocumentsCalls = 0;
  bool lastCloudAccess = false;
  String? lastStoragePlan;

  @override
  void updateSubscriptionStatus(bool hasCloudAccess, String? storagePlan) {
    lastCloudAccess = hasCloudAccess;
    lastStoragePlan = storagePlan;
    super.updateSubscriptionStatus(hasCloudAccess, storagePlan);
  }

  @override
  Future<void> setUserId(String? userId) {
    setUserIdCalls++;
    return super.setUserId(userId);
  }

  @override
  Future<void> loadDocuments([String? userId]) async {
    loadDocumentsCalls++;
  }
}
