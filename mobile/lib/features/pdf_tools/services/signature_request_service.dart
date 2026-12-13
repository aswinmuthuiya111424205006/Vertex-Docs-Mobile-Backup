import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/signature_request_models.dart';

class SignatureRequestService {
  @visibleForTesting
  static Future<SignatureRequestItem> Function({
    required Uint8List fileBytes,
    required String fileName,
    required String title,
    String? message,
    required SigningOrder signingOrder,
    required int expiresInDays,
    required List<SignatureRecipientItem> recipients,
    required List<SignatureFieldItem> fields,
  })?
  createRequestOverride;

  @visibleForTesting
  static Future<List<SignatureRequestItem>> Function({String? statusFilter})?
  listRequestsOverride;

  @visibleForTesting
  static Future<SignatureRequestItem> Function(String id)?
  getRequestDetailOverride;

  @visibleForTesting
  static Future<bool> Function(String id)? cancelRequestOverride;

  @visibleForTesting
  static Future<bool> Function(String id)? sendReminderOverride;

  @visibleForTesting
  static Future<RecipientSigningContext> Function(String tokenHash)?
  getSigningContextOverride;

  @visibleForTesting
  static Future<bool> Function({
    required String tokenHash,
    required List<Map<String, String>> fieldValues,
    String? signatureData,
  })?
  submitSignatureOverride;

  @visibleForTesting
  static Future<bool> Function({
    required String tokenHash,
    required String reason,
  })?
  declineSignatureOverride;

  @visibleForTesting
  static Future<Uint8List> Function(
    String requestId, {
    String type,
    String? token,
  })?
  downloadPdfBytesOverride;

  @visibleForTesting
  static Future<List<UserNotificationItem>> Function()?
  fetchUserNotificationsOverride;

  @visibleForTesting
  static Future<Map<String, dynamic>> Function(String tokenHash)?
  requestOtpOverride;

  @visibleForTesting
  static Future<bool> Function(String tokenHash, String otpCode)?
  verifyOtpOverride;

  @visibleForTesting
  static void resetTestOverrides() {
    createRequestOverride = null;
    listRequestsOverride = null;
    getRequestDetailOverride = null;
    cancelRequestOverride = null;
    sendReminderOverride = null;
    getSigningContextOverride = null;
    submitSignatureOverride = null;
    declineSignatureOverride = null;
    downloadPdfBytesOverride = null;
    fetchUserNotificationsOverride = null;
    requestOtpOverride = null;
    verifyOtpOverride = null;
  }

  /// Creates a new signature request with recipients, fields, and original PDF or Cloud Vault documentId.
  static Future<SignatureRequestItem> createRequest({
    Uint8List? fileBytes,
    required String fileName,
    required String title,
    String? message,
    SigningOrder signingOrder = SigningOrder.parallel,
    int expiresInDays = 14,
    String? documentId,
    bool allowGuestSigning = true,
    bool requireOtpVerification = false,
    required List<SignatureRecipientItem> recipients,
    required List<SignatureFieldItem> fields,
  }) async {
    if (createRequestOverride != null) {
      return createRequestOverride!(
        fileBytes: fileBytes ?? Uint8List(0),
        fileName: fileName,
        title: title,
        message: message,
        signingOrder: signingOrder,
        expiresInDays: expiresInDays,
        recipients: recipients,
        fields: fields,
      );
    }

    final recipientsPayload = recipients
        .map(
          (r) => {
            'name': r.name,
            'email': r.email,
            if (r.phoneNumber != null && r.phoneNumber!.trim().isNotEmpty)
              'phoneNumber': r.phoneNumber!.trim(),
            'orderIndex': r.orderIndex,
          },
        )
        .toList();

    final fieldsPayload = fields
        .map(
          (f) => {
            'recipientEmail':
                f.recipientEmail ??
                (recipients.isNotEmpty ? recipients.first.email : ''),
            'fieldType': f.fieldType.apiValue,
            'pageIndex': f.pageIndex,
            'normalizedX': f.normalizedX,
            'normalizedY': f.normalizedY,
            'normalizedWidth': f.normalizedWidth,
            'normalizedHeight': f.normalizedHeight,
            'isRequired': f.isRequired,
          },
        )
        .toList();

    if (fileBytes == null || fileBytes.isEmpty) {
      if (documentId == null || documentId.isEmpty) {
        throw Exception('A PDF file or Cloud Vault documentId is required.');
      }
      final response = await ApiClient.post(
        ApiEndpoints.signatureRequests,
        body: {
          'title': title,
          if (message != null && message.trim().isNotEmpty)
            'message': message.trim(),
          'signingOrder': signingOrder.apiValue,
          'expiresInDays': expiresInDays,
          'documentId': documentId,
          'allowGuestSigning': allowGuestSigning,
          'requireOtpVerification': requireOtpVerification,
          'recipients': recipientsPayload,
          'fields': fieldsPayload,
        },
        requiresAuth: true,
      );
      final data = response['data'];
      if (data is! Map<String, dynamic>) {
        throw Exception(
          'Invalid response payload from signature request server.',
        );
      }
      return SignatureRequestItem.fromJson(data);
    }

    final multipartFiles = [
      http.MultipartFile.fromBytes('file', fileBytes, filename: fileName),
    ];

    final fieldsMap = <String, String>{
      'title': title,
      'signingOrder': signingOrder.apiValue,
      'expiresInDays': expiresInDays.toString(),
      'allowGuestSigning': allowGuestSigning.toString(),
      'requireOtpVerification': requireOtpVerification.toString(),
      if (documentId != null && documentId.isNotEmpty) 'documentId': documentId,
      'recipients': jsonEncode(recipientsPayload),
      'fields': jsonEncode(fieldsPayload),
    };

    if (message != null && message.trim().isNotEmpty) {
      fieldsMap['message'] = message.trim();
    }

    final response = await ApiClient.multipartPost(
      ApiEndpoints.signatureRequests,
      files: multipartFiles,
      fields: fieldsMap,
      requiresAuth: true,
    );

    final data = response['data'];
    if (data is! Map<String, dynamic>) {
      throw Exception(
        'Invalid response payload from signature request server.',
      );
    }
    return SignatureRequestItem.fromJson(data);
  }

  /// Lists signature requests for the authenticated user (sent, received, or all).
  static Future<List<SignatureRequestItem>> listRequests({
    String? statusFilter,
    String scope = 'sent',
  }) async {
    if (listRequestsOverride != null) {
      return listRequestsOverride!(statusFilter: statusFilter);
    }

    final queryParams = <String, String>{};
    if (statusFilter != null && statusFilter != 'ALL') {
      queryParams['status'] = statusFilter;
    }
    if (scope.isNotEmpty) {
      queryParams['scope'] = scope;
    }
    final query = queryParams.isNotEmpty
        ? '?${queryParams.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}'
        : '';

    final response = await ApiClient.get(
      '${ApiEndpoints.signatureRequests}$query',
      requiresAuth: true,
    );

    final data = response['data'];
    if (data is! List<dynamic>) {
      throw Exception('Invalid list response from signature request server.');
    }
    return data
        .map((d) => SignatureRequestItem.fromJson(d as Map<String, dynamic>))
        .toList();
  }

  /// Adds additional recipients (and optional fields) to an active signature request.
  static Future<SignatureRequestItem> addRecipients({
    required String requestId,
    required List<SignatureRecipientItem> recipients,
    List<SignatureFieldItem> fields = const [],
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.addSignatureRecipients(requestId),
      body: {
        'recipients': recipients
            .map(
              (r) => {
                'name': r.name,
                'email': r.email,
                if (r.phoneNumber != null && r.phoneNumber!.trim().isNotEmpty)
                  'phoneNumber': r.phoneNumber!.trim(),
                'orderIndex': r.orderIndex,
              },
            )
            .toList(),
        'fields': fields
            .map(
              (f) => {
                'recipientEmail':
                    f.recipientEmail ??
                    (recipients.isNotEmpty ? recipients.first.email : ''),
                'fieldType': f.fieldType.apiValue,
                'pageIndex': f.pageIndex,
                'normalizedX': f.normalizedX,
                'normalizedY': f.normalizedY,
                'normalizedWidth': f.normalizedWidth,
                'normalizedHeight': f.normalizedHeight,
                'isRequired': f.isRequired,
              },
            )
            .toList(),
      },
      requiresAuth: true,
    );
    final data = response['data'];
    if (data is! Map<String, dynamic>) {
      throw Exception('Invalid add-recipients response.');
    }
    return SignatureRequestItem.fromJson(data);
  }

  /// Retrieves full request detail, recipients, fields, and audit trail.
  static Future<SignatureRequestItem> getRequestDetail(String id) async {
    if (getRequestDetailOverride != null) {
      return getRequestDetailOverride!(id);
    }

    final response = await ApiClient.get(
      ApiEndpoints.signatureRequest(id),
      requiresAuth: true,
    );

    final data = response['data'];
    if (data is! Map<String, dynamic>) {
      throw Exception('Invalid detail response from signature request server.');
    }
    return SignatureRequestItem.fromJson(data);
  }

  /// Cancels an active or pending signature request.
  static Future<bool> cancelRequest(String id) async {
    if (cancelRequestOverride != null) {
      return cancelRequestOverride!(id);
    }

    final response = await ApiClient.post(
      ApiEndpoints.cancelSignatureRequest(id),
      body: {},
      requiresAuth: true,
    );
    return response['success'] == true;
  }

  /// Sends a reminder notification to pending recipients.
  static Future<bool> sendReminder(String id) async {
    if (sendReminderOverride != null) {
      return sendReminderOverride!(id);
    }

    final response = await ApiClient.post(
      ApiEndpoints.remindSignatureRequest(id),
      body: {},
      requiresAuth: true,
    );
    final data = response['data'];
    if (data is Map<String, dynamic> && data.containsKey('acceptedCount')) {
      return (data['acceptedCount'] as num?)?.toInt() != 0;
    }
    return response['success'] == true;
  }

  /// Requests a 6-digit OTP verification email for an OTP-protected signing link.
  static Future<Map<String, dynamic>> requestOtp(String tokenHash) async {
    if (requestOtpOverride != null) {
      return requestOtpOverride!(tokenHash);
    }
    final response = await ApiClient.post(
      ApiEndpoints.signatureRequestOtpRequest(tokenHash),
      body: {},
      requiresAuth: false,
    );
    return (response['data'] as Map<String, dynamic>?) ?? {};
  }

  /// Verifies a 6-digit recipient OTP code.
  static Future<bool> verifyOtp(String tokenHash, String otpCode) async {
    if (verifyOtpOverride != null) {
      return verifyOtpOverride!(tokenHash, otpCode);
    }
    final response = await ApiClient.post(
      ApiEndpoints.signatureRequestOtpVerify(tokenHash),
      body: {'otpCode': otpCode.trim()},
      requiresAuth: false,
    );
    return response['success'] == true;
  }

  /// Downloads PDF bytes for original or completed signed document using recipient token or auth.
  static Future<Uint8List> downloadPdfBytes(
    String requestId, {
    String type = 'completed',
    String? token,
  }) async {
    if (downloadPdfBytesOverride != null) {
      return downloadPdfBytesOverride!(requestId, type: type, token: token);
    }
    return ApiClient.downloadBytes(
      ApiEndpoints.downloadSignatureRequestDoc(
        requestId,
        type: type,
        token: token,
      ),
      requiresAuth: token == null || token.isEmpty,
    );
  }

  /// Retrieves signing context using recipient's secure invitation token.
  static Future<RecipientSigningContext> getSigningContext(
    String tokenHash,
  ) async {
    if (getSigningContextOverride != null) {
      return getSigningContextOverride!(tokenHash);
    }

    final response = await ApiClient.get(
      '${ApiEndpoints.signatureRequestSign(tokenHash)}?format=json',
      requiresAuth: false,
    );

    final data = response['data'];
    if (data is! Map<String, dynamic>) {
      throw Exception('Invalid signing context response.');
    }
    return RecipientSigningContext.fromJson(data);
  }

  /// Submits the recipient's signature, consent, and field entries.
  static Future<bool> submitSignature({
    required String tokenHash,
    required List<Map<String, String>> fieldValues,
    String? signatureData,
    bool consentAccepted = true,
    String? consentText,
  }) async {
    if (submitSignatureOverride != null) {
      return submitSignatureOverride!(
        tokenHash: tokenHash,
        fieldValues: fieldValues,
        signatureData: signatureData,
      );
    }

    final response = await ApiClient.post(
      ApiEndpoints.signatureRequestSign(tokenHash),
      body: {
        'fieldValues': fieldValues,
        'signatureData': signatureData,
        'consentAccepted': consentAccepted,
        'consentText': ?consentText,
      },
      requiresAuth: false,
    );

    return response['success'] == true;
  }

  /// Declines the signature request with a reason.
  static Future<bool> declineSignature({
    required String tokenHash,
    required String reason,
  }) async {
    if (declineSignatureOverride != null) {
      return declineSignatureOverride!(tokenHash: tokenHash, reason: reason);
    }

    final response = await ApiClient.post(
      ApiEndpoints.signatureRequestDecline(tokenHash),
      body: {'reason': reason},
      requiresAuth: false,
    );
    return response['success'] == true;
  }

  /// Fetches user-specific in-app signature & workflow notifications.
  static Future<List<UserNotificationItem>> fetchUserNotifications() async {
    if (fetchUserNotificationsOverride != null) {
      return fetchUserNotificationsOverride!();
    }
    final response = await ApiClient.get(
      ApiEndpoints.userNotifications,
      requiresAuth: true,
    );
    final data = response['data'];
    if (data is! List<dynamic>) return [];
    return data
        .map((e) => UserNotificationItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<void> markAllNotificationsRead() async {
    await ApiClient.post(
      ApiEndpoints.markAllUserNotificationsRead,
      body: {},
      requiresAuth: true,
    );
  }
}
