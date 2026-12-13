import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../core/constants/app_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../documents/models/document_model.dart';
import '../../editor/services/docx_import_service.dart';
import 'local_pdf_service.dart';

enum ConversionMode { editableContent, layoutPreserving }

extension ConversionModeExtension on ConversionMode {
  String get apiValue => this == ConversionMode.layoutPreserving
      ? 'layout-preserving'
      : 'editable-content';
  String get label => this == ConversionMode.layoutPreserving
      ? 'Layout-Preserving'
      : 'Editable-Content';
  String get description => this == ConversionMode.layoutPreserving
      ? 'Preserves exact coordinates, geometry, margins, and presentation shapes.'
      : 'Flowable word-processing structure optimized for natural editing.';
}

class ConsentRequiredException implements Exception {
  final String message;

  ConsentRequiredException([
    this.message = 'Explicit user consent is required before uploading a document for server-side conversion.',
  ]);

  @override
  String toString() => message;
}

/// Offline-first document conversion service.
///
/// By default (`allowCloudUpload == false`), all conversions execute locally
/// on-device without uploading user files. Server endpoints are only invoked
/// when both [allowCloudUpload] == true AND [cloudUploadConsent] == true.
class PdfConversionApiService {
  @visibleForTesting
  static Future<dynamic> Function(
    String path, {
    required List<http.MultipartFile> files,
    Map<String, String>? fields,
  })?
  multipartPostOverride;

  @visibleForTesting
  static Future<Uint8List> Function(String path)? downloadBytesOverride;

  @visibleForTesting
  static Future<({Uint8List bytes, Map<String, String> headers})> Function(
    String path, {
    required File file,
    Map<String, String>? fields,
    Map<String, String>? extraHeaders,
  })?
  officeStreamOverride;

  static Future<dynamic> _postMultipart(
    String path, {
    required List<http.MultipartFile> files,
    Map<String, String>? fields,
  }) {
    if (multipartPostOverride != null) {
      return multipartPostOverride!(path, files: files, fields: fields);
    }
    return ApiClient.multipartPost(path, files: files, fields: fields);
  }

  static Future<Uint8List> _downloadBytes(String path) {
    if (downloadBytesOverride != null) {
      return downloadBytesOverride!(path);
    }
    return ApiClient.downloadBytes(path);
  }

  static List<String> _parseWarnings(dynamic raw) {
    final list = raw as List? ?? [];
    return list
        .map((w) => w is Map ? (w['message']?.toString() ?? '') : w.toString())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static String _stripExtension(File file, Pattern extPattern) =>
      file.path.split(RegExp(r'[\\/]')).last.replaceAll(extPattern, '');

  /// Executes a consented cloud upload/conversion request against a supported
  /// synchronous backend endpoint, downloads the result atomically into managed
  /// storage, and falls back only if [fallbackToLocalOnError] is true.
  static Future<
    ({
      Map<String, dynamic> response,
      ManagedVaultWriteResult writeRes,
      DocumentModel document,
      String docId,
    })?
  >
  _runConsentedCloudConversion({
    required File sourceFile,
    required String endpoint,
    required String fallbackIdPrefix,
    required String title,
    required String outputExtension,
    required String outputMimeType,
    required bool allowCloudUpload,
    required bool fallbackToLocalOnError,
    Map<String, String>? fields,
    int? currentUsedBytes,
    void Function(String stage, double progress)? onProgress,
    String uploadStage = 'Uploading document...',
    String processStage = 'Processing on server...',
  }) async {
    if (!allowCloudUpload) return null;

    try {
      final size = await sourceFile.length();
      if (size > AppConstants.maxFileSizeBytes) {
        throw Exception(
          'File exceeds maximum cloud conversion size of '
          '${AppConstants.maxFileSizeBytes ~/ (1024 * 1024)} MB.',
        );
      }

      onProgress?.call(uploadStage, 0.15);
      final multipartFile = await http.MultipartFile.fromPath(
        'file',
        sourceFile.path,
      );
      onProgress?.call(processStage, 0.45);

      final response = await _postMultipart(
        endpoint,
        files: [multipartFile],
        fields: fields,
      );

      if (response is Map && response.containsKey('document')) {
        onProgress?.call('Preparing download...', 0.85);
        final rawMap = Map<String, dynamic>.from(response);
        final docJson = Map<String, dynamic>.from(rawMap['document'] as Map);
        final docId =
            docJson['id']?.toString() ??
            '$fallbackIdPrefix-${DateTime.now().millisecondsSinceEpoch}';
        final bytes = await _downloadBytes('/documents/$docId/download');

        final writeRes = await LocalStorageService.writeBytesToManagedVault(
          targetFileName: '$title.$outputExtension',
          bytes: bytes,
          currentUsedBytes: currentUsedBytes,
          sourceFileToPreserveCheck: sourceFile,
        );

        final document = writeRes.toDocumentModel(
          id: docId,
          title: title,
          mimeType: outputMimeType,
          fileExtension: outputExtension,
          originalFileName: '$title.$outputExtension',
          syncStatus: SyncStatus.synced,
        );
        return (
          response: rawMap,
          writeRes: writeRes,
          document: document,
          docId: docId,
        );
      }
    } catch (e) {
      if (!fallbackToLocalOnError || e is StorageQuotaExceededException) {
        rethrow;
      }
    }

    return null;
  }

  /// Shared helper for PDF -> Office (`docx`, `xlsx`, `pptx`) conversions.
  static Future<PdfConversionResult> _convertPdfToOfficeFormat({
    required File file,
    required String? outputTitle,
    required ConversionMode mode,
    required bool allowCloudUpload,
    required bool fallbackToLocalOnError,
    required int? currentUsedBytes,
    required String endpoint,
    required String format,
    required String mimeType,
    required String metricKey,
    required String processStage,
    required String offlineStage,
    required Future<PdfConversionResult> Function(String title) offlineBuilder,
    Future<DocumentModel> Function(DocumentModel doc, File savedFile)?
    postProcessDoc,
    void Function(String stage, double progress)? onProgress,
  }) async {
    final title =
        outputTitle ??
        _stripExtension(file, RegExp(r'\.pdf$', caseSensitive: false));

    final cloudRes = await _runConsentedCloudConversion(
      sourceFile: file,
      endpoint: endpoint,
      fallbackIdPrefix: format,
      title: title,
      outputExtension: format,
      outputMimeType: mimeType,
      allowCloudUpload: allowCloudUpload,
      fallbackToLocalOnError: fallbackToLocalOnError,
      fields: {'mode': mode.apiValue},
      currentUsedBytes: currentUsedBytes,
      onProgress: onProgress,
      uploadStage: 'Uploading PDF...',
      processStage: processStage,
    );

    if (cloudRes != null) {
      final finalDoc = postProcessDoc != null
          ? await postProcessDoc(cloudRes.document, cloudRes.writeRes.file)
          : cloudRes.document;
      onProgress?.call('Completed', 1.0);
      return PdfConversionResult(
        outputFile: cloudRes.writeRes.file,
        document: finalDoc,
        format: format,
        metricCount: cloudRes.response[metricKey] as int? ?? 1,
        isBackendGenerated: true,
        mode: mode.apiValue,
        warnings: _parseWarnings(cloudRes.response['warnings']),
        downloadUrl: '/documents/${cloudRes.docId}/download',
      );
    }

    onProgress?.call(offlineStage, 0.60);
    final res = await offlineBuilder(title);
    onProgress?.call('Completed', 1.0);
    return res;
  }

  /// Shared helper for consented ephemeral Office (`doc`, `docx`, `xls`,
  /// `xlsx`, `ppt`, `pptx`) -> PDF conversion via `/pdf/office-to-pdf`.
  static Future<LocalPdfResult> _convertOfficeFormatToPdf({
    required File file,
    required String? outputTitle,
    required Pattern extPattern,
    required String fallbackIdPrefix,
    required bool allowCloudUpload,
    required bool cloudUploadConsent,
    required bool fallbackToLocalOnError,
    required int? currentUsedBytes,
    Map<String, String>? fields,
    void Function(String stage, double progress)? onProgress,
    required Future<LocalPdfResult> Function(String title) offlineBuilder,
  }) async {
    final title = outputTitle ?? _stripExtension(file, extPattern);

    if (allowCloudUpload) {
      if (!cloudUploadConsent) {
        throw ConsentRequiredException();
      }

      try {
        final size = await file.length();
        if (size <= 0) {
          throw Exception('Selected Office document is empty.');
        }
        if (size > AppConstants.maxFileSizeBytes) {
          throw Exception(
            'File exceeds maximum server conversion size of '
            '${AppConstants.maxFileSizeBytes ~/ (1024 * 1024)} MB.',
          );
        }

        final mergedFields = <String, String>{
          ...?fields,
          'cloudUploadConsent': 'true',
        };
        const headers = <String, String>{'X-Cloud-Upload-Consent': 'true'};

        onProgress?.call('Uploading document with consent...', 0.25);

        final ({Uint8List bytes, Map<String, String> headers}) streamRes;
        if (officeStreamOverride != null) {
          onProgress?.call('Converting via LibreOffice worker...', 0.60);
          streamRes = await officeStreamOverride!(
            '/pdf/office-to-pdf',
            file: file,
            fields: mergedFields,
            extraHeaders: headers,
          );
        } else {
          onProgress?.call('Converting via LibreOffice worker...', 0.60);
          streamRes = await ApiClient.multipartPostRawBytes(
            '/pdf/office-to-pdf',
            filesBuilder: () async => [
              await http.MultipartFile.fromPath('file', file.path),
            ],
            fields: mergedFields,
            extraHeaders: headers,
          );
        }

        final pdfBytes = streamRes.bytes;
        if (pdfBytes.length < 5 ||
            pdfBytes[0] != 0x25 ||
            pdfBytes[1] != 0x50 ||
            pdfBytes[2] != 0x44 ||
            pdfBytes[3] != 0x46 ||
            pdfBytes[4] != 0x2D) {
          throw Exception(
            'Server returned invalid PDF data. Please verify the source document and try again.',
          );
        }

        onProgress?.call('Saving PDF to Local Vault...', 0.88);
        final safeTitle = title.trim().isNotEmpty
            ? title.trim()
            : fallbackIdPrefix;
        final writeRes = await LocalStorageService.writeBytesToManagedVault(
          targetFileName: '$safeTitle.pdf',
          bytes: pdfBytes,
          currentUsedBytes: currentUsedBytes,
          sourceFileToPreserveCheck: file,
        );

        final lowerHeaders = streamRes.headers.map(
          (k, v) => MapEntry(k.toLowerCase(), v),
        );
        final headerPages = int.tryParse(
          lowerHeaders['x-vertex-page-count'] ?? '',
        );

        final doc = writeRes.toDocumentModel(
          id: '$fallbackIdPrefix-${DateTime.now().millisecondsSinceEpoch}',
          title: safeTitle,
          mimeType: 'application/pdf',
          fileExtension: 'pdf',
          originalFileName: '$safeTitle.pdf',
          syncStatus: SyncStatus.localOnly,
        );

        onProgress?.call('Completed', 1.0);
        return LocalPdfResult(
          document: doc,
          pageCount: headerPages != null && headerPages > 0 ? headerPages : 1,
          sizeBytes: writeRes.fileSizeBytes,
        );
      } catch (e) {
        if (!fallbackToLocalOnError ||
            e is StorageQuotaExceededException ||
            e is ConsentRequiredException) {
          rethrow;
        }
      }
    }

    onProgress?.call('Generating quick offline PDF...', 0.60);
    final offline = await offlineBuilder(title);
    onProgress?.call('Completed', 1.0);
    return offline;
  }

  /// Converts PDF to Word DOCX locally by default; uploads only if
  /// [allowCloudUpload] is explicitly enabled by the user.
  static Future<PdfConversionResult> convertPdfToWord({
    required File file,
    String? outputTitle,
    ConversionMode mode = ConversionMode.editableContent,
    bool allowCloudUpload = false,
    bool fallbackToLocalOnError = true,
    int? currentUsedBytes,
    void Function(String stage, double progress)? onProgress,
  }) => _convertPdfToOfficeFormat(
    file: file,
    outputTitle: outputTitle,
    mode: mode,
    allowCloudUpload: allowCloudUpload,
    fallbackToLocalOnError: fallbackToLocalOnError,
    currentUsedBytes: currentUsedBytes,
    endpoint: '/pdf/pdf-to-word',
    format: 'docx',
    mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    metricKey: 'totalParagraphs',
    processStage: 'Processing Document IR & Layout...',
    offlineStage: 'Generating DOCX on-device...',
    onProgress: onProgress,
    offlineBuilder: (title) => LocalPdfService.convertPdfToWordOnDevice(
      file: file,
      outputTitle: title,
    ),
    postProcessDoc: (doc, savedFile) async {
      final extracted = await DocxImportService.extractPlainText(savedFile);
      return extracted.isNotEmpty ? doc.copyWith(content: extracted) : doc;
    },
  );

  /// Converts PDF to Excel XLSX locally by default; uploads only if
  /// [allowCloudUpload] is explicitly enabled by the user.
  static Future<PdfConversionResult> convertPdfToExcel({
    required File file,
    String? outputTitle,
    ConversionMode mode = ConversionMode.editableContent,
    bool allowCloudUpload = false,
    bool fallbackToLocalOnError = true,
    int? currentUsedBytes,
    void Function(String stage, double progress)? onProgress,
  }) => _convertPdfToOfficeFormat(
    file: file,
    outputTitle: outputTitle,
    mode: mode,
    allowCloudUpload: allowCloudUpload,
    fallbackToLocalOnError: fallbackToLocalOnError,
    currentUsedBytes: currentUsedBytes,
    endpoint: '/pdf/pdf-to-excel',
    format: 'xlsx',
    mimeType:
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    metricKey: 'rowCount',
    processStage: 'Extracting 2D Table Grids...',
    offlineStage: 'Reconstructing tables on-device...',
    onProgress: onProgress,
    offlineBuilder: (title) => LocalPdfService.convertPdfToExcelOnDevice(
      file: file,
      outputTitle: title,
    ),
  );

  /// Converts PDF to PowerPoint PPTX locally by default; uploads only if
  /// [allowCloudUpload] is explicitly enabled by the user.
  static Future<PdfConversionResult> convertPdfToPowerpoint({
    required File file,
    String? outputTitle,
    ConversionMode mode = ConversionMode.layoutPreserving,
    bool allowCloudUpload = false,
    bool fallbackToLocalOnError = true,
    int? currentUsedBytes,
    void Function(String stage, double progress)? onProgress,
  }) => _convertPdfToOfficeFormat(
    file: file,
    outputTitle: outputTitle,
    mode: mode,
    allowCloudUpload: allowCloudUpload,
    fallbackToLocalOnError: fallbackToLocalOnError,
    currentUsedBytes: currentUsedBytes,
    endpoint: '/pdf/pdf-to-powerpoint',
    format: 'pptx',
    mimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    metricKey: 'totalSlides',
    processStage: 'Mapping Adaptive Slide Layouts...',
    offlineStage: 'Generating presentation on-device...',
    onProgress: onProgress,
    offlineBuilder: (title) => LocalPdfService.convertPdfToPowerpointOnDevice(
      file: file,
      outputTitle: title,
    ),
  );

  /// Legacy method retained only as an unsupported guard; the backend does not
  /// expose `/pdf/conversion-jobs`.
  @Deprecated('Server /pdf/conversion-jobs endpoint is not supported.')
  static Future<PdfConversionResult> startAsyncConversionJob({
    required File file,
    required String target,
    required ConversionMode mode,
    required String outputTitle,
    void Function(String stage, double progress)? onProgress,
  }) async {
    throw UnsupportedError(
      'Background conversion queue (/pdf/conversion-jobs) is not supported by the server.',
    );
  }

  /// Converts Word (.docx, .doc) locally by default; uploads via `/pdf/office-to-pdf`
  /// only when both [allowCloudUpload] and [cloudUploadConsent] are true.
  static Future<LocalPdfResult> convertWordToPdf({
    required File file,
    String? outputTitle,
    bool allowCloudUpload = false,
    bool cloudUploadConsent = false,
    bool fallbackToLocalOnError = true,
    int? currentUsedBytes,
    void Function(String stage, double progress)? onProgress,
  }) => _convertOfficeFormatToPdf(
    file: file,
    outputTitle: outputTitle,
    extPattern: RegExp(r'\.(docx|doc)$', caseSensitive: false),
    fallbackIdPrefix: 'word-pdf',
    allowCloudUpload: allowCloudUpload,
    cloudUploadConsent: cloudUploadConsent,
    fallbackToLocalOnError: fallbackToLocalOnError,
    currentUsedBytes: currentUsedBytes,
    onProgress: onProgress,
    offlineBuilder: (title) => LocalPdfService.convertWordToPdfOnDevice(
      file: file,
      outputTitle: title,
      currentUsedBytes: currentUsedBytes,
    ),
  );

  /// Converts Excel (.xlsx, .xls) locally by default; uploads via `/pdf/office-to-pdf`
  /// only when both [allowCloudUpload] and [cloudUploadConsent] are true.
  static Future<LocalPdfResult> convertExcelToPdf({
    required File file,
    String? outputTitle,
    String orientation = 'landscape',
    bool fitToPage = true,
    bool allowCloudUpload = false,
    bool cloudUploadConsent = false,
    bool fallbackToLocalOnError = true,
    int? currentUsedBytes,
    void Function(String stage, double progress)? onProgress,
  }) => _convertOfficeFormatToPdf(
    file: file,
    outputTitle: outputTitle,
    extPattern: RegExp(r'\.(xlsx|xls)$', caseSensitive: false),
    fallbackIdPrefix: 'excel-pdf',
    allowCloudUpload: allowCloudUpload,
    cloudUploadConsent: cloudUploadConsent,
    fallbackToLocalOnError: fallbackToLocalOnError,
    currentUsedBytes: currentUsedBytes,
    fields: {'orientation': orientation, 'fitToPage': fitToPage.toString()},
    onProgress: onProgress,
    offlineBuilder: (title) => LocalPdfService.convertExcelToPdfOnDevice(
      file: file,
      outputTitle: title,
      orientation: orientation,
      currentUsedBytes: currentUsedBytes,
    ),
  );

  /// Converts PowerPoint (.pptx, .ppt) locally by default; uploads via `/pdf/office-to-pdf`
  /// only when both [allowCloudUpload] and [cloudUploadConsent] are true.
  static Future<LocalPdfResult> convertPowerpointToPdf({
    required File file,
    String? outputTitle,
    bool allowCloudUpload = false,
    bool cloudUploadConsent = false,
    bool fallbackToLocalOnError = true,
    int? currentUsedBytes,
    void Function(String stage, double progress)? onProgress,
  }) => _convertOfficeFormatToPdf(
    file: file,
    outputTitle: outputTitle,
    extPattern: RegExp(r'\.(pptx|ppt)$', caseSensitive: false),
    fallbackIdPrefix: 'pptx-pdf',
    allowCloudUpload: allowCloudUpload,
    cloudUploadConsent: cloudUploadConsent,
    fallbackToLocalOnError: fallbackToLocalOnError,
    currentUsedBytes: currentUsedBytes,
    onProgress: onProgress,
    offlineBuilder: (title) => LocalPdfService.convertPowerpointToPdfOnDevice(
      file: file,
      outputTitle: title,
      currentUsedBytes: currentUsedBytes,
    ),
  );

  /// Performs OCR locally by default; uploads only when [allowCloudUpload] is
  /// explicitly enabled by the user.
  static Future<OcrPdfResult> ocrPdf({
    required File file,
    String language = 'eng',
    String? outputTitle,
    bool allowCloudUpload = false,
    bool fallbackToLocalOnError = true,
    int? currentUsedBytes,
  }) async {
    final title =
        outputTitle ??
        '${_stripExtension(file, RegExp(r'\.pdf$', caseSensitive: false))}_searchable';

    final cloudRes = await _runConsentedCloudConversion(
      sourceFile: file,
      endpoint: '/pdf/ocr',
      fallbackIdPrefix: 'ocr-pdf',
      title: title,
      outputExtension: 'pdf',
      outputMimeType: 'application/pdf',
      allowCloudUpload: allowCloudUpload,
      fallbackToLocalOnError: fallbackToLocalOnError,
      fields: {'language': language},
      currentUsedBytes: currentUsedBytes,
    );

    if (cloudRes != null) {
      final meta = cloudRes.response['metadata'] as Map<String, dynamic>?;
      return OcrPdfResult(
        pages: [],
        totalWords: meta?['totalWords'] as int? ?? 0,
        scannedPagesCount: meta?['scannedPagesCount'] as int? ?? 0,
        document: cloudRes.document,
      );
    }

    return LocalPdfService.ocrPdf(file, language: language, outputTitle: title);
  }
}
