import 'dart:io';
import 'dart:typed_data';

import 'package:printing/printing.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'local_pdf_service.dart';

/// Validation diagnostics and metrics for an input PDF file
class PdfValidationResult {
  final bool isValid;
  final int pageCount;
  final int sizeBytes;
  final bool isEncrypted;
  final bool isCorrupted;
  final String? errorMessage;

  const PdfValidationResult({
    required this.isValid,
    this.pageCount = 0,
    this.sizeBytes = 0,
    this.isEncrypted = false,
    this.isCorrupted = false,
    this.errorMessage,
  });

  bool get hasError => !isValid || errorMessage != null;
}

/// Comprehensive metadata and validation model for a PDF page in the organizer
class OrganizePageDetail {
  final int index;
  final int originalPageIndex;
  final double width;
  final double height;
  final int rotation;
  final bool isDeleted;
  final bool isDuplicate;

  const OrganizePageDetail({
    required this.index,
    required this.originalPageIndex,
    required this.width,
    required this.height,
    required this.rotation,
    required this.isDeleted,
    required this.isDuplicate,
  });

  bool get isLandscape => width > height;
}

/// Dedicated processing engine for PDF page organization, rotation, duplication,
/// reordering, insertion, extraction, and selective removal.
class OrganizePdfEngine {
  /// Validates a PDF file, checking for existence, empty payload, valid PDF header,
  /// encryption/password protection, and structural integrity.
  static Future<PdfValidationResult> validatePdf(File file) async {
    try {
      if (!await file.exists()) {
        return const PdfValidationResult(
          isValid: false,
          errorMessage: 'The selected file does not exist on device storage.',
        );
      }

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        return const PdfValidationResult(
          isValid: false,
          errorMessage: 'The selected PDF file is empty (0 bytes).',
        );
      }

      // Check for %PDF- signature in first 1024 bytes
      final headerLength = bytes.length < 1024 ? bytes.length : 1024;
      final headerSnippet = String.fromCharCodes(
        bytes.sublist(0, headerLength),
      );
      if (!headerSnippet.contains('%PDF-')) {
        return PdfValidationResult(
          isValid: false,
          sizeBytes: bytes.length,
          isCorrupted: true,
          errorMessage: 'Invalid PDF format. The file header does not contain a valid %PDF signature.',
        );
      }

      // Attempt to parse with Syncfusion
      try {
        final sf.PdfDocument doc = sf.PdfDocument(inputBytes: bytes);
        final count = doc.pages.count;
        doc.dispose();

        if (count <= 0) {
          return PdfValidationResult(
            isValid: false,
            sizeBytes: bytes.length,
            isCorrupted: true,
            errorMessage: 'Document parsed successfully but contains 0 pages.',
          );
        }

        return PdfValidationResult(
          isValid: true,
          pageCount: count,
          sizeBytes: bytes.length,
        );
      } catch (e) {
        final errStr = e.toString().toLowerCase();
        if (errStr.contains('password') || errStr.contains('encrypt')) {
          return PdfValidationResult(
            isValid: false,
            sizeBytes: bytes.length,
            isEncrypted: true,
            errorMessage: 'This PDF is password-protected. Please unlock it using the Unlock PDF tool first.',
          );
        }

        return PdfValidationResult(
          isValid: false,
          sizeBytes: bytes.length,
          isCorrupted: true,
          errorMessage:
              'The PDF file is corrupted or has an unsupported format: ${e.toString().replaceAll("Exception: ", "")}',
        );
      }
    } catch (e) {
      return PdfValidationResult(
        isValid: false,
        errorMessage: 'Failed to access PDF file: $e',
      );
    }
  }

  /// Safely renders a thumbnail image (PNG bytes) for a specific page using Printing rasterizer.
  /// Gracefully catches exceptions in tests or environments without native printing plugins.
  static Future<Uint8List?> renderPageThumbnail(
    File file,
    int pageIndex, {
    int dpi = 72,
  }) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    try {
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      await for (final page in Printing.raster(
        bytes,
        pages: [pageIndex],
        dpi: dpi.toDouble(),
      )) {
        return await page.toPng();
      }
    } catch (_) {
      // Graceful fallback to wireframe card
    }
    return null;
  }

  /// Analyzes a PDF file and returns details for each page
  static Future<List<OrganizePageDetail>> inspectPages(File file) async {
    final bytes = file.existsSync()
        ? file.readAsBytesSync()
        : await file.readAsBytes();
    final sf.PdfDocument doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    final List<OrganizePageDetail> result = [];
    for (int i = 0; i < count; i++) {
      final page = doc.pages[i];
      final size = page.size;
      int rot = 0;
      switch (page.rotation) {
        case sf.PdfPageRotateAngle.rotateAngle90:
          rot = 90;
          break;
        case sf.PdfPageRotateAngle.rotateAngle180:
          rot = 180;
          break;
        case sf.PdfPageRotateAngle.rotateAngle270:
          rot = 270;
          break;
        case sf.PdfPageRotateAngle.rotateAngle0:
          rot = 0;
          break;
      }

      result.add(
        OrganizePageDetail(
          index: i,
          originalPageIndex: i,
          width: size.width,
          height: size.height,
          rotation: rot,
          isDeleted: false,
          isDuplicate: false,
        ),
      );
    }
    doc.dispose();
    return result;
  }

  /// Executes page organization with verified disk persistence and rotation checks
  static Future<LocalPdfResult> process({
    required File file,
    required List<OrganizePageItem> pages,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.1, 'Analyzing document structure...');
    onProgress?.call(0.3, 'Reordering and transforming pages...');
    final result = await LocalPdfService.organizePdf(
      file: file,
      pages: pages,
      outputTitle: outputTitle,
    );
    onProgress?.call(1.0, 'Organization complete.');
    return result;
  }

  /// Extracts the specified pages into a separate standalone PDF document
  static Future<LocalPdfResult> extractPages({
    required File file,
    required List<OrganizePageItem> selectedPages,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.1, 'Extracting selected pages...');
    final activeSelected = selectedPages.where((p) => !p.isDeleted).toList();
    if (activeSelected.isEmpty) {
      throw Exception('No pages selected to extract.');
    }

    final result = await LocalPdfService.organizePdf(
      file: file,
      pages: activeSelected,
      outputTitle:
          outputTitle ??
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_extracted',
    );
    onProgress?.call(1.0, 'Extraction complete.');
    return result;
  }
}
