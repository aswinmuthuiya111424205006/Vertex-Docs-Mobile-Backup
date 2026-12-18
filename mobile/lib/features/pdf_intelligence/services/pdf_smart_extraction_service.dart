import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../models/ai_summary_model.dart';
import 'ocr_service.dart';

enum SummarizerStage {
  validatingPdf,
  extractingText,
  detectingScannedPages,
  runningOcr,
  preparingChunks,
  generatingAiSummary,
  preparingFinalResults,
}

extension SummarizerStageExt on SummarizerStage {
  String get label {
    switch (this) {
      case SummarizerStage.validatingPdf:
        return 'Validating PDF';
      case SummarizerStage.extractingText:
        return 'Extracting text';
      case SummarizerStage.detectingScannedPages:
        return 'Detecting scanned pages';
      case SummarizerStage.runningOcr:
        return 'Running OCR fallback';
      case SummarizerStage.preparingChunks:
        return 'Preparing document chunks';
      case SummarizerStage.generatingAiSummary:
        return 'Generating AI summary';
      case SummarizerStage.preparingFinalResults:
        return 'Preparing final results';
    }
  }
}

class SmartExtractionException implements Exception {
  final PdfFailureDiagnosis diagnosis;

  const SmartExtractionException(this.diagnosis);

  @override
  String toString() =>
      '${diagnosis.whatHappened} ${diagnosis.whyItHappened} ${diagnosis.recommendedAction}';
}

class SmartExtractionCancelled implements Exception {
  const SmartExtractionCancelled();
  @override
  String toString() => 'PDF extraction cancelled by user.';
}

class SmartExtractionResult {
  final String fileName;
  final int fileSizeBytes;
  final List<ExtractedPdfPage> pages;
  final ExtractionQuality quality;
  final PdfFailureDiagnosis? partialDiagnosis;
  final List<String> warnings;

  const SmartExtractionResult({
    required this.fileName,
    required this.fileSizeBytes,
    required this.pages,
    required this.quality,
    this.partialDiagnosis,
    this.warnings = const [],
  });
}

typedef ExtractionProgressCallback =
    void Function(
      SummarizerStage stage,
      double progress,
      int processedPages,
      int totalPages,
    );

class PdfSmartExtractionService {
  static const int maxPdfSizeBytes = 50 * 1024 * 1024; // 50 MB

  @visibleForTesting
  static Future<String> Function(Uint8List pngBytes, int pageNumber)?
  ocrPageOverride;

  static int _countWords(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  }

  static bool _hasUnsupportedEncoding(String text) {
    final nonSpace = text.replaceAll(RegExp(r'\s+'), '');
    if (nonSpace.length < 10) return false;
    int bad = 0;
    for (int i = 0; i < nonSpace.length; i++) {
      final code = nonSpace.codeUnitAt(i);
      if (code == 0xFFFD ||
          (code < 32 && code != 9 && code != 10 && code != 13)) {
        bad++;
      }
    }
    return (bad / nonSpace.length) > 0.25;
  }

  /// Inspects page count quickly without full text extraction for file card display.
  static Future<int?> inspectPageCount(
    Uint8List pdfBytes, {
    String? password,
  }) async {
    if (pdfBytes.isEmpty) return null;
    final header = latin1.decode(
      pdfBytes.take(min(pdfBytes.length, 1024)).toList(),
      allowInvalid: true,
    );
    if (!header.contains('%PDF-')) return null;

    sf.PdfDocument? doc;
    try {
      doc = sf.PdfDocument(inputBytes: pdfBytes, password: password);
      return doc.pages.count;
    } catch (_) {
      return null;
    } finally {
      doc?.dispose();
    }
  }

  /// Runs the 4-step smart extraction pipeline:
  /// 1. Validate PDF structure, size, page count, encryption.
  /// 2. Extract selectable text page-by-page preserving page numbers.
  /// 3. Run OCR fallback ONLY on scanned/empty/garbled pages.
  /// 4. Compute extraction quality metrics & failure diagnosis.
  static Future<SmartExtractionResult> extract({
    required Uint8List pdfBytes,
    required String fileName,
    String? password,
    bool enableOcrFallback = true,
    bool Function()? isCancelled,
    ExtractionProgressCallback? onProgress,
  }) async {
    void checkCancelled() {
      if (isCancelled != null && isCancelled()) {
        throw const SmartExtractionCancelled();
      }
    }

    onProgress?.call(SummarizerStage.validatingPdf, 0.05, 0, 0);
    checkCancelled();

    if (pdfBytes.isEmpty) {
      throw const SmartExtractionException(
        PdfFailureDiagnosis(
          category: PdfFailureCategory.emptyPdf,
          whatHappened: 'The selected PDF file is empty (0 bytes).',
          whyItHappened: 'The file contains no data.',
          recommendedAction: 'Please select a valid, non-empty PDF document.',
        ),
      );
    }

    if (pdfBytes.length > maxPdfSizeBytes) {
      final sizeMb = (pdfBytes.length / (1024 * 1024)).toStringAsFixed(1);
      throw SmartExtractionException(
        PdfFailureDiagnosis(
          category: PdfFailureCategory.fileTooLarge,
          whatHappened: 'The PDF ($sizeMb MB) exceeds the 50 MB processing limit.',
          whyItHappened:
              'Very large files exceed single-session memory and upload limits.',
          recommendedAction:
              'Use Split PDF to break the document into smaller page ranges.',
        ),
      );
    }

    final header = latin1.decode(
      pdfBytes.take(min(pdfBytes.length, 1024)).toList(),
      allowInvalid: true,
    );
    if (!header.contains('%PDF-')) {
      throw SmartExtractionException(
        PdfFailureDiagnosis(
          category: PdfFailureCategory.corruptedPdf,
          whatHappened: 'The file "$fileName" is not a valid PDF.',
          whyItHappened:
              'The PDF header (%PDF-) is missing or the file structure is damaged.',
          recommendedAction:
              'Open the original file in a PDF viewer and save a fresh copy.',
        ),
      );
    }

    late final sf.PdfDocument document;
    try {
      document = sf.PdfDocument(inputBytes: pdfBytes, password: password);
    } catch (e) {
      final err = e.toString().toLowerCase();
      if (err.contains('password') ||
          err.contains('encrypt') ||
          err.contains('security')) {
        throw const SmartExtractionException(
          PdfFailureDiagnosis(
            category: PdfFailureCategory.passwordProtected,
            whatHappened: 'This PDF is password-protected.',
            whyItHappened:
                'Encryption prevents reading text without the document password.',
            recommendedAction:
                'Enter the PDF password to continue, or unlock it with Unlock PDF.',
          ),
        );
      }
      throw SmartExtractionException(
        PdfFailureDiagnosis(
          category: PdfFailureCategory.corruptedPdf,
          whatHappened: 'Could not open "$fileName".',
          whyItHappened: 'The PDF cross-reference or internal structure is damaged.',
          recommendedAction:
              'Open and re-save the original PDF, or run Repair PDF first.',
        ),
      );
    }

    final int totalPages;
    final List<ExtractedPdfPage> pages = [];
    final List<int> ocrCandidatePages = [];
    final List<String> warnings = [];

    try {
      totalPages = document.pages.count;
      if (totalPages == 0) {
        throw const SmartExtractionException(
          PdfFailureDiagnosis(
            category: PdfFailureCategory.emptyPdf,
            whatHappened: 'The PDF contains 0 pages.',
            whyItHappened: 'There are no pages in this document.',
            recommendedAction: 'Please select another PDF document.',
          ),
        );
      }

      onProgress?.call(SummarizerStage.extractingText, 0.12, 0, totalPages);
      final extractor = sf.PdfTextExtractor(document);

      for (int i = 0; i < totalPages; i++) {
        checkCancelled();
        final pageNum = i + 1;
        String rawText = '';
        bool failed = false;

        try {
          rawText = extractor
              .extractText(startPageIndex: i, endPageIndex: i)
              .replaceAll('\r\n', '\n')
              .trim();
        } catch (_) {
          failed = true;
        }

        final encodingIssue = !failed && _hasUnsupportedEncoding(rawText);
        final words = (failed || encodingIssue) ? 0 : _countWords(rawText);
        final isScanned = !failed && !encodingIssue && (rawText.length < 25 || words < 4);

        if (isScanned || encodingIssue || failed) {
          ocrCandidatePages.add(pageNum);
        }

        pages.add(
          ExtractedPdfPage(
            pageNumber: pageNum,
            text: (failed || encodingIssue) ? '' : rawText,
            charCount: rawText.length,
            wordCount: words,
            isScanned: isScanned,
            usedOcr: false,
            encodingIssue: encodingIssue,
            extractionFailed: failed || encodingIssue,
            confidence: (failed || encodingIssue)
                ? 0.0
                : (isScanned ? 0.1 : 0.96),
          ),
        );

        final progress = 0.12 + ((i + 1) / totalPages) * 0.28;
        onProgress?.call(
          SummarizerStage.extractingText,
          progress,
          i + 1,
          totalPages,
        );
      }
    } finally {
      document.dispose();
    }

    onProgress?.call(
      SummarizerStage.detectingScannedPages,
      0.42,
      totalPages,
      totalPages,
    );
    checkCancelled();

    bool ocrAttempted = false;
    if (enableOcrFallback && ocrCandidatePages.isNotEmpty) {
      ocrAttempted = true;
      onProgress?.call(
        SummarizerStage.runningOcr,
        0.45,
        0,
        ocrCandidatePages.length,
      );

      Directory? tempDir;
      try {
        if (ocrPageOverride == null) {
          tempDir = await getTemporaryDirectory();
        }
        final pageIndices = ocrCandidatePages.map((p) => p - 1).toList();
        int ocrDone = 0;

        await for (final rasterPage in Printing.raster(
          pdfBytes,
          pages: pageIndices,
          dpi: 150,
        )) {
          checkCancelled();
          final targetPageNum = ocrCandidatePages[ocrDone];
          String recognized = '';
          try {
            final pngBytes = await rasterPage.toPng();
            if (ocrPageOverride != null) {
              recognized = (await ocrPageOverride!(
                pngBytes,
                targetPageNum,
              )).trim();
            } else if (tempDir != null) {
              final tempFile = File(
                '${tempDir.path}/sum_ocr_${DateTime.now().microsecondsSinceEpoch}_p$targetPageNum.png',
              );
              try {
                await tempFile.writeAsBytes(pngBytes, flush: true);
                recognized = (await OcrService.extractTextFromImage(
                  tempFile,
                )).trim();
              } finally {
                if (await tempFile.exists()) {
                  await tempFile.delete().catchError((_) => tempFile);
                }
              }
            }
          } catch (_) {
            recognized = '';
          }

          final words = _countWords(recognized);
          if (words >= 3) {
            pages[targetPageNum - 1] = ExtractedPdfPage(
              pageNumber: targetPageNum,
              text: recognized,
              charCount: recognized.length,
              wordCount: words,
              isScanned: true,
              usedOcr: true,
              encodingIssue: false,
              extractionFailed: false,
              confidence: 0.85,
            );
          }

          ocrDone++;
          final progress = 0.45 + (ocrDone / ocrCandidatePages.length) * 0.25;
          onProgress?.call(
            SummarizerStage.runningOcr,
            progress,
            ocrDone,
            ocrCandidatePages.length,
          );
        }
      } catch (e) {
        if (e is SmartExtractionCancelled) rethrow;
        warnings.add('OCR fallback encountered an error on scanned pages: $e');
      }
    }

    // Compute extraction quality metrics
    final List<int> emptyPages = [];
    final List<int> failedPages = [];
    int extractedPages = 0;
    int ocrProcessedPages = 0;
    int totalWords = 0;
    double confidenceSum = 0.0;

    for (final p in pages) {
      if (p.extractionFailed || p.encodingIssue) {
        failedPages.add(p.pageNumber);
      } else if (p.wordCount < 3 && p.charCount < 15) {
        emptyPages.add(p.pageNumber);
      } else {
        extractedPages++;
        totalWords += p.wordCount;
        confidenceSum += p.confidence;
      }
      if (p.usedOcr) {
        ocrProcessedPages++;
      }
    }

    final avgConfidence = extractedPages > 0
        ? double.parse((confidenceSum / extractedPages).toStringAsFixed(2))
        : 0.0;
    final isSufficient = totalWords >= 10 && extractedPages >= 1;
    final isPartial =
        isSufficient && (emptyPages.isNotEmpty || failedPages.isNotEmpty);

    final quality = ExtractionQuality(
      totalPages: totalPages,
      extractedPages: extractedPages,
      ocrProcessedPages: ocrProcessedPages,
      emptyPages: emptyPages,
      failedPages: failedPages,
      wordCount: totalWords,
      confidence: avgConfidence,
      isSufficient: isSufficient,
      isPartial: isPartial,
      insufficientReason: !isSufficient
          ? 'Extracted fewer than 10 readable words across $totalPages page(s).'
          : null,
    );

    if (!isSufficient) {
      final encodingPages = pages
          .where((p) => p.encodingIssue)
          .map((p) => p.pageNumber)
          .toList();
      if (ocrAttempted) {
        throw SmartExtractionException(
          PdfFailureDiagnosis(
            category: PdfFailureCategory.ocrFailed,
            whatHappened: 'OCR could not recognize readable text in "$fileName".',
            whyItHappened:
                'Pages ${ocrCandidatePages.join(", ")} appeared scanned or image-only, and OCR recovered insufficient text.',
            affectedPages: ocrCandidatePages,
            ocrAttempted: true,
            recommendedAction:
                'Retry OCR or use a clearer, higher-resolution scan.',
          ),
        );
      }
      if (encodingPages.isNotEmpty) {
        throw SmartExtractionException(
          PdfFailureDiagnosis(
            category: PdfFailureCategory.unsupportedEncoding,
            whatHappened: 'Unsupported text encoding detected.',
            whyItHappened:
                'Pages ${encodingPages.join(", ")} use a custom/damaged font map.',
            affectedPages: encodingPages,
            ocrAttempted: ocrAttempted,
            recommendedAction:
                'Enable OCR fallback or re-export the PDF with standard Unicode fonts.',
          ),
        );
      }
      throw SmartExtractionException(
        PdfFailureDiagnosis(
          category: PdfFailureCategory.emptyPdf,
          whatHappened: 'No meaningful text was found in "$fileName".',
          whyItHappened:
              'All $totalPages page(s) were blank or contained fewer than 10 readable words.',
          affectedPages: emptyPages,
          ocrAttempted: ocrAttempted,
          recommendedAction: 'Please select another PDF document.',
        ),
      );
    }

    PdfFailureDiagnosis? partialDiagnosis;
    if (isPartial) {
      final missing = [...emptyPages, ...failedPages]..sort();
      warnings.add(
        'Partial extraction: ${missing.length} page(s) (${missing.join(", ")}) had no usable text.',
      );
      partialDiagnosis = PdfFailureDiagnosis(
        category: PdfFailureCategory.partialExtraction,
        whatHappened: 'Some pages could not be extracted.',
        whyItHappened:
            'Page(s) ${missing.join(", ")} were blank or unreadable even after extraction.',
        affectedPages: missing,
        ocrAttempted: ocrAttempted,
        recommendedAction:
            'The summary uses the $extractedPages extracted page(s) and discloses the missing pages.',
      );
    }

    return SmartExtractionResult(
      fileName: fileName,
      fileSizeBytes: pdfBytes.length,
      pages: pages,
      quality: quality,
      partialDiagnosis: partialDiagnosis,
      warnings: warnings,
    );
  }
}
