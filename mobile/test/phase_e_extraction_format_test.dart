import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/features/pdf_tools/models/pdf_tool_registry.dart';
import 'package:vertexdoxs/features/pdf_tools/services/extraction_format_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('phase_e_test_');
  });

  tearDownAll(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  /// Helper to create a multi-page PDF with selectable text
  File createSampleTextPdf(String name, {int pageCount = 3}) {
    final doc = sf.PdfDocument();
    for (int i = 0; i < pageCount; i++) {
      final page = doc.pages.add();
      final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
      page.graphics.drawString(
        'Vertex Docs Phase E Test Document\nPage ${i + 1} of $pageCount\nSample paragraph text for extraction verification.',
        font,
        bounds: const Rect.fromLTWH(50, 50, 450, 200),
      );
    }
    final bytes = doc.saveSync();
    doc.dispose();

    final file = File('${tempDir.path}/$name.pdf');
    file.writeAsBytesSync(bytes);
    return file;
  }

  /// Helper to create a PDF with an embedded bitmap image
  File createSampleImagePdf(String name) {
    final testImg = img.Image(width: 40, height: 40);
    img.fill(testImg, color: img.ColorRgb8(255, 0, 0));
    final samplePng = Uint8List.fromList(img.encodePng(testImg));

    final doc = sf.PdfDocument();
    final p1 = doc.pages.add();
    p1.graphics.drawString(
      'Image Page 1',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
      bounds: const Rect.fromLTWH(30, 30, 200, 20),
    );
    final bitmap = sf.PdfBitmap(samplePng);
    p1.graphics.drawImage(bitmap, const Rect.fromLTRB(40, 60, 240, 260));

    final p2 = doc.pages.add();
    p2.graphics.drawString(
      'Plain Text Page 2',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
      bounds: const Rect.fromLTWH(30, 30, 200, 20),
    );

    final bytes = doc.saveSync();
    doc.dispose();

    final file = File('${tempDir.path}/$name.pdf');
    file.writeAsBytesSync(bytes);
    return file;
  }

  // ==========================================================================
  // 54. EXTRACT IMAGES FROM PDF TESTS
  // ==========================================================================
  group('Tool 54: Extract Images from PDF', () {
    test('extracts embedded images from PDF with correct format & metadata', () async {
      final file = createSampleImagePdf('extract_img_test');
      final result = await ExtractionFormatEngine.extractImages(
        file: file,
        createZip: true,
      );

      expect(result.hasImages, isTrue);
      expect(result.totalFound, greaterThanOrEqualTo(1));
      expect(result.images, isNotEmpty);

      final img = result.images.first;
      expect(img.bytes, isNotEmpty);
      expect(img.sizeBytes, greaterThan(0));
      expect(img.format, anyOf(equals('PNG'), equals('JPG')));
      expect(img.savedFile, isNotNull);
      expect(img.savedFile!.existsSync(), isTrue);
      expect(img.dimensionsLabel, contains('x'));

      // Check ZIP archive
      expect(result.zipFile, isNotNull);
      expect(result.zipFile!.existsSync(), isTrue);
      expect(result.zipFile!.lengthSync(), greaterThan(0));
    });

    test('returns empty result safely when PDF has zero embedded raster images', () async {
      final file = createSampleTextPdf('no_images_doc', pageCount: 2);
      final result = await ExtractionFormatEngine.extractImages(
        file: file,
        createZip: false,
      );

      expect(result.hasImages, isFalse);
      expect(result.totalFound, equals(0));
      expect(result.images, isEmpty);
      expect(result.zipFile, isNull);
    });

    test('respects selective page filter during image extraction', () async {
      final file = createSampleImagePdf('selective_img_doc');
      // Page 2 has no images
      final result = await ExtractionFormatEngine.extractImages(
        file: file,
        pageNumbers: [2],
      );

      expect(result.hasImages, isFalse);
      expect(result.totalFound, equals(0));
    });
  });

  // ==========================================================================
  // 55. FLIP PDF TESTS
  // ==========================================================================
  group('Tool 55: Flip PDF', () {
    test('flips pages horizontally (Mirror X) with valid output structure', () async {
      final file = createSampleTextPdf('flip_h_doc', pageCount: 2);
      final origBytes = file.readAsBytesSync();

      final result = await ExtractionFormatEngine.flipPdf(
        file: file,
        direction: FlipDirection.horizontal,
      );

      expect(result.pageCount, equals(2));
      expect(result.sizeBytes, greaterThan(100));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      // Verify read-back
      final readDoc = sf.PdfDocument(inputBytes: File(result.document.storagePath!).readAsBytesSync());
      expect(readDoc.pages.count, equals(2));
      readDoc.dispose();

      // Original document remains completely immutable
      expect(file.readAsBytesSync(), equals(origBytes));
    });

    test('flips pages vertically (Invert Y)', () async {
      final file = createSampleTextPdf('flip_v_doc', pageCount: 3);

      final result = await ExtractionFormatEngine.flipPdf(
        file: file,
        direction: FlipDirection.vertical,
      );

      expect(result.pageCount, equals(3));
      expect(result.sizeBytes, greaterThan(100));
      expect(File(result.document.storagePath!).existsSync(), isTrue);
    });

    test('flips both axes simultaneously (Mirror Both)', () async {
      final file = createSampleTextPdf('flip_both_doc', pageCount: 1);

      final result = await ExtractionFormatEngine.flipPdf(
        file: file,
        direction: FlipDirection.both,
      );

      expect(result.pageCount, equals(1));
      expect(result.sizeBytes, greaterThan(100));
      expect(File(result.document.storagePath!).existsSync(), isTrue);
    });

    test('supports selective page subset flipping', () async {
      final file = createSampleTextPdf('flip_selective_doc', pageCount: 4);

      // Flip only pages 1 and 3
      final result = await ExtractionFormatEngine.flipPdf(
        file: file,
        direction: FlipDirection.horizontal,
        pageNumbers: [1, 3],
      );

      expect(result.pageCount, equals(4));
      expect(File(result.document.storagePath!).existsSync(), isTrue);
    });
  });

  // ==========================================================================
  // 56. GRAYSCALE PDF TESTS
  // ==========================================================================
  group('Tool 56: Grayscale PDF', () {
    test('converts multi-page color PDF into monochromatic grayscale', () async {
      final file = createSampleTextPdf('grayscale_doc', pageCount: 3);
      final origBytes = file.readAsBytesSync();

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
      );

      expect(result.pageCount, equals(3));
      expect(result.sizeBytes, greaterThan(100));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final readDoc = sf.PdfDocument(inputBytes: File(result.document.storagePath!).readAsBytesSync());
      expect(readDoc.pages.count, equals(3));
      readDoc.dispose();

      // Original file immutability
      expect(file.readAsBytesSync(), equals(origBytes));
    });

    test('supports selective page grayscale conversion', () async {
      final file = createSampleTextPdf('grayscale_selective', pageCount: 3);

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
        pageNumbers: [2],
      );

      expect(result.pageCount, equals(3));
      expect(File(result.document.storagePath!).existsSync(), isTrue);
    });
  });

  // ==========================================================================
  // 57. PDF TO TEXT TESTS
  // ==========================================================================
  group('Tool 57: PDF to Text', () {
    test('extracts structured selectable text and generates TXT file', () async {
      final file = createSampleTextPdf('text_extract_doc', pageCount: 3);

      final result = await ExtractionFormatEngine.pdfToText(
        file: file,
      );

      expect(result.isScannedOnly, isFalse);
      expect(result.totalCharacters, greaterThan(0));
      expect(result.totalWords, greaterThan(0));
      expect(result.pages.length, equals(3));

      // Check text contents
      expect(result.fullText, contains('Vertex Docs Phase E Test Document'));
      expect(result.fullText, contains('Page 1 of 3'));
      expect(result.fullText, contains('Page 2 of 3'));
      expect(result.fullText, contains('Page 3 of 3'));

      // Check page-level items
      expect(result.pages[0].hasSelectableText, isTrue);
      expect(result.pages[0].wordCount, greaterThan(0));
      expect(result.pages[0].pageNumber, equals(1));

      // Check TXT file in vault
      expect(result.txtFile, isNotNull);
      expect(result.txtFile!.existsSync(), isTrue);
      expect(result.txtFile!.readAsStringSync(), equals(result.fullText));
    });

    test('supports selective page text extraction', () async {
      final file = createSampleTextPdf('text_page_subset', pageCount: 4);

      // Extract only pages 2 and 4
      final result = await ExtractionFormatEngine.pdfToText(
        file: file,
        pageNumbers: [2, 4],
      );

      expect(result.pages.length, equals(2));
      expect(result.pages[0].pageNumber, equals(2));
      expect(result.pages[1].pageNumber, equals(4));
      expect(result.fullText, contains('Page 2 of 4'));
      expect(result.fullText, contains('Page 4 of 4'));
      expect(result.fullText, isNot(contains('Page 1 of 4')));
    });

    test('detects scanned document with zero text characters', () async {
      // Create empty PDF with zero text
      final doc = sf.PdfDocument();
      doc.pages.add(); // Blank page
      final bytes = doc.saveSync();
      doc.dispose();

      final blankFile = File('${tempDir.path}/blank_doc.pdf');
      blankFile.writeAsBytesSync(bytes);

      final result = await ExtractionFormatEngine.pdfToText(
        file: blankFile,
      );

      expect(result.isScannedOnly, isTrue);
      expect(result.totalCharacters, equals(0));
      expect(result.totalWords, equals(0));
    });
  });

  // ==========================================================================
  // 58. PDF TO PNG TESTS
  // ==========================================================================
  group('Tool 58: PDF to PNG', () {
    test('converts document pages into PNG images at 72, 150, and 300 DPI', () async {
      final file = createSampleTextPdf('png_dpi_doc', pageCount: 2);

      // 1. 72 DPI
      final res72 = await ExtractionFormatEngine.pdfToPng(
        file: file,
        dpi: 72,
        asZip: true,
      );
      expect(res72.totalPages, equals(2));
      expect(res72.imageFiles.length, equals(2));
      expect(res72.imageInfos.length, equals(2));
      expect(res72.dpi, equals(72));

      // Verify PNG magic numbers
      final p1Bytes = res72.imageFiles[0].readAsBytesSync();
      expect(p1Bytes.take(8), equals([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]));

      // 2. 150 DPI
      final res150 = await ExtractionFormatEngine.pdfToPng(
        file: file,
        dpi: 150,
        asZip: false,
      );
      expect(res150.totalPages, equals(2));
      expect(res150.imageInfos[0].width, greaterThan(res72.imageInfos[0].width));

      // 3. 300 DPI
      final res300 = await ExtractionFormatEngine.pdfToPng(
        file: file,
        dpi: 300,
        asZip: true,
      );
      expect(res300.totalPages, equals(2));
      expect(res300.imageInfos[0].width, greaterThan(res150.imageInfos[0].width));
      expect(res300.zipFile, isNotNull);
      expect(res300.zipFile!.existsSync(), isTrue);
    });

    test('supports selective page PNG conversion', () async {
      final file = createSampleTextPdf('png_subset_doc', pageCount: 4);

      // Convert only page 3
      final result = await ExtractionFormatEngine.pdfToPng(
        file: file,
        pageNumbers: [3],
        dpi: 150,
      );

      expect(result.totalPages, equals(1));
      expect(result.imageInfos[0].pageNumber, equals(3));
    });
  });

  // ==========================================================================
  // EDGE CASES & EXCEPTION HANDLING
  // ==========================================================================
  group('Phase E: Edge Cases & Validation', () {
    test('non-existent input file throws ArgumentError', () async {
      final missingFile = File('${tempDir.path}/missing_ghost_doc.pdf');

      expect(
        () => ExtractionFormatEngine.extractImages(file: missingFile),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => ExtractionFormatEngine.flipPdf(file: missingFile, direction: FlipDirection.horizontal),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => ExtractionFormatEngine.grayscalePdf(file: missingFile),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => ExtractionFormatEngine.pdfToText(file: missingFile),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => ExtractionFormatEngine.pdfToPng(file: missingFile),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('corrupted file throws FormatException', () async {
      final corruptFile = File('${tempDir.path}/corrupt_doc.pdf');
      corruptFile.writeAsStringSync('NOT A VALID PDF FILE AT ALL');

      expect(
        () => ExtractionFormatEngine.flipPdf(file: corruptFile, direction: FlipDirection.horizontal),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => ExtractionFormatEngine.grayscalePdf(file: corruptFile),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => ExtractionFormatEngine.pdfToText(file: corruptFile),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => ExtractionFormatEngine.pdfToPng(file: corruptFile),
        throwsA(isA<FormatException>()),
      );
    });
  });

  // ==========================================================================
  // REGISTRY INTEGRITY TESTS
  // ==========================================================================
  group('Phase E: Registry Verification', () {
    test('all 5 Phase E tools are registered in PdfToolRegistry', () {
      final tools = PdfToolRegistry.tools;

      final extractImg = tools.firstWhere((t) => t.id == 'extract-images');
      expect(extractImg.name, equals('Extract Images from PDF'));
      expect(extractImg.category, equals(PdfToolCategory.convertFromPdf));
      expect(extractImg.route, equals('/pdf-tools/extract-images'));

      final flip = tools.firstWhere((t) => t.id == 'flip-pdf');
      expect(flip.name, equals('Flip PDF'));
      expect(flip.category, equals(PdfToolCategory.edit));
      expect(flip.route, equals('/pdf-tools/flip'));

      final grayscale = tools.firstWhere((t) => t.id == 'grayscale-pdf');
      expect(grayscale.name, equals('Grayscale PDF'));
      expect(grayscale.category, equals(PdfToolCategory.optimize));
      expect(grayscale.route, equals('/pdf-tools/grayscale'));

      final pdfToText = tools.firstWhere((t) => t.id == 'pdf-to-text');
      expect(pdfToText.name, equals('PDF to Text'));
      expect(pdfToText.category, equals(PdfToolCategory.convertFromPdf));
      expect(pdfToText.route, equals('/pdf-tools/pdf-to-text'));

      final pdfToPng = tools.firstWhere((t) => t.id == 'pdf-to-png');
      expect(pdfToPng.name, equals('PDF to PNG'));
      expect(pdfToPng.category, equals(PdfToolCategory.convertFromPdf));
      expect(pdfToPng.route, equals('/pdf-tools/pdf-to-png'));

      expect(tools.length, greaterThanOrEqualTo(54));
    });
  });
}
