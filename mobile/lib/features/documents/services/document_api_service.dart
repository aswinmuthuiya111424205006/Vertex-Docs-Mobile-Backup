import 'dart:io';
import 'package:http/http.dart' as http;

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/utils/file_utils.dart';
import '../models/document_model.dart';

class CloudStorageUsage {
  final int quotaBytes;
  final int usedBytes;
  final int remainingBytes;
  final double usagePercentage;
  final String plan;
  final int documentCount;
  final bool hasCloudAccess;
  final String subscriptionStatus;
  final String? message;

  CloudStorageUsage({
    required this.quotaBytes,
    required this.usedBytes,
    required this.remainingBytes,
    required this.usagePercentage,
    required this.plan,
    required this.documentCount,
    this.hasCloudAccess = true,
    this.subscriptionStatus = 'ACTIVE',
    this.message,
  });

  String get formattedQuota => FileUtils.formatBytes(quotaBytes);
  String get formattedUsed => FileUtils.formatBytes(usedBytes);
  String get formattedRemaining => FileUtils.formatBytes(remainingBytes);

  factory CloudStorageUsage.fromJson(Map<String, dynamic> json) {
    return CloudStorageUsage(
      quotaBytes: (json['quotaBytes'] as num?)?.toInt() ?? 0,
      usedBytes: (json['usedBytes'] as num?)?.toInt() ?? 0,
      remainingBytes: (json['remainingBytes'] as num?)?.toInt() ?? 0,
      usagePercentage: (json['usagePercentage'] as num?)?.toDouble() ?? 0.0,
      plan: json['plan']?.toString() ?? 'FREE',
      documentCount: (json['documentCount'] as num?)?.toInt() ?? 0,
      hasCloudAccess: json['hasCloudAccess'] == true,
      subscriptionStatus: json['subscriptionStatus']?.toString() ?? 'FREE',
      message: json['message']?.toString(),
    );
  }

  factory CloudStorageUsage.freeTier() {
    return CloudStorageUsage(
      quotaBytes: 0,
      usedBytes: 0,
      remainingBytes: 0,
      usagePercentage: 0.0,
      plan: 'FREE',
      documentCount: 0,
      hasCloudAccess: false,
      subscriptionStatus: 'FREE',
      message:
          'Cloud Vault is available with a subscription. Upgrade your plan to access cloud storage.',
    );
  }
}

class DocumentApiService {
  /// Fetches live cloud storage usage metrics (quota, consumed, remaining)
  static Future<CloudStorageUsage> getStorageUsage() async {
    try {
      final response = await ApiClient.get(ApiEndpoints.storageUsage);
      if (response is Map<String, dynamic>) {
        return CloudStorageUsage.fromJson(response);
      }
      return CloudStorageUsage.freeTier();
    } on ApiException catch (e) {
      if (e.statusCode == 403) {
        return CloudStorageUsage.freeTier();
      }
      rethrow;
    }
  }

  /// Uploads a single document to the user's cloud vault.
  static Future<DocumentModel> uploadDocument({
    required File file,
    String? title,
    String? description,
  }) async {
    final multipartFile = await http.MultipartFile.fromPath('file', file.path);
    final fields = <String, String>{};
    if (title != null && title.trim().isNotEmpty) {
      fields['title'] = title.trim();
    }
    if (description != null && description.trim().isNotEmpty) {
      fields['description'] = description.trim();
    }

    final response = await ApiClient.multipartPost(
      ApiEndpoints.uploadDocument,
      files: [multipartFile],
      fields: fields.isNotEmpty ? fields : null,
    );

    if (response is Map && response.containsKey('document')) {
      final docMap = response['document'] as Map<String, dynamic>;
      final doc = DocumentModel.fromJson(docMap);
      return doc.copyWith(
        storagePath: file.path,
        syncStatus: SyncStatus.synced,
      );
    }

    throw Exception('Failed to upload document to cloud vault.');
  }

  /// Uploads and merges 2 or more PDF files on the backend via pdf-lib.
  static Future<Map<String, dynamic>> mergePdfs({
    required List<File> files,
    String? title,
  }) async {
    if (files.length < 2) {
      throw Exception('At least 2 PDF files are required for merging.');
    }

    final multipartFiles = <http.MultipartFile>[];
    for (final file in files) {
      final multipartFile = await http.MultipartFile.fromPath(
        'files',
        file.path,
      );
      multipartFiles.add(multipartFile);
    }

    final fields = <String, String>{};
    if (title != null && title.trim().isNotEmpty) {
      fields['title'] = title.trim();
    }

    final response = await ApiClient.multipartPost(
      ApiEndpoints.mergeDocuments,
      files: multipartFiles,
      fields: fields.isNotEmpty ? fields : null,
    );

    if (response is Map && response.containsKey('document')) {
      final docMap = response['document'] as Map<String, dynamic>;
      final document = DocumentModel.fromJson(docMap);
      final totalPages =
          docMap['totalPages'] is int ? docMap['totalPages'] as int : 0;
      final downloadUrl = docMap['downloadUrl']?.toString();

      return {
        'message':
            response['message']?.toString() ??
            'Documents merged successfully',
        'document': document,
        'totalPages': totalPages,
        'downloadUrl': downloadUrl,
      };
    }

    throw Exception('Unexpected server response format during PDF merge.');
  }

  /// Fetches the user's remote documents from PostgreSQL.
  static Future<List<DocumentModel>> fetchUserDocuments() async {
    try {
      final response = await ApiClient.get(ApiEndpoints.documents);
      if (response is Map && response.containsKey('documents')) {
        final list = response['documents'] as List<dynamic>;
        return list
            .map(
              (item) => DocumentModel.fromJson(item as Map<String, dynamic>),
            )
            .toList();
      }
      return [];
    } on ApiException catch (e) {
      if (e.statusCode == 403) {
        return [];
      }
      rethrow;
    }
  }

  /// Securely downloads document bytes from the backend and writes to local file path.
  static Future<File> downloadDocumentToFile({
    required String documentId,
    required String targetFilePath,
  }) async {
    final bytes = await ApiClient.downloadBytes(
      ApiEndpoints.downloadDocument(documentId),
    );

    final targetFile = File(targetFilePath);
    await targetFile.parent.create(recursive: true);
    await targetFile.writeAsBytes(bytes);
    return targetFile;
  }

  /// Deletes a document from the remote server.
  static Future<void> deleteDocument(String documentId) async {
    await ApiClient.delete(ApiEndpoints.documentDetail(documentId));
  }
}
