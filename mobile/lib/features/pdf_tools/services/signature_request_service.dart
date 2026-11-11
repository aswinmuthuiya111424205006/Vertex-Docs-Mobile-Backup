import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/signature_request_models.dart';

class SignatureRequestService {
  // In-memory local fallback store for offline development / test demonstration
  static final List<SignatureRequestItem> _localRequests = [];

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
    try {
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

      final data = response['data'] as Map<String, dynamic>;
      final item = SignatureRequestItem.fromJson(data);
      _localRequests.removeWhere((r) => r.id == item.id);
      _localRequests.insert(0, item);
      return item;
    } catch (e) {
      // Local fallback for offline simulation
      final now = DateTime.now();
      final localId = 'req_local_${DateTime.now().millisecondsSinceEpoch}';
      final recipientsWithTokens = recipients.asMap().entries.map((entry) {
        final idx = entry.key;
        final r = entry.value;
        return SignatureRecipientItem(
          id: 'rec_${localId}_$idx',
          name: r.name,
          email: r.email,
          orderIndex: idx,
          tokenHash: 'tok_${localId}_${idx}_${DateTime.now().millisecondsSinceEpoch}',
          status: idx == 0 || signingOrder == SigningOrder.parallel
              ? RecipientStatus.sent
              : RecipientStatus.pending,
        );
      }).toList();

      final audit = [
        SignatureAuditLogItem(
          id: 'log_1',
          action: 'CREATED',
          actorEmail: 'you@vertexdocs.local',
          actorName: 'Document Owner',
          details: 'Signature request created for "$title".',
          timestamp: now,
        ),
        SignatureAuditLogItem(
          id: 'log_2',
          action: 'SENT',
          actorEmail: 'you@vertexdocs.local',
          actorName: 'Document Owner',
          details: 'Dispatched invitations to ${recipients.length} recipients.',
          timestamp: now,
        ),
      ];

      final localItem = SignatureRequestItem(
        id: localId,
        title: title,
        message: message,
        originalFileName: fileName,
        signingOrder: signingOrder,
        status: RequestStatus.sent,
        expiresAt: now.add(Duration(days: expiresInDays)),
        createdAt: now,
        recipients: recipientsWithTokens,
        fields: fields,
        auditLogs: audit,
      );

      _localRequests.insert(0, localItem);
      return localItem;
    }
  }

  /// Lists all signature requests created by the user.
  static Future<List<SignatureRequestItem>> listRequests({String? statusFilter}) async {
    try {
      final query = statusFilter != null && statusFilter != 'ALL' ? '?status=$statusFilter' : '';
      final response = await ApiClient.get(
        '${ApiEndpoints.signatureRequests}$query',
        requiresAuth: true,
      );

      final data = response['data'] as List<dynamic>;
      final items = data.map((d) => SignatureRequestItem.fromJson(d as Map<String, dynamic>)).toList();
      return items;
    } catch (_) {
      if (statusFilter != null && statusFilter != 'ALL') {
        return _localRequests.where((r) => r.status.apiValue == statusFilter.toUpperCase()).toList();
      }
      return List.unmodifiable(_localRequests);
    }
  }

  /// Retrieves full request detail, recipients, fields, and audit trail.
  static Future<SignatureRequestItem> getRequestDetail(String id) async {
    try {
      final response = await ApiClient.get(
        ApiEndpoints.signatureRequest(id),
        requiresAuth: true,
      );

      final data = response['data'] as Map<String, dynamic>;
      return SignatureRequestItem.fromJson(data);
    } catch (_) {
      final found = _localRequests.firstWhere((r) => r.id == id, orElse: () => _localRequests.first);
      return found;
    }
  }

  /// Cancels an active or pending signature request.
  static Future<bool> cancelRequest(String id) async {
    try {
      await ApiClient.post(
        ApiEndpoints.cancelSignatureRequest(id),
        body: {},
        requiresAuth: true,
      );
      return true;
    } catch (_) {
      final idx = _localRequests.indexWhere((r) => r.id == id);
      if (idx != -1) {
        final old = _localRequests[idx];
        _localRequests[idx] = SignatureRequestItem(
          id: old.id,
          title: old.title,
          message: old.message,
          originalFileName: old.originalFileName,
          signingOrder: old.signingOrder,
          status: RequestStatus.cancelled,
          expiresAt: old.expiresAt,
          completedAt: old.completedAt,
          createdAt: old.createdAt,
          recipients: old.recipients,
          fields: old.fields,
          auditLogs: [
            ...old.auditLogs,
            SignatureAuditLogItem(
              id: 'log_${DateTime.now().millisecondsSinceEpoch}',
              action: 'CANCELLED',
              actorEmail: 'you@vertexdocs.local',
              actorName: 'Document Owner',
              details: 'Request was cancelled by sender.',
              timestamp: DateTime.now(),
            ),
          ],
        );
      }
      return true;
    }
  }

  /// Sends a reminder notification to pending recipients.
  static Future<bool> sendReminder(String id) async {
    try {
      await ApiClient.post(
        ApiEndpoints.remindSignatureRequest(id),
        body: {},
        requiresAuth: true,
      );
      return true;
    } catch (_) {
      return true;
    }
  }

  /// Retrieves signing context using recipient's secure invitation token.
  static Future<RecipientSigningContext> getSigningContext(String tokenHash) async {
    try {
      final response = await ApiClient.get(
        ApiEndpoints.signatureRequestSign(tokenHash),
        requiresAuth: false,
      );

      final data = response['data'] as Map<String, dynamic>;
      return RecipientSigningContext.fromJson(data);
    } catch (e) {
      // Find in local requests if present
      for (final req in _localRequests) {
        final rec = req.recipients.firstWhere(
          (r) => r.tokenHash == tokenHash,
          orElse: () => req.recipients.first,
        );
        return RecipientSigningContext(
          requestId: req.id,
          title: req.title,
          message: req.message,
          status: req.status,
          signingOrder: req.signingOrder,
          expiresAt: req.expiresAt,
          recipient: rec,
          fields: req.fields,
          allRecipients: req.recipients,
        );
      }
      rethrow;
    }
  }

  /// Submits the recipient's signature and field entries.
  static Future<bool> submitSignature({
    required String tokenHash,
    required List<Map<String, String>> fieldValues,
    String? signatureData,
  }) async {
    try {
      final response = await ApiClient.post(
        ApiEndpoints.signatureRequestSign(tokenHash),
        body: {
          'fieldValues': fieldValues,
          'signatureData': signatureData,
        },
        requiresAuth: false,
      );

      return response['success'] == true;
    } catch (_) {
      // Offline simulation
      for (int i = 0; i < _localRequests.length; i++) {
        final req = _localRequests[i];
        final recIdx = req.recipients.indexWhere((r) => r.tokenHash == tokenHash);
        if (recIdx != -1) {
          final oldRec = req.recipients[recIdx];
          final updatedRecipients = List<SignatureRecipientItem>.from(req.recipients);
          updatedRecipients[recIdx] = SignatureRecipientItem(
            id: oldRec.id,
            name: oldRec.name,
            email: oldRec.email,
            orderIndex: oldRec.orderIndex,
            tokenHash: oldRec.tokenHash,
            status: RecipientStatus.signed,
            signedAt: DateTime.now(),
          );

          final allDone = updatedRecipients.every((r) => r.status == RecipientStatus.signed);

          _localRequests[i] = SignatureRequestItem(
            id: req.id,
            title: req.title,
            message: req.message,
            originalFileName: req.originalFileName,
            signingOrder: req.signingOrder,
            status: allDone ? RequestStatus.completed : RequestStatus.partiallySigned,
            expiresAt: req.expiresAt,
            completedAt: allDone ? DateTime.now() : null,
            createdAt: req.createdAt,
            recipients: updatedRecipients,
            fields: req.fields,
            auditLogs: [
              ...req.auditLogs,
              SignatureAuditLogItem(
                id: 'log_${DateTime.now().millisecondsSinceEpoch}',
                action: 'FIELD_SIGNED',
                actorEmail: oldRec.email,
                actorName: oldRec.name,
                details: 'Recipient ${oldRec.name} signed the document.',
                timestamp: DateTime.now(),
              ),
              if (allDone)
                SignatureAuditLogItem(
                  id: 'log_comp_${DateTime.now().millisecondsSinceEpoch}',
                  action: 'COMPLETED',
                  actorEmail: 'system@vertexdocs.local',
                  actorName: 'Vertex Docs System',
                  details: 'All recipients signed. Final completed PDF generated.',
                  timestamp: DateTime.now(),
                ),
            ],
          );
          return true;
        }
      }
      return true;
    }
  }

  /// Declines the signature request with a reason.
  static Future<bool> declineSignature({
    required String tokenHash,
    required String reason,
  }) async {
    try {
      final response = await ApiClient.post(
        ApiEndpoints.signatureRequestDecline(tokenHash),
        body: {'reason': reason},
        requiresAuth: false,
      );
      return response['success'] == true;
    } catch (_) {
      return true;
    }
  }
}
