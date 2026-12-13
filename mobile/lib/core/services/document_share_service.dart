import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';

import '../../features/documents/models/document_model.dart';
import '../constants/file_type_registry.dart';

enum DocumentShareOutcome { shared, cancelled, noValidFiles, failed }

class DocumentShareResponse {
  final DocumentShareOutcome outcome;
  final int sharedCount;
  final int skippedCount;
  final String message;

  const DocumentShareResponse({
    required this.outcome,
    this.sharedCount = 0,
    this.skippedCount = 0,
    required this.message,
  });
}

typedef ShareParamsInvoker = Future<ShareResult> Function(ShareParams params);

/// Centralized outgoing document sharing service using the native Android Sharesheet.
///
/// Supports sharing single or multiple documents with accurate MIME types,
/// handles missing files, user cancellation, and platform errors gracefully,
/// and never deletes original documents.
class DocumentShareService {
  DocumentShareService._();

  static ShareParamsInvoker _defaultInvoker = (params) =>
      SharePlus.instance.share(params);

  @visibleForTesting
  static void setTestShareInvoker(ShareParamsInvoker? invoker) {
    _defaultInvoker = invoker ?? (params) => SharePlus.instance.share(params);
  }

  /// Shares a single local [file] through the system Sharesheet.
  static Future<DocumentShareResponse> shareFile(
    File file, {
    String? title,
    String? mimeType,
    ShareParamsInvoker? invoker,
  }) async {
    try {
      if (!await file.exists()) {
        return const DocumentShareResponse(
          outcome: DocumentShareOutcome.noValidFiles,
          message: 'Document file is not available locally on this device.',
        );
      }

      final resolvedMime = mimeType ?? FileTypeRegistry.getMimeType(file.path);
      final xFile = XFile(file.path, mimeType: resolvedMime, name: title);
      final result = await (invoker ?? _defaultInvoker)(
        ShareParams(
          files: [xFile],
          subject: title ?? file.uri.pathSegments.last,
        ),
      );
      return _mapResult(result, sharedCount: 1, skippedCount: 0);
    } catch (_) {
      return const DocumentShareResponse(
        outcome: DocumentShareOutcome.failed,
        message: 'Unable to open the share sheet for this document.',
      );
    }
  }

  /// Shares a single [document] from the library.
  static Future<DocumentShareResponse> shareDocument(
    DocumentModel document, {
    ShareParamsInvoker? invoker,
  }) {
    return shareDocuments([document], invoker: invoker);
  }

  /// Shares one or multiple [documents] via the native Android Sharesheet.
  static Future<DocumentShareResponse> shareDocuments(
    List<DocumentModel> documents, {
    ShareParamsInvoker? invoker,
  }) async {
    if (documents.isEmpty) {
      return const DocumentShareResponse(
        outcome: DocumentShareOutcome.noValidFiles,
        message: 'Select at least one document to share.',
      );
    }

    final xFiles = <XFile>[];
    int skipped = 0;

    for (final doc in documents) {
      final path = doc.storagePath;
      if (path == null || path.isEmpty) {
        skipped++;
        continue;
      }
      final file = File(path);
      if (!await file.exists()) {
        skipped++;
        continue;
      }
      final mime = doc.mimeType.isNotEmpty
          ? doc.mimeType
          : FileTypeRegistry.getMimeType(path);
      xFiles.add(XFile(path, mimeType: mime, name: doc.fileName));
    }

    if (xFiles.isEmpty) {
      return DocumentShareResponse(
        outcome: DocumentShareOutcome.noValidFiles,
        skippedCount: skipped,
        message: documents.length == 1
            ? 'Download the document locally before sharing.'
            : 'Selected documents are not stored locally on this device.',
      );
    }

    try {
      final subject = documents.length == 1
          ? documents.first.title
          : '${xFiles.length} Documents from Vertex Docs';
      final result = await (invoker ?? _defaultInvoker)(
        ShareParams(files: xFiles, subject: subject),
      );
      return _mapResult(
        result,
        sharedCount: xFiles.length,
        skippedCount: skipped,
      );
    } catch (_) {
      return const DocumentShareResponse(
        outcome: DocumentShareOutcome.failed,
        message: 'Sharing failed. Please try again.',
      );
    }
  }

  static DocumentShareResponse _mapResult(
    ShareResult result, {
    required int sharedCount,
    required int skippedCount,
  }) {
    if (result.status == ShareResultStatus.dismissed) {
      return DocumentShareResponse(
        outcome: DocumentShareOutcome.cancelled,
        sharedCount: 0,
        skippedCount: skippedCount,
        message: 'Sharing cancelled.',
      );
    }

    final suffix = skippedCount > 0
        ? ' ($skippedCount cloud-only file(s) skipped)'
        : '';
    return DocumentShareResponse(
      outcome: DocumentShareOutcome.shared,
      sharedCount: sharedCount,
      skippedCount: skippedCount,
      message: sharedCount == 1
          ? 'Shared document.$suffix'
          : 'Shared $sharedCount documents.$suffix',
    );
  }
}
