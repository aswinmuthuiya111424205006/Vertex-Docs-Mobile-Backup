import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/config/api_config.dart';
import 'package:vertexdoxs/core/constants/api_endpoints.dart';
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
      expect(ApiConfig.isGoogleSignInConfigured, equals(ApiConfig.googleWebClientId.trim().isNotEmpty));
    });

    testWidgets('2. LoginScreen displays Email/Password form, OR divider, and Continue with Google button',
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
          child: const MaterialApp(
            home: LoginScreen(),
          ),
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
    });

    testWidgets('3. Tapping Continue with Google displays clear feedback when build-time Client ID is unset',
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
          child: const MaterialApp(
            home: LoginScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap the Continue with Google button
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      // Verify clean error snackbar instructing build-time configuration
      expect(find.textContaining('Google Sign-In is not configured'), findsOneWidget);
    });

    testWidgets('4. GoogleLogo widget paints standard 4-color arcs without error', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: GoogleLogo(size: 32),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.byType(GoogleLogo), findsOneWidget);
    });

    testWidgets('5. Capture LoginScreen with Google Sign-In screenshot', (WidgetTester tester) async {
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
            home: RepaintBoundary(
              key: repaintKey,
              child: const LoginScreen(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        final boundary = repaintKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        final bytes = byteData!.buffer.asUint8List();
        final outDir = Directory(r'C:\Users\aswin\.gemini\antigravity\brain\0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe');
        if (!outDir.existsSync()) outDir.createSync(recursive: true);
        final file = File('${outDir.path}\\vertex_docs_login_screen_with_google.png');
        await file.writeAsBytes(bytes);
      });
    });
  });
}
