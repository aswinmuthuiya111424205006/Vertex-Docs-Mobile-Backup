import 'dart:convert';
import 'dart:io';

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';
import '../models/user_login_history_model.dart';
import '../models/user_profile_model.dart';
import '../models/user_session_model.dart';

class SupportTicketItem {
  final String id;
  final String subject;
  final String category;
  final String priority;
  final String status;
  final DateTime updatedAt;
  final List<({String senderRole, String message, DateTime createdAt})>
  messages;

  const SupportTicketItem({
    required this.id,
    required this.subject,
    required this.category,
    required this.priority,
    required this.status,
    required this.updatedAt,
    required this.messages,
  });

  factory SupportTicketItem.fromJson(Map<String, dynamic> json) {
    final rawMsgs = json['messages'] as List<dynamic>? ?? const [];
    final parsedMsgs = rawMsgs.whereType<Map<String, dynamic>>().map((m) {
      return (
        senderRole: m['senderRole']?.toString() ?? 'USER',
        message: m['message']?.toString() ?? '',
        createdAt: m['createdAt'] != null
            ? DateTime.tryParse(m['createdAt'].toString()) ?? DateTime.now()
            : DateTime.now(),
      );
    }).toList();

    return SupportTicketItem(
      id: json['id']?.toString() ?? '',
      subject: json['subject']?.toString() ?? '',
      category: json['category']?.toString() ?? 'GENERAL',
      priority: json['priority']?.toString() ?? 'MEDIUM',
      status: json['status']?.toString() ?? 'OPEN',
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      messages: parsedMsgs,
    );
  }
}

class ProfileApiService {
  /// Fetches comprehensive user profile details and storage metrics.
  static Future<UserProfileModel> getProfile() async {
    final response = await ApiClient.get(ApiEndpoints.profile);
    if (response is Map<String, dynamic> &&
        response['data'] is Map<String, dynamic>) {
      return UserProfileModel.fromJson(
        response['data'] as Map<String, dynamic>,
      );
    }
    throw Exception('Invalid profile payload received from server');
  }

  /// Updates profile metadata (fullName, phoneNumber, preferences, avatarUrl).
  static Future<UserProfileModel> updateProfile({
    String? fullName,
    String? phoneNumber,
    bool clearPhoneNumber = false,
    String? avatarUrl,
    bool clearAvatar = false,
    Map<String, dynamic>? preferences,
  }) async {
    final body = <String, dynamic>{};
    if (fullName != null) body['fullName'] = fullName;
    if (clearPhoneNumber) {
      body['phoneNumber'] = null;
    } else if (phoneNumber != null) {
      body['phoneNumber'] = phoneNumber;
    }
    if (clearAvatar) {
      body['avatarUrl'] = null;
    } else if (avatarUrl != null) {
      body['avatarUrl'] = avatarUrl;
    }
    if (preferences != null) {
      final sanitized = Map<String, dynamic>.from(preferences);
      sanitized.remove('theme');
      body['preferences'] = sanitized;
    }

    final response = await ApiClient.patch(ApiEndpoints.profile, body: body);
    if (response is Map<String, dynamic> &&
        response['data'] is Map<String, dynamic>) {
      return UserProfileModel.fromJson(
        response['data'] as Map<String, dynamic>,
      );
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

  /// Encodes an image file as a validated Data URI and uploads it to the profile avatar endpoint.
  static Future<String> uploadAvatarFile(File imageFile) async {
    final bytes = await imageFile.readAsBytes();
    final lower = imageFile.path.toLowerCase();
    final mime = lower.endsWith('.png')
        ? 'image/png'
        : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
    final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';
    return uploadAvatar(dataUri);
  }

  /// Fetches recent authenticated login history for the current user.
  static Future<List<UserLoginHistoryModel>> getLoginHistory({
    int limit = 25,
  }) async {
    final response = await ApiClient.get(
      '${ApiEndpoints.profileLoginHistory}?limit=$limit',
    );
    if (response is Map<String, dynamic> && response['data'] is List) {
      return (response['data'] as List)
          .whereType<Map<String, dynamic>>()
          .map(UserLoginHistoryModel.fromJson)
          .toList();
    }
    return const [];
  }

  /// Fetches support tickets submitted by the authenticated user.
  static Future<List<SupportTicketItem>> getMySupportTickets() async {
    final response = await ApiClient.get(ApiEndpoints.mySupportTickets);
    final data = response is Map<String, dynamic> ? response['data'] : null;
    if (data is Map<String, dynamic> && data['items'] is List) {
      return (data['items'] as List)
          .whereType<Map<String, dynamic>>()
          .map(SupportTicketItem.fromJson)
          .toList();
    }
    return const [];
  }

  /// Submits a support / problem-report ticket to the backend.
  static Future<SupportTicketItem> submitSupportTicket({
    required String subject,
    required String message,
    String category = 'GENERAL',
    String priority = 'MEDIUM',
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.supportTickets,
      body: {
        'subject': subject.trim(),
        'category': category,
        'priority': priority,
        'message': message.trim(),
      },
    );
    if (response is Map<String, dynamic> &&
        response['data'] is Map<String, dynamic>) {
      return SupportTicketItem.fromJson(
        response['data'] as Map<String, dynamic>,
      );
    }
    throw Exception('Failed to submit support ticket');
  }

  /// Changes account password with verification of current password.
  static Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    await ApiClient.post(
      ApiEndpoints.changePassword,
      body: {'oldPassword': oldPassword, 'newPassword': newPassword},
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
