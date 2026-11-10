import 'dart:io';
import 'package:http/http.dart' as http;

import '../../../core/network/api_client.dart';
import '../../documents/models/document_model.dart';
import 'local_pdf_service.dart';

/// Hybrid Client & Backend Conversion API Service for Vertex Docs Mobile.
/// Prefers backend conversion for deep server-side rendering, falling back
/// seamlessly to genuine client-side OpenXML packaging when offline.
class PdfConversionApiService {
  static Future<PdfConversionResult> convertPdfToWord({
    required File file,
    String? outputTitle,
  }) async {
    final title = outputTitle ?? file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');

    // 1. Try Backend Conversion if authenticated & online
    try {
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      final response = await ApiClient.multipartPost(
        '/pdf/pdf-to-word',
        files: [multipartFile],
      );

      if (response is Map && response.containsKey('document')) {
        final docJson = response['document'] as Map<String, dynamic>;
        final docId = docJson['id']?.toString() ?? 'docx-${DateTime.now().millisecondsSinceEpoch}';
        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.docx');

        // Download the genuine server-generated DOCX buffer
        final bytes = await ApiClient.downloadBytes('/documents/$docId/download');
        await localFile.writeAsBytes(bytes, flush: true);

        final docModel = DocumentModel(
          id: docId,
          title: title,
          fileName: '$title.docx',
          mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          fileSizeBytes: bytes.length,
          storagePath: localFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.synced,
        );

        final meta = response['metadata'] as Map<String, dynamic>?;
        final paragraphs = meta?['paragraphs'] as int? ?? 1;

        return PdfConversionResult(
          outputFile: localFile,
          document: docModel,
          format: 'docx',
          metricCount: paragraphs,
          isBackendGenerated: true,
        );
      }
    } catch (_) {
      // Backend unavailable or offline: proceed to genuine client-side conversion
    }

    // 2. Client-Side Genuine OpenXML DOCX Generation
    return await LocalPdfService.convertPdfToWordOnDevice(
      file: file,
      outputTitle: title,
    );
  }

  static Future<PdfConversionResult> convertPdfToExcel({
    required File file,
    String? outputTitle,
  }) async {
    final title = outputTitle ?? file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');

    // 1. Try Backend Conversion
    try {
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      final response = await ApiClient.multipartPost(
        '/pdf/pdf-to-excel',
        files: [multipartFile],
      );

      if (response is Map && response.containsKey('document')) {
        final docJson = response['document'] as Map<String, dynamic>;
        final docId = docJson['id']?.toString() ?? 'xlsx-${DateTime.now().millisecondsSinceEpoch}';
        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.xlsx');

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

        final meta = response['metadata'] as Map<String, dynamic>?;
        final rows = meta?['rowCount'] as int? ?? 1;

        return PdfConversionResult(
          outputFile: localFile,
          document: docModel,
          format: 'xlsx',
          metricCount: rows,
          isBackendGenerated: true,
        );
      }
    } catch (_) {
      // Fallback to client-side
    }

    // 2. Client-Side Genuine OpenXML XLSX Generation
    return await LocalPdfService.convertPdfToExcelOnDevice(
      file: file,
      outputTitle: title,
    );
  }

  static Future<PdfConversionResult> convertPdfToPowerpoint({
    required File file,
    String? outputTitle,
  }) async {
    final title = outputTitle ?? file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');

    // 1. Try Backend Conversion
    try {
      final multipartFile = await http.MultipartFile.fromPath('file', file.path);
      final response = await ApiClient.multipartPost(
        '/pdf/pdf-to-powerpoint',
        files: [multipartFile],
      );

      if (response is Map && response.containsKey('document')) {
        final docJson = response['document'] as Map<String, dynamic>;
        final docId = docJson['id']?.toString() ?? 'pptx-${DateTime.now().millisecondsSinceEpoch}';
        final vaultDir = await LocalPdfService.getLocalVaultDirectory();
        final localFile = File('${vaultDir.path}/$title.pptx');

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

        final meta = response['metadata'] as Map<String, dynamic>?;
        final slides = meta?['totalSlides'] as int? ?? 1;

        return PdfConversionResult(
          outputFile: localFile,
          document: docModel,
          format: 'pptx',
          metricCount: slides,
          isBackendGenerated: true,
        );
      }
    } catch (_) {
      // Fallback to client-side
    }

    // 2. Client-Side Genuine OpenXML PPTX Generation
    return await LocalPdfService.convertPdfToPowerpointOnDevice(
      file: file,
      outputTitle: title,
    );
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
