import 'dart:io';

import 'package:http/http.dart' as http;

import '../../../core/network/api_client.dart';
import '../../../core/storage/preference_storage.dart';
import '../../../core/storage/token_storage.dart';
import '../models/document_permission_model.dart';

/// Client service for document-level access control and cloud file content updates.
class DocumentPermissionService {
  static Future<DocumentPermissionsInfo> Function(String documentId)?
  debugFetchPermissionsOverride;

  static Future<DocumentPermissionsInfo> getPermissions(
    String documentId, {
    String? shareToken,
  }) async {
    if (debugFetchPermissionsOverride != null) {
      return debugFetchPermissionsOverride!(documentId);
    }
    final query = (shareToken != null && shareToken.isNotEmpty)
        ? '?shareToken=${Uri.encodeQueryComponent(shareToken)}'
        : '';
    final data = await ApiClient.get(
      '/documents/$documentId/permissions$query',
    );
    return DocumentPermissionsInfo.fromJson(data as Map<String, dynamic>);
  }

  static Future<DocumentCollaborator> grantAccess({
    required String documentId,
    required String email,
    required DocumentRole role,
  }) async {
    final data = await ApiClient.post(
      '/documents/$documentId/permissions',
      body: {'email': email.trim(), 'permissionRole': role.apiValue},
    );
    final permJson = (data as Map<String, dynamic>)['permission'];
    return DocumentCollaborator.fromJson(permJson as Map<String, dynamic>);
  }

  static Future<DocumentCollaborator> updatePermission({
    required String documentId,
    required String permissionId,
    required DocumentRole role,
  }) async {
    final data = await ApiClient.patch(
      '/documents/$documentId/permissions/$permissionId',
      body: {'permissionRole': role.apiValue},
    );
    final permJson = (data as Map<String, dynamic>)['permission'];
    return DocumentCollaborator.fromJson(permJson as Map<String, dynamic>);
  }

  static Future<void> revokePermission({
    required String documentId,
    required String permissionId,
  }) async {
    await ApiClient.delete('/documents/$documentId/permissions/$permissionId');
  }

  static Future<
    ({
      GeneralAccessMode generalAccess,
      DocumentRole linkPermission,
      String? shareToken,
    })
  >
  updateGeneralAccess({
    required String documentId,
    required GeneralAccessMode generalAccess,
    required DocumentRole linkPermission,
  }) async {
    final data = await ApiClient.patch(
      '/documents/$documentId/general-access',
      body: {
        'generalAccess': generalAccess.apiValue,
        'linkPermission': linkPermission.apiValue,
      },
    ) as Map<String, dynamic>;

    return (
      generalAccess: GeneralAccessMode.fromString(
        data['generalAccess']?.toString(),
      ),
      linkPermission: DocumentRole.fromString(
        data['linkPermission']?.toString(),
      ),
      shareToken: data['shareToken']?.toString(),
    );
  }

  /// Uploads updated file bytes to `PUT /api/documents/:id/content` (OWNER/EDITOR only).
  static Future<void> updateDocumentContent({
    required String documentId,
    required File file,
    String? shareToken,
  }) async {
    final baseUrl = await PreferenceStorage.getBaseUrl();
    final query = (shareToken != null && shareToken.isNotEmpty)
        ? '?shareToken=${Uri.encodeQueryComponent(shareToken)}'
        : '';
    final uri = Uri.parse('$baseUrl/documents/$documentId/content$query');
    final token = await TokenStorage.getAccessToken();

    final req = http.MultipartRequest('PUT', uri);
    if (token != null && token.isNotEmpty) {
      req.headers['Authorization'] = 'Bearer $token';
    }
    req.files.add(await http.MultipartFile.fromPath('file', file.path));

    final streamed = await req.send();
    final resp = await http.Response.fromStream(streamed);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException(
        'Cloud save rejected (${resp.statusCode}): ${resp.body}',
      );
    }
  }
}
