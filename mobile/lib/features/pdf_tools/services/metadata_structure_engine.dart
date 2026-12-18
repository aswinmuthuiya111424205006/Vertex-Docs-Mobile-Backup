import 'dart:io';
import 'dart:math';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/material.dart' show Color;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/storage/local_storage_service.dart';
import '../../documents/models/document_model.dart';
import 'local_pdf_service.dart';

// ============================================================================
// MODELS & ENUMS FOR PHASE C
// ============================================================================

enum BatesPosition {
  topLeft,
  topCenter,
  topRight,
  bottomLeft,
  bottomCenter,
  bottomRight,
}

enum HeaderFooterPosition {
  headerLeft,
  headerCenter,
  headerRight,
  footerLeft,
  footerCenter,
  footerRight,
}

class PdfMetadataModel {
  final String title;
  final String author;
  final String subject;
  final String keywords;
  final String creator;
  final String producer;
  final DateTime? creationDate;
  final DateTime? modificationDate;

  const PdfMetadataModel({
    this.title = '',
    this.author = '',
    this.subject = '',
    this.keywords = '',
    this.creator = '',
    this.producer = '',
    this.creationDate,
    this.modificationDate,
  });
}

class CustomBookmarkItem {
  final String title;
  final int pageNumber; // 1-indexed

  const CustomBookmarkItem({required this.title, required this.pageNumber});
}

// ============================================================================
// 1. FLATTEN PDF ENGINE
// ============================================================================

class FlattenPdfEngine {
  /// Flattens all interactive form fields, buttons, signatures, and annotations
  /// into non-editable, static visual content.
  static Future<LocalPdfResult> flattenPdf({
    required File file,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.15, 'Reading PDF document structure...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    onProgress?.call(
      0.35,
      'Flattening form fields and interactive elements...',
    );
    try {
      if (doc.form.fields.count > 0) {
        doc.form.flattenAllFields();
      }
    } catch (_) {}

    onProgress?.call(0.60, 'Flattening annotations across $count pages...');
    try {
      for (int i = 0; i < count; i++) {
        final page = doc.pages[i];
        try {
          if (page.annotations.count > 0) {
            page.annotations.flattenAllAnnotations();
          }
        } catch (_) {}
      }
    } catch (_) {}

    onProgress?.call(0.85, 'Rendering static document stream...');
    final outBytes = doc.saveSync();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_flattened',
    );
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'PDF successfully flattened!');
    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: outBytes.length,
    );
  }
}

// ============================================================================
// 2. BATES NUMBERING ENGINE
// ============================================================================

class BatesNumberingEngine {
  /// Applies sequential legal Bates numbering across all document pages.
  static Future<LocalPdfResult> applyBatesNumbering({
    required File file,
    String prefix = 'CONFIDENTIAL-',
    String suffix = '',
    int startNumber = 1,
    int digitCount = 6,
    BatesPosition position = BatesPosition.bottomRight,
    double fontSize = 10,
    double margin = 36, // 0.5 inch = 36 points
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.10, 'Opening PDF for Bates numbering...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, fontSize);
    final brush = sf.PdfSolidBrush(sf.PdfColor(40, 40, 40));

    for (int i = 0; i < count; i++) {
      final pageNum = i + 1;
      onProgress?.call(
        0.20 + (0.70 * (i / count)),
        'Stamping Bates code on page $pageNum/$count...',
      );

      final currentSeq = startNumber + i;
      final padded = currentSeq.toString().padLeft(digitCount, '0');
      final batesText = '$prefix$padded$suffix';

      final page = doc.pages[i];
      final pageSize = page.size;
      final textSize = font.measureString(batesText);

      double x = margin;
      double y = margin;

      switch (position) {
        case BatesPosition.topLeft:
          x = margin;
          y = margin;
          break;
        case BatesPosition.topCenter:
          x = (pageSize.width - textSize.width) / 2;
          y = margin;
          break;
        case BatesPosition.topRight:
          x = pageSize.width - margin - textSize.width;
          y = margin;
          break;
        case BatesPosition.bottomLeft:
          x = margin;
          y = pageSize.height - margin - textSize.height;
          break;
        case BatesPosition.bottomCenter:
          x = (pageSize.width - textSize.width) / 2;
          y = pageSize.height - margin - textSize.height;
          break;
        case BatesPosition.bottomRight:
          x = pageSize.width - margin - textSize.width;
          y = pageSize.height - margin - textSize.height;
          break;
      }

      page.graphics.drawString(
        batesText,
        font,
        brush: brush,
        bounds: Rect.fromLTWH(x, y, textSize.width, textSize.height),
      );
    }

    onProgress?.call(0.92, 'Saving Bates-indexed PDF to Local Vault...');
    final outBytes = doc.saveSync();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_bates',
    );
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'Bates numbering applied!');
    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: outBytes.length,
    );
  }
}

// ============================================================================
// 3. CREATE BOOKMARKS ENGINE
// ============================================================================

class BookmarksEditorEngine {
  /// Embeds a new Table of Contents / bookmark hierarchy into the PDF.
  static Future<LocalPdfResult> addBookmarks({
    required File file,
    required List<CustomBookmarkItem> bookmarks,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.15, 'Loading document outline table...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    onProgress?.call(0.35, 'Clearing existing bookmarks...');
    doc.bookmarks.clear();

    onProgress?.call(0.55, 'Embedding ${bookmarks.length} chapter outlines...');
    for (int i = 0; i < bookmarks.length; i++) {
      final bmItem = bookmarks[i];
      final targetPageIdx = (bmItem.pageNumber - 1).clamp(0, count - 1);
      final targetPage = doc.pages[targetPageIdx];

      final bm = doc.bookmarks.add(bmItem.title);
      bm.destination = sf.PdfDestination(targetPage, const Offset(0, 0));
    }

    onProgress?.call(0.85, 'Saving structured PDF...');
    final outBytes = doc.saveSync();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_bookmarked',
    );
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'Bookmarks successfully created!');
    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: outBytes.length,
    );
  }
}

// ============================================================================
// 4. EDIT METADATA ENGINE
// ============================================================================

class EditMetadataEngine {
  /// Reads metadata from a PDF file.
  static Future<PdfMetadataModel> readMetadata(File file) async {
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final info = doc.documentInformation;

    final meta = PdfMetadataModel(
      title: info.title,
      author: info.author,
      subject: info.subject,
      keywords: info.keywords,
      creator: info.creator,
      producer: info.producer,
      creationDate: info.creationDate,
      modificationDate: info.modificationDate,
    );

    doc.dispose();
    return meta;
  }

  /// Writes updated metadata to a PDF file.
  static Future<LocalPdfResult> saveMetadata({
    required File file,
    required PdfMetadataModel metadata,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.20, 'Reading PDF properties...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    onProgress?.call(0.50, 'Writing updated document metadata fields...');
    doc.documentInformation.title = metadata.title;
    doc.documentInformation.author = metadata.author;
    doc.documentInformation.subject = metadata.subject;
    doc.documentInformation.keywords = metadata.keywords;
    doc.documentInformation.creator = metadata.creator;
    doc.documentInformation.producer = metadata.producer;
    doc.documentInformation.modificationDate = DateTime.now();

    onProgress?.call(0.80, 'Saving PDF with updated metadata...');
    final outBytes = doc.saveSync();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_metadata',
    );
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'Metadata updated successfully!');
    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: outBytes.length,
    );
  }
}

// ============================================================================
// 5. HEADER & FOOTER ENGINE
// ============================================================================

class HeaderFooterEngine {
  /// Applies customizable headers and footers with page number macros ({page}, {total}, {date}).
  static Future<LocalPdfResult> applyHeaderFooter({
    required File file,
    String? headerLeft,
    String? headerCenter,
    String? headerRight,
    String? footerLeft,
    String? footerCenter,
    String? footerRight,
    double fontSize = 10,
    double margin = 36,
    Color textColor = const Color(0xFF4B5563),
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(
      0.10,
      'Opening document for header & footer application...',
    );
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, fontSize);
    final brush = sf.PdfSolidBrush(
      sf.PdfColor(
        (textColor.r * 255).round().clamp(0, 255),
        (textColor.g * 255).round().clamp(0, 255),
        (textColor.b * 255).round().clamp(0, 255),
      ),
    );

    final dateStr = DateTime.now().toLocal().toString().split(' ').first;

    String resolveMacros(String template, int pageNum) {
      return template
          .replaceAll('{page}', '$pageNum')
          .replaceAll('{total}', '$count')
          .replaceAll('{date}', dateStr);
    }

    for (int i = 0; i < count; i++) {
      final pageNum = i + 1;
      onProgress?.call(
        0.20 + (0.70 * (i / count)),
        'Formatting header & footer on page $pageNum/$count...',
      );
      final page = doc.pages[i];
      final pSize = page.size;

      // Top Y & Bottom Y
      final topY = margin;
      final bottomY = pSize.height - margin - fontSize;

      // 1. Header Left
      if (headerLeft?.trim().isNotEmpty == true) {
        final text = resolveMacros(headerLeft!.trim(), pageNum);
        page.graphics.drawString(
          text,
          font,
          brush: brush,
          bounds: Rect.fromLTWH(
            margin,
            topY,
            pSize.width - 2 * margin,
            fontSize + 4,
          ),
        );
      }

      // 2. Header Center
      if (headerCenter?.trim().isNotEmpty == true) {
        final text = resolveMacros(headerCenter!.trim(), pageNum);
        final tSize = font.measureString(text);
        final x = (pSize.width - tSize.width) / 2;
        page.graphics.drawString(
          text,
          font,
          brush: brush,
          bounds: Rect.fromLTWH(x, topY, tSize.width, fontSize + 4),
        );
      }

      // 3. Header Right
      if (headerRight?.trim().isNotEmpty == true) {
        final text = resolveMacros(headerRight!.trim(), pageNum);
        final tSize = font.measureString(text);
        final x = pSize.width - margin - tSize.width;
        page.graphics.drawString(
          text,
          font,
          brush: brush,
          bounds: Rect.fromLTWH(x, topY, tSize.width, fontSize + 4),
        );
      }

      // 4. Footer Left
      if (footerLeft?.trim().isNotEmpty == true) {
        final text = resolveMacros(footerLeft!.trim(), pageNum);
        page.graphics.drawString(
          text,
          font,
          brush: brush,
          bounds: Rect.fromLTWH(
            margin,
            bottomY,
            pSize.width - 2 * margin,
            fontSize + 4,
          ),
        );
      }

      // 5. Footer Center
      if (footerCenter?.trim().isNotEmpty == true) {
        final text = resolveMacros(footerCenter!.trim(), pageNum);
        final tSize = font.measureString(text);
        final x = (pSize.width - tSize.width) / 2;
        page.graphics.drawString(
          text,
          font,
          brush: brush,
          bounds: Rect.fromLTWH(x, bottomY, tSize.width, fontSize + 4),
        );
      }

      // 6. Footer Right
      if (footerRight?.trim().isNotEmpty == true) {
        final text = resolveMacros(footerRight!.trim(), pageNum);
        final tSize = font.measureString(text);
        final x = pSize.width - margin - tSize.width;
        page.graphics.drawString(
          text,
          font,
          brush: brush,
          bounds: Rect.fromLTWH(x, bottomY, tSize.width, fontSize + 4),
        );
      }
    }

    onProgress?.call(0.92, 'Saving PDF to Local Vault...');
    final outBytes = doc.saveSync();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_header_footer',
    );
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'Header & footer applied!');
    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: outBytes.length,
    );
  }
}

// ============================================================================
// 6. REMOVE ANNOTATIONS ENGINE
// ============================================================================

class RemoveAnnotationsEngine {
  /// Strips all annotations (sticky notes, highlights, freehand inks, popups)
  /// while preserving document pages, text, and vector graphics.
  static Future<LocalPdfResult> removeAnnotations({
    required File file,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.15, 'Scanning document pages for annotations...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    int totalRemoved = 0;
    for (int i = 0; i < count; i++) {
      onProgress?.call(
        0.20 + (0.65 * (i / count)),
        'Removing annotations on page ${i + 1}/$count...',
      );
      final page = doc.pages[i];
      try {
        final annotCount = page.annotations.count;
        if (annotCount > 0) {
          totalRemoved += annotCount;
          while (page.annotations.count > 0) {
            page.annotations.remove(page.annotations[0]);
          }
        }
      } catch (_) {}
    }

    onProgress?.call(
      0.90,
      'Saving cleaned PDF document ($totalRemoved annotations removed)...',
    );
    final outBytes = doc.saveSync();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_clean',
    );
    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: '$baseName.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'Annotations successfully removed!');
    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: outBytes.length,
    );
  }
}
