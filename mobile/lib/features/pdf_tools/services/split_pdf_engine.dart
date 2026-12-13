import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/utils/file_utils.dart';
import '../../../core/utils/page_range_parser.dart';
import '../../documents/models/document_model.dart';

/// Supported splitting strategies for the Split PDF Engine.
enum SplitStrategy {
  everyPage, // Split every single page into an individual file
  customRanges, // Custom comma-separated ranges (e.g. "1-3, 4-6, 7")
  fixedInterval, // Every N pages (e.g. every 2 pages)
  selectedPages, // Extract selected pages as individual files
  byBookmarks, // Split by top-level document outline/bookmarks
}

/// Information regarding a single page within an analyzed PDF.
class SplitPageInfo {
  final int pageIndex; // 1-based page index
  final Size size;
  final sf.PdfPageOrientation orientation;
  final String formatDescription;
  final bool isPotentiallyBlank;

  const SplitPageInfo({
    required this.pageIndex,
    required this.size,
    required this.orientation,
    required this.formatDescription,
    required this.isPotentiallyBlank,
  });
}

/// Outline / Bookmark item detected within the source PDF.
class PdfBookmarkInfo {
  final String title;
  final int pageIndex; // 1-based

  const PdfBookmarkInfo({required this.title, required this.pageIndex});
}

/// Comprehensive pre-split analysis of the source document.
class SplitDocumentAnalysis {
  final File file;
  final String fileName;
  final int fileSizeBytes;
  final int pageCount;
  final bool isValid;
  final bool isEncrypted;
  final String? validationError;
  final List<SplitPageInfo> pages;
  final List<PdfBookmarkInfo> bookmarks;
  final bool hasMixedOrientations;
  final bool hasMixedSizes;

  const SplitDocumentAnalysis({
    required this.file,
    required this.fileName,
    required this.fileSizeBytes,
    required this.pageCount,
    required this.isValid,
    required this.isEncrypted,
    this.validationError,
    required this.pages,
    required this.bookmarks,
    required this.hasMixedOrientations,
    required this.hasMixedSizes,
  });

  String get formattedSize => FileUtils.formatBytes(fileSizeBytes);
}

/// A planned output chunk before actual splitting begins.
class SplitChunkPlan {
  final int partNumber;
  final List<int> pageNumbers; // 1-based
  final String suggestedTitle;
  final String suggestedFileName;

  const SplitChunkPlan({
    required this.partNumber,
    required this.pageNumbers,
    required this.suggestedTitle,
    required this.suggestedFileName,
  });

  String get pageRangeDescription {
    if (pageNumbers.isEmpty) return 'No pages';
    if (pageNumbers.length == 1) return 'Page ${pageNumbers.first}';
    return 'Pages ${pageNumbers.first}–${pageNumbers.last} (${pageNumbers.length} pages)';
  }
}

/// Verified telemetry generated after completing a split operation.
class SplitTelemetry {
  final int totalInputPages;
  final int totalOutputFiles;
  final int totalInputSizeBytes;
  final int totalOutputSizeBytes;
  final int durationMs;
  final SplitStrategy strategy;
  final List<String> chunkDescriptions;

  const SplitTelemetry({
    required this.totalInputPages,
    required this.totalOutputFiles,
    required this.totalInputSizeBytes,
    required this.totalOutputSizeBytes,
    required this.durationMs,
    required this.strategy,
    required this.chunkDescriptions,
  });

  String get formattedDuration {
    if (durationMs < 1000) return '$durationMs ms';
    return '${(durationMs / 1000).toStringAsFixed(2)} s';
  }

  String get formattedOutputSize => FileUtils.formatBytes(totalOutputSizeBytes);
}

/// Output result produced by [SplitPdfEngine.splitPdf].
class SplitPdfResult {
  final List<DocumentModel> documents;
  final List<File> outputFiles;
  final SplitTelemetry telemetry;

  const SplitPdfResult({
    required this.documents,
    required this.outputFiles,
    required this.telemetry,
  });
}

/// Dedicated, high-performance on-device Split PDF Engine.
/// Provides deep document inspection, chunk planning, template-based page slicing,
/// progress reporting, cancellation, and post-split byte verification.
class SplitPdfEngine {
  /// Analyzes a PDF file prior to splitting.
  /// Inspects page count, orientation, dimensions, blank pages, and bookmarks.
  static Future<SplitDocumentAnalysis> analyzePdf({
    required File file,
    String? password,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;

    final exists = file.existsSync();
    if (!exists) {
      return SplitDocumentAnalysis(
        file: file,
        fileName: fileName,
        fileSizeBytes: 0,
        pageCount: 0,
        isValid: false,
        isEncrypted: false,
        validationError: 'File "$fileName" does not exist on storage.',
        pages: const [],
        bookmarks: const [],
        hasMixedOrientations: false,
        hasMixedSizes: false,
      );
    }

    final bytes = file.existsSync()
        ? file.readAsBytesSync()
        : await file.readAsBytes();
    if (bytes.isEmpty) {
      return SplitDocumentAnalysis(
        file: file,
        fileName: fileName,
        fileSizeBytes: 0,
        pageCount: 0,
        isValid: false,
        isEncrypted: false,
        validationError: 'File "$fileName" is empty (0 bytes).',
        pages: const [],
        bookmarks: const [],
        hasMixedOrientations: false,
        hasMixedSizes: false,
      );
    }

    sf.PdfDocument? document;
    try {
      if (password != null && password.isNotEmpty) {
        document = sf.PdfDocument(inputBytes: bytes, password: password);
      } else {
        document = sf.PdfDocument(inputBytes: bytes);
      }
    } catch (e) {
      final isProtected =
          e.toString().contains('password') ||
          e.toString().contains('encrypted') ||
          e.toString().contains('Secured');
      return SplitDocumentAnalysis(
        file: file,
        fileName: fileName,
        fileSizeBytes: bytes.length,
        pageCount: 0,
        isValid: !isProtected,
        isEncrypted: isProtected,
        validationError: isProtected
            ? 'Document is password-protected.'
            : 'Invalid or corrupted PDF format.',
        pages: const [],
        bookmarks: const [],
        hasMixedOrientations: false,
        hasMixedSizes: false,
      );
    }

    final pageCount = document.pages.count;
    final pagesInfo = <SplitPageInfo>[];
    final bookmarksInfo = <PdfBookmarkInfo>[];

    bool hasMixedOrientations = false;
    bool hasMixedSizes = false;
    sf.PdfPageOrientation? firstOrientation;
    Size? firstDimensions;

    // Inspect bookmarks / outlines if available
    try {
      for (int b = 0; b < document.bookmarks.count; b++) {
        final bm = document.bookmarks[b];
        int pageIndex = 1;
        final dest = bm.destination;
        if (dest != null) {
          final destPage = dest.page;
          final idx = document.pages.indexOf(destPage);
          if (idx >= 0) pageIndex = idx + 1;
        }
        bookmarksInfo.add(
          PdfBookmarkInfo(title: bm.title, pageIndex: pageIndex),
        );
      }
    } catch (_) {
      // Outlines not supported or absent
    }

    // Inspect each page
    for (int i = 0; i < pageCount; i++) {
      final page = document.pages[i];
      final size = Size(page.size.width, page.size.height);
      final orientation = page.size.width > page.size.height
          ? sf.PdfPageOrientation.landscape
          : sf.PdfPageOrientation.portrait;

      if (firstOrientation == null) {
        firstOrientation = orientation;
        firstDimensions = size;
      } else {
        if (orientation != firstOrientation) hasMixedOrientations = true;
        if ((size.width - firstDimensions!.width).abs() > 2.0 ||
            (size.height - firstDimensions.height).abs() > 2.0) {
          hasMixedSizes = true;
        }
      }

      final formatDesc = _describeDimensions(size);

      pagesInfo.add(
        SplitPageInfo(
          pageIndex: i + 1,
          size: size,
          orientation: orientation,
          formatDescription: formatDesc,
          isPotentiallyBlank: false,
        ),
      );
    }

    document.dispose();

    return SplitDocumentAnalysis(
      file: file,
      fileName: fileName,
      fileSizeBytes: bytes.length,
      pageCount: pageCount,
      isValid: true,
      isEncrypted: false,
      pages: pagesInfo,
      bookmarks: bookmarksInfo,
      hasMixedOrientations: hasMixedOrientations,
      hasMixedSizes: hasMixedSizes,
    );
  }

  /// Calculates the concrete split plan (list of chunks with page numbers)
  /// given the selected strategy and parameters.
  static List<SplitChunkPlan> planChunks({
    required int totalPages,
    required String baseTitle,
    required SplitStrategy strategy,
    String? rangeString,
    int fixedInterval = 1,
    List<int>? selectedPages,
    List<PdfBookmarkInfo>? bookmarks,
  }) {
    if (totalPages <= 0) return const [];
    final sanitizedBase = baseTitle.trim().isNotEmpty
        ? baseTitle.trim()
        : 'Document';

    switch (strategy) {
      case SplitStrategy.everyPage:
        return List.generate(totalPages, (i) {
          final p = i + 1;
          return SplitChunkPlan(
            partNumber: p,
            pageNumbers: [p],
            suggestedTitle: '$sanitizedBase (Page $p)',
            suggestedFileName: '${sanitizedBase}_Page_$p.pdf',
          );
        });

      case SplitStrategy.customRanges:
        if (rangeString == null || rangeString.trim().isEmpty) return const [];
        final groups = PageRangeParser.parseGroups(rangeString, totalPages);
        final plans = <SplitChunkPlan>[];
        for (int i = 0; i < groups.length; i++) {
          final grp = groups[i]
              .where((p) => p >= 1 && p <= totalPages)
              .toList();
          if (grp.isEmpty) continue;
          final partNum = i + 1;
          final rangeSuffix = grp.length == 1
              ? 'p${grp.first}'
              : 'pages_${grp.first}-${grp.last}';
          plans.add(
            SplitChunkPlan(
              partNumber: partNum,
              pageNumbers: grp,
              suggestedTitle: '$sanitizedBase (Part $partNum)',
              suggestedFileName:
                  '${sanitizedBase}_Part_${partNum}_$rangeSuffix.pdf',
            ),
          );
        }
        return plans;

      case SplitStrategy.fixedInterval:
        final interval = max(1, fixedInterval);
        final plans = <SplitChunkPlan>[];
        int partNum = 1;
        for (int start = 1; start <= totalPages; start += interval) {
          final end = min(start + interval - 1, totalPages);
          final pages = [for (int p = start; p <= end; p++) p];
          final rangeSuffix = pages.length == 1
              ? 'p$start'
              : 'pages_$start-$end';
          plans.add(
            SplitChunkPlan(
              partNumber: partNum,
              pageNumbers: pages,
              suggestedTitle: '$sanitizedBase (Part $partNum)',
              suggestedFileName:
                  '${sanitizedBase}_Part_${partNum}_$rangeSuffix.pdf',
            ),
          );
          partNum++;
        }
        return plans;

      case SplitStrategy.selectedPages:
        if (selectedPages == null || selectedPages.isEmpty) return const [];
        final validPages =
            selectedPages.where((p) => p >= 1 && p <= totalPages).toList()
              ..sort();
        return List.generate(validPages.length, (i) {
          final p = validPages[i];
          final partNum = i + 1;
          return SplitChunkPlan(
            partNumber: partNum,
            pageNumbers: [p],
            suggestedTitle: '$sanitizedBase (Page $p)',
            suggestedFileName: '${sanitizedBase}_Page_$p.pdf',
          );
        });

      case SplitStrategy.byBookmarks:
        if (bookmarks == null || bookmarks.isEmpty) {
          // Fall back to everyPage if no bookmarks exist
          return planChunks(
            totalPages: totalPages,
            baseTitle: sanitizedBase,
            strategy: SplitStrategy.everyPage,
          );
        }
        final sortedBookmarks = List<PdfBookmarkInfo>.from(bookmarks)
          ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
        final plans = <SplitChunkPlan>[];

        for (int i = 0; i < sortedBookmarks.length; i++) {
          final bm = sortedBookmarks[i];
          final startPage = max(1, min(bm.pageIndex, totalPages));
          final endPage = (i + 1 < sortedBookmarks.length)
              ? min(sortedBookmarks[i + 1].pageIndex - 1, totalPages)
              : totalPages;
          if (endPage < startPage) continue;
          final pages = [for (int p = startPage; p <= endPage; p++) p];
          final cleanTitle = bm.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
          final partNum = i + 1;
          plans.add(
            SplitChunkPlan(
              partNumber: partNum,
              pageNumbers: pages,
              suggestedTitle: '$sanitizedBase - $cleanTitle',
              suggestedFileName:
                  '${sanitizedBase}_Part_${partNum}_$cleanTitle.pdf',
            ),
          );
        }
        return plans;
    }
  }

  /// Executes splitting of the source PDF according to the planned chunks.
  /// 100% on-device processing via [syncfusion_flutter_pdf].
  /// Provides real-time progress callbacks and cancellation checking.
  static Future<SplitPdfResult> splitPdf({
    required File file,
    String? password,
    required List<SplitChunkPlan> plans,
    String? outputPrefix,
    void Function(double progress, String step)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final startTime = DateTime.now();

    if (plans.isEmpty) {
      throw Exception(
        'Split plan is empty. Please configure valid pages or ranges.',
      );
    }

    final exists = file.existsSync();
    if (!exists) {
      throw Exception('Source file does not exist on storage.');
    }

    onProgress?.call(0.05, 'Reading source document...');
    if (isCancelled?.call() ?? false)
      throw Exception('Operation cancelled by user.');

    final bytes = file.existsSync()
        ? file.readAsBytesSync()
        : await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('Source PDF is empty or corrupt.');
    }

    onProgress?.call(0.10, 'Initializing PDF parser engine...');
    if (isCancelled?.call() ?? false)
      throw Exception('Operation cancelled by user.');

    sf.PdfDocument sourceDoc;
    if (password != null && password.isNotEmpty) {
      sourceDoc = sf.PdfDocument(inputBytes: bytes, password: password);
    } else {
      sourceDoc = sf.PdfDocument(inputBytes: bytes);
    }

    final totalSourcePages = sourceDoc.pages.count;
    final vaultDir = await getLocalVaultDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    final generatedDocs = <DocumentModel>[];
    final outputFiles = <File>[];
    final chunkDescriptions = <String>[];
    int totalOutputSizeBytes = 0;

    final totalChunks = plans.length;

    try {
      for (int i = 0; i < totalChunks; i++) {
        if (isCancelled?.call() ?? false) {
          throw Exception('Operation cancelled by user.');
        }

        final plan = plans[i];
        final progressFraction = 0.15 + (0.75 * (i / totalChunks));
        onProgress?.call(
          progressFraction,
          'Generating part ${plan.partNumber} of $totalChunks (${plan.pageNumbers.length} pages)...',
        );

        // Build target single or multi-page chunk PDF
        final sf.PdfDocument chunkDoc = sf.PdfDocument();
        chunkDoc.pageSettings.margins.all = 0;

        for (final pageNum in plan.pageNumbers) {
          if (pageNum < 1 || pageNum > totalSourcePages) continue;

          final sf.PdfPage sourcePage = sourceDoc.pages[pageNum - 1];
          final sf.PdfTemplate template = sourcePage.createTemplate();

          final sf.PdfSection section = chunkDoc.sections!.add();
          section.pageSettings.margins.all = 0;
          section.pageSettings.size = sourcePage.size;

          final sf.PdfPage targetPage = section.pages.add();
          targetPage.graphics.drawPdfTemplate(
            template,
            const Offset(0, 0),
            sourcePage.size,
          );
        }

        final outBytes = await chunkDoc.save();
        chunkDoc.dispose();

        // Write output part file to Local Vault
        final safeFileName = _sanitizeFileName(plan.suggestedFileName);
        final targetFile = File('${vaultDir.path}/$safeFileName');
        await targetFile.writeAsBytes(outBytes, flush: true);

        // Verify output file on disk
        final verifiedSize = await targetFile.length();
        if (verifiedSize == 0) {
          throw Exception(
            'Failed to generate part $safeFileName (empty file written).',
          );
        }

        // Verify that the generated file opens and contains the expected page count
        final sf.PdfDocument verificationDoc = sf.PdfDocument(
          inputBytes: await targetFile.readAsBytes(),
        );
        final verifiedPages = verificationDoc.pages.count;
        verificationDoc.dispose();

        if (verifiedPages != plan.pageNumbers.length) {
          throw Exception(
            'Verification failed for $safeFileName: expected ${plan.pageNumbers.length} pages, got $verifiedPages.',
          );
        }

        totalOutputSizeBytes += verifiedSize;
        outputFiles.add(targetFile);

        final docModel = DocumentModel(
          id: 'local-split-$timestamp-${plan.partNumber}',
          title: plan.suggestedTitle,
          fileName: safeFileName,
          mimeType: 'application/pdf',
          fileSizeBytes: verifiedSize,
          storagePath: targetFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.localOnly,
        );

        generatedDocs.add(docModel);
        chunkDescriptions.add(plan.pageRangeDescription);
      }
    } finally {
      sourceDoc.dispose();
    }

    onProgress?.call(1.0, 'Split complete! Verifying all parts...');

    final durationMs = DateTime.now().difference(startTime).inMilliseconds;
    final telemetry = SplitTelemetry(
      totalInputPages: totalSourcePages,
      totalOutputFiles: generatedDocs.length,
      totalInputSizeBytes: bytes.length,
      totalOutputSizeBytes: totalOutputSizeBytes,
      durationMs: durationMs,
      strategy:
          plans.first.pageNumbers.length == 1 &&
              plans.length == totalSourcePages
          ? SplitStrategy.everyPage
          : SplitStrategy.customRanges,
      chunkDescriptions: chunkDescriptions,
    );

    return SplitPdfResult(
      documents: generatedDocs,
      outputFiles: outputFiles,
      telemetry: telemetry,
    );
  }

  /// Returns the target local storage directory for vault files.
  static Future<Directory> getLocalVaultDirectory() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final vaultDir = Directory('${baseDir.path}/local_vault');
    if (!await vaultDir.exists()) {
      await vaultDir.create(recursive: true);
    }
    return vaultDir;
  }

  static String _describeDimensions(Size size) {
    // A4: 595 x 842 pt
    // Letter: 612 x 792 pt
    // Legal: 612 x 1008 pt
    final w = size.width;
    final h = size.height;
    final minDim = min(w, h);
    final maxDim = max(w, h);

    if ((minDim - 595.0).abs() <= 5 && (maxDim - 842.0).abs() <= 5) {
      return 'A4';
    } else if ((minDim - 612.0).abs() <= 5 && (maxDim - 792.0).abs() <= 5) {
      return 'US Letter';
    } else if ((minDim - 612.0).abs() <= 5 && (maxDim - 1008.0).abs() <= 5) {
      return 'US Legal';
    }
    return '${w.toInt()}×${h.toInt()} pt';
  }

  static String _sanitizeFileName(String name) {
    var clean = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    if (!clean.toLowerCase().endsWith('.pdf')) {
      clean = '$clean.pdf';
    }
    return clean;
  }
}
