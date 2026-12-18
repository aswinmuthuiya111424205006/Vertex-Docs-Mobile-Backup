import 'dart:io';
import 'dart:math';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/storage/local_storage_service.dart';
import '../../documents/models/document_model.dart';
import '../models/pdf_annotation_model.dart';
import 'local_pdf_service.dart';

/// Result produced after applying annotations and saving to Vault.
class PdfAnnotatorResult {
  final DocumentModel document;
  final int totalAnnotationsApplied;
  final int pageCount;
  final int fileSizeBytes;

  const PdfAnnotatorResult({
    required this.document,
    required this.totalAnnotationsApplied,
    required this.pageCount,
    required this.fileSizeBytes,
  });
}

/// Centralized engine for applying, rendering, and embedding PDF annotations.
class PdfAnnotatorEngine {
  /// Applies a list of in-memory annotation items into a genuine PDF document
  /// and saves a new annotated copy into Local Vault without modifying the original.
  static Future<PdfAnnotatorResult> applyAnnotations({
    required File file,
    required List<PdfAnnotationItem> annotations,
    String? outputTitle,
    Function(double progress, String step)? onProgress,
  }) async {
    if (!file.existsSync()) {
      throw ArgumentError('Input PDF file not found: ${file.path}');
    }

    onProgress?.call(0.1, 'Opening PDF document...');
    final rawBytes = await file.readAsBytes();

    sf.PdfDocument doc;
    try {
      doc = sf.PdfDocument(inputBytes: rawBytes);
    } catch (e) {
      throw FormatException('Failed to load PDF for annotation: $e');
    }

    final totalPages = doc.pages.count;
    if (totalPages == 0) {
      doc.dispose();
      throw StateError('Cannot annotate an empty PDF document.');
    }

    onProgress?.call(0.3, 'Applying vector annotations...');

    // Group annotations by page
    final annotationsByPage = <int, List<PdfAnnotationItem>>{};
    for (final ann in annotations) {
      if (ann.pageNumber >= 1 && ann.pageNumber <= totalPages) {
        annotationsByPage.putIfAbsent(ann.pageNumber, () => []).add(ann);
      }
    }

    int appliedCount = 0;

    for (var pageIdx = 0; pageIdx < totalPages; pageIdx++) {
      final pageNum = pageIdx + 1;
      final page = doc.pages[pageIdx];
      final pageAnnotations = annotationsByPage[pageNum] ?? [];

      for (final item in pageAnnotations) {
        try {
          _embedAnnotationOnPage(page, item);
          appliedCount++;
        } catch (e) {
          debugPrint('Warning: Failed to embed annotation ${item.id}: $e');
        }
      }
    }

    onProgress?.call(0.8, 'Encoding and saving annotated document...');
    final outBytes = doc.saveSync();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(RegExp(r"\.pdf$", caseSensitive: false), "")}_annotated',
    );

    var safeFileName = '$timestamp-$baseName.pdf';
    var outFile = File('${vaultDir.path}/$safeFileName');
    var suffix = 1;
    while (outFile.existsSync()) {
      safeFileName = '$timestamp-${suffix}_$baseName.pdf';
      outFile = File('${vaultDir.path}/$safeFileName');
      suffix++;
    }
    await outFile.writeAsBytes(outBytes);

    onProgress?.call(0.95, 'Registering annotated copy in Vault...');
    final docModel = DocumentModel(
      id: 'doc_${timestamp}_${Random().nextInt(9999)}',
      title: baseName,
      fileName: safeFileName,
      mimeType: 'application/pdf',
      fileSizeBytes: outBytes.length,
      storagePath: outFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    onProgress?.call(1.0, 'Annotation complete.');
    return PdfAnnotatorResult(
      document: docModel,
      totalAnnotationsApplied: appliedCount,
      pageCount: totalPages,
      fileSizeBytes: outBytes.length,
    );
  }

  /// Embeds an individual annotation item into a Syncfusion PdfPage.
  static void _embedAnnotationOnPage(sf.PdfPage page, PdfAnnotationItem item) {
    final r = (item.color.r * 255).round();
    final g = (item.color.g * 255).round();
    final b = (item.color.b * 255).round();
    final pdfColor = sf.PdfColor(r, g, b);

    switch (item.type) {
      case PdfAnnotationType.highlight:
        final markup = sf.PdfTextMarkupAnnotation(
          item.rect,
          item.text ?? 'Highlight',
          pdfColor,
        );
        markup.textMarkupAnnotationType =
            sf.PdfTextMarkupAnnotationType.highlight;
        if (item.author != null) markup.author = item.author!;
        page.annotations.add(markup);
        break;

      case PdfAnnotationType.underline:
        final markup = sf.PdfTextMarkupAnnotation(
          item.rect,
          item.text ?? 'Underline',
          pdfColor,
        );
        markup.textMarkupAnnotationType =
            sf.PdfTextMarkupAnnotationType.underline;
        if (item.author != null) markup.author = item.author!;
        page.annotations.add(markup);
        break;

      case PdfAnnotationType.strikeOut:
        final markup = sf.PdfTextMarkupAnnotation(
          item.rect,
          item.text ?? 'Strikeout',
          pdfColor,
        );
        markup.textMarkupAnnotationType =
            sf.PdfTextMarkupAnnotationType.strikethrough;
        if (item.author != null) markup.author = item.author!;
        page.annotations.add(markup);
        break;

      case PdfAnnotationType.rectangle:
        final rectAnn = sf.PdfRectangleAnnotation(
          item.rect,
          item.text ?? 'Rectangle',
        );
        rectAnn.color = pdfColor;
        rectAnn.border.width = item.strokeWidth.clamp(1.0, 10.0);
        if (item.author != null) rectAnn.author = item.author!;
        page.annotations.add(rectAnn);
        break;

      case PdfAnnotationType.circle:
        final ellipseAnn = sf.PdfEllipseAnnotation(
          item.rect,
          item.text ?? 'Circle',
        );
        ellipseAnn.color = pdfColor;
        ellipseAnn.border.width = item.strokeWidth.clamp(1.0, 10.0);
        if (item.author != null) ellipseAnn.author = item.author!;
        page.annotations.add(ellipseAnn);
        break;

      case PdfAnnotationType.line:
      case PdfAnnotationType.arrow:
        if (item.points.length >= 2) {
          final p1 = item.points.first;
          final p2 = item.points.last;
          final lineAnn = sf.PdfLineAnnotation(
            [p1.dx.toInt(), p1.dy.toInt(), p2.dx.toInt(), p2.dy.toInt()],
            item.text ??
                (item.type == PdfAnnotationType.arrow ? 'Arrow' : 'Line'),
          );
          lineAnn.color = pdfColor;
          lineAnn.border.width = item.strokeWidth.clamp(1.0, 10.0);
          if (item.type == PdfAnnotationType.arrow) {
            lineAnn.lineIntent = sf.PdfLineIntent.lineArrow;
            lineAnn.endLineStyle = sf.PdfLineEndingStyle.closedArrow;
          }
          if (item.author != null) lineAnn.author = item.author!;
          page.annotations.add(lineAnn);
        } else {
          // Fallback to rect diagonal if points not specified
          final lineAnn = sf.PdfLineAnnotation([
            item.rect.left.toInt(),
            item.rect.top.toInt(),
            item.rect.right.toInt(),
            item.rect.bottom.toInt(),
          ], item.text ?? 'Line');
          lineAnn.color = pdfColor;
          page.annotations.add(lineAnn);
        }
        break;

      case PdfAnnotationType.stickyNote:
        final popup = sf.PdfPopupAnnotation(
          item.rect,
          item.text ?? 'Sticky Note',
        );
        popup.color = pdfColor;
        popup.icon = sf.PdfPopupIcon.note;
        if (item.author != null) popup.author = item.author!;
        page.annotations.add(popup);
        break;

      case PdfAnnotationType.pen:
        // Freehand ink drawing directly to page vector graphics for crisp permanent rendering
        if (item.points.length >= 2) {
          final pen = sf.PdfPen(pdfColor, width: item.strokeWidth);
          for (var i = 0; i < item.points.length - 1; i++) {
            final pt1 = item.points[i];
            final pt2 = item.points[i + 1];
            page.graphics.drawLine(
              pen,
              Offset(pt1.dx, pt1.dy),
              Offset(pt2.dx, pt2.dy),
            );
          }
        }
        break;
    }
  }

  /// Inspects a PDF and counts existing embedded annotations across all pages.
  static Future<int> countEmbeddedAnnotations(File file) async {
    if (!file.existsSync()) return 0;
    try {
      final bytes = await file.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      var total = 0;
      for (var i = 0; i < doc.pages.count; i++) {
        total += doc.pages[i].annotations.count;
      }
      doc.dispose();
      return total;
    } catch (_) {
      return 0;
    }
  }
}
