import 'dart:io';
import 'package:http/http.dart' as http;

import '../../../core/network/api_client.dart';
import '../../documents/models/document_model.dart';
import '../../editor/services/docx_import_service.dart';
import 'local_pdf_service.dart';

enum ConversionMode {
  editableContent,
  layoutPreserving,
}

extension ConversionModeExtension on ConversionMode {
  String get apiValue =>
      this == ConversionMode.layoutPreserving ? 'layout-preserving' : 'editable-content';
  String get label =>
      this == ConversionMode.layoutPreserving ? 'Layout-Preserving' : 'Editable-Content';
  String get description => this == ConversionMode.layoutPreserving
      ? 'Preserves exact coordinates, geometry, margins, and presentation shapes.'
      : 'Flowable word-processing structure optimized for natural editing.';
}

/// Hybrid Client & Backend Conversion API Service for Vertex Docs Mobile.
/// Prefers backend conversion for deep server-side rendering, falling back
/// seamlessly to genuine client-side OpenXML packaging when offline.
class PdfConversionApiService {
  /// Converts PDF to Word DOCX via synchronous endpoint or async background queue
  static Future<PdfConversionResult> convertPdfToWord({
    required File file,
    String? outputTitle,
    ConversionMode mode = ConversionMode.editableContent,
    void Function(String stage, double progress)? onProgress,
  }) async {
    final title = outputTitle ?? file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');

    // 1. Try Backend Conversion if online
    try {
      final size = await file.length();
      // For large files (> 8 MB), utilize background queued jobs
      if (size > 8 * 1024 * 1024) {
        return await startAsyncConversionJob(
          file: file,
          target: 'docx',
          mode: mode,
          outputTitle: title,
          onProgress: onProgress,
        );
      }

      onProgress?.call('Uploading PDF...', 0.15);
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      onProgress?.call('Processing Document IR & Layout...', 0.45);

      final response = await ApiClient.multipartPost(
        '/pdf/pdf-to-word',
        files: [multipartFile],
        fields: {'mode': mode.apiValue},
      );

      if (response is Map && response.containsKey('document')) {
        onProgress?.call('Synthesizing OpenXML DOCX...', 0.80);
        final docJson = response['document'] as Map<String, dynamic>;
        final docId = docJson['id']?.toString() ?? 'docx-${DateTime.now().millisecondsSinceEpoch}';
        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.docx');

        onProgress?.call('Preparing download...', 0.92);
        final bytes = await ApiClient.downloadBytes('/documents/$docId/download');
        await localFile.writeAsBytes(bytes, flush: true);

        final extractedContent = await DocxImportService.extractPlainText(localFile);
        final docModel = DocumentModel(
          id: docId,
          title: title,
          fileName: '$title.docx',
          content: extractedContent.isNotEmpty ? extractedContent : null,
          mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          fileSizeBytes: bytes.length,
          storagePath: localFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.synced,
        );

        final paragraphs = response['totalParagraphs'] as int? ?? 1;
        final rawWarnings = response['warnings'] as List? ?? [];
        final warnings = rawWarnings.map((w) => w is Map ? (w['message']?.toString() ?? '') : w.toString()).where((s) => s.isNotEmpty).toList();

        onProgress?.call('Completed', 1.0);
        return PdfConversionResult(
          outputFile: localFile,
          document: docModel,
          format: 'docx',
          metricCount: paragraphs,
          isBackendGenerated: true,
          mode: mode.apiValue,
          warnings: warnings,
          downloadUrl: '/documents/$docId/download',
        );
      }
    } catch (_) {
      // Backend unavailable or offline: proceed to genuine client-side conversion
    }

    onProgress?.call('Generating DOCX on-device...', 0.60);
    // 2. Client-Side Genuine OpenXML DOCX Generation
    final res = await LocalPdfService.convertPdfToWordOnDevice(
      file: file,
      outputTitle: title,
    );
    onProgress?.call('Completed', 1.0);
    return res;
  }

  /// Converts PDF to Excel XLSX via synchronous endpoint or async background queue
  static Future<PdfConversionResult> convertPdfToExcel({
    required File file,
    String? outputTitle,
    ConversionMode mode = ConversionMode.editableContent,
    void Function(String stage, double progress)? onProgress,
  }) async {
    final title = outputTitle ?? file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');

    // 1. Try Backend Conversion
    try {
      final size = await file.length();
      if (size > 8 * 1024 * 1024) {
        return await startAsyncConversionJob(
          file: file,
          target: 'xlsx',
          mode: mode,
          outputTitle: title,
          onProgress: onProgress,
        );
      }

      onProgress?.call('Uploading PDF...', 0.15);
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      onProgress?.call('Extracting 2D Table Grids...', 0.50);

      final response = await ApiClient.multipartPost(
        '/pdf/pdf-to-excel',
        files: [multipartFile],
        fields: {'mode': mode.apiValue},
      );

      if (response is Map && response.containsKey('document')) {
        onProgress?.call('Synthesizing OpenXML XLSX...', 0.80);
        final docJson = response['document'] as Map<String, dynamic>;
        final docId = docJson['id']?.toString() ?? 'xlsx-${DateTime.now().millisecondsSinceEpoch}';
        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.xlsx');

        onProgress?.call('Preparing download...', 0.92);
        final bytes = await ApiClient.downloadBytes('/documents/$docId/download');
        await localFile.writeAsBytes(bytes, flush: true);

        final docModel = DocumentModel(
          id: docId,
          title: title,
          fileName: '$title.xlsx',
          mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          fileSizeBytes: bytes.length,
          storagePath: localFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.synced,
        );

        final rows = response['rowCount'] as int? ?? 1;
        final rawWarnings = response['warnings'] as List? ?? [];
        final warnings = rawWarnings.map((w) => w is Map ? (w['message']?.toString() ?? '') : w.toString()).where((s) => s.isNotEmpty).toList();

        onProgress?.call('Completed', 1.0);
        return PdfConversionResult(
          outputFile: localFile,
          document: docModel,
          format: 'xlsx',
          metricCount: rows,
          isBackendGenerated: true,
          mode: mode.apiValue,
          warnings: warnings,
          downloadUrl: '/documents/$docId/download',
        );
      }
    } catch (_) {
      // Fallback to client-side
    }

    onProgress?.call('Reconstructing tables on-device...', 0.60);
    final res = await LocalPdfService.convertPdfToExcelOnDevice(
      file: file,
      outputTitle: title,
    );
    onProgress?.call('Completed', 1.0);
    return res;
  }

  /// Converts PDF to PowerPoint PPTX via synchronous endpoint or async background queue
  static Future<PdfConversionResult> convertPdfToPowerpoint({
    required File file,
    String? outputTitle,
    ConversionMode mode = ConversionMode.layoutPreserving,
    void Function(String stage, double progress)? onProgress,
  }) async {
    final title = outputTitle ?? file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');

    // 1. Try Backend Conversion
    try {
      final size = await file.length();
      if (size > 8 * 1024 * 1024) {
        return await startAsyncConversionJob(
          file: file,
          target: 'pptx',
          mode: mode,
          outputTitle: title,
          onProgress: onProgress,
        );
      }

      onProgress?.call('Uploading PDF...', 0.15);
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      onProgress?.call('Mapping Adaptive Slide Layouts...', 0.50);

      final response = await ApiClient.multipartPost(
        '/pdf/pdf-to-powerpoint',
        files: [multipartFile],
        fields: {'mode': mode.apiValue},
      );

      if (response is Map && response.containsKey('document')) {
        onProgress?.call('Synthesizing Presentation Slides...', 0.80);
        final docJson = response['document'] as Map<String, dynamic>;
        final docId = docJson['id']?.toString() ?? 'pptx-${DateTime.now().millisecondsSinceEpoch}';
        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.pptx');

        onProgress?.call('Preparing download...', 0.92);
        final bytes = await ApiClient.downloadBytes('/documents/$docId/download');
        await localFile.writeAsBytes(bytes, flush: true);

        final docModel = DocumentModel(
          id: docId,
          title: title,
          fileName: '$title.pptx',
          mimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
          fileSizeBytes: bytes.length,
          storagePath: localFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.synced,
        );

        final slides = response['totalSlides'] as int? ?? 1;
        final rawWarnings = response['warnings'] as List? ?? [];
        final warnings = rawWarnings.map((w) => w is Map ? (w['message']?.toString() ?? '') : w.toString()).where((s) => s.isNotEmpty).toList();

        onProgress?.call('Completed', 1.0);
        return PdfConversionResult(
          outputFile: localFile,
          document: docModel,
          format: 'pptx',
          metricCount: slides,
          isBackendGenerated: true,
          mode: mode.apiValue,
          warnings: warnings,
          downloadUrl: '/documents/$docId/download',
        );
      }
    } catch (_) {
      // Fallback to client-side
    }

    onProgress?.call('Generating presentation on-device...', 0.60);
    final res = await LocalPdfService.convertPdfToPowerpointOnDevice(
      file: file,
      outputTitle: title,
    );
    onProgress?.call('Completed', 1.0);
    return res;
  }

  /// Queued Background Job Runner with status polling and live stage progress
  static Future<PdfConversionResult> startAsyncConversionJob({
    required File file,
    required String target,
    required ConversionMode mode,
    required String outputTitle,
    void Function(String stage, double progress)? onProgress,
  }) async {
    onProgress?.call('Uploading', 0.10);
    final multipartFile = await http.MultipartFile.fromPath('file', file.path);
    final response = await ApiClient.multipartPost(
      '/pdf/conversion-jobs',
      files: [multipartFile],
      fields: {
        'target': target,
        'mode': mode.apiValue,
      },
    );

    if (response is! Map || !response.containsKey('job')) {
      throw Exception('Failed to enqueue background conversion job.');
    }

    final jobId = response['job']['id'].toString();

    // Poll status until completion or failure
    final maxPollAttempts = 90; // Up to ~72 seconds
    for (int attempt = 0; attempt < maxPollAttempts; attempt++) {
      await Future.delayed(const Duration(milliseconds: 800));
      final statusRes = await ApiClient.get('/pdf/conversion-jobs/$jobId');

      if (statusRes is Map && statusRes.containsKey('job')) {
        final job = statusRes['job'] as Map<String, dynamic>;
        final status = job['status'] as String? ?? 'processing';
        final stage = job['stage'] as String? ?? 'Processing';
        final progress = (job['progress'] as num?)?.toDouble() ?? 0.5;

        onProgress?.call(stage, progress);

        if (status == 'completed') {
          final docId = job['resultDocumentId'] as String;
          final outFileName = job['resultFileName'] as String? ?? '$outputTitle.$target';
          final vaultDir = await LocalPdfService.getLocalVaultDirectory();
          final localFile = File('${vaultDir.path}/$outFileName');

          onProgress?.call('Preparing download', 0.95);
          final bytes = await ApiClient.downloadBytes('/documents/$docId/download');
          await localFile.writeAsBytes(bytes, flush: true);

          final docModel = DocumentModel(
            id: docId,
            title: outputTitle,
            fileName: outFileName,
            mimeType: target == 'docx'
                ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
                : target == 'xlsx'
                    ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
                    : 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
            fileSizeBytes: bytes.length,
            storagePath: localFile.path,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            syncStatus: SyncStatus.synced,
          );

          final rawWarnings = job['warnings'] as List? ?? [];
          final warnings = rawWarnings.map((w) => w is Map ? (w['message']?.toString() ?? '') : w.toString()).where((s) => s.isNotEmpty).toList();

          onProgress?.call('Completed', 1.0);
          return PdfConversionResult(
            outputFile: localFile,
            document: docModel,
            format: target,
            metricCount: (job['totalPages'] as int?) ?? 1,
            isBackendGenerated: true,
            mode: mode.apiValue,
            warnings: warnings,
            downloadUrl: '/documents/$docId/download',
          );
        } else if (status == 'failed') {
          throw Exception(job['error'] ?? 'Background conversion failed.');
        } else if (status == 'cancelled') {
          throw Exception('Conversion job was cancelled.');
        }
      }
    }

    throw Exception('Conversion job timed out. Please try again or use direct conversion.');
  }

  // =========================================================================
  // FORWARD CONVERSIONS (Word / Excel / PowerPoint / Scanned Images -> PDF)
  // =========================================================================

  /// Converts Word (.docx, .doc) files into clean, searchable PDF.
  /// Tries backend conversion API when online, and gracefully falls back
  /// to the native on-device OpenXML parser when offline.
  static Future<LocalPdfResult> convertWordToPdf({
    required File file,
    String? outputTitle,
  }) async {
    final title = outputTitle ??
        file.path
            .split(RegExp(r'[\\/]'))
            .last
            .replaceAll(RegExp(r'\.(docx|doc)$', caseSensitive: false), '');

    // 1. Try Backend Conversion if available
    try {
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      final response = await ApiClient.multipartPost(
        '/pdf/word-to-pdf',
        files: [multipartFile],
      );

      if (response is Map && response.containsKey('document')) {
        final docJson = response['document'] as Map<String, dynamic>;
        final docId = docJson['id']?.toString() ??
            'word-pdf-${DateTime.now().millisecondsSinceEpoch}';
        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.pdf');

        final bytes = await ApiClient.downloadBytes('/documents/$docId/download');
        await localFile.writeAsBytes(bytes, flush: true);

        final meta = response['metadata'] as Map<String, dynamic>?;
        final totalPages = meta?['totalPages'] as int? ?? 1;

        final docModel = DocumentModel(
          id: docId,
          title: title,
          fileName: '$title.pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: bytes.length,
          storagePath: localFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.synced,
        );

        return LocalPdfResult(
          document: docModel,
          pageCount: totalPages,
          sizeBytes: bytes.length,
        );
      }
    } catch (_) {
      // Backend unavailable or offline: proceed to genuine client-side conversion
    }

    // 2. Client-Side Genuine OpenXML Word Document Parsing & PDF Generation
    return await LocalPdfService.convertWordToPdfOnDevice(
      file: file,
      outputTitle: title,
    );
  }

  /// Converts Excel (.xlsx, .xls) spreadsheets into structured PDF tables.
  static Future<LocalPdfResult> convertExcelToPdf({
    required File file,
    String? outputTitle,
    String orientation = 'landscape',
  }) async {
    final title = outputTitle ??
        file.path
            .split(RegExp(r'[\\/]'))
            .last
            .replaceAll(RegExp(r'\.(xlsx|xls)$', caseSensitive: false), '');

    // 1. Try Backend Conversion
    try {
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      final response = await ApiClient.multipartPost(
        '/pdf/excel-to-pdf',
        files: [multipartFile],
        fields: {'orientation': orientation},
      );

      if (response is Map && response.containsKey('document')) {
        final docJson = response['document'] as Map<String, dynamic>;
        final docId = docJson['id']?.toString() ??
            'excel-pdf-${DateTime.now().millisecondsSinceEpoch}';
        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.pdf');

        final bytes = await ApiClient.downloadBytes('/documents/$docId/download');
        await localFile.writeAsBytes(bytes, flush: true);

        final meta = response['metadata'] as Map<String, dynamic>?;
        final totalPages = meta?['totalPages'] as int? ?? 1;

        final docModel = DocumentModel(
          id: docId,
          title: title,
          fileName: '$title.pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: bytes.length,
          storagePath: localFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.synced,
        );

        return LocalPdfResult(
          document: docModel,
          pageCount: totalPages,
          sizeBytes: bytes.length,
        );
      }
    } catch (_) {
      // Fallback to client-side
    }

    // 2. Client-Side Genuine SpreadsheetML Parsing & PDF Generation
    return await LocalPdfService.convertExcelToPdfOnDevice(
      file: file,
      outputTitle: title,
      orientation: orientation,
    );
  }

  /// Converts PowerPoint (.pptx, .ppt) presentation slides into 16:9 PDF pages.
  static Future<LocalPdfResult> convertPowerpointToPdf({
    required File file,
    String? outputTitle,
  }) async {
    final title = outputTitle ??
        file.path
            .split(RegExp(r'[\\/]'))
            .last
            .replaceAll(RegExp(r'\.(pptx|ppt)$', caseSensitive: false), '');

    // 1. Try Backend Conversion
    try {
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      final response = await ApiClient.multipartPost(
        '/pdf/powerpoint-to-pdf',
        files: [multipartFile],
      );

      if (response is Map && response.containsKey('document')) {
        final docJson = response['document'] as Map<String, dynamic>;
        final docId = docJson['id']?.toString() ??
            'pptx-pdf-${DateTime.now().millisecondsSinceEpoch}';
        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.pdf');

        final bytes = await ApiClient.downloadBytes('/documents/$docId/download');
        await localFile.writeAsBytes(bytes, flush: true);

        final meta = response['metadata'] as Map<String, dynamic>?;
        final totalPages = meta?['totalPages'] as int? ?? 1;

        final docModel = DocumentModel(
          id: docId,
          title: title,
          fileName: '$title.pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: bytes.length,
          storagePath: localFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.synced,
        );

        return LocalPdfResult(
          document: docModel,
          pageCount: totalPages,
          sizeBytes: bytes.length,
        );
      }
    } catch (_) {
      // Fallback to client-side
    }

    // 2. Client-Side Genuine PresentationML Parsing & PDF Generation
    return await LocalPdfService.convertPowerpointToPdfOnDevice(
      file: file,
      outputTitle: title,
    );
  }

  /// Performs OCR on scanned PDF pages to generate searchable PDF with text overlay.
  static Future<OcrPdfResult> ocrPdf({
    required File file,
    String language = 'eng',
    String? outputTitle,
  }) async {
    final title = outputTitle ??
        '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_searchable';

    // 1. Try Backend OCR
    try {
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      final response = await ApiClient.multipartPost(
        '/pdf/ocr',
        files: [multipartFile],
        fields: {'language': language},
      );

      if (response is Map && response.containsKey('document')) {
        final docJson = response['document'] as Map<String, dynamic>;
        final docId = docJson['id']?.toString() ??
            'ocr-pdf-${DateTime.now().millisecondsSinceEpoch}';
        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.pdf');

        final bytes = await ApiClient.downloadBytes('/documents/$docId/download');
        await localFile.writeAsBytes(bytes, flush: true);

        final meta = response['metadata'] as Map<String, dynamic>?;
        final totalWords = meta?['totalWords'] as int? ?? 0;
        final scannedPagesCount = meta?['scannedPagesCount'] as int? ?? 0;

        final docModel = DocumentModel(
          id: docId,
          title: title,
          fileName: '$title.pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: bytes.length,
          storagePath: localFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.synced,
        );

        return OcrPdfResult(
          pages: [],
          totalWords: totalWords,
          scannedPagesCount: scannedPagesCount,
          document: docModel,
        );
      }
    } catch (_) {
      // Fallback to client-side
    }

    // 2. Client-Side OCR and Searchable Extraction
    return await LocalPdfService.ocrPdf(
      file,
      language: language,
      outputTitle: title,
    );
  }
}
