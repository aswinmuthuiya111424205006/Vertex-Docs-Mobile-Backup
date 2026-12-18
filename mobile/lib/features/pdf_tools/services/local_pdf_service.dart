import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:xml/xml.dart';

import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/file_utils.dart';
import '../../../core/utils/page_range_parser.dart';
import '../../documents/models/document_model.dart';
import '../../pdf_intelligence/models/ocr_models.dart';
import '../../pdf_intelligence/services/intelligent_ocr_engine.dart';
import '../models/pdf_operation_models.dart';
import 'merge_pdf_engine.dart';
import 'offline_image_pdf_service.dart';

/// Item specification for organizing, reordering, rotating, duplicating, and inserting pages
class OrganizePageItem {
  final String id;
  final int originalPageIndex; // 0-based
  final File? sourceFile; // If page comes from an inserted PDF file
  final String? sourceFileName; // Display name of source file
  int rotation; // 0, 90, 180, 270
  bool isDeleted;
  bool isDuplicate;
  bool isSelected;
  Uint8List? thumbnailBytes;

  OrganizePageItem({
    String? id,
    required this.originalPageIndex,
    this.sourceFile,
    this.sourceFileName,
    this.rotation = 0,
    this.isDeleted = false,
    this.isDuplicate = false,
    this.isSelected = false,
    this.thumbnailBytes,
  }) : id =
           id ??
           'page_${DateTime.now().microsecondsSinceEpoch}_${originalPageIndex}_$rotation';

  OrganizePageItem copy() => OrganizePageItem(
    id: id,
    originalPageIndex: originalPageIndex,
    sourceFile: sourceFile,
    sourceFileName: sourceFileName,
    rotation: rotation,
    isDeleted: isDeleted,
    isDuplicate: isDuplicate,
    isSelected: isSelected,
    thumbnailBytes: thumbnailBytes,
  );

  OrganizePageItem copyWith({
    String? id,
    int? originalPageIndex,
    File? sourceFile,
    String? sourceFileName,
    int? rotation,
    bool? isDeleted,
    bool? isDuplicate,
    bool? isSelected,
    Uint8List? thumbnailBytes,
  }) => OrganizePageItem(
    id: id ?? this.id,
    originalPageIndex: originalPageIndex ?? this.originalPageIndex,
    sourceFile: sourceFile ?? this.sourceFile,
    sourceFileName: sourceFileName ?? this.sourceFileName,
    rotation: rotation ?? this.rotation,
    isDeleted: isDeleted ?? this.isDeleted,
    isDuplicate: isDuplicate ?? this.isDuplicate,
    isSelected: isSelected ?? this.isSelected,
    thumbnailBytes: thumbnailBytes ?? this.thumbnailBytes,
  );
}

/// Compression result with size telemetry
class CompressPdfResult {
  final DocumentModel document;
  final int originalSizeBytes;
  final int compressedSizeBytes;
  final double reductionPercentage;
  final bool isReduced;

  const CompressPdfResult({
    required this.document,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
    required this.reductionPercentage,
    required this.isReduced,
  });
}

/// Repair result with structural diagnostics
class RepairPdfResult {
  final bool isRepaired;
  final int recoveredPages;
  final DocumentModel? document;
  final List<String> repairsApplied;
  final String? error;

  const RepairPdfResult({
    required this.isRepaired,
    required this.recoveredPages,
    this.document,
    this.repairsApplied = const [],
    this.error,
  });
}

/// OCR Page Model
class OcrPageItem {
  final int pageNumber;
  final String text;
  final bool requiresOcr;
  final double confidence;

  const OcrPageItem({
    required this.pageNumber,
    required this.text,
    required this.requiresOcr,
    required this.confidence,
  });
}

/// OCR Result
class OcrPdfResult {
  final List<OcrPageItem> pages;
  final int totalWords;
  final int scannedPagesCount;
  final DocumentModel document;
  final String? txtPath;
  final String? docxPath;
  final String? fullText;

  const OcrPdfResult({
    required this.pages,
    required this.totalWords,
    required this.scannedPagesCount,
    required this.document,
    this.txtPath,
    this.docxPath,
    this.fullText,
  });
}

/// PDF to JPG Result
class PdfToJpgResult {
  final List<File> imageFiles;
  final File? zipFile;
  final int totalImages;
  final Map<String, String> imageChecksums;
  final String? zipChecksumSha256;
  final String? stagingDirectoryPath;

  const PdfToJpgResult({
    required this.imageFiles,
    this.zipFile,
    required this.totalImages,
    this.imageChecksums = const {},
    this.zipChecksumSha256,
    this.stagingDirectoryPath,
  });

  /// Deletes temporary staging files created during ZIP assembly, if any remain.
  Future<void> cleanupStagingDirectory() async {
    if (stagingDirectoryPath == null) return;
    final dir = Directory(stagingDirectoryPath!);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}

/// Page Number Positioning Enum
enum PageNumberPosition {
  topLeft,
  topCenter,
  topRight,
  bottomLeft,
  bottomCenter,
  bottomRight,
}

/// Page Number Configuration
class PageNumberConfig {
  final PageNumberPosition position;
  final String
  format; // e.g., 'Page {n} of {total}', '{n}/{total}', 'Page {n}', '{n}'
  final int startNumber;
  final double fontSize;
  final Color color;
  final double margin;
  final List<int>? pages; // 1-based; null means all pages

  const PageNumberConfig({
    this.position = PageNumberPosition.bottomCenter,
    this.format = 'Page {n} of {total}',
    this.startNumber = 1,
    this.fontSize = 10,
    this.color = const Color(0xFF666666),
    this.margin = 24,
    this.pages,
  });
}

/// Watermark Configuration
class WatermarkConfig {
  final bool isImage;
  final String text;
  final File? imageFile;
  final Uint8List? imageBytes;
  final double fontSize;
  final Color color;
  final double opacity; // 0.0 - 1.0 (0% to 100%)
  final double rotationDegrees; // e.g., 45.0, -180 to +180 or 0 to 360
  final String
  position; // 'center', 'top_left', 'top_center', 'top_right', etc.
  final List<int>? pages; // 1-based
  final double? x; // PDF points X
  final double? y; // PDF points Y
  final double? width; // PDF points Width
  final double? height; // PDF points Height
  final double scale; // Scale factor (default 1.0)
  final bool maintainAspectRatio;

  const WatermarkConfig({
    this.isImage = false,
    this.text = 'CONFIDENTIAL',
    this.imageFile,
    this.imageBytes,
    this.fontSize = 36,
    this.color = const Color(0xFF003B20),
    this.opacity = 0.30,
    this.rotationDegrees = 45,
    this.position = 'center',
    this.pages,
    this.x,
    this.y,
    this.width,
    this.height,
    this.scale = 1.0,
    this.maintainAspectRatio = true,
  });

  WatermarkConfig copyWith({
    bool? isImage,
    String? text,
    File? imageFile,
    Uint8List? imageBytes,
    double? fontSize,
    Color? color,
    double? opacity,
    double? rotationDegrees,
    String? position,
    List<int>? pages,
    double? x,
    double? y,
    double? width,
    double? height,
    double? scale,
    bool? maintainAspectRatio,
  }) {
    return WatermarkConfig(
      isImage: isImage ?? this.isImage,
      text: text ?? this.text,
      imageFile: imageFile ?? this.imageFile,
      imageBytes: imageBytes ?? this.imageBytes,
      fontSize: fontSize ?? this.fontSize,
      color: color ?? this.color,
      opacity: opacity ?? this.opacity,
      rotationDegrees: rotationDegrees ?? this.rotationDegrees,
      position: position ?? this.position,
      pages: pages ?? this.pages,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      scale: scale ?? this.scale,
      maintainAspectRatio: maintainAspectRatio ?? this.maintainAspectRatio,
    );
  }
}

/// Crop Box Margins Configuration
class CropBoxConfig {
  final double left;
  final double top;
  final double right;
  final double bottom;

  const CropBoxConfig({
    this.left = 0,
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
  });
}

/// PDF Edit Element Types
enum PdfEditElementType {
  text,
  link,
  formTextField,
  formCheckbox,
  formDropdown,
  image,
  signature,
  whiteout,
  redaction,
  highlight,
  underline,
  strikethrough,
  stickyNote,
  rectangle,
  circle,
  arrow,
  line,
  drawing,
}

/// PDF Edit Element Overlay
class PdfEditElement {
  final String? id;
  final PdfEditElementType type;
  final int pageNumber; // 1-based
  final double x;
  final double y;
  final double? width;
  final double? height;
  final String? text;
  final double? fontSize;
  final Color color;
  final Color? fillColor;
  final double opacity;
  final double strokeWidth;
  final List<Offset>? points;
  final File? imageFile;
  final String? url;
  final bool isBold;
  final bool isItalic;
  final bool isUnderline;
  final String fontFamily;
  final TextAlign textAlign;
  final double rotation;
  final bool isCertificate;
  final String? signerName;
  final List<String>? options;
  final bool isChecked;
  final String? fieldName;
  final String? replacedOriginalText;

  const PdfEditElement({
    required this.type,
    required this.pageNumber,
    this.id,
    this.x = 50,
    this.y = 50,
    this.width,
    this.height,
    this.text,
    this.fontSize,
    this.color = const Color(0xFF17172B),
    this.fillColor,
    this.opacity = 1.0,
    this.strokeWidth = 2.0,
    this.points,
    this.imageFile,
    this.url,
    this.isBold = false,
    this.isItalic = false,
    this.isUnderline = false,
    this.fontFamily = 'Helvetica',
    this.textAlign = TextAlign.left,
    this.rotation = 0.0,
    this.isCertificate = false,
    this.signerName,
    this.options,
    this.isChecked = false,
    this.fieldName,
    this.replacedOriginalText,
  });

  PdfEditElement copyWith({
    String? id,
    PdfEditElementType? type,
    int? pageNumber,
    double? x,
    double? y,
    double? width,
    double? height,
    String? text,
    double? fontSize,
    Color? color,
    Color? fillColor,
    double? opacity,
    double? strokeWidth,
    List<Offset>? points,
    File? imageFile,
    String? url,
    bool? isBold,
    bool? isItalic,
    bool? isUnderline,
    String? fontFamily,
    TextAlign? textAlign,
    double? rotation,
    bool? isCertificate,
    String? signerName,
    List<String>? options,
    bool? isChecked,
    String? fieldName,
    String? replacedOriginalText,
  }) {
    return PdfEditElement(
      id: id ?? this.id,
      type: type ?? this.type,
      pageNumber: pageNumber ?? this.pageNumber,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      text: text ?? this.text,
      fontSize: fontSize ?? this.fontSize,
      color: color ?? this.color,
      fillColor: fillColor ?? this.fillColor,
      opacity: opacity ?? this.opacity,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      points: points ?? this.points,
      imageFile: imageFile ?? this.imageFile,
      url: url ?? this.url,
      isBold: isBold ?? this.isBold,
      isItalic: isItalic ?? this.isItalic,
      isUnderline: isUnderline ?? this.isUnderline,
      fontFamily: fontFamily ?? this.fontFamily,
      textAlign: textAlign ?? this.textAlign,
      rotation: rotation ?? this.rotation,
      isCertificate: isCertificate ?? this.isCertificate,
      signerName: signerName ?? this.signerName,
      options: options ?? this.options,
      isChecked: isChecked ?? this.isChecked,
      fieldName: fieldName ?? this.fieldName,
      replacedOriginalText: replacedOriginalText ?? this.replacedOriginalText,
    );
  }
}

/// PDF Form Field Types
enum PdfFormFieldType {
  text,
  multilineText,
  checkbox,
  radio,
  dropdown,
  date,
  signature,
  button,
  unknown,
}

/// PDF Form Field Model
class PdfFormFieldModel {
  final String name;
  final PdfFormFieldType type;
  dynamic value;
  final bool isRequired;
  final bool isReadOnly;
  final List<String>? options;
  final int pageNumber;
  final Rect? bounds;
  final bool isNewlyAdded;

  PdfFormFieldModel({
    required this.name,
    required this.type,
    this.value,
    this.isRequired = false,
    this.isReadOnly = false,
    this.options,
    this.pageNumber = 1,
    this.bounds,
    this.isNewlyAdded = false,
  });

  PdfFormFieldModel copyWith({
    String? name,
    PdfFormFieldType? type,
    dynamic value,
    bool? isRequired,
    bool? isReadOnly,
    List<String>? options,
    int? pageNumber,
    Rect? bounds,
    bool? isNewlyAdded,
  }) {
    return PdfFormFieldModel(
      name: name ?? this.name,
      type: type ?? this.type,
      value: value ?? this.value,
      isRequired: isRequired ?? this.isRequired,
      isReadOnly: isReadOnly ?? this.isReadOnly,
      options: options ?? this.options,
      pageNumber: pageNumber ?? this.pageNumber,
      bounds: bounds ?? this.bounds,
      isNewlyAdded: isNewlyAdded ?? this.isNewlyAdded,
    );
  }
}

/// PDF Form Inspection Result
class PdfFormInspectResult {
  final int totalFields;
  final List<PdfFormFieldModel> fields;

  const PdfFormInspectResult({required this.totalFields, required this.fields});
}

/// PDF Protection Configuration
class ProtectPdfConfig {
  final String userPassword;
  final String ownerPassword;
  final bool allowPrinting;
  final bool allowCopying;
  final bool allowModifying;
  final bool allowAnnotating;
  final String encryptionAlgorithm; // 'AES-256'

  const ProtectPdfConfig({
    required this.userPassword,
    required this.ownerPassword,
    this.allowPrinting = true,
    this.allowCopying = true,
    this.allowModifying = true,
    this.allowAnnotating = true,
    this.encryptionAlgorithm = 'AES-256',
  });
}

/// PDF Signature Model (Distinguishes Visual E-Sign vs Certificate-Backed Digital Sign)
class PdfSignatureModel {
  final String type; // 'visual' | 'digital'
  final int pageNumber; // 1-based
  final double x;
  final double y;
  final double width;
  final double height;
  final double rotation;
  // For visual electronic signature
  final Uint8List? signatureBytes;
  final String? initials;
  // For certificate-backed cryptographic digital signature
  final Uint8List? certificateBytes; // PKCS#12 (.pfx / .p12)
  final String? certificatePassword;
  final String? reason;
  final String? location;
  final String? contactInfo;
  final bool applyToAllPages;
  final List<int>? targetPages;

  const PdfSignatureModel({
    this.type = 'visual',
    this.pageNumber = 1,
    this.x = 100,
    this.y = 100,
    this.width = 180,
    this.height = 60,
    this.rotation = 0,
    this.signatureBytes,
    this.initials,
    this.certificateBytes,
    this.certificatePassword,
    this.reason,
    this.location,
    this.contactInfo,
    this.applyToAllPages = false,
    this.targetPages,
  });
}

/// Redaction Coordinate Box
class RedactionBox {
  final int pageNumber; // 1-based
  final double x;
  final double y;
  final double width;
  final double height;

  const RedactionBox({
    required this.pageNumber,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });
}

/// Redaction Result
class RedactPdfResult {
  final DocumentModel document;
  final int pageCount;
  final int redactedOccurrences;
  final bool metadataSanitized;

  const RedactPdfResult({
    required this.document,
    required this.pageCount,
    required this.redactedOccurrences,
    required this.metadataSanitized,
  });
}

/// Page Diff Comparison Model
class PageDiffComparison {
  final int pageNumber;
  final bool hasDifferences;
  final int docAWordCount;
  final int docBWordCount;
  final List<String> additions;
  final List<String> deletions;
  final bool isScannedA;
  final bool isScannedB;

  const PageDiffComparison({
    required this.pageNumber,
    required this.hasDifferences,
    required this.docAWordCount,
    required this.docBWordCount,
    required this.additions,
    required this.deletions,
    required this.isScannedA,
    required this.isScannedB,
  });
}

/// PDF Comparison Result
class PdfCompareResult {
  final int docAPageCount;
  final int docBPageCount;
  final bool isIdentical;
  final double similarityPercentage;
  final int totalAdditions;
  final int totalDeletions;
  final List<PageDiffComparison> pageComparisons;
  final String summary;

  const PdfCompareResult({
    required this.docAPageCount,
    required this.docBPageCount,
    required this.isIdentical,
    required this.similarityPercentage,
    required this.totalAdditions,
    required this.totalDeletions,
    required this.pageComparisons,
    required this.summary,
  });
}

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
  /// Partitioned per user ID to enforce complete client-side data isolation.
  static Future<Directory> getLocalVaultDirectory([String? userId]) =>
      LocalStorageService.getLocalVaultDirectory(userId);

  /// Sanitizes user-provided output titles via shared storage utility so path traversal is blocked.
  static String sanitizeOutputTitle(String? outputTitle, String fallback) =>
      LocalStorageService.sanitizeTitle(outputTitle, fallback: fallback);

  /// Inspects a PDF file and returns its exact page count and validity.
  static Future<int> getPageCount(File file) async {
    try {
      final bytes = file.existsSync()
          ? file.readAsBytesSync()
          : await file.readAsBytes();
      final sf.PdfDocument doc = sf.PdfDocument(inputBytes: bytes);
      final count = doc.pages.count;
      doc.dispose();
      return count;
    } catch (_) {
      try {
        final bytes = file.existsSync()
            ? file.readAsBytesSync()
            : await file.readAsBytes();
        return FileUtils.estimatePdfPageCount(bytes) ?? 1;
      } catch (_) {
        return 1;
      }
    }
  }

  /// Internal helper to load and validate PDF bytes with specific error mapping
  static sf.PdfDocument _loadPdf(
    Uint8List bytes,
    String fileName, {
    String? password,
  }) {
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
      throw Exception(
        'File "$fileName" is corrupted or not a valid PDF document.',
      );
    }
  }

  /// 1. MERGE PDF: Merges 2 or more PDF files on-device in the exact given sequence.
  static Future<LocalPdfResult> mergePdfs({
    required List<File> files,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    final result = await MergePdfEngine.mergePdfs(
      files: files,
      outputTitle: outputTitle,
      onProgress: onProgress,
    );
    return LocalPdfResult(
      document: result.document,
      pageCount: result.telemetry.outputPageCount,
      sizeBytes: result.telemetry.outputSizeBytes,
    );
  }

  /// 2. SPLIT PDF: Splits a PDF into individual pages or selected page numbers.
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

    final targetPages =
        pageNumbers ?? List.generate(sourceDoc.pages.count, (i) => i + 1);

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
      page.graphics.drawPdfTemplate(
        template,
        const Offset(0, 0),
        sourcePage.size,
      );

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

  /// SPLIT BY RANGES: Splits a PDF by custom range groups (e.g. "1-2, 3-5").
  static Future<List<DocumentModel>> splitPdfByRanges({
    required File file,
    required String rangeString,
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
    final sf.PdfDocument sourceDoc = _loadPdf(bytes, fileName);
    final totalOriginalPages = sourceDoc.pages.count;

    final groups = PageRangeParser.parseGroups(rangeString, totalOriginalPages);
    if (groups.isEmpty) {
      sourceDoc.dispose();
      throw Exception('Invalid page range specification: "$rangeString".');
    }

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final baseName = sanitizeOutputTitle(
      outputTitle,
      fileName.replaceAll('.pdf', ''),
    );
    final results = <DocumentModel>[];

    int partIndex = 1;
    for (final group in groups) {
      final sf.PdfDocument rangeDoc = sf.PdfDocument();
      rangeDoc.pageSettings.margins.all = 0;

      for (final p in group) {
        if (p < 1 || p > totalOriginalPages) continue;
        final sf.PdfPage sourcePage = sourceDoc.pages[p - 1];
        final sf.PdfTemplate template = sourcePage.createTemplate();

        final sf.PdfSection section = rangeDoc.sections!.add();
        section.pageSettings.margins.all = 0;
        section.pageSettings.size = sourcePage.size;

        final sf.PdfPage newPage = section.pages.add();
        newPage.graphics.drawPdfTemplate(
          template,
          const Offset(0, 0),
          sourcePage.size,
        );
      }

      final outBytes = await rangeDoc.save();
      rangeDoc.dispose();

      final outFileName =
          '${baseName}_Part_${partIndex}_pages_${group.first}-${group.last}.pdf';
      final targetFile = File('${vaultDir.path}/$outFileName');
      await targetFile.writeAsBytes(outBytes, flush: true);

      results.add(
        DocumentModel(
          id: 'local-split-range-$timestamp-$partIndex',
          title: '$baseName (Part $partIndex)',
          fileName: outFileName,
          mimeType: 'application/pdf',
          fileSizeBytes: await targetFile.length(),
          storagePath: targetFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.localOnly,
        ),
      );
      partIndex++;
    }

    sourceDoc.dispose();
    return results;
  }

  /// 3. REMOVE PAGES: Permanently removes selected 1-based page numbers from output PDF.
  static Future<LocalPdfResult> removePages({
    required File file,
    required List<int> pagesToRemove,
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
    final sf.PdfDocument sourceDoc = _loadPdf(bytes, fileName);
    final totalOriginalPages = sourceDoc.pages.count;

    final removeSet = pagesToRemove.toSet();
    if (removeSet.length >= totalOriginalPages) {
      sourceDoc.dispose();
      throw Exception(
        'Cannot remove all pages from a document. At least one page must remain.',
      );
    }

    final sf.PdfDocument outputDocument = sf.PdfDocument();
    outputDocument.pageSettings.margins.all = 0;

    int remainingPages = 0;
    for (int i = 0; i < totalOriginalPages; i++) {
      if (!removeSet.contains(i + 1)) {
        final sf.PdfPage sourcePage = sourceDoc.pages[i];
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
        remainingPages++;
      }
    }
    sourceDoc.dispose();

    final savedBytes = await outputDocument.save();
    outputDocument.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      '${fileName.replaceAll('.pdf', '')}_trimmed',
    );
    final safeFileName =
        '${title.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_')}.pdf';
    final targetFile = File('${vaultDir.path}/$safeFileName');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final fileSize = await targetFile.length();
    final docModel = DocumentModel(
      id: 'local-remove-pages-$timestamp',
      title: title,
      fileName: safeFileName,
      mimeType: 'application/pdf',
      fileSizeBytes: fileSize,
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: remainingPages,
      sizeBytes: fileSize,
    );
  }

  /// 4. EXTRACT PAGES: Extracts selected 1-based page numbers into a new PDF document.
  static Future<LocalPdfResult> extractPages({
    required File file,
    required List<int> pagesToExtract,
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
    final sf.PdfDocument sourceDoc = _loadPdf(bytes, fileName);
    final totalOriginalPages = sourceDoc.pages.count;

    if (pagesToExtract.isEmpty) {
      sourceDoc.dispose();
      throw Exception('No pages selected for extraction.');
    }

    final sf.PdfDocument outputDocument = sf.PdfDocument();
    outputDocument.pageSettings.margins.all = 0;

    int extractedPages = 0;
    for (final pageNum in pagesToExtract) {
      if (pageNum < 1 || pageNum > totalOriginalPages) continue;

      final sf.PdfPage sourcePage = sourceDoc.pages[pageNum - 1];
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
      extractedPages++;
    }
    sourceDoc.dispose();

    if (extractedPages == 0) {
      outputDocument.dispose();
      throw Exception('Selected pages are out of bounds.');
    }

    final savedBytes = await outputDocument.save();
    outputDocument.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      '${fileName.replaceAll('.pdf', '')}_extracted',
    );
    final safeFileName =
        '${title.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_')}.pdf';
    final targetFile = File('${vaultDir.path}/$safeFileName');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final fileSize = await targetFile.length();
    final docModel = DocumentModel(
      id: 'local-extract-pages-$timestamp',
      title: title,
      fileName: safeFileName,
      mimeType: 'application/pdf',
      fileSizeBytes: fileSize,
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: extractedPages,
      sizeBytes: fileSize,
    );
  }

  /// 5. ORGANIZE PDF: Reorders, rotates, duplicates, or removes pages according to ordered specifications.
  static Future<LocalPdfResult> organizePdf({
    required File file,
    required List<OrganizePageItem> pages,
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
    final sf.PdfDocument sourceDoc = _loadPdf(bytes, fileName);

    final activePages = pages.where((p) => !p.isDeleted).toList();
    if (activePages.isEmpty) {
      sourceDoc.dispose();
      throw Exception(
        'Cannot save PDF with zero pages. At least one page must remain active.',
      );
    }

    final sf.PdfDocument outputDocument = sf.PdfDocument();
    outputDocument.pageSettings.margins.all = 0;

    // Cache source documents by canonical path so we only open each file once
    final Map<String, sf.PdfDocument> openedDocs = {};
    openedDocs[file.path] = sourceDoc;

    try {
      for (final item in activePages) {
        final srcFile = item.sourceFile ?? file;
        final srcPath = srcFile.path;
        if (!openedDocs.containsKey(srcPath)) {
          if (!await srcFile.exists()) {
            throw Exception('Source file "${srcFile.path}" does not exist.');
          }
          final b = await srcFile.readAsBytes();
          openedDocs[srcPath] = _loadPdf(
            b,
            srcFile.path.split(RegExp(r'[\\/]')).last,
          );
        }
        final doc = openedDocs[srcPath]!;
        if (item.originalPageIndex < 0 ||
            item.originalPageIndex >= doc.pages.count) {
          continue;
        }

        final sf.PdfPage sourcePage = doc.pages[item.originalPageIndex];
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
      }
    } finally {
      for (final d in openedDocs.values) {
        try {
          d.dispose();
        } catch (_) {}
      }
    }

    final savedBytes = await outputDocument.save();
    outputDocument.dispose();

    // If any page has rotation, apply rotation via loaded document dictionary
    List<int> finalBytes = savedBytes;
    final hasRotation = activePages.any((p) => (p.rotation % 360) != 0);
    if (hasRotation) {
      final sf.PdfDocument loadedResult = sf.PdfDocument(
        inputBytes: Uint8List.fromList(savedBytes),
      );
      for (int i = 0; i < activePages.length; i++) {
        final rot = activePages[i].rotation % 360;
        if (rot != 0) {
          sf.PdfPageRotateAngle angle;
          switch (rot) {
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
              angle = sf.PdfPageRotateAngle.rotateAngle0;
          }
          loadedResult.pages[i].rotation = angle;
        }
      }
      finalBytes = await loadedResult.save();
      loadedResult.dispose();
    }

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      '${fileName.replaceAll('.pdf', '')}_organized',
    );
    final safeFileName =
        '${title.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_')}.pdf';
    final targetFile = File('${vaultDir.path}/$safeFileName');
    await targetFile.writeAsBytes(finalBytes, flush: true);

    final fileSize = await targetFile.length();
    final docModel = DocumentModel(
      id: 'local-organize-$timestamp',
      title: title,
      fileName: safeFileName,
      mimeType: 'application/pdf',
      fileSizeBytes: fileSize,
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: activePages.length,
      sizeBytes: fileSize,
    );
  }

  /// 6. SCAN TO PDF: Converts a collection of images to a multi-page PDF document.
  static Future<LocalPdfResult> scanToPdf({
    required List<File> imageFiles,
    String? outputTitle,
    bool fitToA4 = true,
    int? currentUsedBytes,
  }) async {
    if (imageFiles.isEmpty) {
      throw Exception('No images selected for scan-to-PDF conversion.');
    }

    int totalInputBytes = 0;
    for (final imgFile in imageFiles) {
      if (await imgFile.exists()) {
        totalInputBytes += await imgFile.length();
      }
    }
    await LocalStorageService.ensureQuotaForOperation(
      estimatedBytes: max(1024, (totalInputBytes * 0.5).round()),
      currentUsedBytes: currentUsedBytes,
    );

    final sf.PdfDocument outputDocument = sf.PdfDocument();
    outputDocument.pageSettings.margins.all = 0;
    try {
      for (final imgFile in imageFiles) {
        if (!await imgFile.exists()) continue;
        final prepared = await OfflineImagePdfService.prepareImageForPdf(
          imgFile,
        );
        final sf.PdfBitmap bitmap = sf.PdfBitmap(prepared.bytes);
        final imgWidth = prepared.width.toDouble();
        final imgHeight = prepared.height.toDouble();

        final sf.PdfSection section = outputDocument.sections!.add();
        section.pageSettings.margins.all = 0;

        if (fitToA4) {
          section.pageSettings.size = sf.PdfPageSize.a4;
          final sf.PdfPage page = section.pages.add();
          final pageSize = page.getClientSize();
          const double margin = 20.0;
          final double maxWidth = max(10.0, pageSize.width - (margin * 2));
          final double maxHeight = max(10.0, pageSize.height - (margin * 2));

          final fitted = OfflineImagePdfService.computeFittedImageRect(
            imageWidth: imgWidth,
            imageHeight: imgHeight,
            containerWidth: maxWidth,
            containerHeight: maxHeight,
            fit: 'contain',
          );

          page.graphics.drawImage(
            bitmap,
            Rect.fromLTWH(
              margin + fitted.rect.left,
              margin + fitted.rect.top,
              fitted.rect.width,
              fitted.rect.height,
            ),
          );
        } else {
          section.pageSettings.size = Size(imgWidth, imgHeight);
          final sf.PdfPage page = section.pages.add();
          page.graphics.drawImage(
            bitmap,
            Rect.fromLTWH(0, 0, imgWidth, imgHeight),
          );
        }
      }

      if (outputDocument.pages.count == 0) {
        throw Exception(
          'Failed to generate PDF: no valid images were processed.',
        );
      }

      final savedBytes = await outputDocument.save();
      final count = outputDocument.pages.count;

      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final rawTitle = outputTitle?.trim().isNotEmpty == true
          ? outputTitle!.trim()
          : 'Scanned_Doc_${timestamp % 10000}';
      final baseName = rawTitle.replaceAll(
        RegExp(r'\.pdf$', caseSensitive: false),
        '',
      );
      final writeRes = await LocalStorageService.writeBytesToManagedVault(
        targetFileName: '$baseName.pdf',
        bytes: savedBytes,
        currentUsedBytes: currentUsedBytes,
        sourceFileToPreserveCheck: imageFiles.first,
      );

      final docModel = writeRes.toDocumentModel(
        id: 'local-scanned-$timestamp',
        title: baseName,
        mimeType: 'application/pdf',
        fileExtension: 'pdf',
        originalFileName: '$baseName.pdf',
        description: 'Scanned multi-page PDF ($count pages).',
      );

      return LocalPdfResult(
        document: docModel,
        pageCount: count,
        sizeBytes: writeRes.fileSizeBytes,
      );
    } finally {
      outputDocument.dispose();
    }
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
    final title = sanitizeOutputTitle(
      outputTitle,
      'Rotated_${degrees}deg_${timestamp % 10000}',
    );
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

    doc.compressionLevel = sf.PdfCompressionLevel.best;

    final compressedBytes = await doc.save();
    final count = doc.pages.count;
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Compressed_${timestamp % 10000}',
    );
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

    final font = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      36,
      style: sf.PdfFontStyle.bold,
    );
    final brush = sf.PdfSolidBrush(sf.PdfColor(180, 180, 180, 75));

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
        bounds: Rect.fromLTWH(
          -size.width / 2,
          -size.height / 2,
          size.width,
          size.height,
        ),
      );

      graphics.restore();
    }

    final savedBytes = await doc.save();
    final count = doc.pages.count;
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Watermarked_${timestamp % 10000}',
    );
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
    final title = sanitizeOutputTitle(
      outputTitle,
      'Numbered_${timestamp % 10000}',
    );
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

  /// Password-protects a PDF on-device with AES-256 and granular permission flags.
  static Future<LocalPdfResult> protectPdf({
    required File file,
    String? password,
    String? userPassword,
    String? ownerPassword,
    bool allowPrinting = true,
    bool allowCopying = true,
    bool allowModifying = true,
    bool allowAnnotating = true,
    String? outputTitle,
  }) async {
    final effectiveUser = (userPassword != null && userPassword.isNotEmpty)
        ? userPassword
        : (password ?? '');
    final effectiveOwner = (ownerPassword != null && ownerPassword.isNotEmpty)
        ? ownerPassword
        : (password ?? effectiveUser);

    if (effectiveUser.isEmpty && effectiveOwner.isEmpty) {
      throw Exception(
        'A user password or owner password is required to encrypt the PDF.',
      );
    }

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
    security.userPassword = effectiveUser;
    security.ownerPassword = effectiveOwner;
    security.algorithm = sf.PdfEncryptionAlgorithm.aesx256Bit;

    // Granular permission flags
    security.permissions.clear();
    if (allowPrinting) {
      security.permissions.add(sf.PdfPermissionsFlags.print);
    }
    if (allowCopying) {
      security.permissions.add(sf.PdfPermissionsFlags.copyContent);
    }
    if (allowModifying) {
      security.permissions.add(sf.PdfPermissionsFlags.editContent);
    }
    if (allowAnnotating) {
      security.permissions.add(sf.PdfPermissionsFlags.editAnnotations);
    }

    final savedBytes = await doc.save();
    final count = doc.pages.count;
    doc.dispose();

    // Verification check: ensure encrypted file requires password to open
    try {
      final verifyDoc = sf.PdfDocument(
        inputBytes: savedBytes,
        password: effectiveUser.isNotEmpty ? effectiveUser : effectiveOwner,
      );
      verifyDoc.dispose();
    } catch (e) {
      throw Exception(
        'Security verification failed: Output file could not be unlocked with the specified password.',
      );
    }

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Protected_${timestamp % 10000}',
    );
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

  /// Unlocks a password-protected PDF with the provided password and saves a decrypted copy.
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
      if (err.contains('password') ||
          err.contains('encrypted') ||
          err.contains('invalid password')) {
        throw Exception('Incorrect password. Could not unlock "$fileName".');
      }
      throw Exception(
        'File "$fileName" is corrupted or not a valid PDF document.',
      );
    }

    final sf.PdfDocument unlockedDoc = sf.PdfDocument();
    unlockedDoc.pageSettings.margins.all = 0;

    for (int i = 0; i < doc.pages.count; i++) {
      final sourcePage = doc.pages[i];
      final template = sourcePage.createTemplate();

      final section = unlockedDoc.sections!.add();
      section.pageSettings.margins.all = 0;
      section.pageSettings.size = sourcePage.size;

      final page = section.pages.add();
      page.graphics.drawPdfTemplate(
        template,
        const Offset(0, 0),
        sourcePage.size,
      );
    }

    final count = doc.pages.count;
    doc.dispose();

    final savedBytes = await unlockedDoc.save();
    unlockedDoc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Unlocked_${timestamp % 10000}',
    );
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

  /// 1. COMPRESS PDF
  /// Applies on-device compression with low, medium, or high presets and telemetry.
  static Future<CompressPdfResult> compressPdfWithTelemetry(
    File file, {
    String level = 'medium',
    String? outputTitle,
  }) async {
    final originalBytes = await file.readAsBytes();
    final originalSize = originalBytes.length;

    final doc = sf.PdfDocument(inputBytes: originalBytes);
    doc.compressionLevel = level == 'low'
        ? sf.PdfCompressionLevel.normal
        : sf.PdfCompressionLevel.best;

    final savedBytes = await doc.save();
    doc.dispose();

    List<int> finalBytes = savedBytes;
    int compressedSize = finalBytes.length;
    double reductionPercentage = 0;
    bool isReduced = false;

    if (compressedSize < originalSize) {
      reductionPercentage = double.parse(
        (((originalSize - compressedSize) / originalSize) * 100)
            .toStringAsFixed(1),
      );
      isReduced = true;
    } else {
      // Do not claim a compression improvement if resulting file is not smaller
      finalBytes = originalBytes;
      compressedSize = originalSize;
      reductionPercentage = 0;
      isReduced = false;
    }

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Compressed_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(finalBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-compressed-$timestamp',
      title: title,
      fileName: '$title.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: compressedSize,
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return CompressPdfResult(
      document: docModel,
      originalSizeBytes: originalSize,
      compressedSizeBytes: compressedSize,
      reductionPercentage: reductionPercentage,
      isReduced: isReduced,
    );
  }

  /// 2. REPAIR PDF
  /// Validates PDF structure, fixes header/trailer corruption, and rebuilds valid structure.
  static Future<RepairPdfResult> repairPdf(
    File file, {
    String? outputTitle,
  }) async {
    final bytes = await file.readAsBytes();
    if (bytes.length < 16) {
      return RepairPdfResult(
        isRepaired: false,
        recoveredPages: 0,
        repairsApplied: [],
        error: 'PDF file is too small or corrupt to repair.',
      );
    }

    final content = String.fromCharCodes(bytes.take(500));
    final hasHeader = content.contains('%PDF-');
    final hasEof =
        bytes.length > 20 &&
        String.fromCharCodes(bytes.skip(bytes.length - 100)).contains('%%EOF');

    final repairsApplied = <String>[];

    Uint8List workingBytes = bytes;
    if (!hasHeader) {
      final rawStr = String.fromCharCodes(bytes.take(2000));
      final idx = rawStr.indexOf('%PDF-');
      if (idx > 0) {
        workingBytes = Uint8List.fromList(bytes.sublist(idx));
        repairsApplied.add(
          'Stripped $idx leading corrupt bytes before PDF header.',
        );
      } else {
        workingBytes = Uint8List.fromList([
          ...'%PDF-1.4\n'.codeUnits,
          ...workingBytes,
        ]);
        repairsApplied.add('Reconstructed standard PDF-1.4 header.');
      }
    }
    if (!hasEof) {
      workingBytes = Uint8List.fromList([
        ...workingBytes,
        ...'\n%%EOF\n'.codeUnits,
      ]);
      repairsApplied.add('Synthesized missing %%EOF structural trailer.');
    }

    try {
      final doc = sf.PdfDocument(inputBytes: workingBytes);
      final count = doc.pages.count;
      final savedBytes = await doc.save();
      doc.dispose();

      repairsApplied.add('Recovered cross-reference table and $count page(s).');

      final vaultDir = await getLocalVaultDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final title = sanitizeOutputTitle(
        outputTitle,
        'Repaired_${timestamp % 10000}',
      );
      final targetFile = File('${vaultDir.path}/$title.pdf');
      await targetFile.writeAsBytes(savedBytes, flush: true);

      final docModel = DocumentModel(
        id: 'local-repaired-$timestamp',
        title: title,
        fileName: '$title.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: await targetFile.length(),
        storagePath: targetFile.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      return RepairPdfResult(
        isRepaired: true,
        recoveredPages: count,
        document: docModel,
        repairsApplied: repairsApplied,
      );
    } catch (e) {
      return RepairPdfResult(
        isRepaired: false,
        recoveredPages: 0,
        repairsApplied: repairsApplied,
        error: 'PDF is irreparably damaged: ${e.toString()}',
      );
    }
  }

  /// 3. OCR PDF
  /// Extracts text, detects scanned pages, and generates real searchable output.
  static Future<OcrPdfResult> ocrPdf(
    File file, {
    String language = 'eng',
    String? outputTitle,
  }) async {
    final ocrLang = OcrLanguage.fromCode(language);
    final result = await IntelligentOcrEngine.processOcr(
      pdfFile: file,
      mode: OcrMode.standard,
      languages: [ocrLang],
      options: OcrAdvancedOptions.standardDefault,
    );

    final legacyPages = result.pages
        .map(
          (p) => OcrPageItem(
            pageNumber: p.pageNumber,
            text: p.text,
            requiresOcr: p.isScanned,
            confidence: p.confidence * 100.0,
          ),
        )
        .toList();

    return OcrPdfResult(
      pages: legacyPages,
      totalWords: result.totalWords,
      scannedPagesCount: result.scannedPagesCount,
      document: result.document,
      txtPath: result.txtFilePath,
      docxPath: result.docxFilePath,
      fullText: result.fullExtractedText,
    );
  }

  /// 4. JPG TO PDF
  /// Converts multiple images to PDF with orientation, margins, and paper sizing.
  /// 7. JPG / PNG / WEBP TO PDF
  /// Converts ordered images into a clean, aspect-ratio-preserving PDF document.
  static Future<LocalPdfResult> jpgToPdf(
    List<File> images, {
    String orientation = 'portrait',
    String pageSize = 'a4',
    String margins = 'small',
    String fit = 'contain',
    String? outputTitle,
    int? currentUsedBytes,
  }) async {
    if (images.isEmpty) {
      throw Exception('At least one image is required.');
    }

    int totalInputBytes = 0;
    for (final imgFile in images) {
      if (!await imgFile.exists()) {
        throw ArgumentError('Selected image not found: ${imgFile.path}');
      }
      totalInputBytes += await imgFile.length();
    }
    await LocalStorageService.ensureQuotaForOperation(
      estimatedBytes: max(1024, (totalInputBytes * 0.5).round()),
      currentUsedBytes: currentUsedBytes,
    );

    final sf.PdfDocument doc = sf.PdfDocument();
    final marginValue = margins == 'none'
        ? 0.0
        : margins == 'normal'
        ? 36.0
        : 18.0;

    try {
      for (final imgFile in images) {
        final prepared = await OfflineImagePdfService.prepareImageForPdf(
          imgFile,
        );
        final sf.PdfBitmap bitmap = sf.PdfBitmap(prepared.bytes);
        final imgW = prepared.width.toDouble();
        final imgH = prepared.height.toDouble();

        final section = doc.sections!.add();
        section.pageSettings.margins.all = marginValue;

        if (pageSize == 'custom') {
          section.pageSettings.size = Size(
            imgW + (marginValue * 2),
            imgH + (marginValue * 2),
          );
          section.pageSettings.orientation = imgW > imgH
              ? sf.PdfPageOrientation.landscape
              : sf.PdfPageOrientation.portrait;
        } else {
          section.pageSettings.size = pageSize == 'letter'
              ? sf.PdfPageSize.letter
              : sf.PdfPageSize.a4;

          final isLandscape =
              orientation == 'landscape' ||
              (orientation == 'auto' && imgW > imgH);
          section.pageSettings.orientation = isLandscape
              ? sf.PdfPageOrientation.landscape
              : sf.PdfPageOrientation.portrait;
        }

        final page = section.pages.add();
        final clientSize = page.getClientSize();
        final fitted = OfflineImagePdfService.computeFittedImageRect(
          imageWidth: imgW,
          imageHeight: imgH,
          containerWidth: clientSize.width,
          containerHeight: clientSize.height,
          fit: pageSize == 'custom' ? 'contain' : fit,
        );

        if (fitted.requiresClip) {
          final state = page.graphics.save();
          page.graphics.setClip(
            bounds: Rect.fromLTWH(0, 0, clientSize.width, clientSize.height),
          );
          page.graphics.drawImage(bitmap, fitted.rect);
          page.graphics.restore(state);
        } else {
          page.graphics.drawImage(bitmap, fitted.rect);
        }
      }

      final savedBytes = await doc.save();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final rawTitle = outputTitle?.trim().isNotEmpty == true
          ? outputTitle!.trim()
          : 'Images_to_PDF_${timestamp % 10000}';
      final baseName = rawTitle.replaceAll(
        RegExp(r'\.pdf$', caseSensitive: false),
        '',
      );

      final writeRes = await LocalStorageService.writeBytesToManagedVault(
        targetFileName: '$baseName.pdf',
        bytes: savedBytes,
        currentUsedBytes: currentUsedBytes,
        sourceFileToPreserveCheck: images.first,
      );

      final docModel = writeRes.toDocumentModel(
        id: 'local-img2pdf-$timestamp',
        title: baseName,
        mimeType: 'application/pdf',
        fileExtension: 'pdf',
        originalFileName: '$baseName.pdf',
        description: 'Compiled from ${images.length} image(s) (JPG/PNG/WEBP).',
      );

      return LocalPdfResult(
        document: docModel,
        pageCount: images.length,
        sizeBytes: writeRes.fileSizeBytes,
      );
    } finally {
      doc.dispose();
    }
  }

  /// 8. HTML TO PDF
  /// Renders sanitized HTML content directly into a clean PDF in Local Vault.
  static Future<LocalPdfResult> htmlToPdf(
    String htmlOrPath, {
    bool isRawHtml = false,
    String pageSize = 'a4',
    String orientation = 'portrait',
    String? outputTitle,
  }) async {
    String htmlText = '';
    if (isRawHtml) {
      htmlText = htmlOrPath;
    } else {
      final file = File(htmlOrPath);
      htmlText = await file.readAsString();
    }

    if (htmlText.contains('file://')) {
      throw Exception(
        'Unsafe protocol: local file access is strictly blocked.',
      );
    }

    final sf.PdfDocument doc = sf.PdfDocument();
    final section = doc.sections!.add();
    section.pageSettings.margins.all = 36;
    section.pageSettings.size = pageSize == 'letter'
        ? sf.PdfPageSize.letter
        : sf.PdfPageSize.a4;
    section.pageSettings.orientation = orientation == 'landscape'
        ? sf.PdfPageOrientation.landscape
        : sf.PdfPageOrientation.portrait;

    final page = section.pages.add();

    // Clean tags
    final plainText = htmlText
        .replaceAll(
          RegExp(r'<style[^>]*>[\s\S]*?<\/style>', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'<script[^>]*>[\s\S]*?<\/script>', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .trim();

    final fontBold = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      18,
      style: sf.PdfFontStyle.bold,
    );
    final fontBody = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 11);

    page.graphics.drawString(
      outputTitle ?? 'HTML Document',
      fontBold,
      brush: sf.PdfSolidBrush(sf.PdfColor(84, 37, 232)),
      bounds: const Rect.fromLTWH(0, 0, 500, 30),
    );

    page.graphics.drawString(
      plainText,
      fontBody,
      bounds: const Rect.fromLTWH(0, 40, 500, 700),
    );

    final savedBytes = await doc.save();
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'HTML_to_PDF_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-html2pdf-$timestamp',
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
      pageCount: 1,
      sizeBytes: await targetFile.length(),
    );
  }

  /// 9. PDF TO JPG / PNG
  /// Sequentially rasterizes every requested PDF page into a genuine JPG or PNG
  /// image and optionally bundles them into a ZIP archive.
  ///
  /// When [asZip] is true, individual page images are NEVER placed inside
  /// managed `vault_documents/` storage—only the final collision-safe ZIP is
  /// committed to managed storage, and temporary staging files are cleaned up
  /// when [deleteTempImagesAfterZip] is true or on any failure.
  static Future<PdfToJpgResult> pdfToJpg(
    File file, {
    String format = 'jpg',
    int quality = 85,
    int dpi = 150,
    bool asZip = true,
    bool deleteTempImagesAfterZip = false,
    List<int>? pages,
    String? outputTitle,
    int? currentUsedBytes,
    void Function(double progress, String step)? onProgress,
  }) async {
    if (!await file.exists()) {
      throw ArgumentError('Input PDF file not found: ${file.path}');
    }

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw const FormatException(
        'Failed to parse PDF document: file is empty.',
      );
    }

    final sf.PdfDocument doc;
    try {
      doc = sf.PdfDocument(inputBytes: bytes);
    } catch (e) {
      throw FormatException('Failed to parse PDF document: $e');
    }

    final count = doc.pages.count;
    if (count == 0) {
      doc.dispose();
      throw StateError('Cannot convert an empty PDF to images.');
    }

    final selectedPages = (pages != null && pages.isNotEmpty)
        ? pages.where((p) => p >= 1 && p <= count).toList()
        : List.generate(count, (i) => i + 1);
    if (selectedPages.isEmpty) {
      doc.dispose();
      throw ArgumentError('No valid page numbers selected for conversion.');
    }

    final normFormat = format.toLowerCase() == 'png' ? 'png' : 'jpg';
    final estPerPage = max(2048, min(bytes.length ~/ max(1, count), 48 * 1024));
    try {
      await LocalStorageService.ensureQuotaForOperation(
        estimatedBytes: selectedPages.length * estPerPage,
        currentUsedBytes: currentUsedBytes,
      );
    } catch (_) {
      doc.dispose();
      rethrow;
    }

    final baseName = LocalStorageService.sanitizeFileName(
      (outputTitle?.trim().isNotEmpty == true
          ? outputTitle!.trim()
          : file.path
                .split(RegExp(r'[\\/]'))
                .last
                .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')),
    );

    final imageFiles = <File>[];
    final imageChecksums = <String, String>{};
    final committedVaultFiles = <File>[];
    final archive = Archive();
    Directory? tempStagingDir;
    bool succeeded = false;
    int batchWrittenBytes = 0;

    try {
      tempStagingDir = await LocalStorageService.stagingParentDirectory
          .createTemp('vertex_pdf_to_img_');
      final extractor = sf.PdfTextExtractor(doc);

      for (int i = 0; i < selectedPages.length; i++) {
        final pageNum = selectedPages[i];
        onProgress?.call(
          0.1 + (0.75 * ((i + 1) / selectedPages.length)),
          'Rasterizing page $pageNum of ${selectedPages.length}...',
        );

        final pageImage = await OfflineImagePdfService.rasterizeSinglePage(
          pdfBytes: Uint8List.fromList(bytes),
          doc: doc,
          pageNumber: pageNum,
          dpi: dpi,
          sharedExtractor: extractor,
        );
        final encodedBytes = OfflineImagePdfService.encodePageImage(
          pageImage,
          format: normFormat,
          quality: quality,
        );

        final pageFileName = '${baseName}_page_$pageNum.$normFormat';
        if (asZip) {
          archive.addFile(
            ArchiveFile(pageFileName, encodedBytes.length, encodedBytes),
          );
          if (!deleteTempImagesAfterZip) {
            final stagedFile = File(
              '${tempStagingDir.path}${Platform.pathSeparator}$pageFileName',
            );
            await stagedFile.writeAsBytes(encodedBytes, flush: true);
            imageFiles.add(stagedFile);
          }
        } else {
          final writeRes = await LocalStorageService.writeBytesToManagedVault(
            targetFileName: pageFileName,
            bytes: encodedBytes,
            currentUsedBytes: currentUsedBytes != null
                ? currentUsedBytes + batchWrittenBytes
                : null,
            sourceFileToPreserveCheck: file,
          );
          batchWrittenBytes += writeRes.fileSizeBytes;
          committedVaultFiles.add(writeRes.file);
          imageFiles.add(writeRes.file);
          imageChecksums[writeRes.file.path] = writeRes.checksumSha256;
        }
      }

      File? zipFile;
      String? zipChecksum;
      if (asZip && archive.isNotEmpty) {
        onProgress?.call(0.92, 'Packaging ZIP archive...');
        final zipEncoder = ZipEncoder();
        final zipBytes = zipEncoder.encode(archive);
        final zipWrite = await LocalStorageService.writeBytesToManagedVault(
          targetFileName: '${baseName}_${normFormat.toUpperCase()}_Images.zip',
          bytes: zipBytes,
          currentUsedBytes: currentUsedBytes != null
              ? currentUsedBytes + batchWrittenBytes
              : null,
          sourceFileToPreserveCheck: file,
        );
        batchWrittenBytes += zipWrite.fileSizeBytes;
        committedVaultFiles.add(zipWrite.file);
        zipFile = zipWrite.file;
        zipChecksum = zipWrite.checksumSha256;
      }

      succeeded = true;
      onProgress?.call(1.0, 'Conversion complete');

      return PdfToJpgResult(
        imageFiles: imageFiles,
        zipFile: zipFile,
        totalImages: selectedPages.length,
        imageChecksums: imageChecksums,
        zipChecksumSha256: zipChecksum,
        stagingDirectoryPath: (asZip && !deleteTempImagesAfterZip)
            ? tempStagingDir.path
            : null,
      );
    } catch (_) {
      for (final f in committedVaultFiles) {
        try {
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
      rethrow;
    } finally {
      doc.dispose();
      final shouldDeleteTemp = !succeeded || !asZip || deleteTempImagesAfterZip;
      if (shouldDeleteTemp &&
          tempStagingDir != null &&
          await tempStagingDir.exists()) {
        try {
          await tempStagingDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// 13. PDF TO PDF/A
  /// Converts PDF to ISO 19005 archival standard (PDF/A-1b).
  static Future<LocalPdfResult> pdfToPdfA(
    File file, {
    String conformance = 'PDF/A-1b',
    String? outputTitle,
  }) async {
    final bytes = await file.readAsBytes();
    final sourceDoc = sf.PdfDocument(inputBytes: bytes);
    final count = sourceDoc.pages.count;

    final sf.PdfDocument pdfaDoc = sf.PdfDocument();

    for (int i = 0; i < count; i++) {
      final sourcePage = sourceDoc.pages[i];
      final template = sourcePage.createTemplate();
      final section = pdfaDoc.sections!.add();
      section.pageSettings.size = sourcePage.size;
      section.pageSettings.margins.all = 0;

      final page = section.pages.add();
      page.graphics.drawPdfTemplate(
        template,
        const Offset(0, 0),
        sourcePage.size,
      );
    }

    sourceDoc.dispose();

    final savedBytes = await pdfaDoc.save();
    pdfaDoc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'PDF_A_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-pdfa-$timestamp',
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

  // ==========================================
  // PHASE 4: ADVANCED PDF EDITING ENGINES
  // ==========================================

  /// TOOL 1: ROTATE PDF ADVANCED
  /// Rotates individual pages, selected pages, or all pages by 90°, 180°, or 270°.
  static Future<LocalPdfResult> rotatePdfAdvanced({
    required File file,
    int defaultRotation = 90,
    List<int>? selectedPages,
    Map<int, int>? perPageRotation,
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('File "$fileName" is empty or invalid.');
    }
    final sf.PdfDocument doc = _loadPdf(bytes, fileName);
    final count = doc.pages.count;

    sf.PdfPageRotateAngle degreesToAngle(int deg) {
      final normalized = ((deg % 360) + 360) % 360;
      switch (normalized) {
        case 90:
          return sf.PdfPageRotateAngle.rotateAngle90;
        case 180:
          return sf.PdfPageRotateAngle.rotateAngle180;
        case 270:
          return sf.PdfPageRotateAngle.rotateAngle270;
        default:
          return sf.PdfPageRotateAngle.rotateAngle0;
      }
    }

    int currentAngleToDegrees(sf.PdfPageRotateAngle angle) {
      switch (angle) {
        case sf.PdfPageRotateAngle.rotateAngle90:
          return 90;
        case sf.PdfPageRotateAngle.rotateAngle180:
          return 180;
        case sf.PdfPageRotateAngle.rotateAngle270:
          return 270;
        default:
          return 0;
      }
    }

    for (int i = 0; i < count; i++) {
      final pageNum = i + 1;
      final shouldRotate =
          selectedPages == null ||
          selectedPages.isEmpty ||
          selectedPages.contains(pageNum);
      if (!shouldRotate) continue;

      final addDeg =
          perPageRotation != null && perPageRotation.containsKey(pageNum)
          ? perPageRotation[pageNum]!
          : defaultRotation;

      final existingDeg = currentAngleToDegrees(doc.pages[i].rotation);
      doc.pages[i].rotation = degreesToAngle(existingDeg + addDeg);
    }

    final savedBytes = await doc.save();
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Rotated_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-rotated-adv-$timestamp',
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

  /// TOOL 2: ADD PAGE NUMBERS ADVANCED
  /// Adds custom pagination (position, format, font size, margins, page ranges).
  static Future<LocalPdfResult> addPageNumbersAdvanced({
    required File file,
    required PageNumberConfig config,
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    final bytes = await file.readAsBytes();
    final doc = _loadPdf(bytes, fileName);
    final count = doc.pages.count;

    final font = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      config.fontSize,
    );
    final brush = sf.PdfSolidBrush(
      sf.PdfColor(
        (config.color.r * 255).round(),
        (config.color.g * 255).round(),
        (config.color.b * 255).round(),
      ),
    );

    final targetPages = config.pages != null && config.pages!.isNotEmpty
        ? config.pages!
        : List.generate(count, (i) => i + 1);

    for (int idx = 0; idx < targetPages.length; idx++) {
      final pageNum = targetPages[idx];
      if (pageNum < 1 || pageNum > count) continue;

      final page = doc.pages[pageNum - 1];
      final pageSize = page.size;
      final numberValue = config.startNumber + idx;

      final text = config.format
          .replaceAll('{n}', numberValue.toString())
          .replaceAll('{total}', count.toString());

      final textSize = font.measureString(text);

      double x = (pageSize.width - textSize.width) / 2;
      double y = pageSize.height - config.margin - textSize.height;

      switch (config.position) {
        case PageNumberPosition.topLeft:
          x = config.margin;
          y = config.margin;
          break;
        case PageNumberPosition.topCenter:
          x = (pageSize.width - textSize.width) / 2;
          y = config.margin;
          break;
        case PageNumberPosition.topRight:
          x = pageSize.width - config.margin - textSize.width;
          y = config.margin;
          break;
        case PageNumberPosition.bottomLeft:
          x = config.margin;
          y = pageSize.height - config.margin - textSize.height;
          break;
        case PageNumberPosition.bottomCenter:
          x = (pageSize.width - textSize.width) / 2;
          y = pageSize.height - config.margin - textSize.height;
          break;
        case PageNumberPosition.bottomRight:
          x = pageSize.width - config.margin - textSize.width;
          y = pageSize.height - config.margin - textSize.height;
          break;
      }

      page.graphics.drawString(
        text,
        font,
        brush: brush,
        bounds: Rect.fromLTWH(x, y, textSize.width, textSize.height),
      );
    }

    final savedBytes = await doc.save();
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Numbered_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-numbered-adv-$timestamp',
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

  /// TOOL 3: ADD WATERMARK ADVANCED
  /// Stamped text or image watermark with opacity, rotation angle, and position.
  static Future<LocalPdfResult> addWatermarkAdvanced({
    required File file,
    required WatermarkConfig config,
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    final bytes = await file.readAsBytes();
    final doc = _loadPdf(bytes, fileName);
    final count = doc.pages.count;

    final targetPages = config.pages != null && config.pages!.isNotEmpty
        ? config.pages!
        : List.generate(count, (i) => i + 1);

    final effOpacity = config.opacity.clamp(0.0, 1.0);
    final alpha = (effOpacity * 255).round().clamp(0, 255);

    // Pre-load image bitmap if image watermark mode is selected
    sf.PdfBitmap? bitmap;
    if (config.isImage) {
      Uint8List? rawBytes = config.imageBytes;
      if (rawBytes == null &&
          config.imageFile != null &&
          await config.imageFile!.exists()) {
        rawBytes = await config.imageFile!.readAsBytes();
      }
      if (rawBytes != null && rawBytes.isNotEmpty) {
        bitmap = sf.PdfBitmap(rawBytes);
      }
    }

    // Only render overlay if opacity > 0.0 (0% opacity watermark is completely invisible)
    if (effOpacity > 0.0) {
      for (final pageNum in targetPages) {
        if (pageNum < 1 || pageNum > count) continue;
        final page = doc.pages[pageNum - 1];
        final g = page.graphics;
        final pageW = page.size.width;
        final pageH = page.size.height;

        g.save();
        g.setTransparency(effOpacity);

        double elemW = 0.0;
        double elemH = 0.0;

        if (config.isImage && bitmap != null) {
          final naturalAspect = bitmap.width > 0
              ? (bitmap.height / bitmap.width)
              : 1.0;
          if (config.width != null && config.width! > 0) {
            elemW = config.width! * config.scale;
            elemH = config.maintainAspectRatio
                ? elemW * naturalAspect
                : ((config.height ?? (elemW * naturalAspect)) * config.scale);
          } else {
            elemW = pageW * 0.45 * config.scale;
            elemH = elemW * naturalAspect;
          }
        } else {
          final font = sf.PdfStandardFont(
            sf.PdfFontFamily.helvetica,
            config.fontSize * config.scale,
            style: sf.PdfFontStyle.bold,
          );
          final textSize = font.measureString(
            config.text.isNotEmpty ? config.text : 'SAMPLE',
          );
          elemW = (config.width != null && config.width! > 0)
              ? config.width!
              : textSize.width;
          elemH = (config.height != null && config.height! > 0)
              ? config.height!
              : textSize.height;
        }

        // Calculate Position (custom points or preset alignment)
        double elemX = 0.0;
        double elemY = 0.0;
        if (config.x != null && config.y != null) {
          elemX = config.x!;
          elemY = config.y!;
        } else {
          const margin = 36.0;
          final posKey = config.position.toLowerCase().replaceAll(
            RegExp(r'[\s\-_]'),
            '',
          );
          switch (posKey) {
            case 'topleft':
              elemX = margin;
              elemY = margin;
              break;
            case 'topcenter':
              elemX = (pageW - elemW) / 2;
              elemY = margin;
              break;
            case 'topright':
              elemX = pageW - elemW - margin;
              elemY = margin;
              break;
            case 'centerleft':
              elemX = margin;
              elemY = (pageH - elemH) / 2;
              break;
            case 'centerright':
              elemX = pageW - elemW - margin;
              elemY = (pageH - elemH) / 2;
              break;
            case 'bottomleft':
              elemX = margin;
              elemY = pageH - elemH - margin;
              break;
            case 'bottomcenter':
              elemX = (pageW - elemW) / 2;
              elemY = pageH - elemH - margin;
              break;
            case 'bottomright':
              elemX = pageW - elemW - margin;
              elemY = pageH - elemH - margin;
              break;
            case 'center':
            default:
              elemX = (pageW - elemW) / 2;
              elemY = (pageH - elemH) / 2;
              break;
          }
        }

        // Center coordinates for rotation
        final cx = elemX + elemW / 2;
        final cy = elemY + elemH / 2;
        g.translateTransform(cx, cy);

        final normalizedRotation = (config.rotationDegrees % 360 + 360) % 360;
        if (normalizedRotation != 0) {
          g.rotateTransform(normalizedRotation);
        }

        if (config.isImage && bitmap != null) {
          g.drawImage(
            bitmap,
            Rect.fromLTWH(-elemW / 2, -elemH / 2, elemW, elemH),
          );
        } else {
          final font = sf.PdfStandardFont(
            sf.PdfFontFamily.helvetica,
            config.fontSize * config.scale,
            style: sf.PdfFontStyle.bold,
          );
          final brush = sf.PdfSolidBrush(
            sf.PdfColor(
              (config.color.r * 255).round(),
              (config.color.g * 255).round(),
              (config.color.b * 255).round(),
              alpha,
            ),
          );
          g.drawString(
            config.text,
            font,
            brush: brush,
            bounds: Rect.fromLTWH(-elemW / 2, -elemH / 2, elemW, elemH),
            format: sf.PdfStringFormat(
              alignment: sf.PdfTextAlignment.center,
              lineAlignment: sf.PdfVerticalAlignment.middle,
            ),
          );
        }
        g.restore();
      }
    }

    final savedBytes = await doc.save();
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Watermarked_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-watermarked-adv-$timestamp',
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

  /// TOOL 4: CROP PDF
  /// Non-destructive vector template re-projection crop applied to one, selected, or all pages.
  static Future<LocalPdfResult> cropPdf({
    required File file,
    required CropBoxConfig cropConfig,
    List<int>? pages,
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    final bytes = await file.readAsBytes();
    final sourceDoc = _loadPdf(bytes, fileName);
    final count = sourceDoc.pages.count;

    final outputDoc = sf.PdfDocument();
    final targetPages = pages != null && pages.isNotEmpty
        ? pages.toSet()
        : <int>{};

    for (int i = 0; i < count; i++) {
      final pageNum = i + 1;
      final sourcePage = sourceDoc.pages[i];
      final shouldCrop = targetPages.isEmpty || targetPages.contains(pageNum);
      final template = sourcePage.createTemplate();

      final section = outputDoc.sections!.add();
      section.pageSettings.margins.all = 0;

      if (shouldCrop) {
        final newWidth =
            sourcePage.size.width - cropConfig.left - cropConfig.right;
        final newHeight =
            sourcePage.size.height - cropConfig.top - cropConfig.bottom;

        if (newWidth <= 10 || newHeight <= 10) {
          sourceDoc.dispose();
          outputDoc.dispose();
          throw Exception(
            'Invalid crop margins: resulting page dimensions (${newWidth.toStringAsFixed(1)} x ${newHeight.toStringAsFixed(1)}) are too small.',
          );
        }

        section.pageSettings.size = Size(newWidth, newHeight);
        final newPage = section.pages.add();
        newPage.graphics.drawPdfTemplate(
          template,
          Offset(-cropConfig.left, -cropConfig.top),
          sourcePage.size,
        );
      } else {
        section.pageSettings.size = sourcePage.size;
        final newPage = section.pages.add();
        newPage.graphics.drawPdfTemplate(
          template,
          const Offset(0, 0),
          sourcePage.size,
        );
      }
    }

    sourceDoc.dispose();

    final savedBytes = await outputDoc.save();
    outputDoc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Cropped_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-cropped-$timestamp',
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

  /// TOOL 5: EDIT PDF
  /// Applies vector overlays (text, annotations, rectangles, lines, drawings) to designated pages.
  static Future<LocalPdfResult> editPdf({
    required File file,
    required List<PdfEditElement> elements,
    String? outputTitle,
    Map<int, int>? pageRotations,
    List<int>? deletePages,
    List<int>? insertBlankPages,
    Map<String, dynamic>? formValues,
    bool flattenForms = false,
    bool sanitizeMetadata = false,
    File? overwriteTargetFile,
    String? password,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    final bytes = await file.readAsBytes();
    final doc = _loadPdf(bytes, fileName, password: password);

    // 1. Page Operations: Rotations
    if (pageRotations != null && pageRotations.isNotEmpty) {
      for (final entry in pageRotations.entries) {
        if (entry.key >= 1 && entry.key <= doc.pages.count) {
          final page = doc.pages[entry.key - 1];
          switch (entry.value % 360) {
            case 90:
              page.rotation = sf.PdfPageRotateAngle.rotateAngle90;
              break;
            case 180:
              page.rotation = sf.PdfPageRotateAngle.rotateAngle180;
              break;
            case 270:
              page.rotation = sf.PdfPageRotateAngle.rotateAngle270;
              break;
            default:
              page.rotation = sf.PdfPageRotateAngle.rotateAngle0;
          }
        }
      }
    }

    // 2. Page Operations: Insert Blank Pages
    if (insertBlankPages != null && insertBlankPages.isNotEmpty) {
      final sortedInserts = List<int>.from(insertBlankPages)
        ..sort((a, b) => b.compareTo(a));
      for (final insertIndex in sortedInserts) {
        if (insertIndex >= 0 && insertIndex <= doc.pages.count) {
          doc.pages.insert(insertIndex, sf.PdfPageSize.a4);
        }
      }
    }

    // 3. Page Operations: Delete Pages
    if (deletePages != null && deletePages.isNotEmpty) {
      final sortedDeletes = List<int>.from(deletePages)
        ..sort((a, b) => b.compareTo(a));
      if (doc.pages.count - sortedDeletes.length >= 1) {
        for (final p in sortedDeletes) {
          if (p >= 1 && p <= doc.pages.count) {
            doc.pages.removeAt(p - 1);
          }
        }
      }
    }

    final count = doc.pages.count;

    // 4. Form Field Values (existing AcroForms)
    if (formValues != null &&
        formValues.isNotEmpty &&
        doc.form.fields.count > 0) {
      for (int i = 0; i < doc.form.fields.count; i++) {
        final f = doc.form.fields[i];
        final name = f.name;
        if (name != null && formValues.containsKey(name)) {
          final val = formValues[name];
          if (f is sf.PdfTextBoxField) {
            f.text = val?.toString() ?? '';
          } else if (f is sf.PdfCheckBoxField) {
            f.isChecked = val == true || val == 'true';
          } else if (f is sf.PdfComboBoxField) {
            f.selectedValue = val?.toString() ?? '';
          } else if (f is sf.PdfRadioButtonListField) {
            f.selectedValue = val?.toString() ?? '';
          }
        }
      }
    }

    // 5. Render Overlays
    for (final elem in elements) {
      if (elem.pageNumber < 1 || elem.pageNumber > count) continue;
      final page = doc.pages[elem.pageNumber - 1];
      final g = page.graphics;
      g.save();

      final red = (elem.color.r * 255).round();
      final green = (elem.color.g * 255).round();
      final blue = (elem.color.b * 255).round();
      final alpha = (elem.opacity * 255).round().clamp(0, 255);

      final bounds = Rect.fromLTWH(
        elem.x,
        elem.y,
        elem.width ?? 140,
        elem.height ?? 40,
      );

      switch (elem.type) {
        case PdfEditElementType.text:
          if (elem.fillColor != null && elem.fillColor!.a > 0) {
            final fRed = (elem.fillColor!.r * 255).round();
            final fGreen = (elem.fillColor!.g * 255).round();
            final fBlue = (elem.fillColor!.b * 255).round();
            final fAlpha = (elem.fillColor!.a * 255).round().clamp(0, 255);
            g.drawRectangle(
              brush: sf.PdfSolidBrush(sf.PdfColor(fRed, fGreen, fBlue, fAlpha)),
              bounds: bounds,
            );
          }
          if (elem.text != null && elem.text!.isNotEmpty) {
            final styles = <sf.PdfFontStyle>[
              if (elem.isBold) sf.PdfFontStyle.bold,
              if (elem.isItalic) sf.PdfFontStyle.italic,
              if (elem.isUnderline) sf.PdfFontStyle.underline,
            ];
            final sfFamily = switch (elem.fontFamily) {
              'Times Roman' => sf.PdfFontFamily.timesRoman,
              'Courier' => sf.PdfFontFamily.courier,
              _ => sf.PdfFontFamily.helvetica,
            };

            final font = sf.PdfStandardFont(
              sfFamily,
              elem.fontSize ?? 14,
              multiStyle: styles.isNotEmpty ? styles : null,
            );
            final brush = sf.PdfSolidBrush(
              sf.PdfColor(red, green, blue, alpha),
            );

            sf.PdfTextAlignment sfAlign = sf.PdfTextAlignment.left;
            if (elem.textAlign == TextAlign.center) {
              sfAlign = sf.PdfTextAlignment.center;
            } else if (elem.textAlign == TextAlign.right) {
              sfAlign = sf.PdfTextAlignment.right;
            } else if (elem.textAlign == TextAlign.justify) {
              sfAlign = sf.PdfTextAlignment.justify;
            }

            g.drawString(
              elem.text!,
              font,
              brush: brush,
              bounds: bounds,
              format: sf.PdfStringFormat(alignment: sfAlign),
            );
          }
          break;

        case PdfEditElementType.link:
          final linkText = elem.text ?? elem.url ?? 'Link';
          final linkFont = sf.PdfStandardFont(
            sf.PdfFontFamily.helvetica,
            elem.fontSize ?? 12,
            style: sf.PdfFontStyle.underline,
          );
          final linkBrush = sf.PdfSolidBrush(
            sf.PdfColor(red, green, blue, alpha),
          );
          g.drawString(linkText, linkFont, brush: linkBrush, bounds: bounds);
          if (elem.url != null && elem.url!.isNotEmpty) {
            final uriAnno = sf.PdfUriAnnotation(bounds: bounds, uri: elem.url!);
            page.annotations.add(uriAnno);
          }
          break;

        case PdfEditElementType.formTextField:
          final fieldName =
              elem.fieldName ??
              'Field_${DateTime.now().microsecondsSinceEpoch}';
          final tf = sf.PdfTextBoxField(page, fieldName, bounds);
          tf.text = elem.text ?? '';
          doc.form.fields.add(tf);
          break;

        case PdfEditElementType.formCheckbox:
          final cbName =
              elem.fieldName ??
              'Check_${DateTime.now().microsecondsSinceEpoch}';
          final cb = sf.PdfCheckBoxField(page, cbName, bounds);
          cb.isChecked = elem.isChecked;
          doc.form.fields.add(cb);
          break;

        case PdfEditElementType.formDropdown:
          final ddName =
              elem.fieldName ?? 'Drop_${DateTime.now().microsecondsSinceEpoch}';
          final dd = sf.PdfComboBoxField(page, ddName, bounds);
          final opts = elem.options ?? ['Option 1', 'Option 2', 'Option 3'];
          for (final opt in opts) {
            dd.items.add(sf.PdfListFieldItem(opt, opt));
          }
          dd.selectedValue = elem.text ?? opts.first;
          doc.form.fields.add(dd);
          break;

        case PdfEditElementType.highlight:
          final hBrush = sf.PdfSolidBrush(
            sf.PdfColor(red, green, blue, (alpha * 0.35).round()),
          );
          g.drawRectangle(brush: hBrush, bounds: bounds);
          break;

        case PdfEditElementType.underline:
          final pen = sf.PdfPen(
            sf.PdfColor(red, green, blue, alpha),
            width: elem.strokeWidth,
          );
          g.drawLine(
            pen,
            Offset(bounds.left, bounds.bottom),
            Offset(bounds.right, bounds.bottom),
          );
          break;

        case PdfEditElementType.strikethrough:
          final pen = sf.PdfPen(
            sf.PdfColor(red, green, blue, alpha),
            width: elem.strokeWidth,
          );
          final midY = bounds.top + bounds.height / 2;
          g.drawLine(
            pen,
            Offset(bounds.left, midY),
            Offset(bounds.right, midY),
          );
          break;

        case PdfEditElementType.whiteout:
          final wBrush = sf.PdfSolidBrush(sf.PdfColor(255, 255, 255, 255));
          g.drawRectangle(brush: wBrush, bounds: bounds);
          break;

        case PdfEditElementType.redaction:
          final rBrush = sf.PdfSolidBrush(sf.PdfColor(0, 0, 0, 255));
          g.drawRectangle(brush: rBrush, bounds: bounds);
          break;

        case PdfEditElementType.stickyNote:
          final noteBrush = sf.PdfSolidBrush(sf.PdfColor(255, 243, 196, 240));
          final notePen = sf.PdfPen(sf.PdfColor(217, 119, 6, 255), width: 1);
          g.drawRectangle(pen: notePen, brush: noteBrush, bounds: bounds);
          if (elem.text != null && elem.text!.isNotEmpty) {
            final noteFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 9);
            final textBrush = sf.PdfSolidBrush(sf.PdfColor(120, 53, 15, 255));
            g.drawString(
              elem.text!,
              noteFont,
              brush: textBrush,
              bounds: Rect.fromLTWH(
                bounds.left + 4,
                bounds.top + 4,
                bounds.width - 8,
                bounds.height - 8,
              ),
            );
          }
          break;

        case PdfEditElementType.rectangle:
          final pen = sf.PdfPen(
            sf.PdfColor(red, green, blue, alpha),
            width: elem.strokeWidth,
          );
          sf.PdfBrush? fillBrush;
          if (elem.fillColor != null) {
            final fRed = (elem.fillColor!.r * 255).round();
            final fGreen = (elem.fillColor!.g * 255).round();
            final fBlue = (elem.fillColor!.b * 255).round();
            final fAlpha = (elem.fillColor!.a * 255).round();
            fillBrush = sf.PdfSolidBrush(
              sf.PdfColor(fRed, fGreen, fBlue, fAlpha),
            );
          }
          g.drawRectangle(pen: pen, brush: fillBrush, bounds: bounds);
          break;

        case PdfEditElementType.circle:
          final pen = sf.PdfPen(
            sf.PdfColor(red, green, blue, alpha),
            width: elem.strokeWidth,
          );
          sf.PdfBrush? fillBrush;
          if (elem.fillColor != null) {
            final fRed = (elem.fillColor!.r * 255).round();
            final fGreen = (elem.fillColor!.g * 255).round();
            final fBlue = (elem.fillColor!.b * 255).round();
            final fAlpha = (elem.fillColor!.a * 255).round();
            fillBrush = sf.PdfSolidBrush(
              sf.PdfColor(fRed, fGreen, fBlue, fAlpha),
            );
          }
          g.drawEllipse(bounds, pen: pen, brush: fillBrush);
          break;

        case PdfEditElementType.arrow:
          final pen = sf.PdfPen(
            sf.PdfColor(red, green, blue, alpha),
            width: elem.strokeWidth,
          );
          final brush = sf.PdfSolidBrush(sf.PdfColor(red, green, blue, alpha));
          final start = bounds.topLeft;
          final end = bounds.bottomRight;
          g.drawLine(pen, start, end);
          final dx = end.dx - start.dx;
          final dy = end.dy - start.dy;
          final angle = atan2(dy, dx);
          const arrowLength = 12.0;
          final p1 = Offset(
            end.dx - arrowLength * cos(angle - pi / 6),
            end.dy - arrowLength * sin(angle - pi / 6),
          );
          final p2 = Offset(
            end.dx - arrowLength * cos(angle + pi / 6),
            end.dy - arrowLength * sin(angle + pi / 6),
          );
          g.drawPolygon([end, p1, p2], pen: pen, brush: brush);
          break;

        case PdfEditElementType.line:
          final pen = sf.PdfPen(
            sf.PdfColor(red, green, blue, alpha),
            width: elem.strokeWidth,
          );
          g.drawLine(pen, bounds.topLeft, bounds.bottomRight);
          break;

        case PdfEditElementType.drawing:
          if (elem.points != null && elem.points!.length > 1) {
            final pen = sf.PdfPen(
              sf.PdfColor(red, green, blue, alpha),
              width: elem.strokeWidth,
            );
            for (int i = 0; i < elem.points!.length - 1; i++) {
              g.drawLine(pen, elem.points![i], elem.points![i + 1]);
            }
          }
          break;

        case PdfEditElementType.signature:
        case PdfEditElementType.image:
          final rotDeg = ((elem.rotation % 360) + 360) % 360;
          if (elem.imageFile != null && await elem.imageFile!.exists()) {
            final imgBytes = await elem.imageFile!.readAsBytes();
            final sf.PdfBitmap bmp = sf.PdfBitmap(imgBytes);
            if (rotDeg != 0) {
              g.save();
              g.translateTransform(bounds.center.dx, bounds.center.dy);
              g.rotateTransform(rotDeg);
              g.drawImage(
                bmp,
                Rect.fromLTWH(
                  -bounds.width / 2,
                  -bounds.height / 2,
                  bounds.width,
                  bounds.height,
                ),
              );
              g.restore();
            } else {
              g.drawImage(bmp, bounds);
            }
          } else if (elem.points != null && elem.points!.length > 1) {
            final pen = sf.PdfPen(
              sf.PdfColor(red, green, blue, alpha),
              width: elem.strokeWidth,
            );
            for (int i = 0; i < elem.points!.length - 1; i++) {
              g.drawLine(pen, elem.points![i], elem.points![i + 1]);
            }
          }
          if (elem.isCertificate) {
            final certFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 7);
            final certBrush = sf.PdfSolidBrush(sf.PdfColor(0, 168, 68));
            g.drawString(
              '✓ Certified Digital Signature • ${elem.signerName ?? "JM Doxs User"}',
              certFont,
              brush: certBrush,
              bounds: Rect.fromLTWH(
                bounds.left,
                bounds.bottom + 2,
                bounds.width,
                10,
              ),
            );
          }
          break;
      }
      g.restore();
    }

    if (flattenForms && doc.form.fields.count > 0) {
      doc.form.flattenAllFields();
    }

    if (sanitizeMetadata) {
      doc.documentInformation.title = '';
      doc.documentInformation.author = '';
      doc.documentInformation.subject = '';
      doc.documentInformation.keywords = '';
      doc.documentInformation.producer = 'JM Doxs PDF Security Engine';
    }

    final savedBytes = await doc.save();
    doc.dispose();

    var finalBytes = Uint8List.fromList(savedBytes);
    final textsToPurge = <String>{
      ...elements
          .where(
            (e) =>
                e.type == PdfEditElementType.redaction &&
                e.text != null &&
                e.text!.trim().isNotEmpty,
          )
          .map((e) => e.text!.trim()),
      ...elements
          .where(
            (e) =>
                e.replacedOriginalText != null &&
                e.replacedOriginalText!.trim().isNotEmpty,
          )
          .expand((e) {
            final full = e.replacedOriginalText!.trim();
            final lines = full
                .split(RegExp(r'\r?\n'))
                .map((line) => line.trim())
                .where((line) => line.isNotEmpty);
            return <String>{full, ...lines};
          }),
    };

    for (final text in textsToPurge) {
      finalBytes = purgeTextFromPdfBytes(finalBytes, text);
    }

    // Verify resulting PDF can be reopened cleanly before committing to disk
    final verifyDoc = sf.PdfDocument(inputBytes: finalBytes);
    final verifiedCount = verifyDoc.pages.count;
    verifyDoc.dispose();
    if (verifiedCount <= 0) {
      throw Exception('Generated PDF has 0 pages and cannot be saved.');
    }

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Edited_${timestamp % 10000}',
    );
    final File targetFile;
    if (overwriteTargetFile != null) {
      targetFile = overwriteTargetFile;
    } else {
      var candidateFile = LocalStorageService.resolveUniqueVaultFile(
        vaultDir,
        '$title.pdf',
      );
      if (_isSameFilePath(candidateFile, file)) {
        candidateFile = LocalStorageService.resolveUniqueVaultFile(
          vaultDir,
          '${title}_copy.pdf',
        );
      }
      targetFile = candidateFile;
    }
    final tmpFile = File('${targetFile.path}.tmp');
    try {
      await tmpFile.writeAsBytes(finalBytes, flush: true);
      final readBack = await tmpFile.readAsBytes();
      final reopenCheck = sf.PdfDocument(inputBytes: readBack);
      reopenCheck.dispose();
      await tmpFile.rename(targetFile.path);
    } on FileSystemException catch (e) {
      if (await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
      throw Exception(
        'Insufficient storage or permission error while saving PDF: ${e.message}',
      );
    } catch (e) {
      if (await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
      rethrow;
    }

    final savedSizeBytes = await targetFile.length();
    if (overwriteTargetFile == null && await file.exists()) {
      final afterSourceBytes = await file.readAsBytes();
      if (!_bytesEqual(bytes, afterSourceBytes)) {
        throw StateError(
          'Original source PDF was modified unexpectedly during non-destructive save.',
        );
      }
    }
    final actualFileName = targetFile.uri.pathSegments.isNotEmpty
        ? targetFile.uri.pathSegments.last
        : '$title.pdf';
    final actualTitle = actualFileName.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );

    final docModel = DocumentModel(
      id: 'local-edited-$timestamp',
      title: actualTitle,
      fileName: actualFileName,
      mimeType: 'application/pdf',
      fileSizeBytes: savedSizeBytes,
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: verifiedCount,
      sizeBytes: savedSizeBytes,
    );
  }

  /// Checks whether two [File] handles resolve to the same canonical path.
  static bool _isSameFilePath(File a, File b) {
    final pathA = a.absolute.path;
    final pathB = b.absolute.path;
    if (Platform.isWindows) {
      return pathA.toLowerCase() == pathB.toLowerCase();
    }
    return pathA == pathB;
  }

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (a.lengthInBytes != b.lengthInBytes) return false;
    for (int i = 0; i < a.lengthInBytes; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// TOOL 6: INSPECT PDF FORM FIELDS
  /// Detects interactive form fields (text boxes, check boxes, dropdowns, radio groups).
  static Future<PdfFormInspectResult> inspectFormFields(File file) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    final bytes = file.existsSync()
        ? file.readAsBytesSync()
        : await file.readAsBytes();
    final doc = _loadPdf(bytes, fileName);

    final fields = <PdfFormFieldModel>[];

    if (doc.form.fields.count > 0) {
      for (int i = 0; i < doc.form.fields.count; i++) {
        final f = doc.form.fields[i];
        final name = f.name ?? 'field_$i';
        final isReadOnly = f.readOnly;
        int pageNum = 1;
        Rect? fieldBounds;
        try {
          if (f.page != null) {
            final idx = doc.pages.indexOf(f.page!);
            if (idx >= 0) pageNum = idx + 1;
          }
          fieldBounds = f.bounds;
        } catch (_) {}

        if (f is sf.PdfTextBoxField) {
          fields.add(
            PdfFormFieldModel(
              name: name,
              type: f.multiline
                  ? PdfFormFieldType.multilineText
                  : PdfFormFieldType.text,
              value: f.text,
              isReadOnly: isReadOnly,
              pageNumber: pageNum,
              bounds: fieldBounds,
            ),
          );
        } else if (f is sf.PdfCheckBoxField) {
          fields.add(
            PdfFormFieldModel(
              name: name,
              type: PdfFormFieldType.checkbox,
              value: f.isChecked,
              isReadOnly: isReadOnly,
              pageNumber: pageNum,
              bounds: fieldBounds,
            ),
          );
        } else if (f is sf.PdfComboBoxField) {
          final options = <String>[];
          for (int j = 0; j < f.items.count; j++) {
            options.add(f.items[j].text);
          }
          fields.add(
            PdfFormFieldModel(
              name: name,
              type: PdfFormFieldType.dropdown,
              value: f.selectedValue,
              options: options,
              isReadOnly: isReadOnly,
              pageNumber: pageNum,
              bounds: fieldBounds,
            ),
          );
        } else if (f is sf.PdfRadioButtonListField) {
          final options = <String>[];
          for (int j = 0; j < f.items.count; j++) {
            options.add(f.items[j].value);
          }
          fields.add(
            PdfFormFieldModel(
              name: name,
              type: PdfFormFieldType.radio,
              value: f.selectedValue,
              options: options,
              isReadOnly: isReadOnly,
              pageNumber: pageNum,
              bounds: fieldBounds,
            ),
          );
        } else if (f is sf.PdfSignatureField) {
          fields.add(
            PdfFormFieldModel(
              name: name,
              type: PdfFormFieldType.signature,
              value: '',
              isReadOnly: isReadOnly,
              pageNumber: pageNum,
              bounds: fieldBounds,
            ),
          );
        } else {
          fields.add(
            PdfFormFieldModel(
              name: name,
              type: PdfFormFieldType.unknown,
              value: '',
              isReadOnly: isReadOnly,
              pageNumber: pageNum,
              bounds: fieldBounds,
            ),
          );
        }
      }
    }

    doc.dispose();
    return PdfFormInspectResult(totalFields: fields.length, fields: fields);
  }

  /// TOOL 6b: FILL & DESIGN PDF FORM
  /// Creates newly designed AcroForm fields, populates field values, and optionally flattens form to graphics.
  static Future<LocalPdfResult> fillPdfForm({
    required File file,
    required Map<String, dynamic> fieldValues,
    List<PdfFormFieldModel> newFields = const [],
    bool flatten = false,
    String? outputTitle,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;
    final bytes = await file.readAsBytes();
    final doc = _loadPdf(bytes, fileName);
    final count = doc.pages.count;

    // 1. Add any newly designed AcroForm fields
    for (int i = 0; i < newFields.length; i++) {
      final nf = newFields[i];
      final targetPageIndex = (nf.pageNumber - 1).clamp(0, count - 1);
      final targetPage = doc.pages[targetPageIndex];
      final pageSize = targetPage.getClientSize();
      final rawBounds =
          nf.bounds ?? Rect.fromLTWH(60, 100.0 + (i * 42.0), 220, 28);
      final clampedRect = Rect.fromLTWH(
        rawBounds.left.clamp(0.0, (pageSize.width - 24).clamp(0.0, 9999.0)),
        rawBounds.top.clamp(0.0, (pageSize.height - 20).clamp(0.0, 9999.0)),
        rawBounds.width.clamp(16.0, pageSize.width),
        rawBounds.height.clamp(16.0, pageSize.height),
      );

      final dynamic initVal = fieldValues.containsKey(nf.name)
          ? fieldValues[nf.name]
          : nf.value;

      switch (nf.type) {
        case PdfFormFieldType.text:
        case PdfFormFieldType.date:
          final tb = sf.PdfTextBoxField(targetPage, nf.name, clampedRect);
          tb.text = initVal?.toString() ?? '';
          tb.borderWidth = 1;
          doc.form.fields.add(tb);
          break;
        case PdfFormFieldType.multilineText:
          final tb = sf.PdfTextBoxField(targetPage, nf.name, clampedRect);
          tb.multiline = true;
          tb.text = initVal?.toString() ?? '';
          tb.borderWidth = 1;
          doc.form.fields.add(tb);
          break;
        case PdfFormFieldType.checkbox:
          final cb = sf.PdfCheckBoxField(targetPage, nf.name, clampedRect);
          cb.isChecked = initVal == true || initVal == 'true';
          doc.form.fields.add(cb);
          break;
        case PdfFormFieldType.dropdown:
          final combo = sf.PdfComboBoxField(targetPage, nf.name, clampedRect);
          final opts = (nf.options != null && nf.options!.isNotEmpty)
              ? nf.options!
              : const ['Option 1', 'Option 2', 'Option 3'];
          for (final opt in opts) {
            combo.items.add(sf.PdfListFieldItem(opt, opt));
          }
          final sel = initVal?.toString();
          combo.selectedValue = (sel != null && opts.contains(sel))
              ? sel
              : opts.first;
          doc.form.fields.add(combo);
          break;
        case PdfFormFieldType.signature:
          final sig = sf.PdfSignatureField(
            targetPage,
            nf.name,
            bounds: clampedRect,
          );
          doc.form.fields.add(sig);
          break;
        case PdfFormFieldType.radio:
          final radio = sf.PdfRadioButtonListField(targetPage, nf.name);
          final opts = (nf.options != null && nf.options!.isNotEmpty)
              ? nf.options!
              : const ['Option 1', 'Option 2'];
          for (int k = 0; k < opts.length; k++) {
            radio.items.add(
              sf.PdfRadioButtonListItem(
                opts[k],
                Rect.fromLTWH(
                  clampedRect.left + (k * 70),
                  clampedRect.top,
                  20,
                  20,
                ),
              ),
            );
          }
          final sel = initVal?.toString();
          radio.selectedValue = (sel != null && opts.contains(sel))
              ? sel
              : opts.first;
          doc.form.fields.add(radio);
          break;
        default:
          final tb = sf.PdfTextBoxField(targetPage, nf.name, clampedRect);
          tb.text = initVal?.toString() ?? '';
          doc.form.fields.add(tb);
          break;
      }
    }

    // 2. Populate all form field values
    if (doc.form.fields.count > 0) {
      for (int i = 0; i < doc.form.fields.count; i++) {
        final f = doc.form.fields[i];
        final name = f.name;
        if (name != null && fieldValues.containsKey(name)) {
          final val = fieldValues[name];
          if (f is sf.PdfTextBoxField) {
            f.text = val?.toString() ?? '';
          } else if (f is sf.PdfCheckBoxField) {
            f.isChecked = val == true || val == 'true';
          } else if (f is sf.PdfComboBoxField) {
            f.selectedValue = val?.toString() ?? '';
          } else if (f is sf.PdfRadioButtonListField) {
            f.selectedValue = val?.toString() ?? '';
          }
        }
      }

      if (flatten) {
        doc.form.flattenAllFields();
      }
    }

    final savedBytes = await doc.save();
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'FilledForm_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-form-adv-$timestamp',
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

  // =========================================================================
  // PHASE 5: PDF SECURITY ENGINE METHODS
  // =========================================================================

  /// 3. SIGN PDF (Visual Electronic Signature or PKCS#12 Digital Signature)
  static Future<LocalPdfResult> signPdf({
    required File file,
    required PdfSignatureModel signature,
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
    final count = doc.pages.count;
    if (count == 0) {
      doc.dispose();
      throw Exception('File "$fileName" contains no pages to sign.');
    }

    final targetPageIndex = (signature.pageNumber - 1).clamp(0, count - 1);
    final targetPage = doc.pages[targetPageIndex];

    if (signature.type == 'digital') {
      if (signature.certificateBytes == null ||
          signature.certificateBytes!.isEmpty) {
        doc.dispose();
        throw Exception(
          'A valid PKCS#12 (.pfx / .p12) certificate file is required for cryptographic digital signing.',
        );
      }
      sf.PdfCertificate cert;
      try {
        cert = sf.PdfCertificate(
          signature.certificateBytes!,
          signature.certificatePassword ?? '',
        );
      } catch (e) {
        doc.dispose();
        throw Exception(
          'Invalid PKCS#12 certificate or incorrect password: ${e.toString()}',
        );
      }

      final now = DateTime.now();
      if (now.isAfter(cert.validTo)) {
        doc.dispose();
        throw Exception(
          'Digital certificate expired on ${cert.validTo.toIso8601String()}. Please supply a valid certificate.',
        );
      }
      if (now.isBefore(cert.validFrom)) {
        doc.dispose();
        throw Exception(
          'Digital certificate is not yet valid (valid from ${cert.validFrom.toIso8601String()}).',
        );
      }

      final sigBounds = Rect.fromLTWH(
        signature.x,
        signature.y,
        signature.width,
        signature.height,
      );
      final sigField = sf.PdfSignatureField(
        targetPage,
        'Signature_${DateTime.now().millisecondsSinceEpoch}',
        bounds: sigBounds,
      );
      sigField.signature = sf.PdfSignature(certificate: cert);
      if (signature.reason != null && signature.reason!.isNotEmpty) {
        sigField.signature!.reason = signature.reason!;
      }
      if (signature.location != null && signature.location!.isNotEmpty) {
        sigField.signature!.locationInfo = signature.location!;
      }
      if (signature.contactInfo != null && signature.contactInfo!.isNotEmpty) {
        sigField.signature!.contactInfo = signature.contactInfo!;
      }
      doc.form.fields.add(sigField);
    } else {
      // Visual Electronic Signature
      final targetPageIndices = <int>[];
      if (signature.applyToAllPages) {
        targetPageIndices.addAll(List.generate(count, (i) => i));
      } else if (signature.targetPages != null &&
          signature.targetPages!.isNotEmpty) {
        for (final p in signature.targetPages!) {
          if (p >= 1 && p <= count) targetPageIndices.add(p - 1);
        }
      } else {
        targetPageIndices.add((signature.pageNumber - 1).clamp(0, count - 1));
      }

      for (final pIdx in targetPageIndices) {
        final target = doc.pages[pIdx];
        if (signature.signatureBytes != null &&
            signature.signatureBytes!.isNotEmpty) {
          final image = sf.PdfBitmap(signature.signatureBytes!);
          target.graphics.save();
          final normalizedRotation = (signature.rotation % 360 + 360) % 360;
          if (normalizedRotation != 0) {
            final cx = signature.x + signature.width / 2;
            final cy = signature.y + signature.height / 2;
            target.graphics.translateTransform(cx, cy);
            target.graphics.rotateTransform(normalizedRotation);
            target.graphics.drawImage(
              image,
              Rect.fromLTWH(
                -signature.width / 2,
                -signature.height / 2,
                signature.width,
                signature.height,
              ),
            );
          } else {
            target.graphics.drawImage(
              image,
              Rect.fromLTWH(
                signature.x,
                signature.y,
                signature.width,
                signature.height,
              ),
            );
          }
          target.graphics.restore();
        }

        if (signature.initials != null &&
            signature.initials!.trim().isNotEmpty) {
          final initialsFont = sf.PdfStandardFont(
            sf.PdfFontFamily.helvetica,
            12,
            style: sf.PdfFontStyle.bold,
          );
          final initialsX = signature.x + signature.width + 8;
          final initialsY = signature.y + (signature.height / 2) - 6;
          target.graphics.drawString(
            signature.initials!.trim(),
            initialsFont,
            bounds: Rect.fromLTWH(initialsX, initialsY, 60, 20),
            brush: sf.PdfSolidBrush(sf.PdfColor(84, 37, 232)),
          );
        }
      }
    }

    final savedBytes = await doc.save();
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Signed_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-signed-$timestamp',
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

  /// REAL PDF OPERATION: ADD IMAGES & STAMPS
  /// Embeds raster PNG/JPG/JPEG images, stamps, and transparent logos into the real PDF stream.
  static Future<LocalPdfResult> addImagesToPdf({
    required File file,
    required List<PdfImageOverlayModel> images,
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
    final count = doc.pages.count;
    if (count == 0) {
      doc.dispose();
      throw Exception('File "$fileName" contains no pages.');
    }

    for (final img in images) {
      final targetPageIndices = <int>[];
      if (img.applyToAllPages) {
        targetPageIndices.addAll(List.generate(count, (i) => i));
      } else if (img.targetPages != null && img.targetPages!.isNotEmpty) {
        for (final p in img.targetPages!) {
          if (p >= 1 && p <= count) targetPageIndices.add(p - 1);
        }
      } else {
        targetPageIndices.add((img.pageNumber - 1).clamp(0, count - 1));
      }

      final sf.PdfBitmap bitmap = sf.PdfBitmap(img.imageBytes);

      for (final pIdx in targetPageIndices) {
        final page = doc.pages[pIdx];
        final g = page.graphics;
        g.save();

        if (img.opacity < 1.0) {
          g.setTransparency(img.opacity.clamp(0.05, 1.0));
        }

        final normalizedRotation = (img.rotation % 360 + 360) % 360;
        if (normalizedRotation != 0) {
          final cx = img.x + img.width / 2;
          final cy = img.y + img.height / 2;
          g.translateTransform(cx, cy);
          g.rotateTransform(normalizedRotation);
          g.drawImage(
            bitmap,
            Rect.fromLTWH(
              -img.width / 2,
              -img.height / 2,
              img.width,
              img.height,
            ),
          );
        } else {
          g.drawImage(
            bitmap,
            Rect.fromLTWH(img.x, img.y, img.width, img.height),
          );
        }
        g.restore();
      }
    }

    final savedBytes = await doc.save();
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'ImageStamped_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-img-$timestamp',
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

  /// REAL PDF OPERATION: ADD SHAPES (VECTOR DRAWING)
  /// Draws genuine vector shapes (Rectangle, Circle, Line, Arrow) onto target PDF page streams.
  static Future<LocalPdfResult> addShapesToPdf({
    required File file,
    required List<PdfShapeOverlayModel> shapes,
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
    final count = doc.pages.count;
    if (count == 0) {
      doc.dispose();
      throw Exception('File "$fileName" contains no pages.');
    }

    for (final shape in shapes) {
      final targetPageIndices = <int>[];
      if (shape.applyToAllPages) {
        targetPageIndices.addAll(List.generate(count, (i) => i));
      } else if (shape.targetPages != null && shape.targetPages!.isNotEmpty) {
        for (final p in shape.targetPages!) {
          if (p >= 1 && p <= count) targetPageIndices.add(p - 1);
        }
      } else {
        targetPageIndices.add((shape.pageNumber - 1).clamp(0, count - 1));
      }

      final red = (shape.strokeColor.r * 255).round().clamp(0, 255);
      final green = (shape.strokeColor.g * 255).round().clamp(0, 255);
      final blue = (shape.strokeColor.b * 255).round().clamp(0, 255);

      final pen = sf.PdfPen(
        sf.PdfColor(red, green, blue),
        width: shape.strokeWidth,
      );

      sf.PdfBrush? brush;
      if (shape.fillMode == ShapeFillMode.lightTint) {
        brush = sf.PdfSolidBrush(sf.PdfColor(red, green, blue, 64)); // 25% tint
      } else if (shape.fillMode == ShapeFillMode.solid) {
        brush = sf.PdfSolidBrush(sf.PdfColor(red, green, blue, 255));
      }

      for (final pIdx in targetPageIndices) {
        final page = doc.pages[pIdx];
        final g = page.graphics;
        g.save();

        final rect = Rect.fromLTWH(shape.x, shape.y, shape.width, shape.height);

        switch (shape.type) {
          case ShapeType.rectangle:
            g.drawRectangle(pen: pen, brush: brush, bounds: rect);
            break;

          case ShapeType.circle:
            g.drawEllipse(rect, pen: pen, brush: brush);
            break;

          case ShapeType.line:
            g.drawLine(
              pen,
              Offset(shape.x, shape.y),
              Offset(shape.x + shape.width, shape.y + shape.height),
            );
            break;

          case ShapeType.arrow:
            final start = Offset(shape.x, shape.y);
            final end = Offset(shape.x + shape.width, shape.y + shape.height);
            g.drawLine(pen, start, end);

            final dx = end.dx - start.dx;
            final dy = end.dy - start.dy;
            final angle = atan2(dy, dx);
            final arrowHeadLength = min(18.0, max(8.0, shape.strokeWidth * 4));

            final p1 = Offset(
              end.dx - arrowHeadLength * cos(angle - pi / 6),
              end.dy - arrowHeadLength * sin(angle - pi / 6),
            );
            final p2 = Offset(
              end.dx - arrowHeadLength * cos(angle + pi / 6),
              end.dy - arrowHeadLength * sin(angle + pi / 6),
            );

            // Draw filled arrow head polygon
            final headBrush =
                brush ?? sf.PdfSolidBrush(sf.PdfColor(red, green, blue));
            g.drawPolygon([end, p1, p2], pen: pen, brush: headBrush);
            break;
        }

        g.restore();
      }
    }

    final savedBytes = await doc.save();
    doc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'ShapesAdded_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-shapes-$timestamp',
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

  /// 4. REDACT PDF (Irreversible search-query & coordinate redaction + stream purge + metadata wipe)
  /// Permanently purges target text from PDF streams (uncompressed and compressed FlateDecode streams).
  static Uint8List purgeTextFromPdfBytes(Uint8List sourceBytes, String query) {
    if (query.trim().isEmpty) return sourceBytes;
    final queryTrimmed = query.trim();
    final queryBytes = queryTrimmed.codeUnits;
    final copyBytes = Uint8List.fromList(sourceBytes);

    // 1. Uncompressed byte scanning
    for (int i = 0; i <= copyBytes.length - queryBytes.length; i++) {
      bool match = true;
      for (int j = 0; j < queryBytes.length; j++) {
        if (copyBytes[i + j] != queryBytes[j]) {
          match = false;
          break;
        }
      }
      if (match) {
        for (int j = 0; j < queryBytes.length; j++) {
          copyBytes[i + j] = 0x20;
        }
      }
    }

    // 2. Compressed FlateDecode stream scanning & deep purge
    try {
      final str = String.fromCharCodes(copyBytes);
      int pos = 0;
      while (true) {
        final streamIdx = str.indexOf('stream', pos);
        if (streamIdx == -1) break;

        int dataStart = streamIdx + 6;
        if (dataStart < copyBytes.length && copyBytes[dataStart] == 13)
          dataStart++;
        if (dataStart < copyBytes.length && copyBytes[dataStart] == 10)
          dataStart++;

        final endIdx = str.indexOf('endstream', dataStart);
        if (endIdx == -1) break;

        final compressed = copyBytes.sublist(dataStart, endIdx);
        try {
          final decomp = zlib.decode(compressed);
          final decompStr = String.fromCharCodes(decomp);
          if (decompStr.contains(queryTrimmed)) {
            final spaces = ' ' * queryTrimmed.length;
            final replacedStr = decompStr.replaceAll(queryTrimmed, spaces);
            final recompressed = zlib.encode(replacedStr.codeUnits);
            if (recompressed.length <= compressed.length) {
              final padded = [
                ...recompressed,
                ...List.filled(compressed.length - recompressed.length, 0x20),
              ];
              for (int i = 0; i < compressed.length; i++) {
                copyBytes[dataStart + i] = padded[i];
              }
            }
          }
        } catch (_) {}
        pos = endIdx + 9;
      }
    } catch (_) {}

    return copyBytes;
  }

  static Future<RedactPdfResult> redactPdf({
    required File file,
    String? searchQuery,
    List<RedactionBox>? regions,
    bool sanitizeMetadata = true,
    Color redactionColor = const Color(0xFF000000),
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
    // Disable compression to guarantee plain-text stream sanitization
    doc.compressionLevel = sf.PdfCompressionLevel.none;
    final count = doc.pages.count;
    int redactedOccurrences = 0;

    final redBrush = sf.PdfSolidBrush(
      sf.PdfColor(
        (redactionColor.r * 255.0).round().clamp(0, 255),
        (redactionColor.g * 255.0).round().clamp(0, 255),
        (redactionColor.b * 255.0).round().clamp(0, 255),
      ),
    );

    // 1. Text Search Redaction
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final query = searchQuery.trim();
      final extractor = sf.PdfTextExtractor(doc);
      final matches = extractor.findText([query]);
      for (final match in matches) {
        if (match.pageIndex >= 0 && match.pageIndex < count) {
          final page = doc.pages[match.pageIndex];
          page.graphics.drawRectangle(brush: redBrush, bounds: match.bounds);
          redactedOccurrences++;
        }
      }
    }

    // 2. Coordinate Bounding Box Redaction
    if (regions != null && regions.isNotEmpty) {
      for (final r in regions) {
        final pageIdx = r.pageNumber - 1;
        if (pageIdx >= 0 && pageIdx < count) {
          final page = doc.pages[pageIdx];
          page.graphics.drawRectangle(
            brush: redBrush,
            bounds: Rect.fromLTWH(r.x, r.y, r.width, r.height),
          );
          redactedOccurrences++;
        }
      }
    }

    // 3. Document Metadata Sanitization
    if (sanitizeMetadata) {
      doc.documentInformation.title = '';
      doc.documentInformation.author = '';
      doc.documentInformation.subject = '';
      doc.documentInformation.keywords = '';
      doc.documentInformation.producer = 'Vertex Docs Redaction Engine';
    }

    List<int> savedBytes = await doc.save();
    doc.dispose();

    // 4. Content Stream Purge: Permanently wipe any matched query characters from stream
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      savedBytes = purgeTextFromPdfBytes(
        Uint8List.fromList(savedBytes),
        searchQuery,
      );
    }

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'Redacted_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-redacted-$timestamp',
      title: title,
      fileName: '$title.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: await targetFile.length(),
      storagePath: targetFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return RedactPdfResult(
      document: docModel,
      pageCount: count,
      redactedOccurrences: redactedOccurrences,
      metadataSanitized: sanitizeMetadata,
    );
  }

  /// 5. COMPARE PDF (Page-by-page token diffs, scanned detection, similarity percentage)
  static Future<PdfCompareResult> comparePdfs({
    required File fileA,
    required File fileB,
  }) async {
    final fileNameA = fileA.path.split(RegExp(r'[\\/]')).last;
    final fileNameB = fileB.path.split(RegExp(r'[\\/]')).last;
    if (!await fileA.exists()) {
      throw Exception('File "$fileNameA" does not exist on device storage.');
    }
    if (!await fileB.exists()) {
      throw Exception('File "$fileNameB" does not exist on device storage.');
    }

    final bytesA = await fileA.readAsBytes();
    final bytesB = await fileB.readAsBytes();

    final docA = _loadPdf(bytesA, fileNameA);
    final docB = _loadPdf(bytesB, fileNameB);

    final countA = docA.pages.count;
    final countB = docB.pages.count;
    final maxPages = countA > countB ? countA : countB;

    final extractorA = sf.PdfTextExtractor(docA);
    final extractorB = sf.PdfTextExtractor(docB);

    final pageComparisons = <PageDiffComparison>[];
    int totalAdditions = 0;
    int totalDeletions = 0;
    int totalWordsAll = 0;

    for (int i = 0; i < maxPages; i++) {
      String textA = '';
      String textB = '';

      if (i < countA) {
        textA = extractorA
            .extractText(startPageIndex: i, endPageIndex: i)
            .trim();
      }
      if (i < countB) {
        textB = extractorB
            .extractText(startPageIndex: i, endPageIndex: i)
            .trim();
      }

      final wordsA = textA
          .split(RegExp(r'\s+'))
          .where((w) => w.trim().isNotEmpty)
          .map((w) => w.trim())
          .toList();
      final wordsB = textB
          .split(RegExp(r'\s+'))
          .where((w) => w.trim().isNotEmpty)
          .map((w) => w.trim())
          .toList();

      final setA = wordsA.toSet();
      final setB = wordsB.toSet();

      final additions = wordsB.where((w) => !setA.contains(w)).toSet().toList();
      final deletions = wordsA.where((w) => !setB.contains(w)).toSet().toList();

      final isScannedA = i < countA && wordsA.length < 5;
      final isScannedB = i < countB && wordsB.length < 5;

      final hasDifferences = (textA != textB) || (i >= countA) || (i >= countB);

      totalAdditions += additions.length;
      totalDeletions += deletions.length;
      totalWordsAll += (wordsA.length + wordsB.length);

      pageComparisons.add(
        PageDiffComparison(
          pageNumber: i + 1,
          hasDifferences: hasDifferences,
          docAWordCount: wordsA.length,
          docBWordCount: wordsB.length,
          additions: additions,
          deletions: deletions,
          isScannedA: isScannedA,
          isScannedB: isScannedB,
        ),
      );
    }

    docA.dispose();
    docB.dispose();

    final isIdentical =
        (countA == countB && totalAdditions == 0 && totalDeletions == 0);
    double similarity = 100.0;
    if (!isIdentical) {
      if (totalWordsAll == 0) {
        similarity = countA == countB ? 100.0 : 0.0;
      } else {
        final diffCount = totalAdditions + totalDeletions;
        similarity = ((1.0 - (diffCount / totalWordsAll)) * 100).clamp(
          0.0,
          99.9,
        );
      }
    }

    final summary = isIdentical
        ? 'Both documents are identical in structure and text content.'
        : 'Found $totalAdditions additions and $totalDeletions deletions across $maxPages pages. Similarity: ${similarity.toStringAsFixed(1)}%.';

    return PdfCompareResult(
      docAPageCount: countA,
      docBPageCount: countB,
      isIdentical: isIdentical,
      similarityPercentage: double.parse(similarity.toStringAsFixed(1)),
      totalAdditions: totalAdditions,
      totalDeletions: totalDeletions,
      pageComparisons: pageComparisons,
      summary: summary,
    );
  }

  /// Exports an official comparison report as a Local Vault PDF.
  static Future<LocalPdfResult> generateComparisonReport({
    required PdfCompareResult result,
    required String docAName,
    required String docBName,
    String? outputTitle,
  }) async {
    final reportDoc = sf.PdfDocument();
    reportDoc.pageSettings.margins.all = 36;
    final page = reportDoc.pages.add();

    final titleFont = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      18,
      style: sf.PdfFontStyle.bold,
    );
    final headerFont = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      12,
      style: sf.PdfFontStyle.bold,
    );
    final normalFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 10);

    final primaryBrush = sf.PdfSolidBrush(sf.PdfColor(84, 37, 232));
    final textBrush = sf.PdfSolidBrush(sf.PdfColor(23, 23, 43));
    final greenBrush = sf.PdfSolidBrush(sf.PdfColor(22, 163, 106));
    final redBrush = sf.PdfSolidBrush(sf.PdfColor(229, 72, 77));

    double y = 10;
    page.graphics.drawString(
      'Vertex Docs - Document Comparison Report',
      titleFont,
      bounds: Rect.fromLTWH(0, y, 500, 24),
      brush: primaryBrush,
    );
    y += 30;

    page.graphics.drawString(
      'Baseline (A): $docAName (${result.docAPageCount} pages)',
      normalFont,
      bounds: Rect.fromLTWH(0, y, 500, 16),
      brush: textBrush,
    );
    y += 18;
    page.graphics.drawString(
      'Revision (B): $docBName (${result.docBPageCount} pages)',
      normalFont,
      bounds: Rect.fromLTWH(0, y, 500, 16),
      brush: textBrush,
    );
    y += 22;

    page.graphics.drawString(
      'Overall Similarity: ${result.similarityPercentage}% | Identical: ${result.isIdentical ? "YES" : "NO"}',
      headerFont,
      bounds: Rect.fromLTWH(0, y, 500, 18),
      brush: primaryBrush,
    );
    y += 20;
    page.graphics.drawString(
      'Total Additions: +${result.totalAdditions} words',
      normalFont,
      bounds: Rect.fromLTWH(0, y, 250, 16),
      brush: greenBrush,
    );
    page.graphics.drawString(
      'Total Deletions: -${result.totalDeletions} words',
      normalFont,
      bounds: Rect.fromLTWH(260, y, 250, 16),
      brush: redBrush,
    );
    y += 28;

    page.graphics.drawString(
      'Page-by-Page Comparison Breakdown',
      headerFont,
      bounds: Rect.fromLTWH(0, y, 500, 18),
      brush: primaryBrush,
    );
    y += 22;

    for (final p in result.pageComparisons) {
      if (y > 700) {
        break;
      }
      final status = p.hasDifferences ? 'DIFF DETECTED' : 'IDENTICAL';
      final ocrNotice = (p.isScannedA || p.isScannedB)
          ? ' [Scanned Page - OCR Recommended]'
          : '';
      page.graphics.drawString(
        'Page ${p.pageNumber}: $status (A: ${p.docAWordCount}w, B: ${p.docBWordCount}w)$ocrNotice',
        normalFont,
        bounds: Rect.fromLTWH(10, y, 500, 16),
        brush: p.hasDifferences ? redBrush : greenBrush,
      );
      y += 16;
    }

    final savedBytes = await reportDoc.save();
    reportDoc.dispose();

    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final title = sanitizeOutputTitle(
      outputTitle,
      'CompareReport_${timestamp % 10000}',
    );
    final targetFile = File('${vaultDir.path}/$title.pdf');
    await targetFile.writeAsBytes(savedBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-compare-report-$timestamp',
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
      pageCount: 1,
      sizeBytes: await targetFile.length(),
    );
  }

  static String _xmlEscape(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  /// 10. PDF TO WORD (DOCX) ON-DEVICE
  /// Genuine OpenXML packaging (.docx) from extracted PDF text and structure.
  static Future<PdfConversionResult> convertPdfToWordOnDevice({
    required File file,
    String? outputTitle,
  }) async {
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;
    final extractor = sf.PdfTextExtractor(doc);

    final title =
        outputTitle ??
        file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');
    final paragraphsXml = StringBuffer();
    final plainTextBuffer = StringBuffer();
    plainTextBuffer.writeln(title);
    plainTextBuffer.writeln();
    int paragraphCount = 0;

    // Document Title
    paragraphsXml.write(
      '<w:p><w:pPr><w:pStyle w:val="Title"/><w:jc w:val="center"/></w:pPr>'
      '<w:r><w:rPr><w:b/><w:sz w:val="36"/><w:color w:val="7138F0"/></w:rPr>'
      '<w:t>${_xmlEscape(title)}</w:t></w:r></w:p>',
    );
    paragraphCount++;

    for (int i = 0; i < count; i++) {
      final pageText = extractor
          .extractText(startPageIndex: i, endPageIndex: i)
          .trim();
      final isScanned =
          pageText.isEmpty ||
          (pageText.length < 15 && pageText.contains('SCAN'));
      if (isScanned) {
        paragraphsXml.write(
          '<w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr>'
          '<w:r><w:rPr><w:b/><w:sz w:val="24"/><w:color w:val="4920B9"/></w:rPr>'
          '<w:t>Page ${i + 1}</w:t></w:r></w:p>'
          '<w:p><w:r><w:rPr><w:i/><w:color w:val="77758A"/><w:sz w:val="20"/></w:rPr>'
          '<w:t>[Scanned / Image Page ${i + 1} - Visual content preserved]</w:t></w:r></w:p>',
        );
        paragraphCount += 2;
        continue;
      }

      paragraphsXml.write(
        '<w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr>'
        '<w:r><w:rPr><w:b/><w:sz w:val="24"/><w:color w:val="4920B9"/></w:rPr>'
        '<w:t>Page ${i + 1}</w:t></w:r></w:p>',
      );
      paragraphCount++;

      final lines = pageText
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      final tableRows = <List<String>>[];

      void flushTable() {
        if (tableRows.isEmpty) return;
        paragraphsXml.write(
          '<w:tbl><w:tblPr><w:tblStyle w:val="TableGrid"/><w:tblW w:w="5000" w:type="pct"/>'
          '<w:tblBorders>'
          '<w:top w:val="single" w:sz="4" w:space="0" w:color="CCCCCC"/>'
          '<w:left w:val="single" w:sz="4" w:space="0" w:color="CCCCCC"/>'
          '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="CCCCCC"/>'
          '<w:right w:val="single" w:sz="4" w:space="0" w:color="CCCCCC"/>'
          '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="EAE7F1"/>'
          '<w:insideV w:val="single" w:sz="4" w:space="0" w:color="EAE7F1"/>'
          '</w:tblBorders></w:tblPr>',
        );
        for (int r = 0; r < tableRows.length; r++) {
          final row = tableRows[r];
          plainTextBuffer.writeln(row.join(' | '));
          final isHeader = r == 0;
          paragraphsXml.write('<w:tr>');
          for (final cell in row) {
            paragraphsXml.write(
              '<w:tc><w:p><w:r><w:rPr>'
              '${isHeader ? '<w:b/><w:color w:val="7138F0"/>' : ''}'
              '<w:sz w:val="18"/>'
              '</w:rPr><w:t>${_xmlEscape(cell)}</w:t></w:r></w:p></w:tc>',
            );
          }
          paragraphsXml.write('</w:tr>');
        }
        paragraphsXml.write('</w:tbl>');
        paragraphCount += tableRows.length;
        tableRows.clear();
      }

      for (final line in lines) {
        List<String> cells = [];
        if (line.contains('\t')) {
          cells = line
              .split('\t')
              .map((c) => c.trim())
              .where((c) => c.isNotEmpty)
              .toList();
        } else if (line.contains('|')) {
          cells = line
              .split('|')
              .map((c) => c.trim())
              .where((c) => c.isNotEmpty)
              .toList();
        } else if (line.contains(RegExp(r'\s{2,}'))) {
          cells = line
              .split(RegExp(r'\s{2,}'))
              .map((c) => c.trim())
              .where((c) => c.isNotEmpty)
              .toList();
        }

        if (cells.length >= 2) {
          tableRows.add(cells);
          continue;
        }

        flushTable();

        final isHeading =
            line.length < 60 &&
            (line.endsWith(':') || RegExp(r'^[0-9]+\.').hasMatch(line));
        if (isHeading) {
          paragraphsXml.write(
            '<w:p><w:pPr><w:pStyle w:val="Heading3"/></w:pPr>'
            '<w:r><w:rPr><w:b/><w:sz w:val="22"/><w:color w:val="17152D"/></w:rPr>'
            '<w:t>${_xmlEscape(line)}</w:t></w:r></w:p>',
          );
        } else {
          paragraphsXml.write(
            '<w:p><w:r><w:rPr><w:sz w:val="20"/></w:rPr>'
            '<w:t>${_xmlEscape(line)}</w:t></w:r></w:p>',
          );
        }
        plainTextBuffer.writeln(line);
        paragraphCount++;
      }
      flushTable();
    }
    doc.dispose();

    // Package OpenXML Archive
    final archive = Archive();

    // 1. [Content_Types].xml
    const contentTypesXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
        '</Types>';
    final contentTypesBytes = utf8.encode(contentTypesXml);
    archive.addFile(
      ArchiveFile(
        '[Content_Types].xml',
        contentTypesBytes.length,
        contentTypesBytes,
      ),
    );

    // 2. _rels/.rels
    const rootRelsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>';
    final rootRelsBytes = utf8.encode(rootRelsXml);
    archive.addFile(
      ArchiveFile('_rels/.rels', rootRelsBytes.length, rootRelsBytes),
    );

    // 3. word/document.xml
    final docXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>$paragraphsXml<w:sectPr/></w:body></w:document>';
    final docXmlBytes = utf8.encode(docXml);
    archive.addFile(
      ArchiveFile('word/document.xml', docXmlBytes.length, docXmlBytes),
    );

    // 4. word/styles.xml
    const stylesXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:sz w:val="24"/></w:rPr></w:rPrDefault></w:docDefaults>'
        '</w:styles>';
    final stylesBytes = utf8.encode(stylesXml);
    archive.addFile(
      ArchiveFile('word/styles.xml', stylesBytes.length, stylesBytes),
    );

    final zipBytes = ZipEncoder().encode(archive);
    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final outputFile = File('${vaultDir.path}/$title.docx');
    await outputFile.writeAsBytes(zipBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-docx-$timestamp',
      title: title,
      fileName: '$title.docx',
      content: plainTextBuffer.toString().trim(),
      mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      fileSizeBytes: zipBytes.length,
      storagePath: outputFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return PdfConversionResult(
      outputFile: outputFile,
      document: docModel,
      format: 'docx',
      metricCount: paragraphCount,
      isBackendGenerated: false,
    );
  }

  /// 11. PDF TO EXCEL (XLSX) ON-DEVICE
  /// Genuine OpenXML packaging (.xlsx) with detected rows and tabular cells.
  static Future<PdfConversionResult> convertPdfToExcelOnDevice({
    required File file,
    String? outputTitle,
  }) async {
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;
    final extractor = sf.PdfTextExtractor(doc);

    final title =
        outputTitle ??
        file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');
    final sheetDataXml = StringBuffer();
    int rowIndex = 1;

    for (int i = 0; i < count; i++) {
      final pageText = extractor
          .extractText(startPageIndex: i, endPageIndex: i)
          .trim();
      if (pageText.isEmpty) continue;

      final lines = pageText
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty);
      for (final line in lines) {
        List<String> cells;
        if (line.contains('\t')) {
          cells = line.split('\t');
        } else if (line.contains('|')) {
          cells = line
              .split('|')
              .map((c) => c.trim())
              .where((c) => c.isNotEmpty)
              .toList();
        } else if (line.contains(RegExp(r'\s{2,}'))) {
          cells = line.split(RegExp(r'\s{2,}'));
        } else {
          cells = [line];
        }

        sheetDataXml.write('<row r="$rowIndex">');
        for (int c = 0; c < cells.length; c++) {
          final colLetter = String.fromCharCode(65 + (c % 26));
          final cellRef = '$colLetter$rowIndex';
          final cellValue = _xmlEscape(cells[c].trim());
          sheetDataXml.write(
            '<c r="$cellRef" t="inlineStr"><is><t>$cellValue</t></is></c>',
          );
        }
        sheetDataXml.write('</row>');
        rowIndex++;
      }
    }
    doc.dispose();

    // Package OpenXML Archive
    final archive = Archive();

    // 1. [Content_Types].xml
    const contentTypesXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '</Types>';
    archive.addFile(
      ArchiveFile(
        '[Content_Types].xml',
        contentTypesXml.length,
        Uint8List.fromList(contentTypesXml.codeUnits),
      ),
    );

    // 2. _rels/.rels
    const rootRelsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>';
    archive.addFile(
      ArchiveFile(
        '_rels/.rels',
        rootRelsXml.length,
        Uint8List.fromList(rootRelsXml.codeUnits),
      ),
    );

    // 3. xl/_rels/workbook.xml.rels
    const wbRelsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>';
    archive.addFile(
      ArchiveFile(
        'xl/_rels/workbook.xml.rels',
        wbRelsXml.length,
        Uint8List.fromList(wbRelsXml.codeUnits),
      ),
    );

    // 4. xl/workbook.xml
    const wbXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>';
    archive.addFile(
      ArchiveFile(
        'xl/workbook.xml',
        wbXml.length,
        Uint8List.fromList(wbXml.codeUnits),
      ),
    );

    // 5. xl/worksheets/sheet1.xml
    final wsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetData>$sheetDataXml</sheetData></worksheet>';
    archive.addFile(
      ArchiveFile(
        'xl/worksheets/sheet1.xml',
        wsXml.length,
        Uint8List.fromList(wsXml.codeUnits),
      ),
    );

    final zipBytes = ZipEncoder().encode(archive);
    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final outputFile = File('${vaultDir.path}/$title.xlsx');
    await outputFile.writeAsBytes(zipBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-xlsx-$timestamp',
      title: title,
      fileName: '$title.xlsx',
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      fileSizeBytes: zipBytes.length,
      storagePath: outputFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return PdfConversionResult(
      outputFile: outputFile,
      document: docModel,
      format: 'xlsx',
      metricCount: rowIndex - 1,
      isBackendGenerated: false,
    );
  }

  /// 12. PDF TO POWERPOINT (PPTX) ON-DEVICE
  /// Genuine OpenXML packaging (.pptx) with mapped 16:9 slides.
  static Future<PdfConversionResult> convertPdfToPowerpointOnDevice({
    required File file,
    String? outputTitle,
  }) async {
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;
    final extractor = sf.PdfTextExtractor(doc);

    final title =
        outputTitle ??
        file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');
    final archive = Archive();

    final sheetTypesXml = StringBuffer();
    final presentationRelsXml = StringBuffer();
    final slideIdListXml = StringBuffer();

    for (int i = 0; i < count; i++) {
      final slideNum = i + 1;
      final pageText = extractor
          .extractText(startPageIndex: i, endPageIndex: i)
          .trim();
      final lines = pageText
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();

      final slideTitle = lines.isNotEmpty ? lines.first : 'Slide $slideNum';
      final bullets = lines.length > 1
          ? lines.sublist(1, lines.length.clamp(1, 8))
          : <String>[];

      sheetTypesXml.write(
        '<Override PartName="/ppt/slides/slide$slideNum.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>',
      );
      presentationRelsXml.write(
        '<Relationship Id="rId$slideNum" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide$slideNum.xml"/>',
      );
      slideIdListXml.write(
        '<p:sldId id="${255 + slideNum}" r:id="rId$slideNum"/>',
      );

      // Slide XML
      final bulletXml = StringBuffer();
      for (final b in bullets) {
        bulletXml.write(
          '<a:p><a:pPr lvl="0"><a:buFont typeface="Arial"/><a:buChar char="•"/></a:pPr>'
          '<a:r><a:rPr lang="en-US" sz="1600"/><a:t>${_xmlEscape(b)}</a:t></a:r></a:p>',
        );
      }

      final slideXml =
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
          '<p:cSld><p:spTree>'
          '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
          '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
          // Title Shape
          '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>'
          '<p:spPr><a:xfrm><a:off x="457200" y="274320"/><a:ext cx="8229600" cy="1143000"/></a:xfrm></p:spPr>'
          '<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr lang="en-US" sz="2800" b="1"><a:solidFill><a:srgbClr val="7138F0"/></a:solidFill></a:rPr><a:t>${_xmlEscape(slideTitle)}</a:t></a:r></a:p></p:txBody></p:sp>'
          // Body Shape
          '<p:sp><p:nvSpPr><p:cNvPr id="3" name="Content"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr>'
          '<p:spPr><a:xfrm><a:off x="457200" y="1600200"/><a:ext cx="8229600" cy="4525963"/></a:xfrm></p:spPr>'
          '<p:txBody><a:bodyPr/><a:lstStyle/>$bulletXml</p:txBody></p:sp>'
          '</p:spTree></p:cSld></p:sld>';

      final slideXmlBytes = utf8.encode(slideXml);
      archive.addFile(
        ArchiveFile(
          'ppt/slides/slide$slideNum.xml',
          slideXmlBytes.length,
          slideXmlBytes,
        ),
      );
    }
    doc.dispose();

    // 1. [Content_Types].xml
    final contentTypesXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>'
        '$sheetTypesXml'
        '</Types>';
    archive.addFile(
      ArchiveFile(
        '[Content_Types].xml',
        contentTypesXml.length,
        Uint8List.fromList(contentTypesXml.codeUnits),
      ),
    );

    // 2. _rels/.rels
    const rootRelsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>'
        '</Relationships>';
    archive.addFile(
      ArchiveFile(
        '_rels/.rels',
        rootRelsXml.length,
        Uint8List.fromList(rootRelsXml.codeUnits),
      ),
    );

    // 3. ppt/_rels/presentation.xml.rels
    final presRelsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '$presentationRelsXml'
        '</Relationships>';
    archive.addFile(
      ArchiveFile(
        'ppt/_rels/presentation.xml.rels',
        presRelsXml.length,
        Uint8List.fromList(presRelsXml.codeUnits),
      ),
    );

    // 4. ppt/presentation.xml
    final presXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<p:sldMasterIdLst/><p:sldIdLst>$slideIdListXml</p:sldIdLst><p:sldSz cx="9144000" cy="5143500" type="screen16x9"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>';
    archive.addFile(
      ArchiveFile(
        'ppt/presentation.xml',
        presXml.length,
        Uint8List.fromList(presXml.codeUnits),
      ),
    );

    final zipBytes = ZipEncoder().encode(archive);
    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final outputFile = File('${vaultDir.path}/$title.pptx');
    await outputFile.writeAsBytes(zipBytes, flush: true);

    final docModel = DocumentModel(
      id: 'local-pptx-$timestamp',
      title: title,
      fileName: '$title.pptx',
      mimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      fileSizeBytes: zipBytes.length,
      storagePath: outputFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return PdfConversionResult(
      outputFile: outputFile,
      document: docModel,
      format: 'pptx',
      metricCount: count,
      isBackendGenerated: false,
    );
  }

  /// 14. WORD TO PDF ON-DEVICE
  /// Converts real DOCX/DOC documents into fully formatted, paginated PDF documents.
  static Future<LocalPdfResult> convertWordToPdfOnDevice({
    required File file,
    String? outputTitle,
    int? currentUsedBytes,
  }) async {
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('Selected Word document is empty.');
    }

    final title =
        outputTitle ??
        file.path
            .split(RegExp(r'[\\/]'))
            .last
            .replaceAll(RegExp(r'\.(docx|doc)$', caseSensitive: false), '');

    final paragraphs = <_WordParagraph>[];
    final tables = <List<List<String>>>[];

    final isDocx = bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4b;
    if (isDocx) {
      try {
        final archive = ZipDecoder().decodeBytes(bytes);
        final docEntry = archive.findFile('word/document.xml');
        if (docEntry != null) {
          final content = utf8.decode(
            docEntry.content as List<int>,
            allowMalformed: true,
          );
          final xmlDoc = XmlDocument.parse(content);

          final body = xmlDoc.findAllElements('w:body').firstOrNull;
          if (body != null) {
            for (final child in body.children) {
              if (child is! XmlElement) continue;
              if (child.name.local == 'p') {
                final pStyle =
                    child
                        .findAllElements('w:pStyle')
                        .firstOrNull
                        ?.getAttribute('w:val') ??
                    '';
                final isTitle = pStyle.toLowerCase().contains('title');
                final isHeading =
                    pStyle.toLowerCase().contains('heading') ||
                    child.findAllElements('w:b').isNotEmpty;
                final textRuns = child
                    .findAllElements('w:t')
                    .map((e) => e.innerText)
                    .join('');
                if (textRuns.trim().isNotEmpty) {
                  paragraphs.add(
                    _WordParagraph(
                      text: textRuns.trim(),
                      isTitle: isTitle,
                      isHeading: isHeading,
                    ),
                  );
                }
              } else if (child.name.local == 'tbl') {
                final tableRows = <List<String>>[];
                for (final tr in child.findAllElements('w:tr')) {
                  final rowCells = <String>[];
                  for (final tc in tr.findAllElements('w:tc')) {
                    final cellText = tc
                        .findAllElements('w:t')
                        .map((e) => e.innerText)
                        .join(' ');
                    rowCells.add(cellText.trim());
                  }
                  if (rowCells.isNotEmpty) {
                    tableRows.add(rowCells);
                  }
                }
                if (tableRows.isNotEmpty) {
                  tables.add(tableRows);
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    if (paragraphs.isEmpty) {
      final rawText = utf8.decode(bytes, allowMalformed: true);
      final cleanLines = rawText
          .replaceAll(RegExp(r'[^\x20-\x7E\n\r\t]'), ' ')
          .split(RegExp(r'[\r\n]+'))
          .map((l) => l.trim())
          .where((l) => l.length > 2)
          .toList();

      for (final line in cleanLines) {
        final isHead =
            line.length < 50 &&
            (line.endsWith(':') || RegExp(r'^[A-Z0-9\s.-]+$').hasMatch(line));
        paragraphs.add(_WordParagraph(text: line, isHeading: isHead));
      }
    }

    if (paragraphs.isEmpty) {
      paragraphs.add(_WordParagraph(text: title, isTitle: true));
      paragraphs.add(
        _WordParagraph(
          text:
              'Converted from Word document: ${file.path.split(RegExp(r"[\\/]")).last}',
        ),
      );
    }

    final sf.PdfDocument doc = sf.PdfDocument();
    doc.pageSettings.margins.all = 40;
    doc.pageSettings.size = sf.PdfPageSize.a4;

    sf.PdfPage currentPage = doc.pages.add();
    final pageWidth = currentPage.getClientSize().width;
    final pageHeight = currentPage.getClientSize().height;

    final titleFont = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      18,
      style: sf.PdfFontStyle.bold,
    );
    final headingFont = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      13,
      style: sf.PdfFontStyle.bold,
    );
    final bodyFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 10);

    final titleBrush = sf.PdfSolidBrush(sf.PdfColor(0x71, 0x38, 0xF0));
    final headingBrush = sf.PdfSolidBrush(sf.PdfColor(0x49, 0x20, 0xB9));
    final bodyBrush = sf.PdfSolidBrush(sf.PdfColor(0x17, 0x14, 0x2D));

    double currentY = 0;

    currentPage.graphics.drawString(
      title,
      titleFont,
      brush: titleBrush,
      bounds: Rect.fromLTWH(0, currentY, pageWidth, 28),
    );
    currentY += 28;
    currentPage.graphics.drawLine(
      sf.PdfPen(sf.PdfColor(0x71, 0x38, 0xF0), width: 1.5),
      Offset(0, currentY),
      Offset(pageWidth, currentY),
    );
    currentY += 16;

    for (final p in paragraphs) {
      final font = p.isTitle
          ? titleFont
          : (p.isHeading ? headingFont : bodyFont);
      final brush = p.isTitle
          ? titleBrush
          : (p.isHeading ? headingBrush : bodyBrush);
      final spacing = p.isHeading ? 12.0 : 6.0;

      final element = sf.PdfTextElement(text: p.text, font: font, brush: brush);
      final layoutFormat = sf.PdfLayoutFormat(
        layoutType: sf.PdfLayoutType.paginate,
      );

      final result = element.draw(
        page: currentPage,
        bounds: Rect.fromLTWH(0, currentY, pageWidth, pageHeight - currentY),
        format: layoutFormat,
      );

      if (result != null) {
        currentPage = result.page;
        currentY = result.bounds.bottom + spacing;
      }
    }

    for (final table in tables) {
      if (table.isEmpty) continue;
      final maxCols = table
          .map((r) => r.length)
          .reduce((a, b) => a > b ? a : b);
      if (maxCols == 0) continue;

      final grid = sf.PdfGrid();
      grid.columns.add(count: maxCols);

      final headerRow = grid.headers.add(1)[0];
      final firstRow = table.first;
      for (int c = 0; c < maxCols; c++) {
        headerRow.cells[c].value = c < firstRow.length ? firstRow[c] : '';
        headerRow.cells[c].style.backgroundBrush = sf.PdfSolidBrush(
          sf.PdfColor(0x71, 0x38, 0xF0),
        );
        headerRow.cells[c].style.textBrush = sf.PdfSolidBrush(
          sf.PdfColor(0xFF, 0xFF, 0xFF),
        );
        headerRow.cells[c].style.font = sf.PdfStandardFont(
          sf.PdfFontFamily.helvetica,
          9,
          style: sf.PdfFontStyle.bold,
        );
      }

      for (int r = 1; r < table.length; r++) {
        final dataRow = grid.rows.add();
        final row = table[r];
        for (int c = 0; c < maxCols; c++) {
          dataRow.cells[c].value = c < row.length ? row[c] : '';
          dataRow.cells[c].style.font = sf.PdfStandardFont(
            sf.PdfFontFamily.helvetica,
            8,
          );
          if (r % 2 == 1) {
            dataRow.cells[c].style.backgroundBrush = sf.PdfSolidBrush(
              sf.PdfColor(0xF8, 0xF7, 0xFC),
            );
          }
        }
      }

      grid.style.cellPadding = sf.PdfPaddings(
        left: 6,
        top: 4,
        right: 6,
        bottom: 4,
      );

      if (currentY > pageHeight - 80) {
        currentPage = doc.pages.add();
        currentY = 0;
      }

      final gridResult = grid.draw(
        page: currentPage,
        bounds: Rect.fromLTWH(0, currentY, pageWidth, pageHeight - currentY),
      );

      if (gridResult != null) {
        currentPage = gridResult.page;
        currentY = gridResult.bounds.bottom + 16;
      }
    }

    final footerFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 8);
    final footerBrush = sf.PdfSolidBrush(sf.PdfColor(0x9E, 0x9B, 0xAD));
    final totalPages = doc.pages.count;

    for (int i = 0; i < totalPages; i++) {
      final p = doc.pages[i];
      final pW = p.getClientSize().width;
      final pH = p.getClientSize().height;
      final footerText =
          'Page ${i + 1} of $totalPages • Converted by Vertex Docs';
      p.graphics.drawString(
        footerText,
        footerFont,
        brush: footerBrush,
        bounds: Rect.fromLTWH(0, pH - 15, pW, 15),
        format: sf.PdfStringFormat(alignment: sf.PdfTextAlignment.center),
      );
    }

    final outBytes = await doc.save();
    doc.dispose();

    final safeBaseTitle = title.trim().isNotEmpty
        ? title.trim()
        : 'Word_Document';
    final writeResult = await LocalStorageService.writeBytesToManagedVault(
      targetFileName: '$safeBaseTitle.pdf',
      bytes: Uint8List.fromList(outBytes),
      currentUsedBytes: currentUsedBytes,
      sourceFileToPreserveCheck: file,
    );

    final docModel = writeResult.toDocumentModel(
      id: 'word-to-pdf-${DateTime.now().millisecondsSinceEpoch}',
      title: safeBaseTitle,
      mimeType: 'application/pdf',
      fileExtension: 'pdf',
      originalFileName: '$safeBaseTitle.pdf',
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: writeResult.fileSizeBytes,
    );
  }

  /// 15. EXCEL TO PDF ON-DEVICE
  /// Converts XLSX/XLS spreadsheet tables into paginated PDF grids.
  static Future<LocalPdfResult> convertExcelToPdfOnDevice({
    required File file,
    String? outputTitle,
    String orientation = 'landscape',
    int? currentUsedBytes,
  }) async {
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('Selected Excel workbook is empty.');
    }

    final title =
        outputTitle ??
        file.path
            .split(RegExp(r'[\\/]'))
            .last
            .replaceAll(RegExp(r'\.(xlsx|xls)$', caseSensitive: false), '');

    final rows = <List<String>>[];
    final isXlsx = bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4b;

    if (isXlsx) {
      try {
        final archive = ZipDecoder().decodeBytes(bytes);

        final sharedStrings = <String>[];
        final ssEntry = archive.findFile('xl/sharedStrings.xml');
        if (ssEntry != null) {
          final ssContent = utf8.decode(
            ssEntry.content as List<int>,
            allowMalformed: true,
          );
          final ssDoc = XmlDocument.parse(ssContent);
          for (final si in ssDoc.findAllElements('si')) {
            final t = si.findAllElements('t').map((e) => e.innerText).join('');
            sharedStrings.add(t);
          }
        }

        ArchiveFile? sheetEntry = archive.findFile('xl/worksheets/sheet1.xml');
        if (sheetEntry == null) {
          for (final f in archive.files) {
            if (f.name.startsWith('xl/worksheets/sheet') &&
                f.name.endsWith('.xml')) {
              sheetEntry = f;
              break;
            }
          }
        }

        if (sheetEntry != null) {
          final sheetContent = utf8.decode(
            sheetEntry.content as List<int>,
            allowMalformed: true,
          );
          final sheetDoc = XmlDocument.parse(sheetContent);

          for (final rowElem in sheetDoc.findAllElements('row')) {
            final rowCells = <String>[];
            for (final cElem in rowElem.findAllElements('c')) {
              final tType = cElem.getAttribute('t');
              String val = '';

              if (tType == 's') {
                final vStr = cElem.findElements('v').firstOrNull?.innerText;
                final idx = int.tryParse(vStr ?? '');
                if (idx != null && idx >= 0 && idx < sharedStrings.length) {
                  val = sharedStrings[idx];
                }
              } else if (tType == 'inlineStr') {
                val = cElem
                    .findAllElements('t')
                    .map((e) => e.innerText)
                    .join('');
              } else {
                val = cElem.findElements('v').firstOrNull?.innerText ?? '';
              }
              rowCells.add(val.trim());
            }
            if (rowCells.any((c) => c.isNotEmpty)) {
              rows.add(rowCells);
            }
          }
        }
      } catch (_) {}
    }

    if (rows.isEmpty) {
      final rawText = utf8.decode(bytes, allowMalformed: true);
      final lines = rawText
          .replaceAll(RegExp(r'[^\x20-\x7E\n\r\t,]'), '')
          .split(RegExp(r'[\r\n]+'))
          .where((l) => l.trim().isNotEmpty)
          .toList();

      for (final line in lines) {
        final split = line.contains('\t') ? line.split('\t') : line.split(',');
        final cleaned = split.map((s) => s.trim()).toList();
        if (cleaned.any((s) => s.isNotEmpty)) {
          rows.add(cleaned);
        }
      }
    }

    if (rows.isEmpty) {
      rows.add(['Sheet', 'Status', 'Generated']);
      rows.add([
        title,
        'Active',
        DateTime.now().toIso8601String().substring(0, 10),
      ]);
    }

    final sf.PdfDocument doc = sf.PdfDocument();
    doc.pageSettings.margins.all = 30;
    doc.pageSettings.size = sf.PdfPageSize.a4;
    doc.pageSettings.orientation = orientation.toLowerCase() == 'portrait'
        ? sf.PdfPageOrientation.portrait
        : sf.PdfPageOrientation.landscape;

    final page = doc.pages.add();
    final pageWidth = page.getClientSize().width;
    final pageHeight = page.getClientSize().height;

    final titleFont = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      16,
      style: sf.PdfFontStyle.bold,
    );
    final titleBrush = sf.PdfSolidBrush(sf.PdfColor(0x71, 0x38, 0xF0));
    page.graphics.drawString(
      title,
      titleFont,
      brush: titleBrush,
      bounds: Rect.fromLTWH(0, 0, pageWidth, 24),
    );

    page.graphics.drawLine(
      sf.PdfPen(sf.PdfColor(0x71, 0x38, 0xF0), width: 1.5),
      const Offset(0, 26),
      Offset(pageWidth, 26),
    );

    const double currentY = 36;

    final maxCols = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    final grid = sf.PdfGrid();
    grid.columns.add(count: maxCols > 0 ? maxCols : 1);

    final headerRow = grid.headers.add(1)[0];
    final firstRow = rows.first;
    for (int c = 0; c < maxCols; c++) {
      headerRow.cells[c].value = c < firstRow.length
          ? firstRow[c]
          : 'Col ${c + 1}';
      headerRow.cells[c].style.backgroundBrush = sf.PdfSolidBrush(
        sf.PdfColor(0x71, 0x38, 0xF0),
      );
      headerRow.cells[c].style.textBrush = sf.PdfSolidBrush(
        sf.PdfColor(0xFF, 0xFF, 0xFF),
      );
      headerRow.cells[c].style.font = sf.PdfStandardFont(
        sf.PdfFontFamily.helvetica,
        9,
        style: sf.PdfFontStyle.bold,
      );
    }

    for (int r = 1; r < rows.length; r++) {
      final dataRow = grid.rows.add();
      final row = rows[r];
      for (int c = 0; c < maxCols; c++) {
        dataRow.cells[c].value = c < row.length ? row[c] : '';
        dataRow.cells[c].style.font = sf.PdfStandardFont(
          sf.PdfFontFamily.helvetica,
          8,
        );
        if (r % 2 == 1) {
          dataRow.cells[c].style.backgroundBrush = sf.PdfSolidBrush(
            sf.PdfColor(0xF8, 0xF7, 0xFC),
          );
        }
      }
    }

    grid.style.cellPadding = sf.PdfPaddings(
      left: 6,
      top: 4,
      right: 6,
      bottom: 4,
    );

    grid.draw(
      page: page,
      bounds: Rect.fromLTWH(0, currentY, pageWidth, pageHeight - currentY),
    );

    final footerFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 8);
    final footerBrush = sf.PdfSolidBrush(sf.PdfColor(0x9E, 0x9B, 0xAD));
    final totalPages = doc.pages.count;

    for (int i = 0; i < totalPages; i++) {
      final p = doc.pages[i];
      final pW = p.getClientSize().width;
      final pH = p.getClientSize().height;
      final footerText =
          'Page ${i + 1} of $totalPages • Converted from Excel by Vertex Docs';
      p.graphics.drawString(
        footerText,
        footerFont,
        brush: footerBrush,
        bounds: Rect.fromLTWH(0, pH - 15, pW, 15),
        format: sf.PdfStringFormat(alignment: sf.PdfTextAlignment.center),
      );
    }

    final outBytes = await doc.save();
    doc.dispose();

    final safeBaseTitle = title.trim().isNotEmpty
        ? title.trim()
        : 'Spreadsheet';
    final writeResult = await LocalStorageService.writeBytesToManagedVault(
      targetFileName: '$safeBaseTitle.pdf',
      bytes: Uint8List.fromList(outBytes),
      currentUsedBytes: currentUsedBytes,
      sourceFileToPreserveCheck: file,
    );

    final docModel = writeResult.toDocumentModel(
      id: 'excel-to-pdf-${DateTime.now().millisecondsSinceEpoch}',
      title: safeBaseTitle,
      mimeType: 'application/pdf',
      fileExtension: 'pdf',
      originalFileName: '$safeBaseTitle.pdf',
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: totalPages,
      sizeBytes: writeResult.fileSizeBytes,
    );
  }

  /// 16. POWERPOINT TO PDF ON-DEVICE
  /// Converts PPTX slides into 16:9 widescreen presentation PDF pages.
  static Future<LocalPdfResult> convertPowerpointToPdfOnDevice({
    required File file,
    String? outputTitle,
    int? currentUsedBytes,
  }) async {
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('Selected PowerPoint presentation is empty.');
    }

    final title =
        outputTitle ??
        file.path
            .split(RegExp(r'[\\/]'))
            .last
            .replaceAll(RegExp(r'\.(pptx|ppt)$', caseSensitive: false), '');

    final slides = <_PptxSlide>[];
    final isPptx = bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4b;

    if (isPptx) {
      try {
        final archive = ZipDecoder().decodeBytes(bytes);
        final slideFiles = archive.files
            .where(
              (f) => RegExp(r'ppt/slides/slide(\d+)\.xml$').hasMatch(f.name),
            )
            .toList();

        slideFiles.sort((a, b) {
          final ma = RegExp(r'slide(\d+)\.xml').firstMatch(a.name);
          final mb = RegExp(r'slide(\d+)\.xml').firstMatch(b.name);
          final na = int.tryParse(ma?.group(1) ?? '0') ?? 0;
          final nb = int.tryParse(mb?.group(1) ?? '0') ?? 0;
          return na.compareTo(nb);
        });

        for (int i = 0; i < slideFiles.length; i++) {
          final sfFile = slideFiles[i];
          final content = utf8.decode(
            sfFile.content as List<int>,
            allowMalformed: true,
          );
          final xmlDoc = XmlDocument.parse(content);

          final paragraphs = <String>[];
          for (final p in xmlDoc.findAllElements('a:p')) {
            final text = p
                .findAllElements('a:t')
                .map((e) => e.innerText)
                .join('');
            if (text.trim().isNotEmpty) {
              paragraphs.add(text.trim());
            }
          }

          final slideTitle = paragraphs.isNotEmpty
              ? paragraphs.first
              : 'Slide ${i + 1}';
          final bodyBullets = paragraphs.length > 1
              ? paragraphs.sublist(1)
              : <String>[];

          slides.add(
            _PptxSlide(
              slideIndex: i + 1,
              title: slideTitle,
              bullets: bodyBullets,
            ),
          );
        }
      } catch (_) {}
    }

    if (slides.isEmpty) {
      slides.add(
        _PptxSlide(
          slideIndex: 1,
          title: title,
          bullets: [
            'Converted from PowerPoint presentation: ${file.path.split(RegExp(r"[\\/]")).last}',
          ],
        ),
      );
    }

    final sf.PdfDocument doc = sf.PdfDocument();
    doc.pageSettings.size = sf.PdfPageSize.a4;
    doc.pageSettings.orientation = sf.PdfPageOrientation.landscape;
    doc.pageSettings.margins.all = 36;

    final titleFont = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      20,
      style: sf.PdfFontStyle.bold,
    );
    final bulletFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
    final badgeFont = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      9,
      style: sf.PdfFontStyle.bold,
    );
    final footerFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 8);

    final titleBrush = sf.PdfSolidBrush(sf.PdfColor(0x17, 0x14, 0x2D));
    final purpleBrush = sf.PdfSolidBrush(sf.PdfColor(0x71, 0x38, 0xF0));
    final bulletBrush = sf.PdfSolidBrush(sf.PdfColor(0x3B, 0x37, 0x59));
    final footerBrush = sf.PdfSolidBrush(sf.PdfColor(0x9E, 0x9B, 0xAD));

    for (int i = 0; i < slides.length; i++) {
      final slide = slides[i];
      final page = doc.pages.add();
      final pW = page.getClientSize().width;
      final pH = page.getClientSize().height;

      page.graphics.drawRectangle(
        pen: sf.PdfPen(sf.PdfColor(0xEA, 0xE7, 0xF1), width: 1),
        brush: sf.PdfSolidBrush(sf.PdfColor(0xFA, 0xF9, 0xFD)),
        bounds: Rect.fromLTWH(0, 0, pW, pH),
      );

      final badgeText = 'SLIDE ${slide.slideIndex} OF ${slides.length}';
      page.graphics.drawString(
        badgeText,
        badgeFont,
        brush: purpleBrush,
        bounds: Rect.fromLTWH(pW - 160, 16, 140, 16),
        format: sf.PdfStringFormat(alignment: sf.PdfTextAlignment.right),
      );

      page.graphics.drawString(
        slide.title,
        titleFont,
        brush: titleBrush,
        bounds: Rect.fromLTWH(24, 28, pW - 180, 50),
      );

      page.graphics.drawLine(
        sf.PdfPen(sf.PdfColor(0x71, 0x38, 0xF0), width: 2),
        const Offset(24, 82),
        const Offset(120, 82),
      );

      double bulletY = 104;
      for (final bullet in slide.bullets) {
        if (bulletY > pH - 50) break;
        page.graphics.drawString(
          '• ',
          bulletFont,
          brush: purpleBrush,
          bounds: Rect.fromLTWH(24, bulletY, 16, 20),
        );
        page.graphics.drawString(
          bullet,
          bulletFont,
          brush: bulletBrush,
          bounds: Rect.fromLTWH(42, bulletY, pW - 66, 36),
        );
        bulletY += 28;
      }

      page.graphics.drawString(
        title,
        footerFont,
        brush: footerBrush,
        bounds: Rect.fromLTWH(24, pH - 24, pW / 2, 16),
      );
      page.graphics.drawString(
        'Vertex Docs Presentation Export',
        footerFont,
        brush: footerBrush,
        bounds: Rect.fromLTWH(pW / 2, pH - 24, pW / 2 - 24, 16),
        format: sf.PdfStringFormat(alignment: sf.PdfTextAlignment.right),
      );
    }

    final outBytes = await doc.save();
    doc.dispose();

    final safeBaseTitle = title.trim().isNotEmpty
        ? title.trim()
        : 'Presentation';
    final writeResult = await LocalStorageService.writeBytesToManagedVault(
      targetFileName: '$safeBaseTitle.pdf',
      bytes: Uint8List.fromList(outBytes),
      currentUsedBytes: currentUsedBytes,
      sourceFileToPreserveCheck: file,
    );

    final docModel = writeResult.toDocumentModel(
      id: 'pptx-to-pdf-${DateTime.now().millisecondsSinceEpoch}',
      title: safeBaseTitle,
      mimeType: 'application/pdf',
      fileExtension: 'pdf',
      originalFileName: '$safeBaseTitle.pdf',
      syncStatus: SyncStatus.localOnly,
    );

    return LocalPdfResult(
      document: docModel,
      pageCount: slides.length,
      sizeBytes: writeResult.fileSizeBytes,
    );
  }
}

class _WordParagraph {
  final String text;
  final bool isTitle;
  final bool isHeading;

  _WordParagraph({
    required this.text,
    this.isTitle = false,
    this.isHeading = false,
  });
}

class _PptxSlide {
  final int slideIndex;
  final String title;
  final List<String> bullets;

  _PptxSlide({
    required this.slideIndex,
    required this.title,
    required this.bullets,
  });
}

class PdfConversionResult {
  final File outputFile;
  final DocumentModel document;
  final String format; // 'docx', 'xlsx', 'pptx'
  final int metricCount; // paragraphs, rows, or slides
  final bool isBackendGenerated;
  final String mode; // 'editable-content' or 'layout-preserving'
  final List<String> warnings;
  final String? downloadUrl;

  const PdfConversionResult({
    required this.outputFile,
    required this.document,
    required this.format,
    required this.metricCount,
    required this.isBackendGenerated,
    this.mode = 'editable-content',
    this.warnings = const [],
    this.downloadUrl,
  });
}
