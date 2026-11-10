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

class ServerHealthResult {
  final bool isHealthy;
  final String message;
  final int? responseTimeMs;
  final String? databaseStatus;
  final int? statusCode;
  final String? testedUrl;
  final ConnectionMode? mode;

  const ServerHealthResult({
    required this.isHealthy,
    required this.message,
    this.responseTimeMs,
    this.databaseStatus,
    this.statusCode,
    this.testedUrl,
    this.mode,
  });
}

class AuthApiService {
  static Future<Map<String, dynamic>> register({
    required String email,
    required String password,
    String? fullName,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.register,
      requiresAuth: false,
      body: {
        'email': email.trim().toLowerCase(),
        'password': password,
        if (fullName != null && fullName.trim().isNotEmpty)
          'fullName': fullName.trim(),
      },
    );
    return response as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.login,
      requiresAuth: false,
      body: {'email': email.trim().toLowerCase(), 'password': password},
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

  static Future<Map<String, dynamic>> resetPassword({
    required String email,
    required String token,
    required String newPassword,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.resetPassword,
      requiresAuth: false,
      body: {
        'email': email.trim().toLowerCase(),
        'token': token.trim(),
        'newPassword': newPassword,
      },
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

  static Future<ServerHealthResult> testServerHealthDetailed({
    String? baseUrl,
    Duration timeout = const Duration(seconds: 5),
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
        final latency = sw.elapsedMilliseconds;
        return ServerHealthResult(
          isHealthy: true,
          message:
              'Connected (HTTP 200) • Database: $db • Latency: ${latency}ms',
          responseTimeMs: latency,
          databaseStatus: db,
          statusCode: 200,
          testedUrl: targetBase,
          mode: mode,
        );
      }

      final errorMsg = body is Map && body['message'] != null
          ? body['message'].toString()
          : 'Server returned HTTP ${response.statusCode}';

      return ServerHealthResult(
        isHealthy: false,
        message: 'Endpoint reachable but unhealthy: $errorMsg',
        responseTimeMs: sw.elapsedMilliseconds,
        statusCode: response.statusCode,
        testedUrl: targetBase,
        mode: mode,
      );
    } on TimeoutException {
      sw.stop();
      final tip = mode == ConnectionMode.usb
          ? 'Check USB cable or verify "adb reverse tcp:5000 tcp:5000" is running.'
          : 'Check if PC and phone are on the same Wi-Fi network and port 5000 is open in firewall.';
      return ServerHealthResult(
        isHealthy: false,
        message: 'Connection timed out (${timeout.inSeconds}s). $tip',
        responseTimeMs: sw.elapsedMilliseconds,
        testedUrl: targetBase,
        mode: mode,
      );
    } on SocketException catch (e) {
      sw.stop();
      final tip = mode == ConnectionMode.usb
          ? 'Connection refused. Ensure backend is running and execute: adb reverse tcp:5000 tcp:5000'
          : 'Connection refused. Ensure backend binds to 0.0.0.0:5000 and PC firewall allows port 5000.';
      return ServerHealthResult(
        isHealthy: false,
        message: 'Network error (${e.message}). $tip',
        responseTimeMs: sw.elapsedMilliseconds,
        testedUrl: targetBase,
        mode: mode,
      );
    } on NetworkException catch (e) {
      sw.stop();
      return ServerHealthResult(
        isHealthy: false,
        message: e.message,
        responseTimeMs: sw.elapsedMilliseconds,
        testedUrl: targetBase,
        mode: mode,
      );
    } catch (e) {
      sw.stop();
      return ServerHealthResult(
        isHealthy: false,
        message: 'Connection failed: $e',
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
}
