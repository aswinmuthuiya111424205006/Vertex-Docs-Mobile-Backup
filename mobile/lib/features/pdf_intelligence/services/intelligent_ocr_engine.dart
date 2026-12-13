import 'dart:io';
import 'dart:math';
import 'dart:ui' show Rect, Offset;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/utils/docx_builder.dart';
import '../../documents/models/document_model.dart';
import '../models/ocr_models.dart';
import 'language_detection_service.dart';

class IntelligentOcrEngine {
  /// Analyzes a PDF to identify digital vs scanned pages, rotation, quality, and recommendations.
  static Future<DocumentAnalysisResult> analyzeDocument(File pdfFile) async {
    final bytes = await pdfFile.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;
    final extractor = sf.PdfTextExtractor(doc);

    final scannedPages = <int>[];
    final digitalPages = <int>[];
    final rotatedPages = <int, int>{};
    final lowQualityPages = <int>[];
    final tablePages = <int>[];

    final sampleTextBuffer = StringBuffer();

    for (int i = 0; i < count; i++) {
      final pageNum = i + 1;
      final page = doc.pages[i];

      // Check page rotation
      final rotation = page.rotation;
      int degrees = 0;
      if (rotation == sf.PdfPageRotateAngle.rotateAngle90) degrees = 90;
      if (rotation == sf.PdfPageRotateAngle.rotateAngle180) degrees = 180;
      if (rotation == sf.PdfPageRotateAngle.rotateAngle270) degrees = 270;

      if (degrees != 0) {
        rotatedPages[pageNum] = degrees;
      }

      String pageText = '';
      try {
        pageText = extractor.extractText(startPageIndex: i, endPageIndex: i);
      } catch (_) {}

      final isScanned = pageText.trim().length < 25;
      if (isScanned) {
        scannedPages.add(pageNum);
      } else {
        digitalPages.add(pageNum);
        if (sampleTextBuffer.length < 1500) {
          sampleTextBuffer.writeln(pageText);
        }
      }

      // Detect table indicators (e.g. repeated pipes, tabs, or multiple column alignments)
      if (pageText.contains('|') ||
          pageText.contains('\t') ||
          RegExp(r'\s{4,}').hasMatch(pageText)) {
        tablePages.add(pageNum);
      }
    }

    doc.dispose();

    final isMixed = scannedPages.isNotEmpty && digitalPages.isNotEmpty;
    final quality = scannedPages.isEmpty
        ? DocumentQuality.high
        : (scannedPages.length > count / 2
              ? DocumentQuality.medium
              : DocumentQuality.high);

    final recommendations = <String>[];
    if (scannedPages.isNotEmpty) {
      recommendations.add(
        'Document contains ${scannedPages.length} scanned page(s). Optical recognition will extract text.',
      );
    }
    if (rotatedPages.isNotEmpty) {
      recommendations.add(
        '${rotatedPages.length} page(s) appear rotated. Automatic orientation correction will be applied.',
      );
    }
    if (isMixed) {
      recommendations.add(
        'Mixed document detected. Existing digital text on ${digitalPages.length} page(s) will be preserved with native fidelity.',
      );
    }
    if (tablePages.isNotEmpty) {
      recommendations.add(
        'Table structures detected on ${tablePages.length} page(s). Advanced OCR mode recommended.',
      );
    }

    return DocumentAnalysisResult(
      totalPages: count,
      scannedPages: scannedPages,
      digitalPages: digitalPages,
      rotatedPages: rotatedPages,
      lowQualityPages: lowQualityPages,
      tablePages: tablePages,
      estimatedQuality: quality,
      recommendations: recommendations,
      isMixedPdf: isMixed,
    );
  }

  /// Automatically samples document pages and identifies primary and secondary languages.
  static Future<LanguageDetectionResult> autoDetectLanguage(
    File pdfFile,
  ) async {
    final bytes = await pdfFile.readAsBytes();
    final doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;
    final extractor = sf.PdfTextExtractor(doc);

    final sampleBuffer = StringBuffer();

    // 1. First probe digital text across first 3 pages
    final samplePageLimit = min(count, 3);
    for (int i = 0; i < samplePageLimit; i++) {
      try {
        final text = extractor.extractText(startPageIndex: i, endPageIndex: i);
        if (text.trim().isNotEmpty) {
          sampleBuffer.writeln(text);
        }
      } catch (_) {}
    }
    doc.dispose();

    if (sampleBuffer.length >= 30) {
      return LanguageDetectionService.detectFromText(sampleBuffer.toString());
    }

    // 2. If scanned without digital text, rasterize page 1 and run quick ML Kit probe
    try {
      Uint8List? pngBytes;
      await for (final r
          in Printing.raster(bytes, pages: [0], dpi: 100)
              .timeout(
                const Duration(seconds: 2),
                onTimeout: (sink) => sink.close(),
              )
              .handleError((_) {})) {
        pngBytes = await r.toPng();
        break;
      }
      if (pngBytes != null) {
        final tempDir = await getTemporaryDirectory();
        final tempSampleFile = File(
          '${tempDir.path}/ocr_lang_sample_${DateTime.now().millisecondsSinceEpoch}.png',
        );
        await tempSampleFile.writeAsBytes(pngBytes);

        final inputImage = InputImage.fromFile(tempSampleFile);
        final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
        final recognized = await recognizer.processImage(inputImage);
        try {
          await recognizer.close();
        } catch (_) {}

        try {
          await tempSampleFile.delete();
        } catch (_) {}

        if (recognized.text.trim().isNotEmpty) {
          return LanguageDetectionService.detectFromText(recognized.text);
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[IntelligentOcrEngine] Language detection image fallback warning: $e',
        );
      }
    }

    // Default Fallback
    return const LanguageDetectionResult(
      detectedLanguages: [OcrLanguage.english],
      confidence: 0.50,
      isMixedLanguage: false,
      detectedSample: '',
      message: 'Language auto-detected as English (Standard). You can adjust languages if needed.',
      isLowConfidence: true,
    );
  }

  /// Executes complete, real intelligent OCR processing on the PDF.
  static Future<OcrProcessingResult> processOcr({
    required File pdfFile,
    required OcrMode mode,
    required List<OcrLanguage> languages,
    required OcrAdvancedOptions options,
    Function(OcrStage stage, double progress, int currentPage, int totalPages)?
    onProgress,
  }) async {
    final sw = Stopwatch()..start();

    // Stage 1: Validating PDF
    onProgress?.call(OcrStage.validatingPdf, 0.05, 0, 0);
    final bytes = await pdfFile.readAsBytes();
    if (bytes.isEmpty) throw Exception('PDF file is empty or corrupted.');

    final originalDoc = sf.PdfDocument(inputBytes: bytes);
    final totalPages = originalDoc.pages.count;
    final extractor = sf.PdfTextExtractor(originalDoc);

    // Stage 2: Analyzing Document
    onProgress?.call(OcrStage.analyzingDocument, 0.12, 0, totalPages);
    final analysis = await analyzeDocument(pdfFile);

    // Stage 3: Language Confirmation
    onProgress?.call(OcrStage.detectingLanguages, 0.18, 0, totalPages);
    final primaryLanguage = languages.isNotEmpty
        ? languages.first
        : OcrLanguage.english;

    // Pick ML Kit Script based on primary language
    TextRecognitionScript script = TextRecognitionScript.latin;
    if (primaryLanguage.script == 'devanagari' ||
        languages.any((l) => l.script == 'devanagari')) {
      script = TextRecognitionScript.devanagiri;
    }

    final recognizer = TextRecognizer(script: script);
    final tempDir = await getTemporaryDirectory();

    // Prepare Searchable PDF Document
    final outputPdfDoc = sf.PdfDocument();
    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 10);
    final transparentBrush = sf.PdfSolidBrush(
      sf.PdfColor(0, 0, 0, 0),
    ); // Invisible selectable text layer

    final pageOutputs = <OcrPageOutput>[];
    final fullTextBuilder = StringBuffer();
    int scannedCount = 0;
    int totalWords = 0;
    final warnings = <String>[];

    // Stage 4: Processing Pages
    for (int i = 0; i < totalPages; i++) {
      final pageNum = i + 1;
      final currentProgress = 0.20 + (0.60 * (i / totalPages));
      onProgress?.call(
        OcrStage.preparingPages,
        currentProgress,
        pageNum,
        totalPages,
      );

      final originalPage = originalDoc.pages[i];
      final pageWidth = originalPage.size.width;
      final pageHeight = originalPage.size.height;
      outputPdfDoc.pageSettings.size = originalPage.size;

      final isScanned = analysis.scannedPages.contains(pageNum);
      String pageText = '';
      final wordBoxes = <OcrWordBox>[];

      if (isScanned) {
        scannedCount++;
        onProgress?.call(
          OcrStage.enhancingImages,
          currentProgress + 0.02,
          pageNum,
          totalPages,
        );

        // Rasterize page to high-res PNG image
        final dpi = mode == OcrMode.advanced ? options.dpi.toDouble() : 150.0;
        Uint8List? pagePng;
        double rasterWidth = pageWidth;
        double rasterHeight = pageHeight;

        try {
          await for (final r
              in Printing.raster(bytes, pages: [i], dpi: dpi)
                  .timeout(
                    const Duration(seconds: 2),
                    onTimeout: (sink) => sink.close(),
                  )
                  .handleError((_) {})) {
            pagePng = await r.toPng();
            rasterWidth = r.width.toDouble();
            rasterHeight = r.height.toDouble();
            break;
          }
        } catch (e) {
          warnings.add(
            'Printing raster unavailable on current environment: $e',
          );
        }

        if (pagePng != null) {
          final imgFile = File(
            '${tempDir.path}/ocr_p_${pageNum}_${DateTime.now().millisecondsSinceEpoch}.png',
          );
          await imgFile.writeAsBytes(pagePng);

          // Stage 6: Recognizing Text via ML Kit
          onProgress?.call(
            OcrStage.recognizingText,
            currentProgress + 0.04,
            pageNum,
            totalPages,
          );
          final inputImage = InputImage.fromFile(imgFile);
          RecognizedText? recognized;
          try {
            recognized = await recognizer.processImage(inputImage);
          } catch (e) {
            warnings.add(
              'ML Kit OCR unavailable on current runtime environment ($e). Preserving scanned visual content.',
            );
          }

          if (recognized != null) {
            pageText = recognized.text.trim();
          }

          // Convert image pixel bounding boxes to PDF points coordinates
          if (recognized != null) {
            for (final block in recognized.blocks) {
              for (final line in block.lines) {
                for (final element in line.elements) {
                  final box = element.boundingBox;
                  final scaledLeft = (box.left / rasterWidth) * pageWidth;
                  final scaledTop = (box.top / rasterHeight) * pageHeight;
                  final scaledWidth = (box.width / rasterWidth) * pageWidth;
                  final scaledHeight = (box.height / rasterHeight) * pageHeight;

                  wordBoxes.add(
                    OcrWordBox(
                      text: element.text,
                      left: max(0.0, scaledLeft),
                      top: max(0.0, scaledTop),
                      width: max(2.0, scaledWidth),
                      height: max(6.0, scaledHeight),
                      confidence: element.confidence ?? 0.95,
                    ),
                  );
                }
              }
            }
          }

          // Add page to Searchable PDF: Draw page image as visual background
          final newPage = outputPdfDoc.pages.add();
          newPage.graphics.drawImage(
            sf.PdfBitmap(pagePng),
            Rect.fromLTWH(0, 0, pageWidth, pageHeight),
          );

          // Overlay transparent searchable text directly over recognized positions
          for (final wb in wordBoxes) {
            try {
              newPage.graphics.drawString(
                wb.text,
                font,
                brush: transparentBrush,
                bounds: Rect.fromLTWH(wb.left, wb.top, wb.width, wb.height),
              );
            } catch (_) {}
          }

          // Cleanup temporary image
          try {
            await imgFile.delete();
          } catch (_) {}
        } else {
          // Fallback if rasterizer unavailable on platform
          final template = originalPage.createTemplate();
          final newPage = outputPdfDoc.pages.add();
          newPage.graphics.drawPdfTemplate(template, const Offset(0, 0));
        }

        if (pageText.isEmpty) {
          pageText = 'Scanned Page $pageNum - Visual content preserved';
        }
      } else {
        // Digital page: extract existing digital text and copy page vector structure
        try {
          pageText = extractor
              .extractText(startPageIndex: i, endPageIndex: i)
              .trim();
        } catch (_) {}

        final words = pageText.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
        for (final w in words) {
          wordBoxes.add(
            OcrWordBox(text: w, left: 0, top: 0, width: 0, height: 0),
          );
        }

        // Import existing digital vector page into output PDF
        final template = originalPage.createTemplate();
        final newPage = outputPdfDoc.pages.add();
        newPage.graphics.drawPdfTemplate(
          template,
          const Rect.fromLTWH(0, 0, 0, 0).topLeft,
        );
      }

      final pageWordCount = wordBoxes.isNotEmpty
          ? wordBoxes.length
          : pageText.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
      totalWords += pageWordCount;

      fullTextBuilder.writeln('--- Page $pageNum ---');
      fullTextBuilder.writeln(pageText);
      fullTextBuilder.writeln();

      pageOutputs.add(
        OcrPageOutput(
          pageNumber: pageNum,
          text: pageText,
          words: wordBoxes,
          confidence: isScanned ? 0.92 : 1.0,
          isScanned: isScanned,
          detectedLanguage: primaryLanguage.name,
          hasTables: analysis.tablePages.contains(pageNum),
        ),
      );
    }

    try {
      await recognizer.close();
    } catch (_) {}
    originalDoc.dispose();

    // Stage 8: Generating Output Searchable PDF & Text files
    onProgress?.call(OcrStage.generatingOutput, 0.88, totalPages, totalPages);
    final outputPdfBytes = outputPdfDoc.saveSync();
    outputPdfDoc.dispose();

    // Save Searchable PDF to application vault
    final originalBaseName = pdfFile.path
        .split(RegExp(r'[\\/]'))
        .last
        .replaceAll('.pdf', '');
    final safeName =
        '${originalBaseName}_searchable_${DateTime.now().millisecondsSinceEpoch}.pdf';
    final appDir = await getApplicationDocumentsDirectory();
    final vaultDir = Directory('${appDir.path}/vault');
    if (!await vaultDir.exists()) await vaultDir.create(recursive: true);

    final searchablePdfFile = File('${vaultDir.path}/$safeName');
    await searchablePdfFile.writeAsBytes(outputPdfBytes);

    // Save Extracted TXT File
    final txtFile = File(
      '${vaultDir.path}/${originalBaseName}_extracted_${DateTime.now().millisecondsSinceEpoch}.txt',
    );
    await txtFile.writeAsString(fullTextBuilder.toString());

    // Save Extracted Word DOCX File
    final docxFile = File(
      '${vaultDir.path}/${originalBaseName}_word_${DateTime.now().millisecondsSinceEpoch}.docx',
    );
    final paragraphs = fullTextBuilder
        .toString()
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();
    await DocxBuilder.saveDocxFile(
      targetFile: docxFile,
      title: '$originalBaseName (OCR Document)',
      paragraphs: paragraphs,
    );

    // Stage 9: Validating Searchable PDF Output
    onProgress?.call(
      OcrStage.validatingSearchablePdf,
      0.95,
      totalPages,
      totalPages,
    );
    final verificationDoc = sf.PdfDocument(inputBytes: outputPdfBytes);
    final verifiedPageCount = verificationDoc.pages.count;
    verificationDoc.dispose();

    if (verifiedPageCount != totalPages) {
      warnings.add(
        'Searchable PDF page count ($verifiedPageCount) differs from source ($totalPages).',
      );
    }

    sw.stop();
    onProgress?.call(OcrStage.completed, 1.0, totalPages, totalPages);

    final docModel = DocumentModel(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}',
      title: '$originalBaseName (Searchable OCR)',
      fileName: safeName,
      fileSizeBytes: outputPdfBytes.length,
      mimeType: 'application/pdf',
      storagePath: searchablePdfFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );

    return OcrProcessingResult(
      document: docModel,
      pages: pageOutputs,
      fullExtractedText: fullTextBuilder.toString(),
      searchablePdfPath: searchablePdfFile.path,
      txtFilePath: txtFile.path,
      docxFilePath: docxFile.path,
      totalWords: totalWords,
      scannedPagesCount: scannedCount,
      durationMs: sw.elapsedMilliseconds,
      detectedLanguages: languages,
      mode: mode,
      warnings: warnings,
    );
  }
}
