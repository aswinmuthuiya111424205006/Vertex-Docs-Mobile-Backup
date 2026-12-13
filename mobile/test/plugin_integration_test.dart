import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/network/dio_client.dart';
import 'package:vertexdoxs/core/security/biometric_service.dart';
import 'package:vertexdoxs/core/utils/crypto_utils.dart';
import 'package:vertexdoxs/core/utils/url_launcher_utils.dart';
import 'package:vertexdoxs/features/notifications/services/notification_service.dart';
import 'package:vertexdoxs/features/subscription/services/in_app_purchase_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('CryptoUtils SHA-256 & Integrity Tests', () {
    test(
      'calculateStringSha256 returns standard hex digest for sample text',
      () {
        const input = 'VertexDocsSecurePayload2026';
        final hash = CryptoUtils.calculateStringSha256(input);

        expect(hash, isNotEmpty);
        expect(hash.length, 64);
        // Deterministic check
        expect(hash, CryptoUtils.calculateStringSha256(input));
      },
    );

    test('calculateSha256 computes consistent hash from Uint8List', () {
      final bytes = Uint8List.fromList(
        utf8.encode('PDF_DOCUMENT_BINARY_STREAM'),
      );
      final hash = CryptoUtils.calculateSha256(bytes);

      expect(hash, isNotEmpty);
      expect(hash.length, 64);
      expect(hash, CryptoUtils.calculateSha256(bytes));
    });

    test('calculateFileSha256 hashes physical file on disk', () async {
      final tempDir = Directory.systemTemp.createTempSync('vertex_test_');
      final tempFile = File('${tempDir.path}/test_doc.txt');
      await tempFile.writeAsString('Confidential Legal Contract Content');

      final hash = await CryptoUtils.calculateFileSha256(tempFile);
      expect(hash, isNotEmpty);
      expect(hash.length, 64);

      tempDir.deleteSync(recursive: true);
    });
  });

  group('BiometricService App Lock & State Tests', () {
    test('isBiometricLockEnabled defaults to false on fresh install', () async {
      final isEnabled = await BiometricService.isBiometricLockEnabled();
      expect(isEnabled, isFalse);
    });

    test('setBiometricLockEnabled persists preference correctly', () async {
      await BiometricService.setBiometricLockEnabled(true);
      expect(await BiometricService.isBiometricLockEnabled(), isTrue);

      await BiometricService.setBiometricLockEnabled(false);
      expect(await BiometricService.isBiometricLockEnabled(), isFalse);
    });
  });

  group('DioClient Configuration & Network Setup Tests', () {
    test(
      'DioClient initializes with configured API timeouts and headers',
      () async {
        final dio = await DioClient.getInstance();

        expect(dio.options.connectTimeout, const Duration(seconds: 30));
        expect(dio.options.receiveTimeout, const Duration(seconds: 45));
        expect(dio.options.headers['Accept'], 'application/json');
      },
    );

    test('DioClient has interceptors registered', () async {
      final dio = await DioClient.getInstance();
      expect(dio.interceptors.isNotEmpty, isTrue);
    });
  });

  group('InAppPurchaseService Catalog & Identifiers Tests', () {
    test('InAppPurchaseService defines verified subscription product IDs', () {
      expect(
        InAppPurchaseService.monthlySubscriptionId,
        'vertex_docs_pro_monthly',
      );
      expect(
        InAppPurchaseService.yearlySubscriptionId,
        'vertex_docs_pro_yearly',
      );
    });

    test('InAppPurchaseService default state is safe when uninitialized', () {
      expect(InAppPurchaseService.isAvailable, isFalse);
      expect(InAppPurchaseService.products, isEmpty);
    });
  });

  group('NotificationService Channel Metadata Tests', () {
    test('NotificationService channel constants are correctly configured', () {
      expect(NotificationService.channelId, 'vertex_docs_channel');
      expect(NotificationService.channelName, 'Vertex Docs Notifications');
    });
  });

  group('UrlLauncherUtils Security & Validation Tests', () {
    test('isValidUrl validates safe web and mailto links', () {
      expect(
        UrlLauncherUtils.isValidUrl('https://vertexdocs.app/terms'),
        isTrue,
      );
      expect(
        UrlLauncherUtils.isValidUrl('http://10.247.211.157:5000/api'),
        isTrue,
      );
      expect(
        UrlLauncherUtils.isValidUrl('mailto:support@vertexdocs.app'),
        isTrue,
      );
      expect(UrlLauncherUtils.isValidUrl('javascript:alert(1)'), isFalse);
    });
  });
}
