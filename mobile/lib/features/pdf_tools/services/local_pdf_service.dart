import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/utils/file_utils.dart';
import '../../documents/models/document_model.dart';

/// Result of an on-device PDF processing operation
class LocalPdfResult {
  final DocumentModel document;
  final int pageCount;
  final int sizeBytes;

  const LocalPdfResult({
    required this.document,
    required this.pageCount,
    required this.sizeBytes,
  });
}

/// Service providing 100% on-device, local-first PDF processing capabilities.
/// Requires ZERO cloud connection, ZERO subscriptions, and strictly operates
/// within the app-private Local Vault.
class LocalPdfService {
  /// Ensures the dedicated app-private local vault directory exists.
  static Future<Directory> getLocalVaultDirectory() async {
    Directory baseDir;
    try {
      baseDir = await getApplicationDocumentsDirectory();
    } catch (_) {
      baseDir = Directory.systemTemp;
    }
    final vaultDir = Directory('${baseDir.path}/vault_documents');
    if (!await vaultDir.exists()) {
      await vaultDir.create(recursive: true);
    }
    return vaultDir;
  }

  /// Inspects a PDF file and returns its exact page count and validity.
  static Future<int> getPageCount(File file) async {
    try {
      final bytes = await file.readAsBytes();
      final sf.PdfDocument doc = sf.PdfDocument(inputBytes: bytes);
      final count = doc.pages.count;
      doc.dispose();
      return count;
    } catch (_) {
      // Fallback to byte stream catalog estimation
      try {
        final bytes = await file.readAsBytes();
        return FileUtils.estimatePdfPageCount(bytes) ?? 1;
      } catch (_) {
        return 1;
      }
    }
  }

  /// Internal helper to load and validate PDF bytes with specific error mapping
  static sf.PdfDocument _loadPdf(Uint8List bytes, String fileName, {String? password}) {
    try {
      if (password != null) {
        return sf.PdfDocument(inputBytes: bytes, password: password);
      }
      return sf.PdfDocument(inputBytes: bytes);
    } catch (e) {
      final err = e.toString().toLowerCase();
      if (err.contains('password') || err.contains('encrypted')) {
        throw Exception(
          'File "$fileName" is password protected. Please unlock it before processing.',
        );
      }
      throw Exception('File "$fileName" is corrupted or not a valid PDF document.');
    }
  }

  /// Merges 2 or more PDF files on-device in the exact given sequence.
  /// Preserves page dimensions, orientations, and vector templates.
  static Future<LocalPdfResult> mergePdfs({
    required List<File> files,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    if (files.length < 2) {
      throw Exception('At least 2 PDF files are required for merging.');
    }

    onProgress?.call(0.1, 'Initializing local PDF engine...');
    final sf.PdfDocument outputDocument = sf.PdfDocument();
    outputDocument.pageSettings.margins.all = 0;

    int totalPages = 0;
    final totalFiles = files.length;

    for (int i = 0; i < totalFiles; i++) {
      final file = files[i];
      final fileName = file.path.split(RegExp(r'[\\/]')).last;
      final stepProgress = 0.1 + (0.7 * (i / totalFiles));

      onProgress?.call(
        stepProgress,
        'Processing file ${i + 1} of $totalFiles: $fileName...',
      );

      if (!await file.exists()) {
        outputDocument.dispose();
        throw Exception('File "$fileName" does not exist on device storage.');
      }

      Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } catch (e) {
        outputDocument.dispose();
        throw Exception('Could not read "$fileName": $e');
      }

      sf.PdfDocument sourceDoc;
      try {
        sourceDoc = sf.PdfDocument(inputBytes: bytes);
      } catch (e) {
        outputDocument.dispose();
        final err = e.toString().toLowerCase();
        if (err.contains('password') || err.contains('encrypted')) {
          throw Exception(
            'File "$fileName" is password protected. Please unlock it before merging.',
          );
        }
        throw Exception('File "$fileName" is corrupted or not a valid PDF.');
      }

      final pageCount = sourceDoc.pages.count;
      for (int pageIdx = 0; pageIdx < pageCount; pageIdx++) {
        final sf.PdfPage sourcePage = sourceDoc.pages[pageIdx];
        final sf.PdfTemplate template = sourcePage.createTemplate();

        final sf.PdfSection section = outputDocument.sections!.add();
        section.pageSettings.margins.all = 0;
        section.pageSettings.size = sourcePage.size;

        final sf.PdfPage newPage = section.pages.add();
        newPage.graphics.drawPdfTemplate(
          template,
          const Offset(0, 0),
          sourcePage.size,
        );
        totalPages++;
      }

      sourceDoc.dispose();
    }

    onProgress?.call(0.85, 'Rendering and optimizing consolidated PDF...');
    final List<int> mergedBytes = await outputDocument.save();
    outputDocument.dispose();

    onProgress?.call(0.95, 'Saving to Local Vault...');
    final vaultDir = await getLocalVaultDirectory();

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final rawTitle = outputTitle?.trim().isNotEmpty == true
        ? outputTitle!.trim()
        : 'Merged_Document_${timestamp % 10000}';

    final safeFileName =
        '${rawTitle.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_')}.pdf';
    final targetFile = File('${vaultDir.path}/$safeFileName');
    await targetFile.writeAsBytes(mergedBytes, flush: true);

    final fileSize = await targetFile.length();
    final documentId = 'local-merged-$timestamp';

    final document = DocumentModel(
      id: documentId,
      title: rawTitle,
      fileName: safeFileName,
      mimeType: 'application/pdf',
      fileSizeBytes: fileSize,
      storagePath: targetFile.path,
      storageKey: null,
      fileExtension: 'pdf',
      description: 'Consolidated PDF created locally from $totalFiles source documents.',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
      isLocalDraft: false,
    );

    onProgress?.call(1.0, 'Merge completed successfully!');
    return LocalPdfResult(
      document: document,
      pageCount: totalPages,
      sizeBytes: fileSize,
    );
  }

  /// Rotates pages of a PDF by 90, 180, or 270 degrees on-device.
  static Future<LocalPdfResult> rotatePdf({
    required File file,
    required int degrees, // 90, 180, or 270
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    if (!await file.exists()) {
      throw Exception('File "$fileName" does not exist on device storage.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('File "$fileName" is empty or invalid.');
    }
    final sf.PdfDocument doc = _loadPdf(bytes, fileName);

    sf.PdfPageRotateAngle angle;
    switch (degrees) {
      case 90:
        angle = sf.PdfPageRotateAngle.rotateAngle90;
        break;
      case 180:
        angle = sf.PdfPageRotateAngle.rotateAngle180;
        break;
      case 270:
        angle = sf.PdfPageRotateAngle.rotateAngle270;
        break;
      default:
        angle = sf.PdfPageRotateAngle.rotateAngle90;
    }

    for (int i = 0; i < doc.pages.count; i++) {
      doc.pages[i].rotation = angle;
    }

    final savedBytes = await doc.save();
    final count = doc.pages.count;
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = outputTitle ?? 'Rotated_${degrees}deg_${timestamp % 10000}';
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-rotated-$timestamp',
      title: title,
      fileName: '$title.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: await targetFile.length(),
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: await targetFile.length(),
    );
  }

  /// Splits a PDF file into individual pages or extracts selected ranges.
  static Future<List<DocumentModel>> splitPdf({
    required File file,
    List<int>? pageNumbers, // 1-based, null means split every page
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    if (!await file.exists()) {
      throw Exception('File "$fileName" does not exist on device storage.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('File "$fileName" is empty or invalid.');
    }
    final sf.PdfDocument sourceDoc = _loadPdf(bytes, fileName);
    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    final baseName = fileName.replaceAll('.pdf', '');
    final results = <DocumentModel>[];

    final targetPages = pageNumbers ?? List.generate(sourceDoc.pages.count, (i) => i + 1);

    for (final pageNum in targetPages) {
      if (pageNum < 1 || pageNum > sourceDoc.pages.count) continue;
      final sf.PdfDocument singleDoc = sf.PdfDocument();
      singleDoc.pageSettings.margins.all = 0;

      final sourcePage = sourceDoc.pages[pageNum - 1];
      final template = sourcePage.createTemplate();

      final section = singleDoc.sections!.add();
      section.pageSettings.margins.all = 0;
      section.pageSettings.size = sourcePage.size;

      final page = section.pages.add();
      page.graphics.drawPdfTemplate(template, const Offset(0, 0), sourcePage.size);

      final outBytes = await singleDoc.save();
      singleDoc.dispose();

      final outFileName = '${baseName}_Page_$pageNum.pdf';
      final targetFile = File('${vaultDir.path}/$outFileName');
      await targetFile.writeAsBytes(outBytes, flush: true);

      results.add(
        DocumentModel(
          id: 'local-split-$timestamp-$pageNum',
          title: '$baseName (Page $pageNum)',
          fileName: outFileName,
          mimeType: 'application/pdf',
          fileSizeBytes: await targetFile.length(),
          storagePath: targetFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.localOnly,
        ),
      );
    }

    sourceDoc.dispose();
    return results;
  }

  /// Compresses and optimizes a PDF on-device.
  static Future<LocalPdfResult> compressPdf({
    required File file,
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    if (!await file.exists()) {
      throw Exception('File "$fileName" does not exist on device storage.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('File "$fileName" is empty or invalid.');
    }
    final sf.PdfDocument doc = _loadPdf(bytes, fileName);

    // Apply high compression settings
    doc.compressionLevel = sf.PdfCompressionLevel.best;

    final compressedBytes = await doc.save();
    final count = doc.pages.count;
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = outputTitle ?? 'Compressed_${timestamp % 10000}';
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(compressedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-compressed-$timestamp',
      title: title,
      fileName: '$title.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: await targetFile.length(),
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: await targetFile.length(),
    );
  }

  /// Adds a text watermark across every page of a PDF document.
  static Future<LocalPdfResult> addWatermark({
    required File file,
    required String watermarkText,
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    if (!await file.exists()) {
      throw Exception('File "$fileName" does not exist on device storage.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('File "$fileName" is empty or invalid.');
    }
    final sf.PdfDocument doc = _loadPdf(bytes, fileName);

    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 36, style: sf.PdfFontStyle.bold);
    final brush = sf.PdfSolidBrush(sf.PdfColor(180, 180, 180, 75)); // Transparent gray

    for (int i = 0; i < doc.pages.count; i++) {
      final page = doc.pages[i];
      final graphics = page.graphics;
      graphics.save();

      graphics.translateTransform(page.size.width / 2, page.size.height / 2);
      graphics.rotateTransform(-45);

      final size = font.measureString(watermarkText);
      graphics.drawString(
        watermarkText,
        font,
        brush: brush,
        bounds: Rect.fromLTWH(-size.width / 2, -size.height / 2, size.width, size.height),
      );

      graphics.restore();
    }

    final savedBytes = await doc.save();
    final count = doc.pages.count;
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = outputTitle ?? 'Watermarked_${timestamp % 10000}';
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-watermarked-$timestamp',
      title: title,
      fileName: '$title.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: await targetFile.length(),
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: await targetFile.length(),
    );
  }

  /// Adds page numbers ("Page X of Y") at the bottom of every page.
  static Future<LocalPdfResult> addPageNumbers({
    required File file,
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    if (!await file.exists()) {
      throw Exception('File "$fileName" does not exist on device storage.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('File "$fileName" is empty or invalid.');
    }
    final sf.PdfDocument doc = _loadPdf(bytes, fileName);

    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 10);
    final brush = sf.PdfSolidBrush(sf.PdfColor(100, 100, 100));
    final format = sf.PdfStringFormat(alignment: sf.PdfTextAlignment.center);

    final totalPages = doc.pages.count;
    for (int i = 0; i < totalPages; i++) {
      final page = doc.pages[i];
      final text = 'Page ${i + 1} of $totalPages';
      page.graphics.drawString(
        text,
        font,
        brush: brush,
        bounds: Rect.fromLTWH(0, page.size.height - 25, page.size.width, 20),
        format: format,
      );
    }

    final savedBytes = await doc.save();
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = outputTitle ?? 'Numbered_${timestamp % 10000}';
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-numbered-$timestamp',
      title: title,
      fileName: '$title.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: await targetFile.length(),
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: await targetFile.length(),
    );
  }

  /// Password-protects a PDF on-device.
  static Future<LocalPdfResult> protectPdf({
    required File file,
    required String password,
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    if (!await file.exists()) {
      throw Exception('File "$fileName" does not exist on device storage.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('File "$fileName" is empty or invalid.');
    }
    final sf.PdfDocument doc = _loadPdf(bytes, fileName);

    final security = doc.security;
    security.userPassword = password;
    security.ownerPassword = password;
    security.algorithm = sf.PdfEncryptionAlgorithm.aesx256Bit;

    final savedBytes = await doc.save();
    final count = doc.pages.count;
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = outputTitle ?? 'Protected_${timestamp % 10000}';
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-protected-$timestamp',
      title: title,
      fileName: '$title.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: await targetFile.length(),
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: await targetFile.length(),
    );
  }

  /// Unlocks a password-protected PDF with the provided password and saves an decrypted copy.
  static Future<LocalPdfResult> unlockPdf({
    required File file,
    required String password,
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    if (!await file.exists()) {
      throw Exception('File "$fileName" does not exist on device storage.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('File "$fileName" is empty or invalid.');
    }
    sf.PdfDocument doc;
    try {
      doc = sf.PdfDocument(inputBytes: bytes, password: password);
    } catch (e) {
      final err = e.toString().toLowerCase();
      if (err.contains('password') || err.contains('encrypted') || err.contains('invalid password')) {
        throw Exception('Incorrect password. Could not unlock "$fileName".');
      }
      throw Exception('File "$fileName" is corrupted or not a valid PDF document.');
    }

    // Remove security by clearing user/owner passwords on new document
    final sf.PdfDocument unlockedDoc = sf.PdfDocument();
    unlockedDoc.pageSettings.margins.all = 0;

    for (int i = 0; i < doc.pages.count; i++) {
      final sourcePage = doc.pages[i];
      final template = sourcePage.createTemplate();

      final section = unlockedDoc.sections!.add();
      section.pageSettings.margins.all = 0;
      section.pageSettings.size = sourcePage.size;

      final page = section.pages.add();
      page.graphics.drawPdfTemplate(template, const Offset(0, 0), sourcePage.size);
    }

    final count = doc.pages.count;
    doc.dispose();

    final savedBytes = await unlockedDoc.save();
    unlockedDoc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = outputTitle ?? 'Unlocked_${timestamp % 10000}';
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-unlocked-$timestamp',
      title: title,
      fileName: '$title.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: await targetFile.length(),
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: await targetFile.length(),
    );
  }
}
