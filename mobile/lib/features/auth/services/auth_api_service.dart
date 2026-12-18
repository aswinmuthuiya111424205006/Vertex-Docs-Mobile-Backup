import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../core/config/api_config.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/storage/preference_storage.dart';
import '../../../core/storage/token_storage.dart';
import '../models/user_model.dart';

enum ConnectionFailureReason {
  none,
  backendStopped,
  adbReverseMissing,
  networkUnreachable,
  wrongUrl,
  databaseUnavailable,
  requestTimeout,
  unknown,
}

class ServerHealthResult {
  final bool isHealthy;
  final bool backendRunning;
  final bool databaseConnected;
  final String message;
  final String? failureTitle;
  final String? troubleshootingTip;
  final ConnectionFailureReason failureReason;
  final int? responseTimeMs;
  final String? databaseStatus;
  final int? statusCode;
  final String? testedUrl;
  final ConnectionMode? mode;
  final DateTime checkedAt;
  final String? service;

  ServerHealthResult({
    required this.isHealthy,
    bool? backendRunning,
    bool? databaseConnected,
    required this.message,
    this.failureTitle,
    this.troubleshootingTip,
    this.failureReason = ConnectionFailureReason.none,
    this.responseTimeMs,
    this.databaseStatus,
    this.statusCode,
    this.testedUrl,
    this.mode,
    DateTime? checkedAt,
    this.service,
  }) : backendRunning = backendRunning ?? isHealthy,
       databaseConnected = databaseConnected ?? (databaseStatus == 'connected'),
       checkedAt = checkedAt ?? DateTime.now();
}

class AuthApiService {
  static Future<Map<String, dynamic>> sendRegistrationEmailOtp({
    required String email,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.sendRegistrationOtp,
      requiresAuth: false,
      body: {'email': email.trim().toLowerCase()},
    );
    return response as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> verifyRegistrationEmailOtp({
    required String email,
    required String otp,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.verifyRegistrationOtp,
      requiresAuth: false,
      body: {'email': email.trim().toLowerCase(), 'otp': otp.trim()},
    );
    return response as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> register({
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
    final response = await ApiClient.post(
      ApiEndpoints.register,
      requiresAuth: false,
      body: {
        'email': email.trim().toLowerCase(),
        'password': password,
        if (fullName != null && fullName.trim().isNotEmpty)
          'fullName': fullName.trim(),
        'verificationTicket': verificationTicket,
        'termsAccepted': termsAccepted,
        'privacyAccepted': privacyNoticeAcknowledged,
        'privacyNoticeAcknowledged': privacyNoticeAcknowledged,
        if (termsVersion != null && termsVersion.isNotEmpty)
          'termsVersion': termsVersion,
        if (privacyPolicyVersion != null && privacyPolicyVersion.isNotEmpty)
          'privacyPolicyVersion': privacyPolicyVersion,
        'cloudAiConsent': cloudAiConsent,
        'marketingOptIn': marketingOptIn,
      },
    );
    return response as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    Future<dynamic> sendLogin() => ApiClient.post(
      ApiEndpoints.login,
      requiresAuth: false,
      body: {'email': email.trim().toLowerCase(), 'password': password},
    );

    dynamic response;
    try {
      response = await sendLogin();
    } on NetworkException catch (e) {
      final msg = e.message.toLowerCase();
      final isColdStartTimeout =
          msg.contains('timed out') || msg.contains('waking up');
      if (!isColdStartTimeout) rethrow;
      await _wakeBackendBeforeRetry();
      response = await sendLogin();
    } on ApiException catch (e) {
      if (e.statusCode != 502 && e.statusCode != 503 && e.statusCode != 504) {
        rethrow;
      }
      await _wakeBackendBeforeRetry();
      response = await sendLogin();
    }

    final data = response as Map<String, dynamic>;
    final accessToken = data['accessToken']?.toString() ?? '';
    final refreshToken = data['refreshToken']?.toString() ?? '';

    if (accessToken.isNotEmpty && refreshToken.isNotEmpty) {
      await TokenStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
      );
    }

    return data;
  }

  static Future<Map<String, dynamic>> getSecurityStatus() async {
    final response = await ApiClient.get(
      ApiEndpoints.securityStatus,
      requiresAuth: true,
    );
    return response as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> enrollTotp({String? friendlyName}) async {
    final response = await ApiClient.post(
      ApiEndpoints.mfaEnroll,
      requiresAuth: true,
      body: {
        if (friendlyName != null && friendlyName.trim().isNotEmpty)
          'friendlyName': friendlyName.trim(),
      },
    );
    return response as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> verifyTotpEnrollment({
    required String factorId,
    required String code,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.mfaVerify,
      requiresAuth: true,
      body: {'factorId': factorId, 'code': code.trim()},
    );
    final data = response as Map<String, dynamic>;
    final newAccessToken = data['accessToken']?.toString() ?? '';
    if (newAccessToken.isNotEmpty) {
      final currentRefresh = await TokenStorage.getRefreshToken() ?? '';
      await TokenStorage.saveTokens(
        accessToken: newAccessToken,
        refreshToken: currentRefresh,
      );
    }
    return data;
  }

  static Future<Map<String, dynamic>> verifyTotpLogin({
    required String mfaChallengeToken,
    required String code,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.mfaVerify,
      requiresAuth: false,
      body: {'mfaChallengeToken': mfaChallengeToken, 'code': code.trim()},
    );
    final data = response as Map<String, dynamic>;
    final accessToken = data['accessToken']?.toString() ?? '';
    final refreshToken = data['refreshToken']?.toString() ?? '';
    if (accessToken.isNotEmpty && refreshToken.isNotEmpty) {
      await TokenStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
      );
    }
    return data;
  }

  static Future<Map<String, dynamic>> unenrollTotp({
    required String factorId,
    String? password,
    String? code,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.mfaUnenroll,
      requiresAuth: true,
      body: {
        'factorId': factorId,
        if (password != null && password.isNotEmpty) 'password': password,
        if (code != null && code.trim().isNotEmpty) 'code': code.trim(),
      },
    );
    return response as Map<String, dynamic>;
  }

  static Future<void> _wakeBackendBeforeRetry() async {
    try {
      await ApiClient.checkHealthDirect(timeout: const Duration(seconds: 45));
    } catch (_) {
      // Proceed to bounded single retry; any persistent failure surfaces cleanly
    }
  }

  static Future<Map<String, dynamic>> googleAuth({
    required String idToken,
    String? deviceInfo,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.googleAuth,
      requiresAuth: false,
      body: {'idToken': idToken.trim(), 'deviceInfo': ?deviceInfo},
    );

    final data = response as Map<String, dynamic>;
    final accessToken = data['accessToken']?.toString() ?? '';
    final refreshToken = data['refreshToken']?.toString() ?? '';

    if (accessToken.isNotEmpty && refreshToken.isNotEmpty) {
      await TokenStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
      );
    }

    return data;
  }

  static Future<UserModel> getMe() async {
    final response = await ApiClient.get(ApiEndpoints.me, requiresAuth: true);

    final data = response as Map<String, dynamic>;
    final userJson = data['user'] as Map<String, dynamic>;
    return UserModel.fromJson(userJson);
  }

  static Future<Map<String, dynamic>> forgotPassword({
    required String email,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.forgotPassword,
      requiresAuth: false,
      body: {'email': email.trim().toLowerCase()},
    );
    return response as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.verifyResetOtp,
      requiresAuth: false,
      body: {'email': email.trim().toLowerCase(), 'otp': otp.trim()},
    );
    return response as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> resetPassword({
    required String resetToken,
    required String newPassword,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.resetPassword,
      requiresAuth: false,
      body: {'resetToken': resetToken.trim(), 'newPassword': newPassword},
    );
    return response as Map<String, dynamic>;
  }

  static Future<void> logout() async {
    try {
      final refreshToken = await TokenStorage.getRefreshToken();
      if (refreshToken != null && refreshToken.isNotEmpty) {
        await ApiClient.post(
          ApiEndpoints.logout,
          requiresAuth: false,
          body: {'refreshToken': refreshToken},
        );
      }
    } catch (_) {
      // Best-effort server notification; always proceed to clear local credentials
    } finally {
      await TokenStorage.clearTokens();
    }
  }

  static Future<Map<String, dynamic>> updateCloudAiConsent(bool consent) async {
    final response = await ApiClient.patch(
      ApiEndpoints.cloudAiConsent,
      requiresAuth: true,
      body: {'consent': consent},
    );
    return response as Map<String, dynamic>;
  }

  static Future<ServerHealthResult> testServerHealthDetailed({
    String? baseUrl,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final targetBase = baseUrl != null && baseUrl.trim().isNotEmpty
        ? ApiConfig.normalizeUrl(baseUrl)
        : await PreferenceStorage.getBaseUrl();
    final mode = ApiConfig.detectMode(targetBase);
    final sw = Stopwatch()..start();

    try {
      final response = await ApiClient.checkHealthDirect(
        baseUrl: targetBase,
        timeout: timeout,
      );
      sw.stop();

      dynamic body;
      try {
        body = jsonDecode(response.body);
      } catch (_) {
        body = {'message': response.body};
      }

      if (response.statusCode == 200 &&
          body is Map &&
          body['status'] == 'healthy') {
        final db = body['database']?.toString() ?? 'connected';
        final svc = body['service']?.toString() ?? 'vertex-docs-backend';
        final latency = sw.elapsedMilliseconds;
        return ServerHealthResult(
          isHealthy: true,
          backendRunning: true,
          databaseConnected: db == 'connected',
          message:
              'Connected (HTTP 200) • Database: $db • Latency: ${latency}ms',
          failureReason: ConnectionFailureReason.none,
          responseTimeMs: latency,
          databaseStatus: db,
          statusCode: 200,
          testedUrl: targetBase,
          mode: mode,
          service: svc,
        );
      }

      final errorMsg = body is Map && body['message'] != null
          ? body['message'].toString()
          : 'Server returned HTTP ${response.statusCode}';
      final isDbDown = body is Map && body['database'] == 'disconnected';

      return ServerHealthResult(
        isHealthy: false,
        backendRunning: true,
        databaseConnected: !isDbDown,
        message: 'Endpoint reachable but unhealthy: $errorMsg',
        failureTitle: isDbDown
            ? 'Database Unavailable'
            : 'Server Returned HTTP ${response.statusCode}',
        troubleshootingTip: isDbDown
            ? 'Backend Express server is running, but PostgreSQL is disconnected. Check DATABASE_URL in .env and run "npm run verify-db".'
            : 'Check backend console logs for route errors or missing environment variables.',
        failureReason: isDbDown
            ? ConnectionFailureReason.databaseUnavailable
            : ConnectionFailureReason.unknown,
        responseTimeMs: sw.elapsedMilliseconds,
        databaseStatus: body is Map ? body['database']?.toString() : 'unknown',
        statusCode: response.statusCode,
        testedUrl: targetBase,
        mode: mode,
      );
    } on TimeoutException {
      sw.stop();
      final tip = mode == ConnectionMode.usb
          ? 'The phone timed out reaching 127.0.0.1:5000.\n\nRequired steps:\n1. Keep USB cable connected.\n2. Run: adb reverse tcp:5000 tcp:5000 on your PC.\n3. Ensure backend is running (npm run dev in vertex-docs-backend).\n4. Tap "Retry Connection".'
          : mode == ConnectionMode.production
          ? 'The Render cloud service may be spinning up from idle (cold start takes 30-50s). Please wait a few seconds and tap "Retry Connection".'
          : 'Check if PC and phone are on the same Wi-Fi network and port 5000 is open in firewall.';
      return ServerHealthResult(
        isHealthy: false,
        backendRunning: false,
        databaseConnected: false,
        message: 'Connection timed out (${timeout.inSeconds}s).',
        failureTitle: mode == ConnectionMode.usb
            ? 'Connection Timed Out (ADB Reverse Missing or Server Offline)'
            : 'Request Timed Out (${timeout.inSeconds}s)',
        troubleshootingTip: tip,
        failureReason: mode == ConnectionMode.usb
            ? ConnectionFailureReason.adbReverseMissing
            : ConnectionFailureReason.requestTimeout,
        responseTimeMs: sw.elapsedMilliseconds,
        testedUrl: targetBase,
        mode: mode,
      );
    } on SocketException catch (e) {
      sw.stop();
      final msg = e.message.toLowerCase();
      final isRefused =
          msg.contains('refused') ||
          e.osError?.errorCode == 111 ||
          e.osError?.errorCode == 61;

      String tip;
      String failureTitle;
      ConnectionFailureReason failureReason;

      if (mode == ConnectionMode.production) {
        failureReason = ConnectionFailureReason.networkUnreachable;
        failureTitle = 'Render Cloud Backend Unreachable';
        tip =
            'Could not reach Render cloud backend ($targetBase). Verify your device has an active Internet connection (Wi-Fi or Mobile Data).';
      } else if (mode == ConnectionMode.usb) {
        failureReason = ConnectionFailureReason.adbReverseMissing;
        failureTitle =
            'Connection Refused (ADB Reverse Missing or Server Offline)';
        tip = 'The phone cannot reach 127.0.0.1:5000.\n\nRequired steps:\n1. Open a terminal on PC\n2. Run: adb reverse tcp:5000 tcp:5000\n3. Start backend: npm run dev in vertex-docs-backend\n4. Tap "Retry Connection"';
      } else if (mode == ConnectionMode.wifi) {
        failureReason = ConnectionFailureReason.networkUnreachable;
        failureTitle = 'Connection Refused / LAN Unreachable';
        tip = 'Could not reach host PC. Ensure backend binds to 0.0.0.0:5000, phone is on the same Wi-Fi, and PC Firewall allows port 5000.';
      } else if (mode == ConnectionMode.emulator) {
        failureReason = isRefused
            ? ConnectionFailureReason.backendStopped
            : ConnectionFailureReason.networkUnreachable;
        failureTitle = 'Backend Server Not Running (10.0.2.2:5000)';
        tip = 'Ensure Node.js backend is running on host PC: npm run dev in vertex-docs-backend.';
      } else {
        failureReason = ConnectionFailureReason.networkUnreachable;
        failureTitle = 'Connection Failed';
        tip = 'Check the server URL, IP, port, and ensure host is reachable.';
      }

      return ServerHealthResult(
        isHealthy: false,
        backendRunning: false,
        databaseConnected: false,
        message: 'Network error: ${e.message}',
        failureTitle: failureTitle,
        troubleshootingTip: tip,
        failureReason: failureReason,
        responseTimeMs: sw.elapsedMilliseconds,
        testedUrl: targetBase,
        mode: mode,
      );
    } on FormatException catch (e) {
      sw.stop();
      return ServerHealthResult(
        isHealthy: false,
        backendRunning: false,
        databaseConnected: false,
        message: 'Invalid URL format: ${e.message}',
        failureTitle: 'Wrong API URL',
        troubleshootingTip: 'The API base URL format is invalid. Ensure it begins with http:// or https:// and specifies port 5000.',
        failureReason: ConnectionFailureReason.wrongUrl,
        responseTimeMs: sw.elapsedMilliseconds,
        testedUrl: targetBase,
        mode: mode,
      );
    } on NetworkException catch (e) {
      sw.stop();
      return ServerHealthResult(
        isHealthy: false,
        backendRunning: false,
        databaseConnected: false,
        message: e.message,
        failureTitle: 'Network Exception',
        troubleshootingTip: 'Ensure network connection is active.',
        failureReason: ConnectionFailureReason.networkUnreachable,
        responseTimeMs: sw.elapsedMilliseconds,
        testedUrl: targetBase,
        mode: mode,
      );
    } catch (e) {
      sw.stop();
      return ServerHealthResult(
        isHealthy: false,
        backendRunning: false,
        databaseConnected: false,
        message: 'Connection failed: $e',
        failureTitle: 'Connection Error',
        troubleshootingTip:
            'Unexpected error testing server connection. Check server logs.',
        failureReason: ConnectionFailureReason.unknown,
        responseTimeMs: sw.elapsedMilliseconds,
        testedUrl: targetBase,
        mode: mode,
      );
    }
  }

  static Future<bool> testServerHealth([String? baseUrl]) async {
    final res = await testServerHealthDetailed(baseUrl: baseUrl);
    return res.isHealthy;
  }

  static Future<void> sendHeartbeat() async {
    try {
      await ApiClient.post(ApiEndpoints.heartbeat);
    } catch (_) {
      // Best-effort presence ping; never disrupt user flows
    }
  }
}
