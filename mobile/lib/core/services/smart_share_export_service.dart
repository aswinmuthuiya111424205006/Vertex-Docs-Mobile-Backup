import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:xml/xml.dart';

import '../../features/documents/models/document_model.dart';
import '../../features/documents/providers/document_provider.dart';
import '../../features/editor/models/docx_document_model.dart';
import '../../features/editor/services/docx_export_service.dart';
import '../../features/editor/services/docx_import_service.dart';
import '../../features/editor/services/pdf_export_service.dart';
import '../../features/pdf_intelligence/models/ocr_models.dart';
import '../../features/pdf_intelligence/services/intelligent_ocr_engine.dart';
import '../../features/pdf_tools/services/document_conversion_engine.dart';
import '../../features/pdf_tools/services/extraction_format_engine.dart';
import '../../features/pdf_tools/services/local_pdf_service.dart';
import '../../features/pdf_tools/services/offline_image_pdf_service.dart';
import '../constants/file_type_registry.dart';
import '../storage/local_storage_service.dart';
import 'document_share_service.dart';
import 'format_detection_service.dart';

class SmartExportOption {
  final String
  formatExt; // e.g. 'pdf', 'docx', 'png', 'jpg', 'txt', 'html', 'odt', 'csv'
  final String label;
  final String subtitle;
  final IconData icon;
  final bool isOriginal;
  final bool supportsPageRange;
  final bool supportsImageOptions;

  const SmartExportOption({
    required this.formatExt,
    required this.label,
    required this.subtitle,
    required this.icon,
    this.isOriginal = false,
    this.supportsPageRange = false,
    this.supportsImageOptions = false,
  });
}

class SmartExportConfig {
  final String targetExtension;
  final String outputFileName;
  final List<int>? pageNumbers; // 1-based; null means all pages
  final int dpi; // 72, 150, 300
  final int jpegQuality; // 50..100
  final bool compressOutput;
  final bool saveToVault;
  final bool uploadToCloud;
  final List<File>? extraImagesForMultiPdf;

  const SmartExportConfig({
    required this.targetExtension,
    required this.outputFileName,
    this.pageNumbers,
    this.dpi = 150,
    this.jpegQuality = 85,
    this.compressOutput = false,
    this.saveToVault = false,
    this.uploadToCloud = false,
    this.extraImagesForMultiPdf,
  });
}

class SmartExportResult {
  final List<File> outputFiles;
  final String outputExtension;
  final String mimeType;
  final List<String> limitations;
  final DocumentModel? savedVaultDocument;
  final bool isTemporaryCache;

  const SmartExportResult({
    required this.outputFiles,
    required this.outputExtension,
    required this.mimeType,
    this.limitations = const [],
    this.savedVaultDocument,
    required this.isTemporaryCache,
  });
}

typedef ShareCancelCheck = bool Function();
typedef ShareProgressCallback = void Function(double progress, String status);

/// Centralized Smart Share & Format Conversion Engine for JM Vertex Docs.
///
/// Reuses existing document/PDF/OCR/image services, inspects actual file bytes,
/// runs conversions into isolated cache or Vault storage without altering the
/// original document, validates outputs before opening the native Sharesheet,
/// and cleans up intermediate temporary files safely.
class SmartShareExportService {
  SmartShareExportService._();

  static final Set<Directory> _tempSessionDirs = <Directory>{};

  static String? _testCacheRootOverride;

  @visibleForTesting
  static void setTestCacheRoot(String? path) {
    _testCacheRootOverride = path;
  }

  static Future<Directory> _createSessionTempDir() async {
    final Directory base;
    if (_testCacheRootOverride != null) {
      base = Directory(_testCacheRootOverride!);
    } else if (Platform.environment.containsKey('FLUTTER_TEST')) {
      base = Directory.systemTemp;
    } else {
      base = await getTemporaryDirectory();
    }
    final root = Directory(
      '${base.path}${Platform.pathSeparator}vertex_share_cache',
    );
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    final session = Directory(
      '${root.path}${Platform.pathSeparator}s_${DateTime.now().microsecondsSinceEpoch}',
    );
    await session.create(recursive: true);
    _tempSessionDirs.add(session);
    return session;
  }

  /// Cleans up temporary intermediate directories created for sharing.
  static Future<void> cleanupTemporaryCaches() async {
    final dirs = List<Directory>.from(_tempSessionDirs);
    _tempSessionDirs.clear();
    for (final dir in dirs) {
      try {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  /// Dynamically returns ONLY genuinely supported export options for [detectedFormat].
  static List<SmartExportOption> getSupportedOptions(
    DetectedFileFormat detectedFormat, {
    bool hasMultipleImages = false,
  }) {
    if (!detectedFormat.isValid || !detectedFormat.isSupported) {
      return const [];
    }
    final ext = detectedFormat.detectedExtension;
    final List<SmartExportOption> options = [
      SmartExportOption(
        formatExt: ext,
        label: ext.toUpperCase(),
        subtitle: 'Original ${detectedFormat.displayName} (no conversion)',
        icon:
            FileTypeRegistry.lookup(ext)?.icon ??
            Icons.insert_drive_file_rounded,
        isOriginal: true,
      ),
    ];

    switch (ext) {
      case 'docx':
        options.addAll(const [
          SmartExportOption(
            formatExt: 'pdf',
            label: 'PDF',
            subtitle: 'Preserve layout, fonts, tables & images',
            icon: Icons.picture_as_pdf_rounded,
          ),
          SmartExportOption(
            formatExt: 'txt',
            label: 'TXT',
            subtitle: 'Extract plain readable text',
            icon: Icons.text_snippet_rounded,
          ),
          SmartExportOption(
            formatExt: 'html',
            label: 'HTML',
            subtitle: 'Clean web page preserving styles & tables',
            icon: Icons.code_rounded,
          ),
          SmartExportOption(
            formatExt: 'odt',
            label: 'ODT',
            subtitle: 'OpenDocument Text standard format',
            icon: Icons.description_outlined,
          ),
        ]);
        break;

      case 'doc':
        options.addAll(const [
          SmartExportOption(
            formatExt: 'docx',
            label: 'DOCX',
            subtitle: 'Convert readable text into modern OpenXML Word',
            icon: Icons.description_rounded,
          ),
          SmartExportOption(
            formatExt: 'pdf',
            label: 'PDF',
            subtitle: 'Shareable fixed-layout PDF copy',
            icon: Icons.picture_as_pdf_rounded,
          ),
          SmartExportOption(
            formatExt: 'txt',
            label: 'TXT',
            subtitle: 'Extract readable plain text',
            icon: Icons.text_snippet_rounded,
          ),
        ]);
        break;

      case 'pdf':
        options.addAll(const [
          SmartExportOption(
            formatExt: 'docx',
            label: 'DOCX',
            subtitle: 'Convert structured text & tables (OCR for scans)',
            icon: Icons.description_rounded,
          ),
          SmartExportOption(
            formatExt: 'png',
            label: 'PNG',
            subtitle: 'Lossless page images (all or selected pages)',
            icon: Icons.image_rounded,
            supportsPageRange: true,
            supportsImageOptions: true,
          ),
          SmartExportOption(
            formatExt: 'jpg',
            label: 'JPG',
            subtitle: 'Compact JPEG page images with quality setting',
            icon: Icons.photo_library_rounded,
            supportsPageRange: true,
            supportsImageOptions: true,
          ),
          SmartExportOption(
            formatExt: 'txt',
            label: 'TXT',
            subtitle: 'Extract searchable text content',
            icon: Icons.text_snippet_rounded,
            supportsPageRange: true,
          ),
        ]);
        break;

      case 'xlsx':
        options.addAll(const [
          SmartExportOption(
            formatExt: 'pdf',
            label: 'PDF',
            subtitle: 'Paginated spreadsheet grid document',
            icon: Icons.picture_as_pdf_rounded,
          ),
          SmartExportOption(
            formatExt: 'csv',
            label: 'CSV',
            subtitle: 'Comma-separated table rows',
            icon: Icons.view_column_rounded,
          ),
        ]);
        break;

      case 'xls':
      case 'ods':
        options.add(
          const SmartExportOption(
            formatExt: 'pdf',
            label: 'PDF',
            subtitle: 'Spreadsheet converted to shareable PDF',
            icon: Icons.picture_as_pdf_rounded,
          ),
        );
        break;

      case 'csv':
        options.addAll(const [
          SmartExportOption(
            formatExt: 'pdf',
            label: 'PDF',
            subtitle: 'Formatted CSV table PDF',
            icon: Icons.picture_as_pdf_rounded,
          ),
          SmartExportOption(
            formatExt: 'txt',
            label: 'TXT',
            subtitle: 'Plain text copy',
            icon: Icons.text_snippet_rounded,
          ),
          SmartExportOption(
            formatExt: 'html',
            label: 'HTML',
            subtitle: 'Structured HTML table',
            icon: Icons.code_rounded,
          ),
        ]);
        break;

      case 'pptx':
      case 'ppt':
        options.add(
          const SmartExportOption(
            formatExt: 'pdf',
            label: 'PDF',
            subtitle: '16:9 presentation slides PDF',
            icon: Icons.picture_as_pdf_rounded,
          ),
        );
        if (ext == 'pptx') {
          options.add(
            const SmartExportOption(
              formatExt: 'png',
              label: 'PNG',
              subtitle: 'Slide deck exported as PNG images',
              icon: Icons.collections_rounded,
              supportsImageOptions: true,
            ),
          );
        }
        break;

      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'gif':
        options.add(
          SmartExportOption(
            formatExt: 'pdf',
            label: hasMultipleImages ? 'Single PDF' : 'PDF',
            subtitle: hasMultipleImages
                ? 'Combine selected images into one PDF'
                : 'Convert image to shareable PDF',
            icon: Icons.picture_as_pdf_rounded,
            supportsImageOptions: true,
          ),
        );
        if (ext != 'png') {
          options.add(
            const SmartExportOption(
              formatExt: 'png',
              label: 'PNG',
              subtitle: 'Convert to lossless PNG image',
              icon: Icons.image_outlined,
              supportsImageOptions: true,
            ),
          );
        }
        if (ext != 'jpg' && ext != 'jpeg') {
          options.add(
            const SmartExportOption(
              formatExt: 'jpg',
              label: 'JPG',
              subtitle: 'Convert to compressed JPEG image',
              icon: Icons.photo_rounded,
              supportsImageOptions: true,
            ),
          );
        }
        break;

      case 'txt':
        options.addAll(const [
          SmartExportOption(
            formatExt: 'pdf',
            label: 'PDF',
            subtitle: 'Paginated clean text PDF',
            icon: Icons.picture_as_pdf_rounded,
          ),
          SmartExportOption(
            formatExt: 'docx',
            label: 'DOCX',
            subtitle: 'Editable Word document',
            icon: Icons.description_rounded,
          ),
          SmartExportOption(
            formatExt: 'html',
            label: 'HTML',
            subtitle: 'Web-ready HTML document',
            icon: Icons.code_rounded,
          ),
        ]);
        break;

      case 'rtf':
      case 'odt':
        options.addAll(const [
          SmartExportOption(
            formatExt: 'pdf',
            label: 'PDF',
            subtitle: 'Shareable PDF document',
            icon: Icons.picture_as_pdf_rounded,
          ),
          SmartExportOption(
            formatExt: 'txt',
            label: 'TXT',
            subtitle: 'Extract readable plain text',
            icon: Icons.text_snippet_rounded,
          ),
        ]);
        break;
    }

    return options;
  }

  /// Parses human page ranges like "1-3, 5, 7" against [totalPages].
  static List<int>? parsePageRange(String input, int totalPages) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    final pages = <int>{};
    for (final part in trimmed.split(',')) {
      final token = part.trim();
      if (token.isEmpty) continue;
      if (token.contains('-')) {
        final bounds = token.split('-');
        if (bounds.length == 2) {
          final a = int.tryParse(bounds[0].trim());
          final b = int.tryParse(bounds[1].trim());
          if (a != null && b != null) {
            final start = min(a, b).clamp(1, totalPages);
            final end = max(a, b).clamp(1, totalPages);
            for (int p = start; p <= end; p++) {
              pages.add(p);
            }
          }
        }
      } else {
        final single = int.tryParse(token);
        if (single != null && single >= 1 && single <= totalPages) {
          pages.add(single);
        }
      }
    }
    if (pages.isEmpty) return null;
    final sorted = pages.toList()..sort();
    return sorted;
  }

  /// Executes conversion (if target != source), validates generated files,
  /// optionally saves to Local Vault / Cloud Storage, and returns ready files.
  static Future<SmartExportResult> prepareExport({
    required File sourceFile,
    required DetectedFileFormat detectedFormat,
    required SmartExportConfig config,
    String? userId,
    DocumentProvider? documentProvider,
    ShareProgressCallback? onProgress,
    ShareCancelCheck? isCancelled,
  }) async {
    if (!await sourceFile.exists()) {
      throw Exception('Original file does not exist locally.');
    }
    if (!detectedFormat.isValid || !detectedFormat.isSupported) {
      throw Exception(
        detectedFormat.warningMessage ??
            'Unsupported or corrupted file format.',
      );
    }

    void checkCancel() {
      if (isCancelled?.call() == true) {
        throw Exception('Export cancelled.');
      }
    }

    final srcExt = detectedFormat.detectedExtension;
    final dstExt = config.targetExtension.toLowerCase();
    final safeBaseName = LocalStorageService.sanitizeFileName(
      config.outputFileName.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), ''),
    );
    final baseName = safeBaseName.isEmpty ? 'Export' : safeBaseName;

    onProgress?.call(0.1, 'Preparing ${dstExt.toUpperCase()} export...');
    checkCancel();

    // Case 1: Original format requested & no page-subset filtering
    final bool sameFormat =
        dstExt == srcExt ||
        ((dstExt == 'jpg' || dstExt == 'jpeg') &&
            (srcExt == 'jpg' || srcExt == 'jpeg'));
    final bool wantsPageSubset =
        srcExt == 'pdf' &&
        config.pageNumbers != null &&
        config.pageNumbers!.isNotEmpty;

    if (sameFormat && !wantsPageSubset && !config.saveToVault) {
      await _validateOutputFile(sourceFile, dstExt);
      onProgress?.call(1.0, 'Ready to share original file.');
      return SmartExportResult(
        outputFiles: [sourceFile],
        outputExtension: srcExt,
        mimeType: FileTypeRegistry.getMimeType(srcExt),
        isTemporaryCache: false,
      );
    }

    final sessionDir = await _createSessionTempDir();
    final limitations = <String>[];
    List<File> generatedFiles = [];

    try {
      if (sameFormat && !wantsPageSubset) {
        // Save As / Vault copy of original without modifying source
        final copyPath =
            '${sessionDir.path}${Platform.pathSeparator}$baseName.$srcExt';
        final copied = await sourceFile.copy(copyPath);
        generatedFiles = [copied];
      } else {
        generatedFiles = await _performConversion(
          sourceFile: sourceFile,
          srcExt: srcExt,
          dstExt: dstExt,
          baseName: baseName,
          config: config,
          sessionDir: sessionDir,
          userId: userId,
          limitations: limitations,
          onProgress: onProgress,
          checkCancel: checkCancel,
        );
      }

      checkCancel();
      if (generatedFiles.isEmpty) {
        throw Exception('Conversion produced no output files.');
      }

      onProgress?.call(0.9, 'Validating generated output...');
      for (final f in generatedFiles) {
        await _validateOutputFile(f, dstExt);
      }

      // Optional permanent save to Local Vault (and optional Cloud upload)
      DocumentModel? savedVaultDoc;
      if (config.saveToVault) {
        onProgress?.call(0.95, 'Saving output to Local Vault...');
        final vaultDir = await LocalStorageService.getLocalVaultDirectory(
          userId,
        );
        final primary = generatedFiles.first;
        final ts = DateTime.now().millisecondsSinceEpoch;
        final destName = '${baseName}_$ts.$dstExt';
        final vaultFile = File(
          '${vaultDir.path}${Platform.pathSeparator}$destName',
        );
        final tmp = File('${vaultFile.path}.tmp');
        final outBytes = await primary.readAsBytes();
        await tmp.writeAsBytes(outBytes, flush: true);
        await tmp.rename(vaultFile.path);

        savedVaultDoc = DocumentModel(
          id: 'exp_${ts}_${Random().nextInt(9999)}',
          userId: userId,
          title: baseName,
          fileName: destName,
          mimeType: FileTypeRegistry.getMimeType(dstExt),
          fileSizeBytes: outBytes.length,
          storagePath: vaultFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.localOnly,
        );
        if (documentProvider != null) {
          await documentProvider.addDocument(savedVaultDoc);
          if (config.uploadToCloud) {
            await documentProvider.uploadDocumentToCloud(savedVaultDoc);
            savedVaultDoc =
                documentProvider.documents
                    .where((d) => d.id == savedVaultDoc!.id)
                    .firstOrNull ??
                savedVaultDoc.copyWith(syncStatus: SyncStatus.synced);
          }
        }
        generatedFiles[0] = vaultFile;
      }

      onProgress?.call(1.0, 'Export ready.');
      return SmartExportResult(
        outputFiles: generatedFiles,
        outputExtension: dstExt,
        mimeType: FileTypeRegistry.getMimeType(dstExt),
        limitations: limitations,
        savedVaultDocument: savedVaultDoc,
        isTemporaryCache: !config.saveToVault,
      );
    } catch (e) {
      // Clean temporary session directory on failure
      try {
        if (await sessionDir.exists()) {
          await sessionDir.delete(recursive: true);
        }
      } catch (_) {}
      rethrow;
    }
  }

  /// Invokes native system Sharesheet only AFTER [result.outputFiles] exist and
  /// have been validated. Preserves private paths and cleans temporary files.
  static Future<DocumentShareResponse> sharePreparedResult(
    SmartExportResult result, {
    String? subject,
    ShareParamsInvoker? testInvoker,
  }) async {
    if (result.outputFiles.isEmpty) {
      return const DocumentShareResponse(
        outcome: DocumentShareOutcome.noValidFiles,
        message: 'No valid output file generated for sharing.',
      );
    }
    try {
      final xFiles = result.outputFiles.map((f) {
        final name = f.uri.pathSegments.last;
        return XFile(
          f.path,
          mimeType: FileTypeRegistry.getMimeType(f.path),
          name: name,
        );
      }).toList();

      final params = ShareParams(
        files: xFiles,
        subject: subject ?? xFiles.first.name,
        text: 'Shared via JM Vertex Docs',
      );
      final shareRes = testInvoker != null
          ? await testInvoker(params)
          : await SharePlus.instance.share(params);

      if (shareRes.status == ShareResultStatus.dismissed) {
        return const DocumentShareResponse(
          outcome: DocumentShareOutcome.cancelled,
          message: 'Share dismissed.',
        );
      }
      return DocumentShareResponse(
        outcome: DocumentShareOutcome.shared,
        sharedCount: xFiles.length,
        message: 'Shared ${xFiles.length} file(s).',
      );
    } catch (e) {
      return DocumentShareResponse(
        outcome: DocumentShareOutcome.failed,
        message: 'Unable to share file: $e',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Internal Format Conversion Router
  // ---------------------------------------------------------------------------

  static Future<List<File>> _performConversion({
    required File sourceFile,
    required String srcExt,
    required String dstExt,
    required String baseName,
    required SmartExportConfig config,
    required Directory sessionDir,
    required String? userId,
    required List<String> limitations,
    required ShareProgressCallback? onProgress,
    required void Function() checkCancel,
  }) async {
    String outPath(String ext) =>
        '${sessionDir.path}${Platform.pathSeparator}$baseName.$ext';

    // ==================== DOCX ====================
    if (srcExt == 'docx' || srcExt == 'doc') {
      onProgress?.call(0.3, 'Reading Word document structure...');
      final doc = await DocxImportService.importRichDocxFile(sourceFile);
      checkCancel();

      if (dstExt == 'docx') {
        final f = await DocxExportService.exportRichDocx(
          document: doc.copyWith(isLegacyDoc: false, sourceFormat: 'docx'),
          filePath: outPath('docx'),
        );
        if (srcExt == 'doc') {
          limitations.add(
            'Converted readable text from legacy binary .doc; complex binary drawings may be omitted.',
          );
        }
        return [f];
      }
      if (dstExt == 'pdf') {
        onProgress?.call(0.6, 'Rendering Word document to PDF...');
        final f = await PdfExportService.generatePdfFromRichDocument(
          document: doc,
          userId: userId,
          outputPath: outPath('pdf'),
        );
        return [f];
      }
      if (dstExt == 'txt') {
        final f = File(outPath('txt'));
        await f.writeAsString(doc.plainText, flush: true);
        return [f];
      }
      if (dstExt == 'html') {
        final f = File(outPath('html'));
        await f.writeAsString(_docxToHtml(doc), flush: true);
        return [f];
      }
      if (dstExt == 'odt') {
        onProgress?.call(0.6, 'Packaging OpenDocument Text (.odt)...');
        final f = File(outPath('odt'));
        await f.writeAsBytes(_docxToOdtBytes(doc), flush: true);
        return [f];
      }
    }

    // ==================== PDF ====================
    if (srcExt == 'pdf') {
      if (dstExt == 'docx') {
        onProgress?.call(0.35, 'Inspecting PDF text & structure...');
        final bytes = await sourceFile.readAsBytes();
        final sfDoc = sf.PdfDocument(inputBytes: bytes);
        final count = sfDoc.pages.count;
        final extractor = sf.PdfTextExtractor(sfDoc);
        bool hasText = false;
        for (int i = 0; i < min(count, 3); i++) {
          if (extractor
                  .extractText(startPageIndex: i, endPageIndex: i)
                  .trim()
                  .length >=
              15) {
            hasText = true;
            break;
          }
        }
        sfDoc.dispose();
        checkCancel();

        if (!hasText) {
          onProgress?.call(0.5, 'Scanned PDF detected. Running OCR...');
          limitations.add(
            'Scanned PDF pages had no embedded text; OCR text extraction was applied and complex graphics may simplify.',
          );
          try {
            final ocrRes = await IntelligentOcrEngine.processOcr(
              pdfFile: sourceFile,
              mode: OcrMode.standard,
              languages: const [OcrLanguage.english],
              options: OcrAdvancedOptions.standardDefault,
            );
            if (ocrRes.docxFilePath != null &&
                File(ocrRes.docxFilePath!).existsSync()) {
              final copy = await File(ocrRes.docxFilePath!)
                  .copy(outPath('docx'));
              return [copy];
            }
          } catch (_) {
            // Fallback gracefully if ML Kit platform channel unavailable (e.g. unit test)
          }
        } else {
          limitations.add(
            'Extracted searchable PDF paragraphs and tables into DOCX; absolute fixed PDF positioning may reflow cleanly.',
          );
        }

        final conv = await LocalPdfService.convertPdfToWordOnDevice(
          file: sourceFile,
          outputTitle: baseName,
        );
        final generated = File(conv.document.storagePath!);
        final copy = await generated.copy(outPath('docx'));
        return [copy];
      }

      if (dstExt == 'txt') {
        onProgress?.call(0.5, 'Extracting text from PDF...');
        final res = await ExtractionFormatEngine.pdfToText(
          file: sourceFile,
          outputTitle: baseName,
        );
        final pages = config.pageNumbers;
        final text = (pages != null && pages.isNotEmpty)
            ? res.pages
                  .where((p) => pages.contains(p.pageNumber))
                  .map((p) => p.text)
                  .join('\n\n')
            : res.fullText;
        final f = File(outPath('txt'));
        await f.writeAsString(text, flush: true);
        return [f];
      }

      if (dstExt == 'png' || dstExt == 'jpg') {
        onProgress?.call(
          0.4,
          'Rendering PDF pages to ${dstExt.toUpperCase()}...',
        );
        return await _renderPdfPagesToImages(
          sourceFile: sourceFile,
          baseName: baseName,
          format: dstExt,
          dpi: config.dpi,
          jpegQuality: config.jpegQuality,
          pageNumbers: config.pageNumbers,
          sessionDir: sessionDir,
          onProgress: onProgress,
          checkCancel: checkCancel,
        );
      }

      if (dstExt == 'pdf' && config.pageNumbers != null) {
        onProgress?.call(0.5, 'Extracting selected pages...');
        final res = await LocalPdfService.extractPages(
          file: sourceFile,
          pagesToExtract: config.pageNumbers!,
          outputTitle: baseName,
        );
        final copy = await File(res.document.storagePath!).copy(outPath('pdf'));
        return [copy];
      }
    }

    // ==================== SPREADSHEETS ====================
    if (srcExt == 'xlsx' ||
        srcExt == 'xls' ||
        srcExt == 'csv' ||
        srcExt == 'ods') {
      if (dstExt == 'pdf') {
        onProgress?.call(0.5, 'Rendering spreadsheet to PDF...');
        final LocalPdfResult res;
        if (srcExt == 'csv') {
          res = await DocumentConversionEngine.convertCsvToPdf(
            file: sourceFile,
            outputTitle: baseName,
          );
        } else if (srcExt == 'ods') {
          res = await DocumentConversionEngine.convertOdsToPdf(
            file: sourceFile,
            outputTitle: baseName,
          );
        } else {
          res = await LocalPdfService.convertExcelToPdfOnDevice(
            file: sourceFile,
            outputTitle: baseName,
          );
        }
        final copy = await File(res.document.storagePath!).copy(outPath('pdf'));
        return [copy];
      }

      if (srcExt == 'xlsx' && dstExt == 'csv') {
        onProgress?.call(0.5, 'Extracting XLSX worksheet rows to CSV...');
        final csvStr = await _xlsxToCsv(sourceFile);
        final f = File(outPath('csv'));
        await f.writeAsString(csvStr, flush: true);
        return [f];
      }

      if (srcExt == 'csv' && (dstExt == 'txt' || dstExt == 'html')) {
        final raw = await sourceFile.readAsString();
        final f = File(outPath(dstExt));
        await f.writeAsString(
          dstExt == 'txt' ? raw : _csvToHtml(baseName, raw),
          flush: true,
        );
        return [f];
      }
    }

    // ==================== PRESENTATIONS ====================
    if (srcExt == 'pptx' || srcExt == 'ppt') {
      if (dstExt == 'pdf' || dstExt == 'png') {
        onProgress?.call(0.4, 'Rendering presentation slides to PDF...');
        final res = await LocalPdfService.convertPowerpointToPdfOnDevice(
          file: sourceFile,
          outputTitle: baseName,
        );
        final slidePdf = File(res.document.storagePath!);
        if (dstExt == 'pdf') {
          final copy = await slidePdf.copy(outPath('pdf'));
          return [copy];
        }
        onProgress?.call(0.7, 'Exporting slide pages as PNG...');
        return await _renderPdfPagesToImages(
          sourceFile: slidePdf,
          baseName: '${baseName}_slide',
          format: 'png',
          dpi: config.dpi,
          jpegQuality: config.jpegQuality,
          pageNumbers: config.pageNumbers,
          sessionDir: sessionDir,
          onProgress: onProgress,
          checkCancel: checkCancel,
        );
      }
    }

    // ==================== IMAGES ====================
    if (const {'jpg', 'jpeg', 'png', 'webp', 'gif'}.contains(srcExt)) {
      final allImages = <File>[sourceFile, ...?config.extraImagesForMultiPdf];

      if (dstExt == 'pdf') {
        onProgress?.call(
          0.5,
          'Packaging ${allImages.length} image(s) into PDF...',
        );
        final res = await LocalPdfService.jpgToPdf(
          allImages,
          outputTitle: baseName,
        );
        final copy = await File(res.document.storagePath!).copy(outPath('pdf'));
        return [copy];
      }

      if (dstExt == 'png' || dstExt == 'jpg') {
        onProgress?.call(0.5, 'Encoding image as ${dstExt.toUpperCase()}...');
        final bytes = await sourceFile.readAsBytes();
        final decoded = img.decodeImage(bytes);
        if (decoded == null) {
          throw FormatException('Unable to decode corrupted image file.');
        }
        final encoded = dstExt == 'png'
            ? img.encodePng(decoded)
            : img.encodeJpg(
                decoded,
                quality: config.jpegQuality.clamp(50, 100),
              );
        final outFile = File(outPath(dstExt));
        await outFile.writeAsBytes(encoded, flush: true);
        return [outFile];
      }
    }

    // ==================== PLAIN TEXT / RTF / ODT ====================
    if (srcExt == 'txt') {
      final raw = await sourceFile.readAsString();
      if (dstExt == 'pdf') {
        final res = await DocumentConversionEngine.convertTxtToPdf(
          file: sourceFile,
          outputTitle: baseName,
        );
        return [await File(res.document.storagePath!).copy(outPath('pdf'))];
      }
      if (dstExt == 'docx') {
        final doc = DocxDocument.empty(title: baseName, initialText: raw);
        final f = await DocxExportService.exportRichDocx(
          document: doc,
          filePath: outPath('docx'),
        );
        return [f];
      }
      if (dstExt == 'html') {
        final escaped = _escHtml(raw).replaceAll('\n', '<br/>\n');
        final html =
            '<!DOCTYPE html><html><head><meta charset="utf-8"><title>${_escHtml(baseName)}</title>'
            '<style>body{font-family:sans-serif;max-width:800px;margin:24px auto;padding:0 16px;line-height:1.5;}</style></head>'
            '<body><h1>${_escHtml(baseName)}</h1><div>$escaped</div></body></html>';
        final f = File(outPath('html'));
        await f.writeAsString(html, flush: true);
        return [f];
      }
    }

    if (srcExt == 'rtf' || srcExt == 'odt') {
      if (dstExt == 'pdf') {
        final res = srcExt == 'rtf'
            ? await DocumentConversionEngine.convertRtfToPdf(
                file: sourceFile,
                outputTitle: baseName,
              )
            : await DocumentConversionEngine.convertOdtToPdf(
                file: sourceFile,
                outputTitle: baseName,
              );
        return [await File(res.document.storagePath!).copy(outPath('pdf'))];
      }
      if (dstExt == 'txt') {
        final text = await _extractPlainTextFromRtfOrOdt(sourceFile, srcExt);
        final f = File(outPath('txt'));
        await f.writeAsString(text, flush: true);
        return [f];
      }
    }

    throw UnsupportedError(
      'Conversion from ${srcExt.toUpperCase()} to ${dstExt.toUpperCase()} is not supported.',
    );
  }

  static Future<List<File>> _renderPdfPagesToImages({
    required File sourceFile,
    required String baseName,
    required String format, // 'png' or 'jpg'
    required int dpi,
    required int jpegQuality,
    required List<int>? pageNumbers,
    required Directory sessionDir,
    required ShareProgressCallback? onProgress,
    required void Function() checkCancel,
  }) async {
    final pdfBytes = await sourceFile.readAsBytes();
    final sfDoc = sf.PdfDocument(inputBytes: pdfBytes);
    final totalPages = sfDoc.pages.count;
    final targetPages = (pageNumbers != null && pageNumbers.isNotEmpty)
        ? pageNumbers.where((p) => p >= 1 && p <= totalPages).toList()
        : List<int>.generate(totalPages, (i) => i + 1);
    if (targetPages.isEmpty) {
      sfDoc.dispose();
      throw ArgumentError(
        'Selected page range does not match document pages (1-$totalPages).',
      );
    }

    final extractor = sf.PdfTextExtractor(sfDoc);
    final outFiles = <File>[];
    try {
      for (int i = 0; i < targetPages.length; i++) {
        checkCancel();
        final pNum = targetPages[i];
        onProgress?.call(
          0.4 + 0.45 * ((i + 1) / targetPages.length),
          'Rendering page $pNum / $totalPages...',
        );
        final pageImg = await OfflineImagePdfService.rasterizeSinglePage(
          pdfBytes: Uint8List.fromList(pdfBytes),
          doc: sfDoc,
          pageNumber: pNum,
          dpi: dpi,
          sharedExtractor: extractor,
        );
        final encoded = OfflineImagePdfService.encodePageImage(
          pageImg,
          format: format,
          quality: jpegQuality,
        );
        final suffix = targetPages.length > 1 ? '_p$pNum' : '';
        final outFile = File(
          '${sessionDir.path}${Platform.pathSeparator}$baseName$suffix.$format',
        );
        await outFile.writeAsBytes(encoded, flush: true);
        outFiles.add(outFile);
      }
    } finally {
      sfDoc.dispose();
    }
    return outFiles;
  }

  static Future<void> _validateOutputFile(File file, String expectedExt) async {
    if (!await file.exists() || await file.length() == 0) {
      throw Exception('Validation failed: output file is missing or empty.');
    }
    final detected = await FormatDetectionService.detectFile(file);
    if (!detected.isValid) {
      throw Exception(
        detected.warningMessage ??
            'Generated file failed integrity validation.',
      );
    }
    final bytes = await file.readAsBytes();
    if (expectedExt == 'pdf') {
      final doc = sf.PdfDocument(inputBytes: bytes);
      final count = doc.pages.count;
      doc.dispose();
      if (count <= 0) throw Exception('Generated PDF contains 0 pages.');
    } else if (expectedExt == 'png' || expectedExt == 'jpg') {
      if (img.decodeImage(bytes) == null) {
        throw Exception('Generated image could not be decoded.');
      }
    } else if (expectedExt == 'docx' || expectedExt == 'odt') {
      ZipDecoder().decodeBytes(bytes);
    }
  }

  static String _docxToHtml(DocxDocument doc) {
    final buf = StringBuffer(
      '<!DOCTYPE html><html><head><meta charset="utf-8">'
      '<title>${_escHtml(doc.title)}</title>'
      '<style>body{font-family:sans-serif;max-width:820px;margin:28px auto;padding:0 18px;color:#111827;line-height:1.5;}'
      'table{border-collapse:collapse;width:100%;margin:12px 0;}'
      'th,td{border:1px solid #cbd5e1;padding:6px 8px;text-align:left;}</style></head><body>',
    );
    for (final block in doc.blocks) {
      if (block is DocxParagraphBlock) {
        final runsHtml = block.runs.map((r) {
          var txt = _escHtml(r.text);
          if (r.bold) txt = '<strong>$txt</strong>';
          if (r.italic) txt = '<em>$txt</em>';
          if (r.underline) txt = '<u>$txt</u>';
          if (r.strikethrough) txt = '<s>$txt</s>';
          if (r.textColorHex != null) {
            txt = '<span style="color:#${r.textColorHex}">$txt</span>';
          }
          if (r.highlightColorHex != null) {
            txt =
                '<mark style="background:#${r.highlightColorHex}">$txt</mark>';
          }
          if (r.hyperlinkUrl != null && r.hyperlinkUrl!.isNotEmpty) {
            txt = '<a href="${_escHtml(r.hyperlinkUrl!)}">$txt</a>';
          }
          return txt;
        }).join();

        if (block.headingLevel > 0) {
          final h = block.headingLevel.clamp(1, 6);
          buf.writeln('<h$h>$runsHtml</h$h>');
        } else if (block.listType != DocxListType.none) {
          buf.writeln('<li>$runsHtml</li>');
        } else {
          buf.writeln(
            '<p style="text-align:${block.alignment.name}">$runsHtml</p>',
          );
        }
      } else if (block is DocxTableBlock) {
        buf.writeln('<table>');
        for (final row in block.rows) {
          buf.write('<tr>');
          for (final cell in row) {
            final tag = cell.isHeader ? 'th' : 'td';
            buf.write('<$tag>${_escHtml(cell.plainText)}</$tag>');
          }
          buf.writeln('</tr>');
        }
        buf.writeln('</table>');
      } else if (block is DocxImageBlock) {
        final b64 = base64Encode(block.imageBytes);
        buf.writeln(
          '<p><img src="data:${block.mimeType};base64,$b64" style="max-width:100%;"/></p>',
        );
      } else if (block is DocxPageBreakBlock) {
        buf.writeln('<hr/>');
      }
    }
    buf.writeln('</body></html>');
    return buf.toString();
  }

  static List<int> _docxToOdtBytes(DocxDocument doc) {
    final archive = Archive();
    final mimeBytes = utf8.encode('application/vnd.oasis.opendocument.text');
    final mimeEntry = ArchiveFile('mimetype', mimeBytes.length, mimeBytes);
    archive.addFile(mimeEntry);

    final body = StringBuffer();
    for (final block in doc.blocks) {
      if (block is DocxParagraphBlock) {
        if (block.headingLevel > 0) {
          body.write(
            '<text:h text:outline-level="${block.headingLevel}">${_escXml(block.plainText)}</text:h>',
          );
        } else {
          body.write('<text:p>${_escXml(block.plainText)}</text:p>');
        }
      } else if (block is DocxTableBlock) {
        body.write('<table:table>');
        for (final row in block.rows) {
          body.write('<table:table-row>');
          for (final cell in row) {
            body.write(
              '<table:table-cell><text:p>${_escXml(cell.plainText)}</text:p></table:table-cell>',
            );
          }
          body.write('</table:table-row>');
        }
        body.write('</table:table>');
      }
    }

    final contentXml =
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<office:document-content '
        'xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
        'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
        'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
        'office:version="1.2">'
        '<office:body><office:text>${body.toString()}</office:text></office:body>'
        '</office:document-content>';
    final contentBytes = utf8.encode(contentXml);
    archive.addFile(
      ArchiveFile('content.xml', contentBytes.length, contentBytes),
    );

    const manifestXml =
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0">'
        '<manifest:file-entry manifest:full-path="/" manifest:media-type="application/vnd.oasis.opendocument.text"/>'
        '<manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>'
        '</manifest:manifest>';
    final manBytes = utf8.encode(manifestXml);
    archive.addFile(
      ArchiveFile('META-INF/manifest.xml', manBytes.length, manBytes),
    );

    return ZipEncoder().encode(archive);
  }

  static Future<String> _xlsxToCsv(File xlsxFile) async {
    final bytes = await xlsxFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    final sharedStrings = <String>[];
    final ssEntry = archive.findFile('xl/sharedStrings.xml');
    if (ssEntry != null) {
      final ssDoc = XmlDocument.parse(
        utf8.decode(ssEntry.content as List<int>, allowMalformed: true),
      );
      for (final si in ssDoc.findAllElements('si')) {
        sharedStrings.add(
          si.findAllElements('t').map((e) => e.innerText).join(),
        );
      }
    }

    ArchiveFile? sheet = archive.findFile('xl/worksheets/sheet1.xml');
    sheet ??= archive.files.where((f) {
      return f.name.startsWith('xl/worksheets/sheet') &&
          f.name.endsWith('.xml');
    }).firstOrNull;

    if (sheet == null) {
      throw FormatException('No worksheets found inside XLSX workbook.');
    }

    final sheetDoc = XmlDocument.parse(
      utf8.decode(sheet.content as List<int>, allowMalformed: true),
    );
    final csv = StringBuffer();
    for (final rowEl in sheetDoc.findAllElements('row')) {
      final cells = <String>[];
      for (final cEl in rowEl.findAllElements('c')) {
        final tType = cEl.getAttribute('t');
        String val = '';
        if (tType == 's') {
          final idx = int.tryParse(
            cEl.findElements('v').firstOrNull?.innerText ?? '',
          );
          if (idx != null && idx >= 0 && idx < sharedStrings.length) {
            val = sharedStrings[idx];
          }
        } else if (tType == 'inlineStr') {
          val = cEl.findAllElements('t').map((e) => e.innerText).join();
        } else {
          val = cEl.findElements('v').firstOrNull?.innerText ?? '';
        }
        cells.add(_csvEscape(val));
      }
      csv.writeln(cells.join(','));
    }
    return csv.toString();
  }

  static Future<String> _extractPlainTextFromRtfOrOdt(
    File file,
    String ext,
  ) async {
    final bytes = await file.readAsBytes();
    if (ext == 'odt') {
      final archive = ZipDecoder().decodeBytes(bytes);
      final content = archive.findFile('content.xml');
      if (content != null) {
        final doc = XmlDocument.parse(
          utf8.decode(content.content as List<int>, allowMalformed: true),
        );
        return doc.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'p' || e.name.local == 'h')
            .map((e) => e.innerText.trim())
            .where((t) => t.isNotEmpty)
            .join('\n');
      }
    }
    final raw = utf8.decode(bytes, allowMalformed: true);
    return raw
        .replaceAll(RegExp(r'\\[a-z]+\d*\s?'), '')
        .replaceAll('{', '')
        .replaceAll('}', '')
        .trim();
  }

  static String _csvToHtml(String title, String csvRaw) {
    final lines = csvRaw.split('\n').where((l) => l.trim().isNotEmpty).toList();
    final rows = lines.map((line) {
      final cells = line
          .split(',')
          .map((c) => '<td>${_escHtml(c.trim())}</td>')
          .join();
      return '<tr>$cells</tr>';
    }).join();
    return '<!DOCTYPE html><html><head><meta charset="utf-8"><title>${_escHtml(title)}</title>'
        '<style>table{border-collapse:collapse;width:100%;font-family:sans-serif;}td{border:1px solid #cbd5e1;padding:6px;}</style>'
        '</head><body><h2>${_escHtml(title)}</h2><table>$rows</table></body></html>';
  }

  static String _csvEscape(String cell) {
    if (cell.contains(',') || cell.contains('"') || cell.contains('\n')) {
      return '"${cell.replaceAll('"', '""')}"';
    }
    return cell;
  }

  static String _escHtml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _escXml(String s) => _escHtml(s).replaceAll("'", '&apos;');
}
