import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/models/document_model.dart';

/// Information regarding a single PDF page within an analyzed document.
class PdfPageInfo {
  final int pageIndex; // 1-based page index
  final Size size;
  final sf.PdfPageOrientation orientation;
  final String formatDescription;
  final String fingerprint;
  final bool isPotentiallyBlank;
  final String textPreview;

  const PdfPageInfo({
    required this.pageIndex,
    required this.size,
    required this.orientation,
    required this.formatDescription,
    required this.fingerprint,
    required this.isPotentiallyBlank,
    required this.textPreview,
  });
}

/// Analysis metadata for a single input PDF file.
class PdfDocumentAnalysis {
  final File file;
  final String fileName;
  final int fileSizeBytes;
  final int pageCount;
  final bool isValid;
  final bool isEncrypted;
  final String? validationError;
  final List<PdfPageInfo> pages;
  final bool hasMixedOrientations;
  final bool hasMixedSizes;

  const PdfDocumentAnalysis({
    required this.file,
    required this.fileName,
    required this.fileSizeBytes,
    required this.pageCount,
    required this.isValid,
    required this.isEncrypted,
    this.validationError,
    required this.pages,
    required this.hasMixedOrientations,
    required this.hasMixedSizes,
  });

  String get formattedSize => FileUtils.formatBytes(fileSizeBytes);
}

/// Detected candidate duplicate page between two files/pages.
class DuplicatePageCandidate {
  final int sourceFileIndex;
  final String sourceFileName;
  final int sourcePageIndex; // 1-based
  final int targetFileIndex;
  final String targetFileName;
  final int targetPageIndex; // 1-based
  final String fingerprint;
  final String textPreview;

  const DuplicatePageCandidate({
    required this.sourceFileIndex,
    required this.sourceFileName,
    required this.sourcePageIndex,
    required this.targetFileIndex,
    required this.targetFileName,
    required this.targetPageIndex,
    required this.fingerprint,
    required this.textPreview,
  });

  String get uniqueKey =>
      '$targetFileIndex-$targetPageIndex'; // Target page to potentially omit
}

/// A recommendation for optimizing the merge sequence.
class MergeRecommendation {
  final String title;
  final String reason;
  final List<int> recommendedFileIndices;

  const MergeRecommendation({
    required this.title,
    required this.reason,
    required this.recommendedFileIndices,
  });
}

/// Consolidated multi-document analysis before merging.
class ComprehensiveMergeAnalysis {
  final List<PdfDocumentAnalysis> documentAnalyses;
  final int totalFiles;
  final int totalPages;
  final int totalSizeBytes;
  final bool hasMixedOrientations;
  final bool hasMixedSizes;
  final int potentialBlankPagesCount;
  final List<DuplicatePageCandidate> duplicateCandidates;
  final MergeRecommendation? recommendation;

  const ComprehensiveMergeAnalysis({
    required this.documentAnalyses,
    required this.totalFiles,
    required this.totalPages,
    required this.totalSizeBytes,
    required this.hasMixedOrientations,
    required this.hasMixedSizes,
    required this.potentialBlankPagesCount,
    required this.duplicateCandidates,
    this.recommendation,
  });

  String get formattedTotalSize => FileUtils.formatBytes(totalSizeBytes);
}

/// Telemetry metrics recorded during the merge execution.
class MergeTelemetry {
  final int inputFilesCount;
  final int inputPagesCount;
  final int outputPageCount;
  final int outputSizeBytes;
  final Duration duration;
  final int duplicatesOmitted;

  const MergeTelemetry({
    required this.inputFilesCount,
    required this.inputPagesCount,
    required this.outputPageCount,
    required this.outputSizeBytes,
    required this.duration,
    required this.duplicatesOmitted,
  });

  String get formattedOutputSize => FileUtils.formatBytes(outputSizeBytes);
  String get formattedDuration => '${duration.inMilliseconds} ms';
}

/// Result returned upon successful execution of Merge PDF.
class MergePdfEngineResult {
  final DocumentModel document;
  final File outputFile;
  final MergeTelemetry telemetry;
  final ComprehensiveMergeAnalysis analysis;

  const MergePdfEngineResult({
    required this.document,
    required this.outputFile,
    required this.telemetry,
    required this.analysis,
  });
}

/// Custom exception thrown by [MergePdfEngine].
class MergePdfException implements Exception {
  final String message;
  final String? failedFileName;
  final int? failedFileIndex;

  const MergePdfException(
    this.message, {
    this.failedFileName,
    this.failedFileIndex,
  });

  @override
  String toString() => message;
}

/// Production-grade on-device PDF Merge Engine.
class MergePdfEngine {
  /// Internal directory for saved Local Vault documents.
  static Future<Directory> getLocalVaultDirectory() async {
    Directory baseDir;
    try {
      baseDir = await getApplicationDocumentsDirectory();
    } catch (_) {
      baseDir = Directory.systemTemp;
    }
    final vaultDir = Directory('${baseDir.path}/vault_documents');
    if (!await vaultDir.exists()) {
      await vaultDir.create(recursive: true);
    }
    return vaultDir;
  }

  /// Classifies standard page dimensions (A4, Letter, Legal, etc.).
  static String classifyPageFormat(Size size) {
    final w = min(size.width, size.height);
    final h = max(size.width, size.height);

    // Standard points (72 points/inch)
    // A4: 595.28 x 841.89
    if ((w - 595).abs() < 10 && (h - 842).abs() < 10) return 'A4';
    // Letter: 612 x 792
    if ((w - 612).abs() < 10 && (h - 792).abs() < 10) return 'Letter';
    // Legal: 612 x 1008
    if ((w - 612).abs() < 10 && (h - 1008).abs() < 10) return 'Legal';
    // A3: 841.89 x 1190.55
    if ((w - 842).abs() < 10 && (h - 1191).abs() < 10) return 'A3';
    // A5: 419.53 x 595.28
    if ((w - 420).abs() < 10 && (h - 595).abs() < 10) return 'A5';

    return '${w.round()}x${h.round()} pt';
  }

  /// Validates and analyzes a single PDF document.
  static Future<PdfDocumentAnalysis> analyzeSingleDocument(
    File file, {
    String? password,
  }) async {
    final fileName = file.path.split(RegExp(r'[\\/]')).last;

    if (!await file.exists()) {
      return PdfDocumentAnalysis(
        file: file,
        fileName: fileName,
        fileSizeBytes: 0,
        pageCount: 0,
        isValid: false,
        isEncrypted: false,
        validationError: 'File does not exist on device storage.',
        pages: const [],
        hasMixedOrientations: false,
        hasMixedSizes: false,
      );
    }

    final fileSize = await file.length();
    if (fileSize == 0) {
      return PdfDocumentAnalysis(
        file: file,
        fileName: fileName,
        fileSizeBytes: 0,
        pageCount: 0,
        isValid: false,
        isEncrypted: false,
        validationError: 'File is empty (0 bytes).',
        pages: const [],
        hasMixedOrientations: false,
        hasMixedSizes: false,
      );
    }

    Uint8List bytes;
    try {
      bytes = file.existsSync()
          ? file.readAsBytesSync()
          : await file.readAsBytes();
    } catch (e) {
      return PdfDocumentAnalysis(
        file: file,
        fileName: fileName,
        fileSizeBytes: fileSize,
        pageCount: 0,
        isValid: false,
        isEncrypted: false,
        validationError: 'Unable to read file bytes: $e',
        pages: const [],
        hasMixedOrientations: false,
        hasMixedSizes: false,
      );
    }

    // Check %PDF- signature in first 1024 bytes
    final headerSlice = bytes.take(min(bytes.length, 1024)).toList();
    final headerString = latin1.decode(headerSlice, allowInvalid: true);
    if (!headerString.contains('%PDF-')) {
      return PdfDocumentAnalysis(
        file: file,
        fileName: fileName,
        fileSizeBytes: fileSize,
        pageCount: 0,
        isValid: false,
        isEncrypted: false,
        validationError:
            'File is corrupted or not a valid PDF (missing %PDF- header).',
        pages: const [],
        hasMixedOrientations: false,
        hasMixedSizes: false,
      );
    }

    sf.PdfDocument? doc;
    bool isEncrypted = false;
    try {
      if (password != null && password.isNotEmpty) {
        doc = sf.PdfDocument(inputBytes: bytes, password: password);
      } else {
        doc = sf.PdfDocument(inputBytes: bytes);
      }
    } catch (e) {
      final err = e.toString().toLowerCase();
      if (err.contains('password') || err.contains('encrypted')) {
        isEncrypted = true;
        return PdfDocumentAnalysis(
          file: file,
          fileName: fileName,
          fileSizeBytes: fileSize,
          pageCount: 0,
          isValid: false,
          isEncrypted: true,
          validationError:
              'Password protected. Please provide document password.',
          pages: const [],
          hasMixedOrientations: false,
          hasMixedSizes: false,
        );
      }

      return PdfDocumentAnalysis(
        file: file,
        fileName: fileName,
        fileSizeBytes: fileSize,
        pageCount: 0,
        isValid: false,
        isEncrypted: false,
        validationError: 'Corrupted or unreadable PDF document: $e',
        pages: const [],
        hasMixedOrientations: false,
        hasMixedSizes: false,
      );
    }

    final pageCount = doc.pages.count;
    final pages = <PdfPageInfo>[];
    bool hasPortrait = false;
    bool hasLandscape = false;
    Size? firstSize;
    bool hasMixedSizes = false;

    sf.PdfTextExtractor? extractor;
    try {
      extractor = sf.PdfTextExtractor(doc);
    } catch (_) {}

    for (int i = 0; i < pageCount; i++) {
      final page = doc.pages[i];
      final size = page.size;
      final isRotated =
          page.rotation == sf.PdfPageRotateAngle.rotateAngle90 ||
          page.rotation == sf.PdfPageRotateAngle.rotateAngle270;
      final effWidth = isRotated ? size.height : size.width;
      final effHeight = isRotated ? size.width : size.height;

      final orientation = effWidth > effHeight
          ? sf.PdfPageOrientation.landscape
          : sf.PdfPageOrientation.portrait;

      if (orientation == sf.PdfPageOrientation.portrait) {
        hasPortrait = true;
      } else {
        hasLandscape = true;
      }

      if (firstSize == null) {
        firstSize = size;
      } else if ((firstSize.width - size.width).abs() > 2 ||
          (firstSize.height - size.height).abs() > 2) {
        hasMixedSizes = true;
      }

      String pageText = '';
      if (extractor != null) {
        try {
          pageText = extractor
              .extractText(startPageIndex: i, endPageIndex: i)
              .trim();
        } catch (_) {}
      }

      final isBlank = pageText.isEmpty;
      final preview = pageText.length > 120
          ? '${pageText.substring(0, 120)}...'
          : pageText;

      // Fingerprint combines normalized dimensions + text hash
      final normalizedDims = '${size.width.round()}x${size.height.round()}';
      final textSignature = pageText.isEmpty
          ? 'blank'
          : '${pageText.length}_${pageText.hashCode}';
      final fingerprint = '$normalizedDims#$textSignature';

      pages.add(
        PdfPageInfo(
          pageIndex: i + 1,
          size: size,
          orientation: orientation,
          formatDescription: classifyPageFormat(size),
          fingerprint: fingerprint,
          isPotentiallyBlank: isBlank,
          textPreview: preview,
        ),
      );
    }

    doc.dispose();

    return PdfDocumentAnalysis(
      file: file,
      fileName: fileName,
      fileSizeBytes: fileSize,
      pageCount: pageCount,
      isValid: true,
      isEncrypted: isEncrypted,
      pages: pages,
      hasMixedOrientations: hasPortrait && hasLandscape,
      hasMixedSizes: hasMixedSizes,
    );
  }

  /// Runs multi-document analysis: aggregates telemetry, checks duplicates & order recommendations.
  static Future<ComprehensiveMergeAnalysis> analyzeDocumentSet(
    List<File> files, {
    Map<String, String>? passwords,
  }) async {
    final analyses = <PdfDocumentAnalysis>[];
    int totalPages = 0;
    int totalBytes = 0;
    bool anyMixedOrientations = false;
    bool anyMixedSizes = false;
    int totalBlankPages = 0;

    for (int fIdx = 0; fIdx < files.length; fIdx++) {
      final file = files[fIdx];
      final pwd = passwords?[file.path];
      final analysis = await analyzeSingleDocument(file, password: pwd);
      analyses.add(analysis);

      if (analysis.isValid) {
        totalPages += analysis.pageCount;
        totalBytes += analysis.fileSizeBytes;
        if (analysis.hasMixedOrientations) anyMixedOrientations = true;
        if (analysis.hasMixedSizes) anyMixedSizes = true;
        totalBlankPages += analysis.pages
            .where((p) => p.isPotentiallyBlank)
            .length;
      }
    }

    // Check cross-document orientation/size uniformity
    bool seenPortrait = false;
    bool seenLandscape = false;
    for (final a in analyses.where((a) => a.isValid)) {
      for (final p in a.pages) {
        if (p.orientation == sf.PdfPageOrientation.portrait) {
          seenPortrait = true;
        } else {
          seenLandscape = true;
        }
      }
    }
    if (seenPortrait && seenLandscape) {
      anyMixedOrientations = true;
    }

    if (analyses.length > 1) {
      final firstValid = analyses.firstWhere(
        (a) => a.isValid,
        orElse: () => analyses.first,
      );
      if (firstValid.pages.isNotEmpty) {
        final refSize = firstValid.pages.first.size;
        for (final a in analyses.where((a) => a.isValid)) {
          for (final p in a.pages) {
            if ((p.size.width - refSize.width).abs() > 2 ||
                (p.size.height - refSize.height).abs() > 2) {
              anyMixedSizes = true;
              break;
            }
          }
        }
      }
    }

    // Duplicate Page Candidate Detection (excluding blank pages to prevent false positives)
    final duplicateCandidates = <DuplicatePageCandidate>[];
    final seenFingerprints = <String, Map<String, dynamic>>{};

    for (int fIdx = 0; fIdx < analyses.length; fIdx++) {
      final a = analyses[fIdx];
      if (!a.isValid) continue;

      for (final page in a.pages) {
        if (page.isPotentiallyBlank) continue; // Don't match blanks

        final fp = page.fingerprint;
        if (seenFingerprints.containsKey(fp)) {
          final original = seenFingerprints[fp]!;
          duplicateCandidates.add(
            DuplicatePageCandidate(
              sourceFileIndex: original['fileIndex'] as int,
              sourceFileName: original['fileName'] as String,
              sourcePageIndex: original['pageIndex'] as int,
              targetFileIndex: fIdx,
              targetFileName: a.fileName,
              targetPageIndex: page.pageIndex,
              fingerprint: fp,
              textPreview: page.textPreview,
            ),
          );
        } else {
          seenFingerprints[fp] = {
            'fileIndex': fIdx,
            'fileName': a.fileName,
            'pageIndex': page.pageIndex,
          };
        }
      }
    }

    // Merge Recommendation (Natural Sort Order check)
    MergeRecommendation? recommendation;
    if (files.length > 1) {
      final indexedNames = List.generate(
        files.length,
        (i) => MapEntry(i, files[i].path.split(RegExp(r'[\\/]')).last),
      );

      final naturalSorted = List.of(indexedNames)
        ..sort((a, b) => _naturalCompare(a.value, b.value));

      final naturalIndices = naturalSorted.map((e) => e.key).toList();
      final isDifferentOrder = !listEquals(
        naturalIndices,
        List.generate(files.length, (i) => i),
      );

      if (isDifferentOrder) {
        recommendation = MergeRecommendation(
          title: 'Natural Number Sequence Detected',
          reason:
              'Files have numeric or alphabetical sequences (${naturalSorted.map((e) => e.value).join(", ")}).',
          recommendedFileIndices: naturalIndices,
        );
      }
    }

    return ComprehensiveMergeAnalysis(
      documentAnalyses: analyses,
      totalFiles: files.length,
      totalPages: totalPages,
      totalSizeBytes: totalBytes,
      hasMixedOrientations: anyMixedOrientations,
      hasMixedSizes: anyMixedSizes,
      potentialBlankPagesCount: totalBlankPages,
      duplicateCandidates: duplicateCandidates,
      recommendation: recommendation,
    );
  }

  /// Natural Alphanumeric Sort Comparator.
  static int _naturalCompare(String a, String b) {
    final regex = RegExp(r'(\d+|\D+)');
    final aMatches = regex
        .allMatches(a.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    final bMatches = regex
        .allMatches(b.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();

    final minLen = min(aMatches.length, bMatches.length);
    for (int i = 0; i < minLen; i++) {
      final aPart = aMatches[i];
      final bPart = bMatches[i];

      final aNum = int.tryParse(aPart);
      final bNum = int.tryParse(bPart);

      if (aNum != null && bNum != null) {
        final diff = aNum.compareTo(bNum);
        if (diff != 0) return diff;
      } else {
        final diff = aPart.compareTo(bPart);
        if (diff != 0) return diff;
      }
    }
    return aMatches.length.compareTo(bMatches.length);
  }

  /// Primary Merge Execution Method.
  static Future<MergePdfEngineResult> mergePdfs({
    required List<File> files,
    Map<String, String>? passwords,
    Set<String>? excludedPageKeys, // Set of "$fileIndex-$pageIndex"
    String? outputTitle,
    File? customOutputFile,
    ComprehensiveMergeAnalysis? precomputedAnalysis,
    void Function(double progress, String step)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final stopwatch = Stopwatch()..start();

    if (files.length < 2) {
      throw const MergePdfException(
        'At least 2 PDF files are required for merging.',
      );
    }

    if (isCancelled?.call() == true) {
      throw const MergePdfException('Merge operation was cancelled by user.');
    }

    onProgress?.call(0.05, 'Validating input files and security posture...');

    // Use precomputed analysis if provided, otherwise analyze
    final analysis =
        precomputedAnalysis ??
        await analyzeDocumentSet(files, passwords: passwords);

    // Validate that every input is valid
    for (int i = 0; i < analysis.documentAnalyses.length; i++) {
      final docAnalysis = analysis.documentAnalyses[i];
      if (!docAnalysis.isValid) {
        throw MergePdfException(
          'File ${i + 1} ("${docAnalysis.fileName}") cannot be merged: ${docAnalysis.validationError ?? "Invalid PDF"}',
          failedFileName: docAnalysis.fileName,
          failedFileIndex: i,
        );
      }
    }

    if (isCancelled?.call() == true) {
      throw const MergePdfException('Merge operation was cancelled by user.');
    }

    onProgress?.call(0.15, 'Allocating destination PDF document...');
    final sf.PdfDocument outputDocument = sf.PdfDocument();
    outputDocument.pageSettings.margins.all = 0;

    int inputPagesCount = 0;
    int outputPagesCount = 0;
    int duplicatesOmitted = 0;
    final totalFiles = files.length;
    final List<sf.PdfDocument> openSourceDocs = [];

    try {
      for (int fileIdx = 0; fileIdx < totalFiles; fileIdx++) {
        if (isCancelled?.call() == true) {
          throw const MergePdfException(
            'Merge operation was cancelled by user.',
          );
        }

        final file = files[fileIdx];
        final fileName = file.path.split(RegExp(r'[\\/]')).last;
        final progress = 0.15 + (0.65 * (fileIdx / totalFiles));

        onProgress?.call(
          progress,
          'Collation: File ${fileIdx + 1} of $totalFiles ("$fileName")...',
        );

        final Uint8List bytes = file.existsSync()
            ? file.readAsBytesSync()
            : await file.readAsBytes();

        final pwd = passwords?[file.path];
        sf.PdfDocument sourceDoc;
        try {
          if (pwd != null && pwd.isNotEmpty) {
            sourceDoc = sf.PdfDocument(inputBytes: bytes, password: pwd);
          } else {
            sourceDoc = sf.PdfDocument(inputBytes: bytes);
          }
        } catch (e) {
          throw MergePdfException(
            'Failed to decrypt or load "$fileName": $e',
            failedFileName: fileName,
            failedFileIndex: fileIdx,
          );
        }

        openSourceDocs.add(sourceDoc);

        final count = sourceDoc.pages.count;
        inputPagesCount += count;

        for (int pIdx = 0; pIdx < count; pIdx++) {
          final pageNumber = pIdx + 1;
          final pageKey = '$fileIdx-$pageNumber';

          // Check if excluded due to confirmed duplicate removal
          if (excludedPageKeys != null && excludedPageKeys.contains(pageKey)) {
            duplicatesOmitted++;
            continue;
          }

          final sf.PdfPage sourcePage = sourceDoc.pages[pIdx];
          final sf.PdfTemplate template = sourcePage.createTemplate();

          final sf.PdfSection section = outputDocument.sections!.add();
          section.pageSettings.margins.all = 0;
          if (sourcePage.size.width > sourcePage.size.height) {
            section.pageSettings.orientation = sf.PdfPageOrientation.landscape;
            section.pageSettings.size = Size(
              sourcePage.size.height,
              sourcePage.size.width,
            );
          } else {
            section.pageSettings.orientation = sf.PdfPageOrientation.portrait;
            section.pageSettings.size = sourcePage.size;
          }

          final sf.PdfPage newPage = section.pages.add();
          newPage.rotation = sourcePage.rotation;
          newPage.graphics.drawPdfTemplate(
            template,
            const Offset(0, 0),
            sourcePage.size,
          );
          outputPagesCount++;
        }
      }

      if (outputPagesCount == 0) {
        throw const MergePdfException('Output document has no pages to save.');
      }

      if (isCancelled?.call() == true) {
        throw const MergePdfException('Merge operation was cancelled by user.');
      }

      onProgress?.call(
        0.85,
        'Rendering and encoding consolidated PDF streams...',
      );
      final List<int> mergedBytes = await outputDocument.save();
      outputDocument.dispose();

      for (final doc in openSourceDocs) {
        try {
          doc.dispose();
        } catch (_) {}
      }
      openSourceDocs.clear();

      onProgress?.call(0.92, 'Writing output document...');
      File targetFile;
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final rawTitle = LocalStorageService.sanitizeTitle(
        outputTitle,
        fallback: 'Merged_Document_${timestamp % 10000}',
      );

      final safeFileName = '$rawTitle.pdf';

      if (customOutputFile != null) {
        targetFile = customOutputFile;
        await targetFile.writeAsBytes(mergedBytes, flush: true);
      } else {
        final vaultDir = await getLocalVaultDirectory();
        targetFile = File('${vaultDir.path}/$safeFileName');
        await targetFile.writeAsBytes(mergedBytes, flush: true);
      }

      final fileSize = await targetFile.length();
      if (fileSize == 0) {
        throw const MergePdfException(
          'Generated output file is empty (0 bytes).',
        );
      }

      onProgress?.call(0.96, 'Performing post-merge integrity verification...');
      // Re-verify output PDF
      sf.PdfDocument verifyDoc;
      try {
        final verifyBytes = targetFile.readAsBytesSync();
        verifyDoc = sf.PdfDocument(inputBytes: verifyBytes);
        final verifiedCount = verifyDoc.pages.count;
        verifyDoc.dispose();

        if (verifiedCount != outputPagesCount) {
          throw MergePdfException(
            'Integrity check mismatch: expected $outputPagesCount pages, got $verifiedCount.',
          );
        }
      } catch (e) {
        throw MergePdfException('Output verification failed: $e');
      }

      stopwatch.stop();

      final telemetry = MergeTelemetry(
        inputFilesCount: totalFiles,
        inputPagesCount: inputPagesCount,
        outputPageCount: outputPagesCount,
        outputSizeBytes: fileSize,
        duration: stopwatch.elapsed,
        duplicatesOmitted: duplicatesOmitted,
      );

      final documentId = 'local-merged-$timestamp';
      final document = DocumentModel(
        id: documentId,
        title: rawTitle,
        fileName: safeFileName,
        fileSizeBytes: fileSize,
        mimeType: 'application/pdf',
        storagePath: targetFile.path,
        syncStatus: SyncStatus.localOnly,
        description:
            'Merged PDF ($outputPagesCount pages from $totalFiles source files)',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      onProgress?.call(1.0, 'Merge completed successfully!');

      return MergePdfEngineResult(
        document: document,
        outputFile: targetFile,
        telemetry: telemetry,
        analysis: analysis,
      );
    } catch (e) {
      for (final doc in openSourceDocs) {
        try {
          doc.dispose();
        } catch (_) {}
      }
      openSourceDocs.clear();
      outputDocument.dispose();
      if (e is MergePdfException) rethrow;
      throw MergePdfException('Failed to merge documents: $e');
    }
  }

  /// Batch Merging: merges multiple distinct lists of files into separate output files.
  static Future<List<MergePdfEngineResult>> batchMerge({
    required List<List<File>> batches,
    List<String>? batchTitles,
    void Function(
      int currentBatch,
      int totalBatches,
      double batchProgress,
      String step,
    )?
    onBatchProgress,
  }) async {
    final results = <MergePdfEngineResult>[];
    for (int i = 0; i < batches.length; i++) {
      final batchFiles = batches[i];
      final title = (batchTitles != null && i < batchTitles.length)
          ? batchTitles[i]
          : 'Batch_Merged_${i + 1}';

      final res = await mergePdfs(
        files: batchFiles,
        outputTitle: title,
        onProgress: (p, s) {
          onBatchProgress?.call(i + 1, batches.length, p, s);
        },
      );
      results.add(res);
    }
    return results;
  }
}
