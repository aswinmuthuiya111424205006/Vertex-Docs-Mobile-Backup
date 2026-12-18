import 'dart:io';
import 'dart:math';
import 'dart:ui' show Offset, Size, Rect;

import 'package:flutter/foundation.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/storage/local_storage_service.dart';
import '../../documents/models/document_model.dart';
import 'local_pdf_service.dart';

// ============================================================================
// MODELS & ENUMS FOR PHASE D: PAGE MANIPULATION & LAYOUT
// ============================================================================

enum NUpLayout {
  twoUp, // 2 pages per sheet (1x2 or 2x1)
  fourUp, // 4 pages per sheet (2x2)
  sixUp, // 6 pages per sheet (2x3 or 3x2)
  nineUp, // 9 pages per sheet (3x3)
}

enum SheetOrientation { auto, portrait, landscape }

enum BookletReadingOrder {
  leftToRight, // Western, standard
  rightToLeft, // Arabic, Hebrew, Manga
}

enum PageResizeStandard {
  a4, // 595.28 x 841.89 pt
  letter, // 612 x 792 pt
  legal, // 612 x 1008 pt
  a3, // 841.89 x 1190.55 pt
  a5, // 419.53 x 595.28 pt
  custom,
}

enum ResizeScaleMode {
  fitToPage, // Preserve aspect ratio, center with margins
  stretchToFill, // Fill entire target canvas
  canvasOnly, // Do not scale content, just change sheet dimensions
}

// ============================================================================
// 1. N-UP PDF ENGINE
// ============================================================================

class NUpPdfEngine {
  /// Packs multiple source pages (2, 4, 6, 9) onto a single output sheet.
  static Future<LocalPdfResult> createNUp({
    required File file,
    NUpLayout layout = NUpLayout.twoUp,
    SheetOrientation orientation = SheetOrientation.auto,
    PageResizeStandard sheetStandard = PageResizeStandard.a4,
    double margin = 24.0,
    double spacing = 12.0,
    bool drawBorders = false,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.10, 'Reading source document structure...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    if (count == 0) {
      doc.dispose();
      throw Exception('PDF document contains zero pages.');
    }

    // Determine grid rows and columns
    int cols;
    int rows;
    switch (layout) {
      case NUpLayout.twoUp:
        cols = 2;
        rows = 1;
        break;
      case NUpLayout.fourUp:
        cols = 2;
        rows = 2;
        break;
      case NUpLayout.sixUp:
        cols = 3;
        rows = 2;
        break;
      case NUpLayout.nineUp:
        cols = 3;
        rows = 3;
        break;
    }

    final pagesPerSheet = cols * rows;

    // Base dimensions for sheet
    Size baseSheetSize;
    switch (sheetStandard) {
      case PageResizeStandard.letter:
        baseSheetSize = const Size(612, 792);
        break;
      case PageResizeStandard.legal:
        baseSheetSize = const Size(612, 1008);
        break;
      case PageResizeStandard.a3:
        baseSheetSize = const Size(841.89, 1190.55);
        break;
      case PageResizeStandard.a5:
        baseSheetSize = const Size(419.53, 595.28);
        break;
      case PageResizeStandard.a4:
      case PageResizeStandard.custom:
        baseSheetSize = const Size(595.28, 841.89);
        break;
    }

    // Resolve orientation
    bool isLandscape;
    if (orientation == SheetOrientation.landscape) {
      isLandscape = true;
    } else if (orientation == SheetOrientation.portrait) {
      isLandscape = false;
    } else {
      // Auto: if cols > rows, landscape sheet fits better; else portrait
      isLandscape = cols > rows;
    }

    final sheetW = isLandscape
        ? max(baseSheetSize.width, baseSheetSize.height)
        : min(baseSheetSize.width, baseSheetSize.height);
    final sheetH = isLandscape
        ? min(baseSheetSize.width, baseSheetSize.height)
        : max(baseSheetSize.width, baseSheetSize.height);

    final outputDoc = sf.PdfDocument();
    outputDoc.pageSettings.margins.all = 0;
    outputDoc.pageSettings.orientation = isLandscape
        ? sf.PdfPageOrientation.landscape
        : sf.PdfPageOrientation.portrait;
    outputDoc.pageSettings.size = Size(
      min(sheetW, sheetH),
      max(sheetW, sheetH),
    );

    final totalSheets = (count / pagesPerSheet).ceil();

    final borderPen = sf.PdfPen(sf.PdfColor(180, 180, 180), width: 0.5);

    for (int s = 0; s < totalSheets; s++) {
      onProgress?.call(
        0.20 + (0.70 * (s / totalSheets)),
        'Generating N-Up Sheet ${s + 1} of $totalSheets...',
      );

      final outPage = outputDoc.pages.add();
      final g = outPage.graphics;

      // Available drawing width & height inside margins
      final availW = sheetW - 2 * margin - (cols - 1) * spacing;
      final availH = sheetH - 2 * margin - (rows - 1) * spacing;
      final cellW = availW / cols;
      final cellH = availH / rows;

      for (int cellIdx = 0; cellIdx < pagesPerSheet; cellIdx++) {
        final srcPageIdx = s * pagesPerSheet + cellIdx;
        if (srcPageIdx >= count) break;

        final srcPage = doc.pages[srcPageIdx];
        final template = srcPage.createTemplate();

        final c = cellIdx % cols;
        final r = cellIdx ~/ cols;

        final cellX = margin + c * (cellW + spacing);
        final cellY = margin + r * (cellH + spacing);

        // Aspect-fit scale calculation
        final scaleX = cellW / template.size.width;
        final scaleY = cellH / template.size.height;
        final scale = min(scaleX, scaleY);

        final drawW = template.size.width * scale;
        final drawH = template.size.height * scale;

        // Center within cell
        final offsetX = cellX + (cellW - drawW) / 2;
        final offsetY = cellY + (cellH - drawH) / 2;

        if (drawBorders) {
          g.drawRectangle(
            pen: borderPen,
            bounds: Rect.fromLTWH(cellX, cellY, cellW, cellH),
          );
        }

        g.drawPdfTemplate(
          template,
          Offset(offsetX, offsetY),
          Size(drawW, drawH),
        );
      }
    }

    onProgress?.call(0.92, 'Saving N-Up document to Local Vault...');
    final outBytes = outputDoc.saveSync();
    outputDoc.dispose();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_${pagesPerSheet}up',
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

    onProgress?.call(1.0, 'N-Up layout complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalSheets,
      sizeBytes: outBytes.length,
    );
  }
}

// ============================================================================
// 2. BOOKLET CREATION ENGINE
// ============================================================================

class BookletEngine {
  /// Imposes document pages into a saddle-stitch foldable booklet sequence.
  /// Automatically pads page count to a multiple of 4 with clean blank pages.
  static Future<LocalPdfResult> createBooklet({
    required File file,
    BookletReadingOrder readingOrder = BookletReadingOrder.leftToRight,
    PageResizeStandard sheetStandard = PageResizeStandard.a4,
    bool drawFoldGuide = true,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.10, 'Analyzing document for booklet imposition...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final origCount = doc.pages.count;

    if (origCount == 0) {
      doc.dispose();
      throw Exception('PDF document contains zero pages.');
    }

    // Pad to multiple of 4
    final totalBookletPages = ((origCount + 3) ~/ 4) * 4;
    final totalSheets =
        totalBookletPages ~/ 4; // Each sheet has front & back (2 spreads)
    final totalSpreads = totalSheets * 2;

    onProgress?.call(
      0.20,
      'Padding to $totalBookletPages pages ($totalSpreads printer spreads)...',
    );

    // Create templates for all original pages
    final templates = <int, sf.PdfTemplate>{};
    for (int i = 0; i < origCount; i++) {
      templates[i + 1] = doc.pages[i].createTemplate();
    }

    // Determine sheet dimensions in landscape (2 portrait pages side-by-side)
    Size baseSheetSize;
    switch (sheetStandard) {
      case PageResizeStandard.letter:
        baseSheetSize = const Size(792, 612); // Landscape Letter
        break;
      case PageResizeStandard.legal:
        baseSheetSize = const Size(1008, 612); // Landscape Legal
        break;
      case PageResizeStandard.a3:
        baseSheetSize = const Size(1190.55, 841.89); // Landscape A3
        break;
      case PageResizeStandard.a5:
        baseSheetSize = const Size(595.28, 419.53); // Landscape A5
        break;
      case PageResizeStandard.a4:
      case PageResizeStandard.custom:
        baseSheetSize = const Size(841.89, 595.28); // Landscape A4
        break;
    }

    final sheetW = max(baseSheetSize.width, baseSheetSize.height);
    final sheetH = min(baseSheetSize.width, baseSheetSize.height);
    final halfW = sheetW / 2;

    final outputDoc = sf.PdfDocument();
    outputDoc.pageSettings.margins.all = 0;
    outputDoc.pageSettings.orientation = sf.PdfPageOrientation.landscape;
    outputDoc.pageSettings.size = Size(
      sheetH,
      sheetW,
    ); // Syncfusion landscape setup

    final foldGuidePen = sf.PdfPen(
      sf.PdfColor(200, 200, 200),
      width: 0.5,
      dashStyle: sf.PdfDashStyle.dash,
    );

    // Build saddle-stitch imposition sequence
    // For each sheet k in 0..totalSheets-1:
    // Front side spread (Sheet k Front): Left = M - 2k, Right = 1 + 2k
    // Back side spread (Sheet k Back):   Left = 2 + 2k, Right = M - 1 - 2k
    for (int k = 0; k < totalSheets; k++) {
      onProgress?.call(
        0.30 + (0.60 * (k / totalSheets)),
        'Imposing Booklet Sheet ${k + 1}/$totalSheets (Front & Back)...',
      );

      // --- 1. FRONT SPREAD ---
      int frontLeft = totalBookletPages - 2 * k;
      int frontRight = 1 + 2 * k;

      if (readingOrder == BookletReadingOrder.rightToLeft) {
        final tmp = frontLeft;
        frontLeft = frontRight;
        frontRight = tmp;
      }

      final frontPage = outputDoc.pages.add();
      _drawBookletHalf(
        frontPage.graphics,
        templates,
        frontLeft,
        0,
        halfW,
        sheetH,
      );
      _drawBookletHalf(
        frontPage.graphics,
        templates,
        frontRight,
        halfW,
        halfW,
        sheetH,
      );
      if (drawFoldGuide) {
        frontPage.graphics.drawLine(
          foldGuidePen,
          Offset(halfW, 0),
          Offset(halfW, sheetH),
        );
      }

      // --- 2. BACK SPREAD ---
      int backLeft = 2 + 2 * k;
      int backRight = totalBookletPages - 1 - 2 * k;

      if (readingOrder == BookletReadingOrder.rightToLeft) {
        final tmp = backLeft;
        backLeft = backRight;
        backRight = tmp;
      }

      final backPage = outputDoc.pages.add();
      _drawBookletHalf(
        backPage.graphics,
        templates,
        backLeft,
        0,
        halfW,
        sheetH,
      );
      _drawBookletHalf(
        backPage.graphics,
        templates,
        backRight,
        halfW,
        halfW,
        sheetH,
      );
      if (drawFoldGuide) {
        backPage.graphics.drawLine(
          foldGuidePen,
          Offset(halfW, 0),
          Offset(halfW, sheetH),
        );
      }
    }

    onProgress?.call(0.92, 'Finalizing saddle-stitch booklet...');
    final outBytes = outputDoc.saveSync();
    outputDoc.dispose();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_booklet',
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

    onProgress?.call(1.0, 'Booklet creation complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: totalSpreads,
      sizeBytes: outBytes.length,
    );
  }

  static void _drawBookletHalf(
    sf.PdfGraphics g,
    Map<int, sf.PdfTemplate> templates,
    int pageNum,
    double destX,
    double destW,
    double destH,
  ) {
    if (!templates.containsKey(pageNum)) {
      // Blank padding page — leave white
      return;
    }

    final tpl = templates[pageNum]!;
    final scale = min(destW / tpl.size.width, destH / tpl.size.height);
    final drawW = tpl.size.width * scale;
    final drawH = tpl.size.height * scale;

    final offsetX = destX + (destW - drawW) / 2;
    final offsetY = (destH - drawH) / 2;

    g.drawPdfTemplate(tpl, Offset(offsetX, offsetY), Size(drawW, drawH));
  }
}

// ============================================================================
// 3. DESKEW PDF ENGINE
// ============================================================================

class DeskewPdfEngine {
  /// Detects skew angle heuristic from document text baseline alignment.
  static Future<double> detectSkewAngle(File file) async {
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    double estimatedAngle = 0.0;
    try {
      final extractor = sf.PdfTextExtractor(doc);
      // Sample first 3 pages
      final sampleCount = min(count, 3);
      final lines = <sf.TextLine>[];

      for (int i = 0; i < sampleCount; i++) {
        final pageLines = extractor.extractTextLines(
          startPageIndex: i,
          endPageIndex: i,
        );
        lines.addAll(pageLines);
      }

      if (lines.length >= 2) {
        // Measure horizontal drift across text line bounds
        final angles = <double>[];
        for (final line in lines) {
          final bounds = line.bounds;
          if (bounds.width > 120 && bounds.height > 4) {
            // Estimate slight baseline rotation if bounds aspect ratio indicates slant
            final slope = (bounds.bottom - bounds.top) / bounds.width;
            if (slope.abs() < 0.25) {
              angles.add(atan(slope) * (180 / pi));
            }
          }
        }
        if (angles.isNotEmpty) {
          angles.sort();
          estimatedAngle = angles[angles.length ~/ 2];
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[DeskewPdfEngine] Detection note: $e');
    } finally {
      doc.dispose();
    }

    // Clamp detected angle between -15.0 and +15.0 degrees
    return estimatedAngle.clamp(-15.0, 15.0);
  }

  /// Corrects page rotation angle while scaling to fit canvas, preventing content clipping.
  static Future<LocalPdfResult> deskewPdf({
    required File file,
    double angleDegrees = 0.0,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.10, 'Opening PDF for skew correction...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    final outputDoc = sf.PdfDocument();
    outputDoc.pageSettings.margins.all = 0;

    final rad = angleDegrees.abs() * (pi / 180.0);
    final cosVal = cos(rad);
    final sinVal = sin(rad);

    for (int i = 0; i < count; i++) {
      final pageNum = i + 1;
      onProgress?.call(
        0.20 + (0.70 * (i / count)),
        'Deskewing page $pageNum/$count (${angleDegrees.toStringAsFixed(1)}°)...',
      );

      final srcPage = doc.pages[i];
      final origW = srcPage.size.width;
      final origH = srcPage.size.height;
      final tpl = srcPage.createTemplate();

      final isLandscape = origW > origH;
      outputDoc.pageSettings.orientation = isLandscape
          ? sf.PdfPageOrientation.landscape
          : sf.PdfPageOrientation.portrait;
      outputDoc.pageSettings.size = Size(min(origW, origH), max(origW, origH));

      final outPage = outputDoc.pages.add();
      final g = outPage.graphics;

      if (angleDegrees.abs() < 0.01) {
        // No rotation needed, draw exact template
        g.drawPdfTemplate(tpl, const Offset(0, 0));
        continue;
      }

      // Calculate expanded bounding box of rotated rectangle
      final boundW = origW * cosVal + origH * sinVal;
      final boundH = origW * sinVal + origH * cosVal;

      // Scale to fit within original page bounds to guarantee zero clipping
      final scale = min(origW / boundW, origH / boundH);

      g.save();
      // Translate to page center
      g.translateTransform(origW / 2, origH / 2);
      // Counter-rotate skew
      g.rotateTransform(-angleDegrees);
      // Draw centered template scaled to avoid clipping
      final drawW = origW * scale;
      final drawH = origH * scale;
      g.drawPdfTemplate(
        tpl,
        Offset(-drawW / 2, -drawH / 2),
        Size(drawW, drawH),
      );
      g.restore();
    }

    onProgress?.call(0.92, 'Saving deskewed PDF to Local Vault...');
    final outBytes = outputDoc.saveSync();
    outputDoc.dispose();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_deskewed',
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

    onProgress?.call(1.0, 'Deskew complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: outBytes.length,
    );
  }
}

// ============================================================================
// 4. RESIZE PDF ENGINE
// ============================================================================

class ResizePdfEngine {
  /// Standard page dimensions in points (72 pt = 1 inch).
  static Size getStandardSize(PageResizeStandard standard, {Size? customSize}) {
    switch (standard) {
      case PageResizeStandard.a4:
        return const Size(595.28, 841.89);
      case PageResizeStandard.letter:
        return const Size(612.0, 792.0);
      case PageResizeStandard.legal:
        return const Size(612.0, 1008.0);
      case PageResizeStandard.a3:
        return const Size(841.89, 1190.55);
      case PageResizeStandard.a5:
        return const Size(419.53, 595.28);
      case PageResizeStandard.custom:
        return customSize ?? const Size(595.28, 841.89);
    }
  }

  /// Resizes pages to a target standard or custom dimension with aspect fit or stretch.
  static Future<LocalPdfResult> resizePdf({
    required File file,
    PageResizeStandard standard = PageResizeStandard.a4,
    Size? customSize,
    ResizeScaleMode scaleMode = ResizeScaleMode.fitToPage,
    bool preserveOrientation = true,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.10, 'Opening PDF for page resizing...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    final targetBaseSize = getStandardSize(standard, customSize: customSize);
    final outputDoc = sf.PdfDocument();
    outputDoc.pageSettings.margins.all = 0;

    for (int i = 0; i < count; i++) {
      final pageNum = i + 1;
      onProgress?.call(
        0.20 + (0.70 * (i / count)),
        'Resizing page $pageNum/$count...',
      );

      final srcPage = doc.pages[i];
      final origW = srcPage.size.width;
      final origH = srcPage.size.height;
      final isSrcLandscape = origW > origH;

      double targetW;
      double targetH;

      if (preserveOrientation && isSrcLandscape) {
        // Match landscape orientation of target sheet
        targetW = max(targetBaseSize.width, targetBaseSize.height);
        targetH = min(targetBaseSize.width, targetBaseSize.height);
      } else {
        // Standard portrait orientation
        targetW = min(targetBaseSize.width, targetBaseSize.height);
        targetH = max(targetBaseSize.width, targetBaseSize.height);
      }

      final isTargetLandscape = targetW > targetH;
      outputDoc.pageSettings.orientation = isTargetLandscape
          ? sf.PdfPageOrientation.landscape
          : sf.PdfPageOrientation.portrait;
      outputDoc.pageSettings.size = Size(
        min(targetW, targetH),
        max(targetW, targetH),
      );

      final outPage = outputDoc.pages.add();
      final g = outPage.graphics;
      final tpl = srcPage.createTemplate();

      switch (scaleMode) {
        case ResizeScaleMode.fitToPage:
          final scale = min(targetW / origW, targetH / origH);
          final drawW = origW * scale;
          final drawH = origH * scale;
          final offsetX = (targetW - drawW) / 2;
          final offsetY = (targetH - drawH) / 2;

          g.drawPdfTemplate(tpl, Offset(offsetX, offsetY), Size(drawW, drawH));
          break;

        case ResizeScaleMode.stretchToFill:
          g.drawPdfTemplate(tpl, const Offset(0, 0), Size(targetW, targetH));
          break;

        case ResizeScaleMode.canvasOnly:
          final offsetX = (targetW - origW) / 2;
          final offsetY = (targetH - origH) / 2;
          g.drawPdfTemplate(tpl, Offset(offsetX, offsetY), Size(origW, origH));
          break;
      }
    }

    onProgress?.call(0.92, 'Saving resized PDF to Local Vault...');
    final outBytes = outputDoc.saveSync();
    outputDoc.dispose();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_resized',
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

    onProgress?.call(1.0, 'Resizing complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: outBytes.length,
    );
  }
}

// ============================================================================
// 5. REVERSE PAGE ORDER ENGINE
// ============================================================================

class ReversePageOrderEngine {
  /// Reverses document page sequence from N to 1.
  static Future<LocalPdfResult> reversePages({
    required File file,
    bool reverseInPairs = false,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.10, 'Opening PDF for page sequence reversal...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    if (count == 0) {
      doc.dispose();
      throw Exception('PDF document contains zero pages.');
    }

    // Determine target index sequence (0-based)
    final targetIndices = <int>[];
    if (reverseInPairs && count >= 2) {
      // Invert 2-page duplex sheets: e.g. [1,2, 3,4, 5,6] -> [5,6, 3,4, 1,2]
      final pairCount = (count / 2).ceil();
      for (int p = pairCount - 1; p >= 0; p--) {
        final first = p * 2;
        final second = first + 1;
        if (first < count) targetIndices.add(first);
        if (second < count) targetIndices.add(second);
      }
    } else {
      // Direct reverse N..1
      for (int i = count - 1; i >= 0; i--) {
        targetIndices.add(i);
      }
    }

    final outputDoc = sf.PdfDocument();
    outputDoc.pageSettings.margins.all = 0;

    for (int idx = 0; idx < targetIndices.length; idx++) {
      final srcIdx = targetIndices[idx];
      onProgress?.call(
        0.20 + (0.70 * (idx / targetIndices.length)),
        'Placing Page ${srcIdx + 1} at position ${idx + 1}/$count...',
      );

      final srcPage = doc.pages[srcIdx];
      final isLandscape = srcPage.size.width > srcPage.size.height;

      outputDoc.pageSettings.orientation = isLandscape
          ? sf.PdfPageOrientation.landscape
          : sf.PdfPageOrientation.portrait;
      outputDoc.pageSettings.size = Size(
        min(srcPage.size.width, srcPage.size.height),
        max(srcPage.size.width, srcPage.size.height),
      );

      final outPage = outputDoc.pages.add();
      final tpl = srcPage.createTemplate();
      outPage.graphics.drawPdfTemplate(tpl, const Offset(0, 0));
    }

    onProgress?.call(0.92, 'Saving reversed PDF to Local Vault...');
    final outBytes = outputDoc.saveSync();
    outputDoc.dispose();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback:
          '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_reversed',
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

    onProgress?.call(1.0, 'Page reversal complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: count,
      sizeBytes: outBytes.length,
    );
  }
}
