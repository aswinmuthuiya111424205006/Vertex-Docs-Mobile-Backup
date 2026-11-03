import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/storage/token_storage.dart';
import '../models/user_model.dart';

class ServerHealthResult {
  final bool isHealthy;
  final String message;
  final int? responseTimeMs;
  final String? databaseStatus;

  const ServerHealthResult({
    required this.isHealthy,
    required this.message,
    this.responseTimeMs,
    this.databaseStatus,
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

  static Future<ServerHealthResult> testServerHealthDetailed() async {
    final sw = Stopwatch()..start();
    try {
      final res = await ApiClient.get(ApiEndpoints.health, requiresAuth: false);
      sw.stop();
      if (res is Map && res['status'] == 'healthy') {
        final db = res['database']?.toString() ?? 'unknown';
        return ServerHealthResult(
          isHealthy: true,
          message: 'Connected (HTTP 200). Database: $db (${sw.elapsedMilliseconds}ms)',
          responseTimeMs: sw.elapsedMilliseconds,
          databaseStatus: db,
        );
      }
      return ServerHealthResult(
        isHealthy: false,
        message: 'Server responded with unexpected payload.',
        responseTimeMs: sw.elapsedMilliseconds,
      );
    } on NetworkException catch (e) {
      sw.stop();
      return ServerHealthResult(
        isHealthy: false,
        message: e.message,
        responseTimeMs: sw.elapsedMilliseconds,
      );
    } catch (e) {
      sw.stop();
      return ServerHealthResult(
        isHealthy: false,
        message: 'Connection failed: $e',
        responseTimeMs: sw.elapsedMilliseconds,
      );
    }
  }

  static Future<bool> testServerHealth() async {
    final res = await testServerHealthDetailed();
    return res.isHealthy;
  }
}
