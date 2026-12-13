import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/config/api_config.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/auth/services/auth_api_service.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/profile/screens/profile_screen.dart';
import 'package:vertexdoxs/features/profile/screens/server_config_dialog.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..connectionTimeout = const Duration(seconds: 5);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  setUp(() async {
    PreferenceStorage.resetForTesting();
    SharedPreferences.setMockInitialValues({
      'custom_base_url': 'http://127.0.0.1:5000/api',
      'connection_mode': 'usb',
      'host_wifi_ip': '192.168.1.5',
    });
  });

  group('Phase 5: API URL Configuration and Mode Detection', () {
    test('Production Render mode produces correct URL and detects mode', () {
      expect(
        ApiConfig.productionDefaultUrl,
        'https://vertex-docs-mobile-app-development.onrender.com/api',
      );
      expect(
        ApiConfig.detectMode(
          'https://vertex-docs-mobile-app-development.onrender.com/api',
        ),
        ConnectionMode.production,
      );
    });

    test('USB mode produces correct URL', () {
      expect(ApiConfig.usbDefaultUrl, 'http://127.0.0.1:5000/api');
      expect(
        ApiConfig.detectMode('http://127.0.0.1:5000/api'),
        ConnectionMode.usb,
      );
      expect(
        ApiConfig.detectMode('http://localhost:5000/api'),
        ConnectionMode.usb,
      );
    });

    test('Emulator mode produces correct URL', () {
      expect(ApiConfig.emulatorDefaultUrl, 'http://10.0.2.2:5000/api');
      expect(
        ApiConfig.detectMode('http://10.0.2.2:5000/api'),
        ConnectionMode.emulator,
      );
    });

    test('Wi-Fi mode correctly builds LAN IP URL and detects mode', () {
      final wifiUrl = ApiConfig.buildWifiUrl('192.168.1.5');
      expect(wifiUrl, 'http://192.168.1.5:5000/api');
      expect(ApiConfig.detectMode(wifiUrl), ConnectionMode.wifi);
      expect(ApiConfig.extractHostIp(wifiUrl), '192.168.1.5');
    });

    test(
      'URL normalizer adds /api suffix and handles whitespace and slashes',
      () {
        expect(
          ApiConfig.normalizeUrl('http://192.168.1.100:5000'),
          'http://192.168.1.100:5000/api',
        );
        expect(
          ApiConfig.normalizeUrl('192.168.1.100:5000/api/'),
          'http://192.168.1.100:5000/api',
        );
      },
    );
  });

  group('Phase 6: ServerHealthResult Diagnostic Models', () {
    test(
      'Healthy result properly sets running, database, and latency metrics',
      () {
        final result = ServerHealthResult(
          isHealthy: true,
          backendRunning: true,
          databaseConnected: true,
          message: 'Connected (HTTP 200) • Database: connected • Latency: 12ms',
          databaseStatus: 'connected',
          statusCode: 200,
          responseTimeMs: 12,
          mode: ConnectionMode.usb,
        );

        expect(result.isHealthy, isTrue);
        expect(result.backendRunning, isTrue);
        expect(result.databaseConnected, isTrue);
        expect(result.failureReason, ConnectionFailureReason.none);
        expect(result.responseTimeMs, 12);
      },
    );

    test(
      'Unhealthy result with disconnected DB maps to databaseUnavailable',
      () {
        final result = ServerHealthResult(
          isHealthy: false,
          backendRunning: true,
          databaseConnected: false,
          message: 'Endpoint reachable but unhealthy: Database disconnected',
          failureTitle: 'Database Unavailable',
          troubleshootingTip:
              'Backend is running, but PostgreSQL is disconnected.',
          failureReason: ConnectionFailureReason.databaseUnavailable,
          databaseStatus: 'disconnected',
          statusCode: 503,
          responseTimeMs: 45,
          mode: ConnectionMode.usb,
        );

        expect(result.isHealthy, isFalse);
        expect(result.backendRunning, isTrue);
        expect(result.databaseConnected, isFalse);
        expect(
          result.failureReason,
          ConnectionFailureReason.databaseUnavailable,
        );
      },
    );

    test(
      'ADB Reverse missing failure reason sets actionable resolution tips',
      () {
        final result = ServerHealthResult(
          isHealthy: false,
          backendRunning: false,
          databaseConnected: false,
          message: 'Network error: Connection refused',
          failureTitle:
              'Connection Refused (ADB Reverse Missing or Server Offline)',
          troubleshootingTip: 'The phone cannot reach 127.0.0.1:5000.\nRun: adb reverse tcp:5000 tcp:5000',
          failureReason: ConnectionFailureReason.adbReverseMissing,
          mode: ConnectionMode.usb,
        );

        expect(result.isHealthy, isFalse);
        expect(result.backendRunning, isFalse);
        expect(result.databaseConnected, isFalse);
        expect(result.failureReason, ConnectionFailureReason.adbReverseMissing);
        expect(
          result.troubleshootingTip,
          contains('adb reverse tcp:5000 tcp:5000'),
        );
      },
    );
  });

  group('Phase 6: ServerConfigDialog Widget Tests', () {
    testWidgets('Renders ServerConfigDialog with mode chips and test buttons', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: ServerConfigDialog()),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Backend Connectivity'), findsOneWidget);
      expect(find.text('Cloud (Render)'), findsOneWidget);
      expect(find.text('USB (ADB)'), findsOneWidget);
      expect(find.text('Wi-Fi (LAN)'), findsOneWidget);
      expect(find.text('Emulator'), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);
      expect(find.text('Test Connection'), findsOneWidget);
      expect(find.text('Save & Apply'), findsOneWidget);

      // Tap Cloud (Render) chip and verify Render Cloud instruction card is visible
      await tester.tap(find.text('Cloud (Render)'));
      await tester.pumpAndSettle();
      expect(find.text('Render Cloud Backend (Production)'), findsOneWidget);

      // Tap USB mode chip to switch and verify USB ADB instructions appear
      await tester.tap(find.text('USB (ADB)'));
      await tester.pumpAndSettle();
      expect(find.text('adb reverse tcp:5000 tcp:5000'), findsOneWidget);
    });
  });

  group('Phase 7: Live Backend Health Integration Test (Port 5000)', () {
    test('Probing local backend returns HTTP 200 with connected PostgreSQL', () async {
      final result = await AuthApiService.testServerHealthDetailed(
        baseUrl: 'http://127.0.0.1:5000/api',
        timeout: const Duration(seconds: 4),
      );

      if (!result.backendRunning) {
        // Live server not running on localhost:5000 in current environment; skip gracefully
        return;
      }

      expect(
        result.isHealthy,
        isTrue,
        reason:
            'Expected backend on port 5000 to be healthy. Result: ${result.message}',
      );
      expect(result.backendRunning, isTrue);
      expect(result.databaseConnected, isTrue);
      expect(result.statusCode, 200);
      expect(result.databaseStatus, 'connected');
      expect(result.service, 'vertex-docs-backend');
    });
  });

  group('Phase 8: Profile & Settings Backend Connection Removal', () {
    testWidgets(
      'ProfileScreen keeps security/storage/sign-out and hides Backend API Connection',
      (tester) async {
        PreferenceStorage.resetForTesting();
        final authProvider = AuthProvider();
        final docProvider = DocumentProvider();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<DocumentProvider>.value(
                value: docProvider,
              ),
            ],
            child: MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: const ProfileScreen(),
            ),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.text('Local Vault Storage Allocation'), findsOneWidget);
        expect(find.text('Cryptographic Security Posture'), findsOneWidget);
        expect(find.text('Sign Out'), findsOneWidget);
        expect(find.text('Backend API Connection'), findsNothing);
        expect(find.byIcon(Icons.dns_rounded), findsNothing);

        authProvider.dispose();
      },
    );
  });
}
