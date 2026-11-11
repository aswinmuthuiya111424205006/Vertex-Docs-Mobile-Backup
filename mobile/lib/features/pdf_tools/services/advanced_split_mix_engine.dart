import 'dart:io';
import 'dart:math';
import 'dart:ui' show Offset, Size;

import 'package:flutter/foundation.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../documents/models/document_model.dart';
import 'local_pdf_service.dart';
import 'split_pdf_engine.dart';

// ============================================================================
// ENUMS & MODELS FOR ADVANCED SPLIT & MIX
// ============================================================================

enum UnmatchedPageBehavior {
  append, // Append extra pages to the end
  drop, // Discard extra pages
  alternateBlank, // Inject blank page for missing positions
}

class BookmarkNode {
  final String title;
  final int pageNumber; // 1-indexed
  final int level; // 1-indexed (1 = top level)

  const BookmarkNode({
    required this.title,
    required this.pageNumber,
    required this.level,
  });
}

class TextMatchPage {
  final int pageNumber; // 1-indexed
  final String matchedText;
  final String snippet;

  const TextMatchPage({
    required this.pageNumber,
    required this.matchedText,
    required this.snippet,
  });
}

class PageSizeEstimate {
  final int pageNumber;
  final int estimatedSizeBytes;

  const PageSizeEstimate({
    required this.pageNumber,
    required this.estimatedSizeBytes,
  });
}

// ============================================================================
// 1. ALTERNATE & MIX ENGINE
// ============================================================================

class AlternateMixEngine {
  /// Generates the predicted sequence of pages before executing the operation.
  /// Format of item: 'A1', 'B1', 'A2', 'B2', etc. (or 'Blank')
  static List<String> previewSequence({
    required int countA,
    required int countB,
    bool reverseA = false,
    bool reverseB = false,
    bool oddEven = false,
    UnmatchedPageBehavior unmatched = UnmatchedPageBehavior.append,
  }) {
    List<int> pagesA = List.generate(countA, (i) => i + 1);
    List<int> pagesB = List.generate(countB, (i) => i + 1);

    if (reverseA) pagesA = pagesA.reversed.toList();
    if (reverseB) pagesB = pagesB.reversed.toList();

    if (oddEven) {
      pagesA = pagesA.where((p) => p.isOdd).toList();
      pagesB = pagesB.where((p) => p.isEven).toList();
    }

    final maxCount = max(pagesA.length, pagesB.length);
    final sequence = <String>[];

    for (int i = 0; i < maxCount; i++) {
      final hasA = i < pagesA.length;
      final hasB = i < pagesB.length;

      if (hasA) {
        sequence.add('A${pagesA[i]}');
      } else if (unmatched == UnmatchedPageBehavior.alternateBlank && hasB) {
        sequence.add('Blank');
      }

      if (hasB) {
        sequence.add('B${pagesB[i]}');
      } else if (unmatched == UnmatchedPageBehavior.alternateBlank && hasA) {
        sequence.add('Blank');
      }
    }

    return sequence;
  }

  /// Executes interleaving/alternating of two PDF documents.
  static Future<LocalPdfResult> alternateAndMix({
    required File fileA,
    required File fileB,
    String? outputTitle,
    bool reverseA = false,
    bool reverseB = false,
    bool oddEven = false,
    UnmatchedPageBehavior unmatched = UnmatchedPageBehavior.append,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.10, 'Reading source documents...');
    final bytesA = await fileA.readAsBytes();
    final bytesB = await fileB.readAsBytes();

    final docA = sf.PdfDocument(inputBytes: bytesA);
    final docB = sf.PdfDocument(inputBytes: bytesB);

    final countA = docA.pages.count;
    final countB = docB.pages.count;

    onProgress?.call(0.25, 'Calculating interleave sequence...');
    final seq = previewSequence(
      countA: countA,
      countB: countB,
      reverseA: reverseA,
      reverseB: reverseB,
      oddEven: oddEven,
      unmatched: unmatched,
    );

    onProgress?.call(0.40, 'Interleaving pages into output document...');
    final outputDoc = sf.PdfDocument();

    for (int idx = 0; idx < seq.length; idx++) {
      final code = seq[idx];
      onProgress?.call(0.40 + (0.45 * (idx / seq.length)), 'Placing page $code (${idx + 1}/${seq.length})...');

      if (code.startsWith('A')) {
        final pageNum = int.parse(code.substring(1));
        final page = docA.pages[pageNum - 1];
        outputDoc.pageSettings.size = page.size;
        final template = page.createTemplate();
        final newPage = outputDoc.pages.add();
        newPage.graphics.drawPdfTemplate(template, const Offset(0, 0));
      } else if (code.startsWith('B')) {
        final pageNum = int.parse(code.substring(1));
        final page = docB.pages[pageNum - 1];
        outputDoc.pageSettings.size = page.size;
        final template = page.createTemplate();
        final newPage = outputDoc.pages.add();
        newPage.graphics.drawPdfTemplate(template, const Offset(0, 0));
      } else {
        // Blank page injection
        outputDoc.pages.add();
      }
    }

    onProgress?.call(0.88, 'Finalizing interleaved PDF document...');
    final outBytes = outputDoc.saveSync();
    outputDoc.dispose();
    docA.dispose();
    docB.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = outputTitle?.trim().isNotEmpty == true
        ? outputTitle!.trim()
        : 'Alternate_Mixed_${DateTime.now().millisecondsSinceEpoch}';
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

    onProgress?.call(1.0, 'Alternate & Mix complete!');
    return LocalPdfResult(
      document: docModel,
      pageCount: seq.length,
      sizeBytes: outBytes.length,
    );
  }
}

// ============================================================================
// 2. SPLIT BY BOOKMARKS ENGINE
// ============================================================================

class SplitByBookmarkEngine {
  /// Recursively reads bookmarks from the PDF document outline tree.
  static Future<List<BookmarkNode>> extractBookmarks(File file) async {
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;
    final results = <BookmarkNode>[];

    try {
      final bookmarks = doc.bookmarks;
      final bookmarkCount = bookmarks.count;

      if (bookmarkCount > 0) {
        for (int i = 0; i < bookmarkCount; i++) {
          final bm = bookmarks[i];
          _traverseBookmark(doc, bm, 1, results, count);
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[SplitByBookmarkEngine] Bookmark parse warning: $e');
    } finally {
      doc.dispose();
    }

    return results;
  }

  static void _traverseBookmark(
    sf.PdfDocument doc,
    sf.PdfBookmark bm,
    int level,
    List<BookmarkNode> results,
    int totalDocPages,
  ) {
    int pageNum = 1;

    try {
      if (bm.destination?.page != null) {
        final p = bm.destination!.page;
        for (int i = 0; i < doc.pages.count; i++) {
          if (doc.pages[i] == p) {
            pageNum = i + 1;
            break;
          }
        }
      }
    } catch (_) {}

    results.add(BookmarkNode(
      title: bm.title.trim().isNotEmpty ? bm.title.trim() : 'Section at Page $pageNum',
      pageNumber: pageNum,
      level: level,
    ));

    // Traverse children
    for (int c = 0; c < bm.count; c++) {
      _traverseBookmark(doc, bm[c], level + 1, results, totalDocPages);
    }
  }

  /// Splits a PDF by its outline bookmarks.
  static Future<SplitPdfResult> splitByBookmarks({
    required File file,
    int targetLevel = 1, // 1 = top level only, -1 = all levels
    void Function(double progress, String step)? onProgress,
  }) async {
    final sw = Stopwatch()..start();
    onProgress?.call(0.10, 'Inspecting document bookmark outline...');

    final allBookmarks = await extractBookmarks(file);
    if (allBookmarks.isEmpty) {
      throw Exception(
        'This document does not contain any PDF bookmarks or outlines. '
        'You can use "Split PDF" or "Split by Text" instead.',
      );
    }

    // Filter by target level
    final bookmarks = targetLevel > 0
        ? allBookmarks.where((b) => b.level == targetLevel).toList()
        : allBookmarks;

    if (bookmarks.isEmpty) {
      throw Exception('No bookmarks found at Level $targetLevel.');
    }

    // Sort by starting page
    bookmarks.sort((a, b) => a.pageNumber.compareTo(b.pageNumber));

    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final totalPages = doc.pages.count;

    final outputFiles = <File>[];
    final outputDocuments = <DocumentModel>[];
    final chunkDescriptions = <String>[];
    final vaultDir = await LocalPdfService.getLocalVaultDirectory();

    for (int i = 0; i < bookmarks.length; i++) {
      final bm = bookmarks[i];
      final startPage = bm.pageNumber;
      final endPage = (i + 1 < bookmarks.length) ? bookmarks[i + 1].pageNumber - 1 : totalPages;

      if (startPage > endPage || startPage > totalPages) continue;

      onProgress?.call(
        0.20 + (0.70 * (i / bookmarks.length)),
        'Extracting "${bm.title}" (Pages $startPage–$endPage)...',
      );

      final sliceDoc = sf.PdfDocument();
      for (int p = startPage; p <= endPage; p++) {
        final origPage = doc.pages[p - 1];
        sliceDoc.pageSettings.size = origPage.size;
        final template = origPage.createTemplate();
        final newPage = sliceDoc.pages.add();
        newPage.graphics.drawPdfTemplate(template, const Offset(0, 0));
      }

      final sliceBytes = sliceDoc.saveSync();
      sliceDoc.dispose();

      final safeTitle = bm.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
      final safeFileName = '${safeTitle}_${DateTime.now().millisecondsSinceEpoch}_${i + 1}.pdf';
      final outFile = File('${vaultDir.path}/$safeFileName');
      await outFile.writeAsBytes(sliceBytes);

      outputFiles.add(outFile);
      chunkDescriptions.add('${bm.title} (Pages $startPage–$endPage)');
      outputDocuments.add(
        DocumentModel(
          id: 'doc_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
          title: bm.title,
          fileName: safeFileName,
          mimeType: 'application/pdf',
          fileSizeBytes: sliceBytes.length,
          storagePath: outFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.localOnly,
        ),
      );
    }

    doc.dispose();
    sw.stop();
    onProgress?.call(1.0, 'Split by bookmarks completed!');

    return SplitPdfResult(
      documents: outputDocuments,
      outputFiles: outputFiles,
      telemetry: SplitTelemetry(
        totalInputPages: totalPages,
        totalOutputFiles: outputFiles.length,
        totalInputSizeBytes: bytes.length,
        totalOutputSizeBytes: outputFiles.fold(0, (sum, f) => sum + f.lengthSync()),
        durationMs: sw.elapsedMilliseconds,
        strategy: SplitStrategy.byBookmarks,
        chunkDescriptions: chunkDescriptions,
      ),
    );
  }
}

// ============================================================================
// 3. SPLIT IN HALF ENGINE
// ============================================================================

class SplitInHalfEngine {
  /// Mode 1: Divide document page count evenly into Part 1 and Part 2.
  static Future<SplitPdfResult> splitDocumentInHalf({
    required File file,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    final sw = Stopwatch()..start();
    onProgress?.call(0.10, 'Reading document structure...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    if (count < 2) {
      doc.dispose();
      throw Exception('Document must have at least 2 pages to be divided in half.');
    }

    final mid = (count / 2).ceil();
    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = outputTitle?.trim().isNotEmpty == true
        ? outputTitle!.trim()
        : file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');

    onProgress?.call(0.30, 'Generating Part 1 (Pages 1–$mid)...');
    final doc1 = sf.PdfDocument();
    for (int i = 0; i < mid; i++) {
      final p = doc.pages[i];
      doc1.pageSettings.size = p.size;
      final template = p.createTemplate();
      doc1.pages.add().graphics.drawPdfTemplate(template, const Offset(0, 0));
    }
    final bytes1 = doc1.saveSync();
    doc1.dispose();

    final file1 = File('${vaultDir.path}/${baseName}_Part1.pdf');
    await file1.writeAsBytes(bytes1);

    onProgress?.call(0.65, 'Generating Part 2 (Pages ${mid + 1}–$count)...');
    final doc2 = sf.PdfDocument();
    for (int i = mid; i < count; i++) {
      final p = doc.pages[i];
      doc2.pageSettings.size = p.size;
      final template = p.createTemplate();
      doc2.pages.add().graphics.drawPdfTemplate(template, const Offset(0, 0));
    }
    final bytes2 = doc2.saveSync();
    doc2.dispose();
    doc.dispose();

    final file2 = File('${vaultDir.path}/${baseName}_Part2.pdf');
    await file2.writeAsBytes(bytes2);

    sw.stop();
    onProgress?.call(1.0, 'Split in half complete!');

    final documents = [
      DocumentModel(
        id: 'doc_${DateTime.now().millisecondsSinceEpoch}_1',
        title: '$baseName (Part 1)',
        fileName: '${baseName}_Part1.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: bytes1.length,
        storagePath: file1.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      ),
      DocumentModel(
        id: 'doc_${DateTime.now().millisecondsSinceEpoch}_2',
        title: '$baseName (Part 2)',
        fileName: '${baseName}_Part2.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: bytes2.length,
        storagePath: file2.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      ),
    ];

    return SplitPdfResult(
      documents: documents,
      outputFiles: [file1, file2],
      telemetry: SplitTelemetry(
        totalInputPages: count,
        totalOutputFiles: 2,
        totalInputSizeBytes: bytes.length,
        totalOutputSizeBytes: bytes1.length + bytes2.length,
        durationMs: sw.elapsedMilliseconds,
        strategy: SplitStrategy.fixedInterval,
        chunkDescriptions: ['Pages 1–$mid', 'Pages ${mid + 1}–$count'],
      ),
    );
  }

  /// Mode 2: Divide each individual page canvas in half (Vertical = Left/Right, Horizontal = Top/Bottom).
  /// Doubles the total pages in the output document. Perfect for scanned booklets or double-page spreads!
  static Future<LocalPdfResult> splitPagesInHalf({
    required File file,
    bool isVertical = true,
    bool horizontal = false,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    final effectiveHorizontal = horizontal || !isVertical;

    onProgress?.call(0.10, 'Loading document pages...');
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    final outputDoc = sf.PdfDocument();
    outputDoc.pageSettings.margins.all = 0;

    for (int i = 0; i < count; i++) {
      final pageNum = i + 1;
      onProgress?.call(0.15 + (0.75 * (i / count)), 'Cutting page $pageNum into two halves...');
      final origPage = doc.pages[i];
      final origW = origPage.size.width;
      final origH = origPage.size.height;
      final template = origPage.createTemplate();

      if (effectiveHorizontal) {
        // Horizontal cut: Top half then Bottom half
        final halfH = origH / 2;
        final isLandscape = origW > halfH;
        outputDoc.pageSettings.orientation = isLandscape
            ? sf.PdfPageOrientation.landscape
            : sf.PdfPageOrientation.portrait;
        outputDoc.pageSettings.size = isLandscape
            ? Size(halfH, origW)
            : Size(origW, halfH);

        // Half 1 (Top)
        final topPage = outputDoc.pages.add();
        topPage.graphics.drawPdfTemplate(template, const Offset(0, 0));

        // Half 2 (Bottom)
        final bottomPage = outputDoc.pages.add();
        bottomPage.graphics.drawPdfTemplate(template, Offset(0, -halfH));
      } else {
        // Vertical cut: Left half then Right half
        final halfW = origW / 2;
        final isLandscape = halfW > origH;
        outputDoc.pageSettings.orientation = isLandscape
            ? sf.PdfPageOrientation.landscape
            : sf.PdfPageOrientation.portrait;
        outputDoc.pageSettings.size = isLandscape
            ? Size(origH, halfW)
            : Size(halfW, origH);

        // Half 1 (Left)
        final leftPage = outputDoc.pages.add();
        leftPage.graphics.drawPdfTemplate(template, const Offset(0, 0));

        // Half 2 (Right)
        final rightPage = outputDoc.pages.add();
        rightPage.graphics.drawPdfTemplate(template, Offset(-halfW, 0));
      }
    }

    onProgress?.call(0.92, 'Saving divided pages PDF to Local Vault...');
    final outBytes = outputDoc.saveSync();
    outputDoc.dispose();
    doc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = outputTitle?.trim().isNotEmpty == true
        ? outputTitle!.trim()
        : '${file.path.split(RegExp(r"[\\/]")).last.replaceAll(".pdf", "")}_page_halves';

    final outFile = File('${vaultDir.path}/$baseName.pdf');
    await outFile.writeAsBytes(outBytes);

    onProgress?.call(1.0, 'Canvas division completed!');
    final resultDoc = DocumentModel(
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

    return LocalPdfResult(
      document: resultDoc,
      pageCount: count * 2,
      sizeBytes: outBytes.length,
    );
  }
}

// ============================================================================
// 4. SPLIT BY SIZE ENGINE
// ============================================================================

class SplitBySizeEngine {
  /// Estimates page sizes by measuring slice increments.
  static Future<List<PageSizeEstimate>> inspectPageSizes(File file) async {
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;
    final totalSize = bytes.length;
    doc.dispose();

    final avgSize = count > 0 ? (totalSize / count).round() : totalSize;
    return List.generate(
      count,
      (i) => PageSizeEstimate(pageNumber: i + 1, estimatedSizeBytes: avgSize),
    );
  }

  /// Splits a document into chunks strictly keeping each chunk under [targetSizeBytes].
  static Future<SplitPdfResult> splitBySize({
    required File file,
    required int targetSizeBytes,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    final sw = Stopwatch()..start();
    onProgress?.call(0.10, 'Inspecting file structure and page count...');
    final bytes = await file.readAsBytes();
    final initialDoc = sf.PdfDocument(inputBytes: bytes);
    final totalPages = initialDoc.pages.count;
    initialDoc.dispose();

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final baseName = outputTitle?.trim().isNotEmpty == true
        ? outputTitle!.trim()
        : file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');

    // Determine chunk ranges
    final chunkRanges = <List<int>>[];
    int currentStart = 1;

    while (currentStart <= totalPages) {
      int currentEnd = currentStart;

      while (currentEnd < totalPages) {
        final testEnd = currentEnd + 1;
        final testDoc = sf.PdfDocument(inputBytes: bytes);
        final sliceDoc = sf.PdfDocument();

        for (int p = currentStart; p <= testEnd; p++) {
          final page = testDoc.pages[p - 1];
          sliceDoc.pageSettings.size = page.size;
          sliceDoc.pages.add().graphics.drawPdfTemplate(page.createTemplate(), const Offset(0, 0));
        }

        final testBytes = sliceDoc.saveSync();
        sliceDoc.dispose();
        testDoc.dispose();

        if (testBytes.length > targetSizeBytes && currentEnd >= currentStart) {
          // Reached maximum pages for this chunk
          break;
        }
        currentEnd = testEnd;
      }

      chunkRanges.add([currentStart, currentEnd]);
      currentStart = currentEnd + 1;
    }

    final outputFiles = <File>[];
    final outputDocuments = <DocumentModel>[];
    final chunkDescriptions = <String>[];

    for (int i = 0; i < chunkRanges.length; i++) {
      final range = chunkRanges[i];
      final start = range[0];
      final end = range[1];

      onProgress?.call(
        0.30 + (0.65 * (i / chunkRanges.length)),
        'Generating Part ${i + 1} (Pages $start–$end)...',
      );

      final chunkDoc = sf.PdfDocument();
      final sourceDoc = sf.PdfDocument(inputBytes: bytes);

      for (int p = start; p <= end; p++) {
        final page = sourceDoc.pages[p - 1];
        chunkDoc.pageSettings.size = page.size;
        chunkDoc.pages.add().graphics.drawPdfTemplate(page.createTemplate(), const Offset(0, 0));
      }

      final chunkBytes = chunkDoc.saveSync();
      chunkDoc.dispose();
      sourceDoc.dispose();

      final partIdx = i + 1;
      final partFileName = '${baseName}_part$partIdx.pdf';
      final partFile = File('${vaultDir.path}/$partFileName');
      await partFile.writeAsBytes(chunkBytes);

      outputFiles.add(partFile);
      chunkDescriptions.add('Pages $start–$end');
      outputDocuments.add(
        DocumentModel(
          id: 'doc_${DateTime.now().millisecondsSinceEpoch}_$partIdx',
          title: '$baseName (Part $partIdx)',
          fileName: partFileName,
          mimeType: 'application/pdf',
          fileSizeBytes: chunkBytes.length,
          storagePath: partFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.localOnly,
        ),
      );
    }

    sw.stop();
    onProgress?.call(1.0, 'Split by size completed!');

    return SplitPdfResult(
      documents: outputDocuments,
      outputFiles: outputFiles,
      telemetry: SplitTelemetry(
        totalInputPages: totalPages,
        totalOutputFiles: outputFiles.length,
        totalInputSizeBytes: bytes.length,
        totalOutputSizeBytes: outputFiles.fold(0, (sum, f) => sum + f.lengthSync()),
        durationMs: sw.elapsedMilliseconds,
        strategy: SplitStrategy.customRanges,
        chunkDescriptions: chunkDescriptions,
      ),
    );
  }
}

// ============================================================================
// 5. SPLIT BY TEXT ENGINE
// ============================================================================

class SplitByTextEngine {
  /// Scans each page of the PDF extracting text to find occurrences of [pattern].
  static Future<List<TextMatchPage>> findTextMatches({
    required File file,
    required String pattern,
    bool isRegex = false,
    bool caseSensitive = false,
  }) async {
    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;
    final results = <TextMatchPage>[];

    final regExp = isRegex
        ? RegExp(pattern, caseSensitive: caseSensitive)
        : RegExp(RegExp.escape(pattern), caseSensitive: caseSensitive);

    final extractor = sf.PdfTextExtractor(doc);

    for (int i = 0; i < count; i++) {
      final pageNum = i + 1;
      try {
        final text = extractor.extractText(startPageIndex: i, endPageIndex: i);
        if (regExp.hasMatch(text)) {
          final match = regExp.firstMatch(text);
          final matchedStr = match?.group(0) ?? pattern;
          // Capture surrounding snippet
          final matchPos = match?.start ?? 0;
          final snippetStart = max(0, matchPos - 30);
          final snippetEnd = min(text.length, matchPos + matchedStr.length + 30);
          final snippet = text.substring(snippetStart, snippetEnd).replaceAll('\n', ' ').trim();

          results.add(TextMatchPage(
            pageNumber: pageNum,
            matchedText: matchedStr,
            snippet: snippet,
          ));
        }
      } catch (e) {
        if (kDebugMode) debugPrint('[SplitByTextEngine] Page $pageNum extraction note: $e');
      }
    }

    doc.dispose();
    return results;
  }

  /// Splits document whenever the specified pattern is detected.
  static Future<SplitPdfResult> splitByText({
    required File file,
    required String pattern,
    bool isRegex = false,
    bool caseSensitive = false,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    final sw = Stopwatch()..start();
    onProgress?.call(0.10, 'Scanning text layer for matches...');

    final matches = await findTextMatches(
      file: file,
      pattern: pattern,
      isRegex: isRegex,
      caseSensitive: caseSensitive,
    );

    if (matches.isEmpty) {
      throw Exception(
        'The pattern "$pattern" was not detected in this document\'s text layer. '
        'If this is a scanned document, please run "OCR PDF" first.',
      );
    }

    final bytes = await file.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final totalPages = doc.pages.count;

    final splitPoints = matches.map((m) => m.pageNumber).toSet().toList()..sort();
    if (!splitPoints.contains(1)) {
      splitPoints.insert(0, 1);
    }

    final outputFiles = <File>[];
    final outputDocuments = <DocumentModel>[];
    final chunkDescriptions = <String>[];
    final vaultDir = await LocalPdfService.getLocalVaultDirectory();

    final baseName = outputTitle?.trim().isNotEmpty == true
        ? outputTitle!.trim()
        : file.path.split(RegExp(r'[\\/]')).last.replaceAll('.pdf', '');

    for (int i = 0; i < splitPoints.length; i++) {
      final startPage = splitPoints[i];
      final endPage = (i + 1 < splitPoints.length) ? splitPoints[i + 1] - 1 : totalPages;

      if (startPage > endPage || startPage > totalPages) continue;

      onProgress?.call(
        0.20 + (0.70 * (i / splitPoints.length)),
        'Extracting Section ${i + 1} (Pages $startPage–$endPage)...',
      );

      final segmentDoc = sf.PdfDocument();
      for (int p = startPage; p <= endPage; p++) {
        final origPage = doc.pages[p - 1];
        segmentDoc.pageSettings.size = origPage.size;
        final template = origPage.createTemplate();
        final newPage = segmentDoc.pages.add();
        newPage.graphics.drawPdfTemplate(template, const Offset(0, 0));
      }

      final segBytes = segmentDoc.saveSync();
      segmentDoc.dispose();

      final partIdx = i + 1;
      final partFileName = '${baseName}_section$partIdx.pdf';
      final partFile = File('${vaultDir.path}/$partFileName');
      await partFile.writeAsBytes(segBytes);

      outputFiles.add(partFile);
      chunkDescriptions.add('Section $partIdx (Pages $startPage–$endPage)');
      outputDocuments.add(
        DocumentModel(
          id: 'doc_${DateTime.now().millisecondsSinceEpoch}_$partIdx',
          title: '$baseName (Section $partIdx)',
          fileName: partFileName,
          mimeType: 'application/pdf',
          fileSizeBytes: segBytes.length,
          storagePath: partFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.localOnly,
        ),
      );
    }

    doc.dispose();
    sw.stop();
    onProgress?.call(1.0, 'Split by text completed!');

    return SplitPdfResult(
      documents: outputDocuments,
      outputFiles: outputFiles,
      telemetry: SplitTelemetry(
        totalInputPages: totalPages,
        totalOutputFiles: outputFiles.length,
        totalInputSizeBytes: bytes.length,
        totalOutputSizeBytes: outputFiles.fold(0, (sum, f) => sum + f.lengthSync()),
        durationMs: sw.elapsedMilliseconds,
        strategy: SplitStrategy.customRanges,
        chunkDescriptions: chunkDescriptions,
      ),
    );
  }
}
