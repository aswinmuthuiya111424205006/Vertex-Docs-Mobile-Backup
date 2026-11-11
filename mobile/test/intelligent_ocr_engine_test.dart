import 'dart:io';
import 'dart:ui' show Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/utils/docx_builder.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/ocr_models.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/intelligent_ocr_engine.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/language_detection_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3 – Intelligent Language Detection Service Tests', () {
    test('Detects pure English text correctly with high confidence', () {
      const englishText =
          'This is a professional document created for testing optical character recognition in Vertex Docs Mobile. '
          'It contains standard sentences with typical English vocabulary and structure.';
      final result = LanguageDetectionService.detectFromText(englishText);

      expect(result.detectedLanguages, contains(OcrLanguage.english));
      expect(result.isMixedLanguage, isFalse);
      expect(result.confidence, greaterThanOrEqualTo(0.85));
    });

    test('Detects pure Tamil text from Tamil Unicode range', () {
      const tamilText =
          'வணக்கம்! இது வெர்டெக்ஸ் டாக்ஸ் செயலியில் உள்ள தமிழ் ஆவண பகுப்பாய்வு சோதனை ஆகும். '
          'எழுத்துருக்களை சரியாக அடையாளம் கண்டு தேடக்கூடிய ஆவணமாக மாற்றுகிறது.';
      final result = LanguageDetectionService.detectFromText(tamilText);

      expect(result.detectedLanguages, contains(OcrLanguage.tamil));
      expect(result.detectedLanguages.first, equals(OcrLanguage.tamil));
      expect(result.confidence, greaterThanOrEqualTo(0.85));
    });

    test('Detects pure Hindi text from Devanagari Unicode range', () {
      const hindiText =
          'नमस्ते! यह वर्टेक्स डॉक्स मोबाइल एप्लिकेशन में ऑप्टिकल कैरेक्टर रिकॉग्निशन का परीक्षण दस्तावेज़ है। '
          'यह स्पष्ट रूप से हिंदी वर्णमाला की पहचान करता है।';
      final result = LanguageDetectionService.detectFromText(hindiText);

      expect(result.detectedLanguages, contains(OcrLanguage.hindi));
      expect(result.detectedLanguages.first, equals(OcrLanguage.hindi));
      expect(result.confidence, greaterThanOrEqualTo(0.85));
    });

    test('Detects mixed bilingual document (English + Tamil)', () {
      const mixedText =
          'VERTEX DOCS INVOICE & AGREEMENT\n'
          'Date: 11 November 2026\n'
          'Customer Name: Ashwin Kumar\n\n'
          'விதிமுறைகள் மற்றும் நிபந்தனைகள் (Terms and Conditions):\n'
          'இந்த ஆவணம் சட்டப்பூர்வமாக செல்லுபடியாகும். All rights reserved by Vertex Systems.';
      final result = LanguageDetectionService.detectFromText(mixedText);

      expect(result.isMixedLanguage, isTrue);
      expect(result.detectedLanguages, contains(OcrLanguage.english));
      expect(result.detectedLanguages, contains(OcrLanguage.tamil));
    });

    test('Detects mixed bilingual document (English + Hindi)', () {
      const mixedHindi =
          'OFFICIAL CERTIFICATE OF COMPLETION\n'
          'This certificate is presented to:\n'
          'प्रमाणित किया जाता है कि छात्र ने पाठ्यक्रम सफलतापूर्वक पूर्ण किया है।\n'
          'Authorized Signature & Seal.';
      final result = LanguageDetectionService.detectFromText(mixedHindi);

      expect(result.isMixedLanguage, isTrue);
      expect(result.detectedLanguages, contains(OcrLanguage.english));
      expect(result.detectedLanguages, contains(OcrLanguage.hindi));
    });

    test('Falls back gracefully to English on empty or punctuation-only text', () {
      const emptyText = '... --- 123 456 !!! ???';
      final result = LanguageDetectionService.detectFromText(emptyText);

      expect(result.detectedLanguages, contains(OcrLanguage.english));
      expect(result.isLowConfidence, isTrue);
    });
  });

  group('Phase 8 – Pure Dart OpenXML DOCX Generation Tests', () {
    test('Builds valid DOCX OpenXML archive structure', () {
      final docxBytes = DocxBuilder.createDocx(
        title: 'Test OCR Result',
        paragraphs: [
          'First paragraph of extracted OCR text.',
          'Second paragraph containing bilingual terms: தமிழ் மற்றும் English.',
          'Table Row 1: Item 1 | Value 100',
        ],
      );

      expect(docxBytes.isNotEmpty, isTrue);
      expect(docxBytes.length, greaterThan(500));
      // First 2 bytes of a zip/OpenXML archive are 'PK' (0x50, 0x4B)
      expect(docxBytes[0], equals(0x50));
      expect(docxBytes[1], equals(0x4B));
    });

    test('Saves DOCX file to disk and reads back valid bytes', () async {
      final tempFile = File('${Directory.systemTemp.path}/test_ocr_${DateTime.now().millisecondsSinceEpoch}.docx');
      try {
        await DocxBuilder.saveDocxFile(
          targetFile: tempFile,
          title: 'Document Export',
          paragraphs: ['Hello World', 'Recognized Text Content'],
        );

        expect(await tempFile.exists(), isTrue);
        expect(await tempFile.length(), greaterThan(500));
      } finally {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      }
    });
  });

  group('Phase 5 – Intelligent Document Analysis Tests', () {
    test('Accurately identifies digital PDF with selectable text', () async {
      // Create a pure digital PDF in memory
      final pdf = sf.PdfDocument();
      final page = pdf.pages.add();
      final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
      page.graphics.drawString(
        'This is digital text rendered directly onto the PDF canvas for analysis testing.',
        font,
        bounds: const Rect.fromLTWH(20, 20, 400, 100),
      );

      final pdfBytes = pdf.saveSync();
      pdf.dispose();

      final tempFile = File('${Directory.systemTemp.path}/digital_test_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await tempFile.writeAsBytes(pdfBytes);

      try {
        final analysis = await IntelligentOcrEngine.analyzeDocument(tempFile);

        expect(analysis.totalPages, equals(1));
        expect(analysis.digitalPages, contains(1));
        expect(analysis.scannedPages, isEmpty);
        expect(analysis.isMixedPdf, isFalse);
      } finally {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      }
    });

    test('Identifies scanned / image-only PDF with zero text', () async {
      // Create a page with no text (representing scanned photo or raster page)
      final pdf = sf.PdfDocument();
      pdf.pages.add(); // empty page, no text stream
      final pdfBytes = pdf.saveSync();
      pdf.dispose();

      final tempFile = File('${Directory.systemTemp.path}/scanned_test_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await tempFile.writeAsBytes(pdfBytes);

      try {
        final analysis = await IntelligentOcrEngine.analyzeDocument(tempFile);

        expect(analysis.totalPages, equals(1));
        expect(analysis.scannedPages, contains(1));
        expect(analysis.digitalPages, isEmpty);
        expect(analysis.hasScannedPages, isTrue);
        expect(analysis.recommendations, isNotEmpty);
      } finally {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      }
    });
  });

  group('Phase 4 & 7 – OCR Models & Advanced Options Tests', () {
    test('OcrMode and OcrAdvancedOptions default contracts', () {
      expect(OcrMode.standard.index, equals(0));
      expect(OcrMode.advanced.index, equals(1));

      const std = OcrAdvancedOptions.standardDefault;
      expect(std.deskew, isFalse);
      expect(std.dpi, equals(150));

      const pro = OcrAdvancedOptions.proDefault;
      expect(pro.deskew, isTrue);
      expect(pro.noiseRemoval, isTrue);
      expect(pro.contrastImprovement, isTrue);
      expect(pro.tableDetection, isTrue);
      expect(pro.dpi, equals(300));
    });

    test('OcrLanguage mapping handles code aliases correctly', () {
      expect(OcrLanguage.fromCode('eng'), equals(OcrLanguage.english));
      expect(OcrLanguage.fromCode('tam'), equals(OcrLanguage.tamil));
      expect(OcrLanguage.fromCode('ta'), equals(OcrLanguage.tamil));
      expect(OcrLanguage.fromCode('hin'), equals(OcrLanguage.hindi));
      expect(OcrLanguage.fromCode('hi'), equals(OcrLanguage.hindi));
      expect(OcrLanguage.fromCode('spa'), equals(OcrLanguage.spanish));
      expect(OcrLanguage.fromCode('fra'), equals(OcrLanguage.french));
      expect(OcrLanguage.fromCode('deu'), equals(OcrLanguage.german));
    });

    test('OcrStage display titles provide transparent user progress', () {
      expect(OcrStage.validatingPdf.displayTitle, contains('Validating'));
      expect(OcrStage.analyzingDocument.displayTitle, contains('Analyzing'));
      expect(OcrStage.detectingLanguages.displayTitle, contains('detecting'));
      expect(OcrStage.recognizingText.displayTitle, contains('Recognizing'));
      expect(OcrStage.generatingOutput.displayTitle, contains('Synthesizing'));
    });
  });
}
