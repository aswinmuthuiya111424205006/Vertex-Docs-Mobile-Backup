import 'dart:io';
import 'dart:ui' show Offset;

import 'package:archive/archive.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/models/document_model.dart';
import 'local_pdf_service.dart';
import 'split_pdf_engine.dart';

/// Lightweight page size estimate for document inspection.
class PageSizeEstimate {
  final int pageNumber;
  final int estimatedSizeBytes;

  const PageSizeEstimate({
    required this.pageNumber,
    required this.estimatedSizeBytes,
  });
}

/// Represents a single planned or generated partition chunk.
class SplitPartPartition {
  final int partNumber;
  final int startPage; // 1-indexed
  final int endPage; // 1-indexed
  final int estimatedSizeBytes;
  final int actualSizeBytes;
  final bool isSingleOversizedPage;
  final File? file;
  final DocumentModel? document;

  const SplitPartPartition({
    required this.partNumber,
    required this.startPage,
    required this.endPage,
    required this.estimatedSizeBytes,
    this.actualSizeBytes = 0,
    this.isSingleOversizedPage = false,
    this.file,
    this.document,
  });

  int get pageCount => endPage - startPage + 1;

  String get pageRangeLabel =>
      startPage == endPage ? 'Page $startPage' : 'Pages $startPage–$endPage';

  String get formattedSize => actualSizeBytes > 0
      ? FileUtils.formatBytes(actualSizeBytes)
      : FileUtils.formatBytes(estimatedSizeBytes);

  SplitPartPartition copyWith({
    int? partNumber,
    int? startPage,
    int? endPage,
    int? estimatedSizeBytes,
    int? actualSizeBytes,
    bool? isSingleOversizedPage,
    File? file,
    DocumentModel? document,
  }) {
    return SplitPartPartition(
      partNumber: partNumber ?? this.partNumber,
      startPage: startPage ?? this.startPage,
      endPage: endPage ?? this.endPage,
      estimatedSizeBytes: estimatedSizeBytes ?? this.estimatedSizeBytes,
      actualSizeBytes: actualSizeBytes ?? this.actualSizeBytes,
      isSingleOversizedPage:
          isSingleOversizedPage ?? this.isSingleOversizedPage,
      file: file ?? this.file,
      document: document ?? this.document,
    );
  }
}

/// Pre-split partition plan for live preview in the user interface.
class SplitBySizePlan {
  final int totalPages;
  final int originalSizeBytes;
  final int targetSizeBytes;
  final List<SplitPartPartition> projectedParts;
  final List<int> singleOversizedPages;
  final bool hasOversizedPages;

  const SplitBySizePlan({
    required this.totalPages,
    required this.originalSizeBytes,
    required this.targetSizeBytes,
    required this.projectedParts,
    required this.singleOversizedPages,
    required this.hasOversizedPages,
  });
}

/// Comprehensive outcome of a completed Split by Size operation.
class SplitBySizeResult {
  final List<DocumentModel> documents;
  final List<File> outputFiles;
  final List<SplitPartPartition> parts;
  final File? zipFile;
  final int totalInputPages;
  final int totalInputSizeBytes;
  final int targetSizeBytes;
  final Duration duration;
  final bool hasOversizedPages;
  final List<int> singleOversizedPages;

  const SplitBySizeResult({
    required this.documents,
    required this.outputFiles,
    required this.parts,
    this.zipFile,
    required this.totalInputPages,
    required this.totalInputSizeBytes,
    required this.targetSizeBytes,
    required this.duration,
    required this.hasOversizedPages,
    required this.singleOversizedPages,
  });

  /// Adapts to legacy SplitPdfResult for backwards compatibility if needed.
  SplitPdfResult toSplitPdfResult() {
    final totalOut = outputFiles.fold(
      0,
      (sum, f) => sum + (f.existsSync() ? f.lengthSync() : 0),
    );
    return SplitPdfResult(
      documents: documents,
      outputFiles: outputFiles,
      telemetry: SplitTelemetry(
        totalInputPages: totalInputPages,
        totalOutputFiles: outputFiles.length,
        totalInputSizeBytes: totalInputSizeBytes,
        totalOutputSizeBytes: totalOut,
        durationMs: duration.inMilliseconds,
        strategy: SplitStrategy.customRanges,
        chunkDescriptions: parts.map((p) => p.pageRangeLabel).toList(),
      ),
    );
  }
}

/// Dedicated, high-precision Split by Size Engine.
///
/// Completely independent of compression algorithms. Preserves original page
/// content, images, fonts, and vector elements at 100% fidelity without downsampling.
class SplitBySizeEngine {
  /// Estimates or measures page sizes for document inspection.
  static Future<List<PageSizeEstimate>> inspectPageSizes(File file) async {
    if (!file.existsSync()) return [];
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return [];

    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;
    doc.dispose();

    if (count == 0) return [];

    final estimates = <PageSizeEstimate>[];
    if (count <= 50) {
      for (int i = 1; i <= count; i++) {
        final pSize = _measureSliceBytes(bytes, i, i);
        estimates.add(
          PageSizeEstimate(pageNumber: i, estimatedSizeBytes: pSize),
        );
      }
    } else {
      final avgSize = (bytes.length / count).round();
      for (int i = 1; i <= count; i++) {
        estimates.add(
          PageSizeEstimate(pageNumber: i, estimatedSizeBytes: avgSize),
        );
      }
    }
    return estimates;
  }

  /// Measures the exported byte size of an individual page or slice.
  static int _measureSliceBytes(
    List<int> sourceBytes,
    int startPage,
    int endPage,
  ) {
    final sourceDoc = sf.PdfDocument(inputBytes: sourceBytes);
    final sliceDoc = sf.PdfDocument();
    sliceDoc.pageSettings.margins.all = 0;

    for (int p = startPage; p <= endPage; p++) {
      final sourcePage = sourceDoc.pages[p - 1];
      sliceDoc.pageSettings.size = sourcePage.size;

      final newPage = sliceDoc.pages.add();
      newPage.rotation = sourcePage.rotation;
      newPage.graphics.drawPdfTemplate(
        sourcePage.createTemplate(),
        const Offset(0, 0),
        sourcePage.size,
      );
    }

    final sliceBytes = sliceDoc.saveSync();
    sliceDoc.dispose();
    sourceDoc.dispose();
    return sliceBytes.length;
  }

  /// Calculates a projected partition plan before running the full split operation.
  /// Used for live UI page distribution preview.
  static Future<SplitBySizePlan> calculatePlan({
    required File file,
    required int targetSizeBytes,
  }) async {
    if (!file.existsSync()) {
      return SplitBySizePlan(
        totalPages: 0,
        originalSizeBytes: 0,
        targetSizeBytes: targetSizeBytes,
        projectedParts: [],
        singleOversizedPages: [],
        hasOversizedPages: false,
      );
    }

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      return SplitBySizePlan(
        totalPages: 0,
        originalSizeBytes: 0,
        targetSizeBytes: targetSizeBytes,
        projectedParts: [],
        singleOversizedPages: [],
        hasOversizedPages: false,
      );
    }

    final sourceDoc = sf.PdfDocument(inputBytes: bytes);
    final totalPages = sourceDoc.pages.count;
    sourceDoc.dispose();

    if (totalPages == 0) {
      return SplitBySizePlan(
        totalPages: 0,
        originalSizeBytes: bytes.length,
        targetSizeBytes: targetSizeBytes,
        projectedParts: [],
        singleOversizedPages: [],
        hasOversizedPages: false,
      );
    }

    // Step 1 & 2: Calculate/estimate individual page sizes
    final pageSizes = <int, int>{};
    final singleOversizedPages = <int>[];

    // For reasonable document lengths, measure individual page sizes
    if (totalPages <= 50) {
      for (int p = 1; p <= totalPages; p++) {
        final pSize = _measureSliceBytes(bytes, p, p);
        pageSizes[p] = pSize;
        if (pSize > targetSizeBytes) {
          singleOversizedPages.add(p);
        }
      }
    } else {
      // Proportional estimate for very large multipage documents
      final avgPageSize = (bytes.length / totalPages).round();
      for (int p = 1; p <= totalPages; p++) {
        pageSizes[p] = avgPageSize;
      }
    }

    // Step 3: Group consecutive pages into projected partitions
    final projectedParts = <SplitPartPartition>[];
    int currentStart = 1;
    int partIndex = 1;

    while (currentStart <= totalPages) {
      int currentEnd = currentStart;
      int accumulatedSize =
          pageSizes[currentStart] ?? (bytes.length ~/ totalPages);

      // If single page itself exceeds target, it forms its own part
      if (accumulatedSize > targetSizeBytes) {
        projectedParts.add(
          SplitPartPartition(
            partNumber: partIndex++,
            startPage: currentStart,
            endPage: currentStart,
            estimatedSizeBytes: accumulatedSize,
            isSingleOversizedPage: true,
          ),
        );
        currentStart++;
        continue;
      }

      while (currentEnd < totalPages) {
        final nextSize =
            pageSizes[currentEnd + 1] ?? (bytes.length ~/ totalPages);
        if (accumulatedSize + nextSize > targetSizeBytes) {
          break;
        }
        accumulatedSize += nextSize;
        currentEnd++;
      }

      projectedParts.add(
        SplitPartPartition(
          partNumber: partIndex++,
          startPage: currentStart,
          endPage: currentEnd,
          estimatedSizeBytes: accumulatedSize,
          isSingleOversizedPage: false,
        ),
      );
      currentStart = currentEnd + 1;
    }

    return SplitBySizePlan(
      totalPages: totalPages,
      originalSizeBytes: bytes.length,
      targetSizeBytes: targetSizeBytes,
      projectedParts: projectedParts,
      singleOversizedPages: singleOversizedPages,
      hasOversizedPages: singleOversizedPages.isNotEmpty,
    );
  }

  /// Splits the PDF into genuine standalone documents within [targetSizeBytes].
  ///
  /// Guarantees:
  /// - No compression or quality degradation.
  /// - Exact page boundaries and original page sequence preserved.
  /// - Multi-page partitions are verified and repartitioned if they exceed target.
  /// - Oversized single pages are flagged honestly without false promises.
  static Future<SplitBySizeResult> splitBySize({
    required File file,
    required int targetSizeBytes,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    final sw = Stopwatch()..start();

    if (!file.existsSync()) {
      throw Exception('Source file does not exist.');
    }

    onProgress?.call(0.05, 'Reading original PDF document...');
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw Exception('Source file is empty.');
    }

    final initialDoc = sf.PdfDocument(inputBytes: bytes);
    final totalPages = initialDoc.pages.count;
    initialDoc.dispose();

    if (totalPages == 0) {
      throw Exception('PDF document contains no pages.');
    }

    final vaultDir = await LocalPdfService.getLocalVaultDirectory();
    final cleanFileName = file.path
        .split(RegExp(r'[\\/]'))
        .last
        .replaceAll('.pdf', '');
    final baseName = LocalStorageService.sanitizeTitle(
      outputTitle,
      fallback: cleanFileName,
    );

    onProgress?.call(0.15, 'Evaluating page boundaries and sizes...');

    // Smart Partition Algorithm
    final chunkRanges = <List<int>>[];
    final singleOversizedPages = <int>[];
    int currentStart = 1;

    while (currentStart <= totalPages) {
      int currentEnd = currentStart;

      // Check first page of chunk
      final firstPageBytes = _measureSliceBytes(
        bytes,
        currentStart,
        currentStart,
      );
      if (firstPageBytes > targetSizeBytes) {
        // Single oversized page
        singleOversizedPages.add(currentStart);
        chunkRanges.add([currentStart, currentStart]);
        currentStart++;
        continue;
      }

      // Try extending chunk with consecutive pages
      while (currentEnd < totalPages) {
        final testEnd = currentEnd + 1;
        final testSliceSize = _measureSliceBytes(bytes, currentStart, testEnd);

        if (testSliceSize > targetSizeBytes) {
          // Exceeds limit, stop chunk at currentEnd
          break;
        }
        currentEnd = testEnd;
      }

      chunkRanges.add([currentStart, currentEnd]);
      currentStart = currentEnd + 1;
    }

    final outputFiles = <File>[];
    final outputDocuments = <DocumentModel>[];
    final finalizedParts = <SplitPartPartition>[];
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    // Generate verified PDF files
    for (int i = 0; i < chunkRanges.length; i++) {
      var range = chunkRanges[i];
      var start = range[0];
      var end = range[1];

      final partNumber = i + 1;
      onProgress?.call(
        0.30 + (0.55 * (i / chunkRanges.length)),
        'Generating Part $partNumber (Pages $start–$end)...',
      );

      // Build chunk PDF document
      List<int> chunkBytes = _buildSliceBytes(bytes, start, end);

      // Step 6: Verification & Reparition
      // If exported bytes exceed target and there are multiple pages, repartition
      while (chunkBytes.length > targetSizeBytes && end > start) {
        end--;
        chunkBytes = _buildSliceBytes(bytes, start, end);
        // Note: next iteration or next part will pick up from (end + 1)
        if (i + 1 < chunkRanges.length) {
          chunkRanges[i + 1][0] = end + 1;
        } else {
          chunkRanges.add([end + 1, range[1]]);
        }
      }

      final isOversized = chunkBytes.length > targetSizeBytes;
      final partFileName =
          '${baseName}_part${partNumber}_pages_$start-$end.pdf';
      final partFile = File('${vaultDir.path}/$partFileName');
      await partFile.writeAsBytes(chunkBytes, flush: true);

      final docModel = DocumentModel(
        id: 'split_size_${timestamp}_$partNumber',
        title: '$baseName (Part $partNumber)',
        fileName: partFileName,
        mimeType: 'application/pdf',
        fileSizeBytes: chunkBytes.length,
        storagePath: partFile.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      outputFiles.add(partFile);
      outputDocuments.add(docModel);
      finalizedParts.add(
        SplitPartPartition(
          partNumber: partNumber,
          startPage: start,
          endPage: end,
          estimatedSizeBytes: chunkBytes.length,
          actualSizeBytes: chunkBytes.length,
          isSingleOversizedPage: isOversized && start == end,
          file: partFile,
          document: docModel,
        ),
      );
    }

    // Step 7: Create ZIP Archive containing all parts
    onProgress?.call(0.92, 'Packaging ZIP archive of all parts...');
    File? zipFile;
    try {
      final archive = Archive();
      for (final f in outputFiles) {
        final fileBytes = await f.readAsBytes();
        final name = f.path.split(RegExp(r'[\\/]')).last;
        archive.addFile(ArchiveFile(name, fileBytes.length, fileBytes));
      }

      final zipData = ZipEncoder().encode(archive);
      if (zipData.isNotEmpty) {
        final zipFileName = '${baseName}_all_parts_$timestamp.zip';
        zipFile = File('${vaultDir.path}/$zipFileName');
        await zipFile.writeAsBytes(zipData, flush: true);
      }
    } catch (_) {
      // ZIP creation is a convenience feature; non-fatal if archive packing fails
    }

    sw.stop();
    onProgress?.call(1.0, 'Split by size completed successfully!');

    return SplitBySizeResult(
      documents: outputDocuments,
      outputFiles: outputFiles,
      parts: finalizedParts,
      zipFile: zipFile,
      totalInputPages: totalPages,
      totalInputSizeBytes: bytes.length,
      targetSizeBytes: targetSizeBytes,
      duration: sw.elapsed,
      hasOversizedPages: singleOversizedPages.isNotEmpty,
      singleOversizedPages: singleOversizedPages,
    );
  }

  /// Builds and returns the exact bytes for a slice of pages.
  static List<int> _buildSliceBytes(
    List<int> sourceBytes,
    int startPage,
    int endPage,
  ) {
    final sourceDoc = sf.PdfDocument(inputBytes: sourceBytes);
    final sliceDoc = sf.PdfDocument();
    sliceDoc.pageSettings.margins.all = 0;

    for (int p = startPage; p <= endPage; p++) {
      final sourcePage = sourceDoc.pages[p - 1];
      sliceDoc.pageSettings.size = sourcePage.size;

      final newPage = sliceDoc.pages.add();
      newPage.rotation = sourcePage.rotation;
      newPage.graphics.drawPdfTemplate(
        sourcePage.createTemplate(),
        const Offset(0, 0),
        sourcePage.size,
      );
    }

    final bytes = sliceDoc.saveSync();
    sliceDoc.dispose();
    sourceDoc.dispose();
    return bytes;
  }
}
