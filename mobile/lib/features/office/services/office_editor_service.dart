import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../core/constants/api_endpoints.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/file_type_registry.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/storage/preference_storage.dart';
import '../../../core/storage/token_storage.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';

/// Thrown when an interactive Office editor session attempts to upload a local
/// document without explicit user confirmation.
class OfficeConsentRequiredException implements Exception {
  final String message;

  const OfficeConsentRequiredException([
    this.message = 'Explicit upload consent is required before opening a local document in the Office editor.',
  ]);

  @override
  String toString() => message;
}

/// Thrown when a WOPI editing session has expired or been explicitly revoked.
class OfficeSessionExpiredException implements Exception {
  final String message;
  final int statusCode;
  final bool isRevoked;

  const OfficeSessionExpiredException(
    this.message, {
    required this.statusCode,
    required this.isRevoked,
  });

  @override
  String toString() => message;
}

class OfficeEditSession {
  final String sessionId;
  final String fileName;
  final String extension;
  final String documentType;
  final int sizeBytes;
  final int version;
  final int expiresAt;
  final int maxExpiresAt;
  final String wopiSrc;
  final String accessToken;
  final int accessTokenTtl;
  final String editorUrl;

  const OfficeEditSession({
    required this.sessionId,
    required this.fileName,
    this.extension = '',
    this.documentType = '',
    required this.sizeBytes,
    required this.version,
    this.expiresAt = 0,
    this.maxExpiresAt = 0,
    required this.wopiSrc,
    required this.accessToken,
    required this.accessTokenTtl,
    required this.editorUrl,
  });

  String get resolvedExtension {
    final normalized = extension.trim().toLowerCase().replaceFirst('.', '');
    if (normalized.isNotEmpty) return normalized;
    return FileTypeRegistry.extractExtension(fileName);
  }

  String get resolvedDocumentType {
    if (documentType.isNotEmpty) return documentType;
    final ext = resolvedExtension;
    if (ext == 'xls' || ext == 'xlsx') return 'spreadsheet';
    if (ext == 'ppt' || ext == 'pptx') return 'presentation';
    return 'word';
  }

  String get mimeType => FileTypeRegistry.getMimeType(fileName);

  String get engineDisplayName {
    switch (resolvedDocumentType) {
      case 'spreadsheet':
        return 'Collabora Calc (Excel)';
      case 'presentation':
        return 'Collabora Impress (PowerPoint)';
      default:
        return 'Collabora Writer (Word)';
    }
  }

  bool get isExpired =>
      expiresAt > 0 && DateTime.now().millisecondsSinceEpoch >= expiresAt;

  bool get isPastMaxLifetime =>
      maxExpiresAt > 0 && DateTime.now().millisecondsSinceEpoch >= maxExpiresAt;

  bool get canRenew => !isPastMaxLifetime && !isExpired;

  factory OfficeEditSession.fromJson(Map<String, dynamic> json) {
    final fileName = json['fileName']?.toString() ?? 'Document.docx';
    final rawExt = json['extension']?.toString() ?? '';
    final normalizedExt = rawExt.isNotEmpty
        ? rawExt.toLowerCase()
        : '.${FileTypeRegistry.extractExtension(fileName)}';
    final rawDocType = json['documentType']?.toString() ?? '';
    final resolvedType = rawDocType.isNotEmpty
        ? rawDocType
        : FileTypeRegistry.isExcel(fileName)
        ? 'spreadsheet'
        : FileTypeRegistry.isPowerPoint(fileName)
        ? 'presentation'
        : 'word';

    return OfficeEditSession(
      sessionId: json['sessionId']?.toString() ?? '',
      fileName: fileName,
      extension: normalizedExt,
      documentType: resolvedType,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 1,
      expiresAt: (json['expiresAt'] as num?)?.toInt() ?? 0,
      maxExpiresAt: (json['maxExpiresAt'] as num?)?.toInt() ?? 0,
      wopiSrc: json['wopiSrc']?.toString() ?? '',
      accessToken: json['accessToken']?.toString() ?? '',
      accessTokenTtl: (json['accessTokenTtl'] as num?)?.toInt() ?? 0,
      editorUrl: json['editorUrl']?.toString() ?? '',
    );
  }

  OfficeEditSession copyWithClampedExpiry({required int? ceilingMs}) {
    if (ceilingMs == null || ceilingMs <= 0) return this;
    final cappedMax = maxExpiresAt > 0 && maxExpiresAt < ceilingMs
        ? maxExpiresAt
        : ceilingMs;
    final cappedExp = expiresAt > 0 && expiresAt > cappedMax
        ? cappedMax
        : expiresAt;
    return OfficeEditSession(
      sessionId: sessionId,
      fileName: fileName,
      extension: extension,
      documentType: documentType,
      sizeBytes: sizeBytes,
      version: version,
      expiresAt: cappedExp,
      maxExpiresAt: cappedMax,
      wopiSrc: wopiSrc,
      accessToken: accessToken,
      accessTokenTtl: accessTokenTtl > cappedMax ? cappedMax : accessTokenTtl,
      editorUrl: editorUrl,
    );
  }

  @override
  String toString() =>
      'OfficeEditSession(sessionId: $sessionId, fileName: $fileName, type: $resolvedDocumentType, version: $version, accessToken: [REDACTED])';
}

/// Manages authenticated Collabora CODE WOPI editing sessions for Word, Excel,
/// and PowerPoint and performs atomic save-back into Vertex Docs managed storage.
class OfficeEditorService {
  OfficeEditorService._();

  static const Set<String> supportedExtensions = {
    'doc',
    'docx',
    'xls',
    'xlsx',
    'ppt',
    'pptx',
  };

  static http.Client? _testClient;
  static Future<String?> Function()? _testTokenProvider;
  static Future<String> Function()? _testBaseUrlProvider;
  static Future<bool> Function()? _testTokenRefreshProvider;

  @visibleForTesting
  static void setTestingOverrides({
    http.Client? client,
    Future<String?> Function()? tokenProvider,
    Future<String> Function()? baseUrlProvider,
    Future<bool> Function()? tokenRefreshProvider,
  }) {
    _testClient = client;
    _testTokenProvider = tokenProvider;
    _testBaseUrlProvider = baseUrlProvider;
    _testTokenRefreshProvider = tokenRefreshProvider;
  }

  @visibleForTesting
  static void resetTestingOverrides() {
    _testClient = null;
    _testTokenProvider = null;
    _testBaseUrlProvider = null;
    _testTokenRefreshProvider = null;
  }

  static bool isSupportedExtension(String pathOrName) => supportedExtensions
      .contains(FileTypeRegistry.extractExtension(pathOrName));

  static String engineDisplayNameForPath(String pathOrName) {
    final ext = FileTypeRegistry.extractExtension(pathOrName);
    if (ext == 'xls' || ext == 'xlsx') return 'Collabora Calc (Excel)';
    if (ext == 'ppt' || ext == 'pptx') return 'Collabora Impress (PowerPoint)';
    return 'Collabora Writer (Word)';
  }

  /// Redacts query parameters like `access_token` before any URL is surfaced
  /// in logs or user-facing error banners.
  static String redactUrlForLog(String rawUrl) {
    if (rawUrl.isEmpty) return rawUrl;
    return rawUrl.replaceAllMapped(
      RegExp(r'([?&](?:access_token|token)=)[^&\s]+', caseSensitive: false),
      (m) => '${m.group(1)}[REDACTED]',
    );
  }

  static Future<String> _getBaseUrl() async {
    if (_testBaseUrlProvider != null) {
      return _testBaseUrlProvider!();
    }
    final raw = await PreferenceStorage.getBaseUrl();
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  static Future<String?> _getToken() async {
    if (_testTokenProvider != null) {
      return _testTokenProvider!();
    }
    var token = await TokenStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      final refreshed = await _refreshAuthToken();
      if (refreshed) {
        token = await TokenStorage.getAccessToken();
      }
    }
    return token;
  }

  static Future<bool> _refreshAuthToken() async {
    if (_testTokenRefreshProvider != null) {
      return _testTokenRefreshProvider!();
    }
    if (_testTokenProvider != null) {
      return false;
    }
    return ApiClient.refreshAccessToken();
  }

  static final http.Client _defaultClient = http.Client();

  static http.Client get _http => _testClient ?? _defaultClient;

  static Future<http.Response> _executeWithRetry(
    Future<http.Response> Function() requestFn, {
    required String baseUrl,
    required String endpointPath,
    int maxRetries = 1,
  }) async {
    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        final response = await requestFn();
        final isTransient =
            response.statusCode == 502 ||
            response.statusCode == 503 ||
            response.statusCode == 504;
        if (isTransient && attempt < maxRetries) {
          await Future.delayed(const Duration(milliseconds: 1200));
          continue;
        }
        return response;
      } on TimeoutException {
        if (attempt < maxRetries) {
          await Future.delayed(const Duration(milliseconds: 1000));
          continue;
        }
        throw NetworkException(
          'Connection timed out contacting $baseUrl$endpointPath. '
          'If using Render Cloud, the server may be waking up—please retry.',
        );
      } on SocketException catch (e) {
        if (attempt < maxRetries) {
          await Future.delayed(const Duration(milliseconds: 800));
          continue;
        }
        throw _mapConnectionException(baseUrl, endpointPath, e);
      } on http.ClientException catch (e) {
        throw _mapConnectionException(baseUrl, endpointPath, e);
      }
    }
    throw NetworkException('Failed to reach $baseUrl$endpointPath.');
  }

  static NetworkException _mapConnectionException(
    String baseUrl,
    String endpointPath,
    Object error,
  ) {
    final lower = baseUrl.toLowerCase();
    if (lower.contains('127.0.0.1') || lower.contains('localhost')) {
      return NetworkException(
        'Cannot reach $baseUrl$endpointPath. On a physical Android phone, '
        '127.0.0.1 points to the phone itself—run "adb reverse tcp:5000 tcp:5000" '
        'with the local backend running, or switch Server Connection to Render Cloud.',
      );
    }
    return NetworkException(
      'Unable to connect to $baseUrl$endpointPath: ${redactUrlForLog(error.toString())}',
    );
  }

  static void _validateBinarySignature(String ext, List<int> headerBytes) {
    if (headerBytes.length >= 2 &&
        headerBytes[0] == 0x4D &&
        headerBytes[1] == 0x5A) {
      throw Exception('Invalid ${ext.toUpperCase()} file signature.');
    }
    if (headerBytes.length >= 5 &&
        headerBytes[0] == 0x25 &&
        headerBytes[1] == 0x50 &&
        headerBytes[2] == 0x44 &&
        headerBytes[3] == 0x46 &&
        headerBytes[4] == 0x2D) {
      throw Exception(
        'File content is PDF, not a valid ${ext.toUpperCase()} document.',
      );
    }
    if (ext == 'docx' || ext == 'xlsx' || ext == 'pptx') {
      final isZip =
          headerBytes.length >= 2 &&
          headerBytes[0] == 0x50 &&
          headerBytes[1] == 0x4B;
      final isOle2 =
          headerBytes.length >= 4 &&
          headerBytes[0] == 0xD0 &&
          headerBytes[1] == 0xCF &&
          headerBytes[2] == 0x11 &&
          headerBytes[3] == 0xE0;
      if (!isZip && !isOle2) {
        throw Exception(
          'File content does not match expected ${ext.toUpperCase()} archive structure.',
        );
      }
    }
  }

  static Future<List<int>> _readHeaderBytes(File file) async {
    final raf = await file.open(mode: FileMode.read);
    try {
      return await raf.read(8);
    } finally {
      await raf.close();
    }
  }

  /// Starts an authenticated Collabora WOPI editing session for any supported
  /// Office document (`.doc`, `.docx`, `.xls`, `.xlsx`, `.ppt`, `.pptx`).
  ///
  /// Local files strictly require [uploadConsent] == true so no document is
  /// ever uploaded silently in the background. When [cloudDocumentId] is
  /// supplied for an already-synced Cloud Vault item, the backend initializes
  /// the session from Cloud Vault storage directly.
  static Future<OfficeEditSession> startSession(
    File file, {
    required bool uploadConsent,
    String? cloudDocumentId,
    String? originalFileName,
  }) async {
    final fileName =
        (originalFileName != null && originalFileName.trim().isNotEmpty)
        ? originalFileName.trim()
        : (file.uri.pathSegments.isNotEmpty
              ? file.uri.pathSegments.last
              : 'Document.docx');
    final ext = FileTypeRegistry.extractExtension(fileName);

    if (!supportedExtensions.contains(ext)) {
      throw Exception(
        'Unsupported Office format ".${ext.isEmpty ? 'unknown' : ext}". Supported formats: DOC, DOCX, XLS, XLSX, PPT, PPTX.',
      );
    }

    final isCloudInit =
        cloudDocumentId != null && cloudDocumentId.trim().isNotEmpty;
    if (!isCloudInit && !uploadConsent) {
      throw const OfficeConsentRequiredException();
    }

    if (!isCloudInit) {
      if (!file.existsSync()) {
        throw Exception('Document file not found on device.');
      }
      final size = file.lengthSync();
      if (size <= 0) {
        throw Exception('Cannot edit an empty document.');
      }
      if (size > AppConstants.maxFileSizeBytes) {
        throw Exception('Document exceeds maximum allowed size of 25 MB.');
      }
      final header = await _readHeaderBytes(file);
      _validateBinarySignature(ext, header);
    }

    Future<http.Response> sendCreateRequest(String authToken) async {
      final baseUrl = await _getBaseUrl();
      final uri = Uri.parse('$baseUrl${ApiEndpoints.officeSessions}');
      return _executeWithRetry(
        () async {
          if (isCloudInit) {
            return await _http
                .post(
                  uri,
                  headers: {
                    'Authorization': 'Bearer $authToken',
                    'Content-Type': 'application/json',
                  },
                  body: jsonEncode({'documentId': cloudDocumentId.trim()}),
                )
                .timeout(const Duration(seconds: 45));
          }

          final request = http.MultipartRequest('POST', uri)
            ..headers['Authorization'] = 'Bearer $authToken'
            ..files.add(
              await http.MultipartFile.fromPath(
                'file',
                file.path,
                filename: fileName,
              ),
            );
          final streamed = await _http
              .send(request)
              .timeout(const Duration(seconds: 45));
          return await http.Response.fromStream(streamed);
        },
        baseUrl: baseUrl,
        endpointPath: ApiEndpoints.officeSessions,
      );
    }

    var token = await _getToken();
    if (token == null || token.isEmpty) {
      throw Exception('Authentication required to launch the Office editor.');
    }

    var response = await sendCreateRequest(token);
    if (response.statusCode == 401 && await _refreshAuthToken()) {
      final renewedJwt = await _getToken();
      if (renewedJwt != null && renewedJwt.isNotEmpty) {
        response = await sendCreateRequest(renewedJwt);
      }
    }

    if (response.statusCode != 201 && response.statusCode != 200) {
      throw Exception(
        _extractErrorMessage(
          response,
          'Failed to start Office editing session (${response.statusCode}).',
        ),
      );
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    return OfficeEditSession.fromJson(decoded);
  }

  /// Word-only convenience helper preserved for existing Phase 5B callers.
  static Future<OfficeEditSession> startWordSession(File file) async {
    if (!FileTypeRegistry.isWord(file.path)) {
      throw Exception(
        'Word session helper supports .doc and .docx documents only.',
      );
    }
    return startSession(file, uploadConsent: true);
  }

  /// Renews an active editing session before its idle window expires, enforcing
  /// the session's hard [OfficeEditSession.maxExpiresAt] ceiling on both client
  /// and backend.
  static Future<OfficeEditSession> renewSession(
    OfficeEditSession current,
  ) async {
    if (current.sessionId.isEmpty) {
      throw const OfficeSessionExpiredException(
        'Missing editing session identifier.',
        statusCode: 404,
        isRevoked: false,
      );
    }
    if (current.isPastMaxLifetime) {
      throw const OfficeSessionExpiredException(
        'Maximum editing session lifetime reached. Please reopen the document.',
        statusCode: 401,
        isRevoked: false,
      );
    }

    Future<http.Response> sendRenew(String authToken) async {
      final baseUrl = await _getBaseUrl();
      final path = ApiEndpoints.officeSessionRenew(current.sessionId);
      final uri = Uri.parse('$baseUrl$path');
      return _executeWithRetry(
        () => _http
            .post(uri, headers: {'Authorization': 'Bearer $authToken'})
            .timeout(const Duration(seconds: 20)),
        baseUrl: baseUrl,
        endpointPath: path,
      );
    }

    var token = await _getToken();
    if (token == null || token.isEmpty) {
      throw Exception('Authentication required to renew editing session.');
    }

    var response = await sendRenew(token);
    if (response.statusCode == 401 && await _refreshAuthToken()) {
      final renewedJwt = await _getToken();
      if (renewedJwt != null && renewedJwt.isNotEmpty) {
        response = await sendRenew(renewedJwt);
      }
    }

    if (response.statusCode == 410) {
      throw OfficeSessionExpiredException(
        _extractErrorMessage(response, 'Editing session has been revoked.'),
        statusCode: 410,
        isRevoked: true,
      );
    }
    if (response.statusCode == 401 || response.statusCode == 404) {
      throw OfficeSessionExpiredException(
        _extractErrorMessage(
          response,
          'Editing session expired. Please reopen the document.',
        ),
        statusCode: response.statusCode,
        isRevoked: false,
      );
    }
    if (response.statusCode != 200) {
      throw Exception(
        _extractErrorMessage(
          response,
          'Failed to renew Office editing session (${response.statusCode}).',
        ),
      );
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final refreshed = OfficeEditSession.fromJson(decoded);
    return refreshed.copyWithClampedExpiry(
      ceilingMs: current.maxExpiresAt > 0 ? current.maxExpiresAt : null,
    );
  }

  static Future<Uint8List> _downloadSessionBytes(
    OfficeEditSession session,
  ) async {
    if (session.sessionId.isEmpty) {
      throw const OfficeSessionExpiredException(
        'Missing editing session identifier.',
        statusCode: 404,
        isRevoked: false,
      );
    }
    if (session.isExpired) {
      throw const OfficeSessionExpiredException(
        'Editing session has expired. Your original document was preserved.',
        statusCode: 404,
        isRevoked: false,
      );
    }

    Future<http.Response> sendDownload(String authToken) async {
      final baseUrl = await _getBaseUrl();
      final path = ApiEndpoints.officeSessionDownload(session.sessionId);
      final uri = Uri.parse('$baseUrl$path');
      return _executeWithRetry(
        () => _http
            .get(uri, headers: {'Authorization': 'Bearer $authToken'})
            .timeout(const Duration(seconds: 45)),
        baseUrl: baseUrl,
        endpointPath: path,
      );
    }

    var token = await _getToken();
    if (token == null || token.isEmpty) {
      throw Exception('Authentication required to save edited document.');
    }

    var response = await sendDownload(token);
    if (response.statusCode == 401 && await _refreshAuthToken()) {
      final renewedJwt = await _getToken();
      if (renewedJwt != null && renewedJwt.isNotEmpty) {
        response = await sendDownload(renewedJwt);
      }
    }

    if (response.statusCode == 410) {
      throw OfficeSessionExpiredException(
        _extractErrorMessage(
          response,
          'Editing session was revoked. Original file preserved.',
        ),
        statusCode: 410,
        isRevoked: true,
      );
    }
    if (response.statusCode == 404) {
      throw OfficeSessionExpiredException(
        _extractErrorMessage(
          response,
          'Editing session expired on the server. Original file preserved.',
        ),
        statusCode: 404,
        isRevoked: false,
      );
    }
    if (response.statusCode != 200) {
      throw Exception(
        _extractErrorMessage(
          response,
          'Failed to download edited document (${response.statusCode}).',
        ),
      );
    }

    final bytes = response.bodyBytes;
    if (bytes.isEmpty) {
      throw Exception('Downloaded edited document is empty.');
    }
    if (bytes.length > AppConstants.maxFileSizeBytes) {
      throw Exception('Edited document exceeds maximum allowed size of 25 MB.');
    }
    return bytes;
  }

  /// Downloads the edited document and atomically overwrites [targetFile] via
  /// [LocalStorageService.writeBytesToManagedVault], preserving the original file
  /// until quota verification and staged write both succeed.
  static Future<DocumentModel> saveSessionBackToVault({
    required OfficeEditSession session,
    required DocumentModel document,
    required File targetFile,
    required DocumentProvider docProvider,
    int? quotaBytesOverride,
  }) async {
    final bytes = await _downloadSessionBytes(session);

    final writeResult = await LocalStorageService.writeBytesToManagedVault(
      targetFileName: document.fileName,
      bytes: bytes,
      userId: document.userId ?? docProvider.currentUserId,
      currentUsedBytes: docProvider.actualVaultUsageBytes,
      quotaBytes: quotaBytesOverride,
      overwriteExistingFile: targetFile,
    );

    final ext = FileTypeRegistry.extractExtension(writeResult.storedFileName);
    final updated = document.copyWith(
      fileSizeBytes: writeResult.fileSizeBytes,
      checksumSha256: writeResult.checksumSha256,
      storagePath: writeResult.file.path,
      storedFileName: writeResult.storedFileName,
      fileExtension: ext.isNotEmpty ? ext : document.fileExtension,
      mimeType: FileTypeRegistry.getMimeType(writeResult.storedFileName),
      updatedAt: DateTime.now(),
    );
    await docProvider.addDocument(updated);
    return updated;
  }

  /// Downloads the edited document and saves it as a separate collision-safe
  /// copy in managed storage via [LocalStorageService.writeBytesToManagedVault],
  /// leaving [originalFile] and [document] untouched.
  static Future<DocumentModel> saveSessionAsCopy({
    required OfficeEditSession session,
    required DocumentModel document,
    File? originalFile,
    required DocumentProvider docProvider,
    String? customCopyFileName,
    int? quotaBytesOverride,
  }) async {
    final bytes = await _downloadSessionBytes(session);

    final targetName =
        (customCopyFileName != null && customCopyFileName.trim().isNotEmpty)
        ? customCopyFileName.trim()
        : _buildDefaultCopyName(document.fileName);

    final writeResult = await LocalStorageService.writeBytesToManagedVault(
      targetFileName: targetName,
      bytes: bytes,
      userId: document.userId ?? docProvider.currentUserId,
      currentUsedBytes: docProvider.actualVaultUsageBytes,
      quotaBytes: quotaBytesOverride,
      sourceFileToPreserveCheck: originalFile,
    );

    final now = DateTime.now();
    final storedName = writeResult.storedFileName;
    final ext = FileTypeRegistry.extractExtension(storedName);
    final dotIdx = storedName.lastIndexOf('.');
    final copyTitle = dotIdx > 0 ? storedName.substring(0, dotIdx) : storedName;

    final copyDoc = DocumentModel(
      id: 'local_office_copy_${now.microsecondsSinceEpoch}',
      userId:
          writeResult.userId ?? document.userId ?? docProvider.currentUserId,
      title: copyTitle,
      fileName: storedName,
      originalFileName: document.originalFileName ?? document.fileName,
      storedFileName: storedName,
      fileExtension: ext,
      mimeType: FileTypeRegistry.getMimeType(storedName),
      fileSizeBytes: writeResult.fileSizeBytes,
      checksumSha256: writeResult.checksumSha256,
      storagePath: writeResult.file.path,
      description: 'Edited copy saved from Vertex Docs Office Editor.',
      createdAt: now,
      updatedAt: now,
      importedAt: now,
      syncStatus: SyncStatus.localOnly,
    );

    await docProvider.addDocument(copyDoc);
    return copyDoc;
  }

  static String _buildDefaultCopyName(String rawName) {
    final safe = LocalStorageService.sanitizeFileName(rawName);
    final dotIdx = safe.lastIndexOf('.');
    if (dotIdx > 0) {
      return '${safe.substring(0, dotIdx)} (Copy)${safe.substring(dotIdx)}';
    }
    return '$safe (Copy)';
  }

  static String _extractErrorMessage(http.Response response, String fallback) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['message'] != null) {
        return redactUrlForLog(decoded['message'].toString());
      }
    } catch (_) {}
    return fallback;
  }

  /// Best-effort cleanup of the temporary backend WOPI session.
  static Future<void> closeSession(String sessionId) async {
    if (sessionId.isEmpty) return;
    try {
      final token = await _getToken();
      if (token == null || token.isEmpty) return;
      final baseUrl = await _getBaseUrl();
      final uri = Uri.parse('$baseUrl${ApiEndpoints.officeSession(sessionId)}');
      await _http
          .delete(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // Best-effort cleanup
    }
  }
}
