import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';
import '../models/user_profile_model.dart';
import '../models/user_session_model.dart';

class ProfileApiService {
  /// Fetches comprehensive user profile details and storage metrics.
  static Future<UserProfileModel> getProfile() async {
    final response = await ApiClient.get(ApiEndpoints.profile);
    if (response is Map<String, dynamic> && response['data'] is Map<String, dynamic>) {
      return UserProfileModel.fromJson(response['data'] as Map<String, dynamic>);
    }
    throw Exception('Invalid profile payload received from server');
  }

  /// Updates profile metadata (fullName, preferences, avatarUrl).
  static Future<UserProfileModel> updateProfile({
    String? fullName,
    String? avatarUrl,
    Map<String, dynamic>? preferences,
  }) async {
    final body = <String, dynamic>{};
    if (fullName != null) body['fullName'] = fullName;
    if (avatarUrl != null) body['avatarUrl'] = avatarUrl;
    if (preferences != null) body['preferences'] = preferences;

    final response = await ApiClient.patch(ApiEndpoints.profile, body: body);
    if (response is Map<String, dynamic> && response['data'] is Map<String, dynamic>) {
      return UserProfileModel.fromJson(response['data'] as Map<String, dynamic>);
    }
    throw Exception('Failed to update user profile');
  }

  /// Uploads avatar image (base64 Data URI) and binds it to user profile.
  static Future<String> uploadAvatar(String base64DataUri) async {
    final response = await ApiClient.post(
      ApiEndpoints.profileAvatar,
      body: {'avatarUrl': base64DataUri},
    );
    if (response is Map<String, dynamic> && response['avatarUrl'] != null) {
      return response['avatarUrl'].toString();
    }
    throw Exception('Failed to upload profile avatar');
  }

  /// Changes account password with verification of current password.
  static Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    await ApiClient.post(
      ApiEndpoints.changePassword,
      body: {
        'oldPassword': oldPassword,
        'newPassword': newPassword,
      },
    );
  }

  /// Lists active user sessions across all authenticated devices.
  static Future<List<UserSessionModel>> getSessions() async {
    final refreshToken = await TokenStorage.getRefreshToken();
    final headers = <String, String>{};
    if (refreshToken != null && refreshToken.isNotEmpty) {
      headers['x-refresh-token'] = refreshToken;
    }

    final response = await ApiClient.get(
      ApiEndpoints.sessions,
      headers: headers,
    );

    if (response is Map<String, dynamic> && response['sessions'] is List) {
      return (response['sessions'] as List)
          .whereType<Map<String, dynamic>>()
          .map((item) => UserSessionModel.fromJson(item))
          .toList();
    }
    return [];
  }

  /// Revokes an individual device session.
  static Future<void> revokeSession(String sessionId) async {
    await ApiClient.delete(ApiEndpoints.session(sessionId));
  }

  /// Revokes all active refresh tokens for the authenticated user.
  static Future<void> logoutAll() async {
    await ApiClient.post(ApiEndpoints.logoutAll);
    await TokenStorage.clearTokens();
  }

  /// Permanently deletes user account and cascaded vault documents.
  static Future<void> deleteAccount() async {
    await ApiClient.delete(ApiEndpoints.profile);
    await TokenStorage.clearTokens();
  }
}
