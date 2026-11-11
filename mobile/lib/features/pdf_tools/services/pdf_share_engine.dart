import 'dart:io';
import 'dart:math';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../documents/models/document_model.dart';
import 'local_pdf_service.dart';

/// Result produced after exporting selected pages for sharing.
class PdfPageShareExportResult {
  final File exportedFile;
  final int pageCount;
  final int fileSizeBytes;
  final List<int> exportedPageNumbers;
  final DocumentModel? document;

  const PdfPageShareExportResult({
    required this.exportedFile,
    required this.pageCount,
    required this.fileSizeBytes,
    required this.exportedPageNumbers,
    this.document,
  });
}

/// Centralized service powering native Android PDF sharing and secure exports.
class PdfShareEngine {
  /// Invokes the native Android system share sheet for one or more files.
  /// Never exposes private internal URLs or cloud public links.
  static Future<ShareResult> sharePdf({
    required File file,
    String? subject,
    String? textMessage,
  }) async {
    if (!file.existsSync()) {
      throw ArgumentError('Target PDF file for sharing does not exist: ${file.path}');
    }

    final title = subject ?? file.path.split(RegExp(r"[\\/]")).last;
    final message = textMessage ?? 'Shared via Vertex Docs Mobile';

    try {
      final xFile = XFile(file.path, mimeType: 'application/pdf', name: title);
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [xFile],
          subject: title,
          text: message,
        ),
      );
      return result;
    } catch (e) {
      debugPrint('Share PDF invocation failed: $e');
      rethrow;
    }
  }

  /// Extracts specific page ranges from an input PDF and writes a secure,
  /// temporary export PDF intended for native sharing.
  static Future<PdfPageShareExportResult> extractPagesForSharing({
    required File sourceFile,
    required List<int> pageNumbers, // 1-based indices
    String? exportTitle,
    bool saveToVault = false,
  }) async {
    if (!sourceFile.existsSync()) {
      throw ArgumentError('Source PDF file not found: ${sourceFile.path}');
    }

    final rawBytes = await sourceFile.readAsBytes();
    sf.PdfDocument sourceDoc;
    try {
      sourceDoc = sf.PdfDocument(inputBytes: rawBytes);
    } catch (e) {
      throw FormatException('Failed to load source PDF for page extraction: $e');
    }

    final totalPages = sourceDoc.pages.count;
    if (totalPages == 0) {
      sourceDoc.dispose();
      throw StateError('Cannot extract pages from an empty document.');
    }

    final validPages = pageNumbers
        .where((p) => p >= 1 && p <= totalPages)
        .toSet()
        .toList()
      ..sort();

    if (validPages.isEmpty) {
      sourceDoc.dispose();
      throw ArgumentError('No valid page numbers provided for export.');
    }

    // Build exported document
    final exportDoc = sf.PdfDocument();
    for (final pageNum in validPages) {
      final srcPage = sourceDoc.pages[pageNum - 1];
      final template = srcPage.createTemplate();

      final newPage = exportDoc.pages.add();
      newPage.graphics.drawPdfTemplate(
        template,
        const Offset(0, 0),
        newPage.getClientSize(),
      );
    }

    final outBytes = exportDoc.saveSync();
    exportDoc.dispose();
    sourceDoc.dispose();

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final baseTitle = exportTitle?.trim().isNotEmpty == true
        ? exportTitle!.trim()
        : '${sourceFile.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_pages';

    File targetFile;
    DocumentModel? docModel;
    if (saveToVault) {
      final vaultDir = await LocalPdfService.getLocalVaultDirectory();
      final safeName = '$timestamp-$baseTitle.pdf';
      targetFile = File('${vaultDir.path}/$safeName');
      await targetFile.writeAsBytes(outBytes);

      docModel = DocumentModel(
        id: 'doc_${timestamp}_${Random().nextInt(9999)}',
        title: baseTitle,
        fileName: safeName,
        mimeType: 'application/pdf',
        fileSizeBytes: outBytes.length,
        storagePath: targetFile.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );
    } else {
      final tempDir = Platform.environment.containsKey('FLUTTER_TEST')
          ? Directory.systemTemp
          : await getTemporaryDirectory();
      final shareFolder = Directory('${tempDir.path}/vertex_shares');
      if (!shareFolder.existsSync()) {
        await shareFolder.create(recursive: true);
      }
      targetFile = File('${shareFolder.path}/$baseTitle-$timestamp.pdf');
      await targetFile.writeAsBytes(outBytes);
    }

    return PdfPageShareExportResult(
      exportedFile: targetFile,
      pageCount: validPages.length,
      fileSizeBytes: outBytes.length,
      exportedPageNumbers: validPages,
      document: docModel,
    );
  }

  /// Automatically purges temporary shared exports older than [maxAgeHours].
  static Future<int> cleanupTemporarySharedFiles({int maxAgeHours = 2}) async {
    try {
      final tempDir = Platform.environment.containsKey('FLUTTER_TEST')
          ? Directory.systemTemp
          : await getTemporaryDirectory();
      final shareFolder = Directory('${tempDir.path}/vertex_shares');
      if (!shareFolder.existsSync()) return 0;

      final threshold = DateTime.now().subtract(Duration(hours: maxAgeHours));
      var deletedCount = 0;

      await for (final entity in shareFolder.list()) {
        if (entity is File) {
          final stat = await entity.stat();
          if (stat.modified.isBefore(threshold)) {
            await entity.delete();
            deletedCount++;
          }
        }
      }
      return deletedCount;
    } catch (e) {
      debugPrint('Temporary share cleanup failed: $e');
      return 0;
    }
  }
}
