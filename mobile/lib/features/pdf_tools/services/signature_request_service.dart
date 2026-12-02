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
  })? createRequestOverride;

  @visibleForTesting
  static Future<List<SignatureRequestItem>> Function({String? statusFilter})? listRequestsOverride;

  @visibleForTesting
  static Future<SignatureRequestItem> Function(String id)? getRequestDetailOverride;

  @visibleForTesting
  static Future<bool> Function(String id)? cancelRequestOverride;

  @visibleForTesting
  static Future<bool> Function(String id)? sendReminderOverride;

  @visibleForTesting
  static Future<RecipientSigningContext> Function(String tokenHash)? getSigningContextOverride;

  @visibleForTesting
  static Future<bool> Function({
    required String tokenHash,
    required List<Map<String, String>> fieldValues,
    String? signatureData,
  })? submitSignatureOverride;

  @visibleForTesting
  static Future<bool> Function({
    required String tokenHash,
    required String reason,
  })? declineSignatureOverride;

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
  }

  /// Creates a new signature request with recipients, fields, and original PDF.
  static Future<SignatureRequestItem> createRequest({
    required Uint8List fileBytes,
    required String fileName,
    required String title,
    String? message,
    required SigningOrder signingOrder,
    int expiresInDays = 14,
    required List<SignatureRecipientItem> recipients,
    required List<SignatureFieldItem> fields,
  }) async {
    if (createRequestOverride != null) {
      return createRequestOverride!(
        fileBytes: fileBytes,
        fileName: fileName,
        title: title,
        message: message,
        signingOrder: signingOrder,
        expiresInDays: expiresInDays,
        recipients: recipients,
        fields: fields,
      );
    }

    final multipartFiles = [
      http.MultipartFile.fromBytes(
        'file',
        fileBytes,
        filename: fileName,
      ),
    ];

    final fieldsMap = <String, String>{
      'title': title,
      'signingOrder': signingOrder.apiValue,
      'expiresInDays': expiresInDays.toString(),
      'recipients': jsonEncode(
        recipients.map((r) => {'name': r.name, 'email': r.email, 'orderIndex': r.orderIndex}).toList(),
      ),
      'fields': jsonEncode(
        fields
            .map((f) => {
                  'recipientEmail': f.recipientEmail ?? (recipients.isNotEmpty ? recipients.first.email : ''),
                  'fieldType': f.fieldType.apiValue,
                  'pageIndex': f.pageIndex,
                  'normalizedX': f.normalizedX,
                  'normalizedY': f.normalizedY,
                  'normalizedWidth': f.normalizedWidth,
                  'normalizedHeight': f.normalizedHeight,
                  'isRequired': f.isRequired,
                })
            .toList(),
      ),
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
      throw Exception('Invalid response payload from signature request server.');
    }
    return SignatureRequestItem.fromJson(data);
  }

  /// Lists all signature requests created by the user.
  static Future<List<SignatureRequestItem>> listRequests({String? statusFilter}) async {
    if (listRequestsOverride != null) {
      return listRequestsOverride!(statusFilter: statusFilter);
    }

    final query = statusFilter != null && statusFilter != 'ALL' ? '?status=$statusFilter' : '';
    final response = await ApiClient.get(
      '${ApiEndpoints.signatureRequests}$query',
      requiresAuth: true,
    );

    final data = response['data'];
    if (data is! List<dynamic>) {
      throw Exception('Invalid list response from signature request server.');
    }
    return data.map((d) => SignatureRequestItem.fromJson(d as Map<String, dynamic>)).toList();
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

  /// Retrieves signing context using recipient's secure invitation token.
  static Future<RecipientSigningContext> getSigningContext(String tokenHash) async {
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

  /// Submits the recipient's signature and field entries.
  static Future<bool> submitSignature({
    required String tokenHash,
    required List<Map<String, String>> fieldValues,
    String? signatureData,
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
      return declineSignatureOverride!(
        tokenHash: tokenHash,
        reason: reason,
      );
    }

    final response = await ApiClient.post(
      ApiEndpoints.signatureRequestDecline(tokenHash),
      body: {'reason': reason},
      requiresAuth: false,
    );
    return response['success'] == true;
  }
}
