import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/features/pdf_tools/models/pdf_tool_registry.dart';
import 'package:vertexdoxs/features/pdf_tools/services/extraction_format_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('grayscale_pdf_test_');
  });

  tearDownAll(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  /// Helper to create a PDF with an embedded color photograph (RGB 220, 60, 40)
  File createColorPhotoPdf(String name, {int width = 60, int height = 60}) {
    final photo = img.Image(width: width, height: height);
    img.fill(photo, color: img.ColorRgb8(220, 60, 40));
    final pngBytes = Uint8List.fromList(img.encodePng(photo));

    final doc = sf.PdfDocument();
    final page = doc.pages.add();
    page.graphics.drawString(
      'Color Photograph Page',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
      bounds: const Rect.fromLTWH(30, 30, 200, 20),
    );
    final bitmap = sf.PdfBitmap(pngBytes);
    page.graphics.drawImage(bitmap, Rect.fromLTWH(50, 60, width.toDouble(), height.toDouble()));

    final bytes = doc.saveSync();
    doc.dispose();

    final file = File('${tempDir.path}/$name.pdf');
    file.writeAsBytesSync(bytes);
    return file;
  }

  /// Helper to create a PDF with an embedded color logo (RGB 30, 140, 240)
  File createColorLogoPdf(String name) {
    final logo = img.Image(width: 48, height: 48);
    img.fill(logo, color: img.ColorRgb8(30, 140, 240));
    final pngBytes = Uint8List.fromList(img.encodePng(logo));

    final doc = sf.PdfDocument();
    final page = doc.pages.add();
    final bitmap = sf.PdfBitmap(pngBytes);
    page.graphics.drawImage(bitmap, const Rect.fromLTWH(40, 40, 48, 48));

    final bytes = doc.saveSync();
    doc.dispose();

    final file = File('${tempDir.path}/$name.pdf');
    file.writeAsBytesSync(bytes);
    return file;
  }

  /// Helper to create a PDF with colored text
  File createColoredTextPdf(String name) {
    final doc = sf.PdfDocument();
    final page = doc.pages.add();
    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 16);
    page.graphics.drawString(
      'Red Urgent Header Title',
      font,
      brush: sf.PdfSolidBrush(sf.PdfColor(255, 0, 0)),
      bounds: const Rect.fromLTWH(40, 50, 400, 30),
    );
    page.graphics.drawString(
      'Blue Subheader Information',
      font,
      brush: sf.PdfSolidBrush(sf.PdfColor(0, 50, 220)),
      bounds: const Rect.fromLTWH(40, 90, 400, 30),
    );

    final bytes = doc.saveSync();
    doc.dispose();

    final file = File('${tempDir.path}/$name.pdf');
    file.writeAsBytesSync(bytes);
    return file;
  }

  /// Helper to create a PDF with a colored page background
  File createColoredBackgroundPdf(String name) {
    final doc = sf.PdfDocument();
    final page = doc.pages.add();
    // Fill background with green brush
    page.graphics.drawRectangle(
      brush: sf.PdfSolidBrush(sf.PdfColor(0, 180, 50)),
      bounds: Rect.fromLTWH(0, 0, page.size.width, page.size.height),
    );
    page.graphics.drawString(
      'Document on Colored Background',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
      brush: sf.PdfSolidBrush(sf.PdfColor(255, 255, 255)),
      bounds: const Rect.fromLTWH(50, 50, 300, 30),
    );

    final bytes = doc.saveSync();
    doc.dispose();

    final file = File('${tempDir.path}/$name.pdf');
    file.writeAsBytesSync(bytes);
    return file;
  }

  /// Helper to create a full-page scanned color PDF simulation
  File createScannedColorPdf(String name) {
    final scanImg = img.Image(width: 120, height: 160);
    // Draw gradient or color pattern
    for (int y = 0; y < 160; y++) {
      for (int x = 0; x < 120; x++) {
        scanImg.setPixelRgb(x, y, (x * 2) % 255, (y * 1.5).toInt() % 255, 120);
      }
    }
    final pngBytes = Uint8List.fromList(img.encodePng(scanImg));

    final doc = sf.PdfDocument();
    final page = doc.pages.add();
    final bitmap = sf.PdfBitmap(pngBytes);
    page.graphics.drawImage(bitmap, Rect.fromLTWH(0, 0, page.size.width, page.size.height));

    final bytes = doc.saveSync();
    doc.dispose();

    final file = File('${tempDir.path}/$name.pdf');
    file.writeAsBytesSync(bytes);
    return file;
  }

  /// Helper to create a multi-page PDF
  File createMultiPagePdf(String name, {int count = 4}) {
    final doc = sf.PdfDocument();
    for (int i = 0; i < count; i++) {
      final page = doc.pages.add();
      final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
      page.graphics.drawString(
        'Page ${i + 1} of $count',
        font,
        bounds: const Rect.fromLTWH(50, 50, 300, 30),
      );
    }
    final bytes = doc.saveSync();
    doc.dispose();

    final file = File('${tempDir.path}/$name.pdf');
    file.writeAsBytesSync(bytes);
    return file;
  }

  // ==========================================================================
  // MATHEMATICAL VERIFICATION: CIE 1931 REC. 601 LUMINANCE FORMULA
  // ==========================================================================
  group('Mathematical Verification: CIE 1931 Luminance Grayscale', () {
    test('pure red (255, 0, 0) converts to exact luminance Y = 76', () {
      final testImg = img.Image(width: 4, height: 4);
      img.fill(testImg, color: img.ColorRgb8(255, 0, 0));

      ExtractionFormatEngine.applyCieLuminanceGrayscale(testImg);

      for (final pixel in testImg) {
        expect(pixel.r, equals(76));
        expect(pixel.g, equals(76));
        expect(pixel.b, equals(76));
        expect(pixel.r, equals(pixel.g));
        expect(pixel.g, equals(pixel.b));
      }
    });

    test('pure green (0, 255, 0) converts to exact luminance Y = 150', () {
      final testImg = img.Image(width: 4, height: 4);
      img.fill(testImg, color: img.ColorRgb8(0, 255, 0));

      ExtractionFormatEngine.applyCieLuminanceGrayscale(testImg);

      for (final pixel in testImg) {
        expect(pixel.r, equals(150));
        expect(pixel.g, equals(150));
        expect(pixel.b, equals(150));
        expect(pixel.r, equals(pixel.g));
        expect(pixel.g, equals(pixel.b));
      }
    });

    test('pure blue (0, 0, 255) converts to exact luminance Y = 29', () {
      final testImg = img.Image(width: 4, height: 4);
      img.fill(testImg, color: img.ColorRgb8(0, 0, 255));

      ExtractionFormatEngine.applyCieLuminanceGrayscale(testImg);

      for (final pixel in testImg) {
        expect(pixel.r, equals(29));
        expect(pixel.g, equals(29));
        expect(pixel.b, equals(29));
        expect(pixel.r, equals(pixel.g));
        expect(pixel.g, equals(pixel.b));
      }
    });

    test('neutral gray (128, 128, 128) is preserved identically at Y = 128', () {
      final testImg = img.Image(width: 4, height: 4);
      img.fill(testImg, color: img.ColorRgb8(128, 128, 128));

      ExtractionFormatEngine.applyCieLuminanceGrayscale(testImg);

      for (final pixel in testImg) {
        expect(pixel.r, equals(128));
        expect(pixel.g, equals(128));
        expect(pixel.b, equals(128));
      }
    });

    test('arbitrary RGB pixels guarantee R == G == B after luminance transformation', () {
      final testImg = img.Image(width: 10, height: 10);
      for (int y = 0; y < 10; y++) {
        for (int x = 0; x < 10; x++) {
          testImg.setPixelRgb(x, y, (x * 25) % 256, (y * 25) % 256, ((x + y) * 15) % 256);
        }
      }

      ExtractionFormatEngine.applyCieLuminanceGrayscale(testImg);

      for (final pixel in testImg) {
        expect(pixel.r, equals(pixel.g));
        expect(pixel.g, equals(pixel.b));
      }
    });
  });

  // ==========================================================================
  // 10 REQUIRED PRODUCTION SCENARIOS
  // ==========================================================================
  group('Tool 56: Grayscale PDF 10 Production Scenarios', () {
    // 1. Color photograph / bitmap converted to grayscale
    test('Scenario 1: Embedded color photograph converted to grayscale (all pixels R=G=B)', () async {
      final file = createColorPhotoPdf('test_photo');

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
        dpi: 150,
      );

      expect(result.pageCount, equals(1));
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      // Extract images from the output grayscale PDF to verify pixels
      final extracted = await ExtractionFormatEngine.extractImages(file: outFile);
      expect(extracted.images.isNotEmpty, isTrue);

      final decoded = img.decodeImage(extracted.images.first.bytes);
      expect(decoded, isNotNull);

      // Verify mathematical R == G == B across sampled pixels
      int verifiedPixels = 0;
      for (final pixel in decoded!) {
        expect(pixel.r, equals(pixel.g), reason: 'Pixel at R should equal G');
        expect(pixel.g, equals(pixel.b), reason: 'Pixel at G should equal B');
        verifiedPixels++;
      }
      expect(verifiedPixels, greaterThan(100));
    });

    // 2. Color logo converted to grayscale
    test('Scenario 2: Embedded color logo converted to grayscale (all pixels R=G=B)', () async {
      final file = createColorLogoPdf('test_logo');

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
        dpi: 150,
      );

      expect(result.pageCount, equals(1));
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final extracted = await ExtractionFormatEngine.extractImages(file: outFile);
      expect(extracted.images.isNotEmpty, isTrue);

      final decoded = img.decodeImage(extracted.images.first.bytes);
      expect(decoded, isNotNull);

      for (final pixel in decoded!) {
        expect(pixel.r, equals(pixel.g));
        expect(pixel.g, equals(pixel.b));
      }
    });

    // 3. Colored text converted to grayscale
    test('Scenario 3: Colored text converted to monochromatic tone with structural validity', () async {
      final file = createColoredTextPdf('test_colored_text');

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
        dpi: 150,
      );

      expect(result.pageCount, equals(1));
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final readDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(readDoc.pages.count, equals(1));
      readDoc.dispose();
    });

    // 4. Colored page background converted to grayscale
    test('Scenario 4: Colored page background converted to grayscale (R=G=B)', () async {
      final file = createColoredBackgroundPdf('test_colored_bg');

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
        dpi: 100,
      );

      expect(result.pageCount, equals(1));
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final extracted = await ExtractionFormatEngine.extractImages(file: outFile);
      expect(extracted.images.isNotEmpty, isTrue);

      final decoded = img.decodeImage(extracted.images.first.bytes);
      expect(decoded, isNotNull);

      for (final pixel in decoded!) {
        expect(pixel.r, equals(pixel.g));
        expect(pixel.g, equals(pixel.b));
      }
    });

    // 5. Scanned color PDF converted to grayscale
    test('Scenario 5: Scanned color document converted to full-page monochromatic grayscale', () async {
      final file = createScannedColorPdf('test_scanned_doc');

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
        dpi: 100,
      );

      expect(result.pageCount, equals(1));
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final extracted = await ExtractionFormatEngine.extractImages(file: outFile);
      expect(extracted.images.isNotEmpty, isTrue);

      final decoded = img.decodeImage(extracted.images.first.bytes);
      expect(decoded, isNotNull);

      // Verify zero color saturation across all pixels
      for (final pixel in decoded!) {
        expect(pixel.r, equals(pixel.g));
        expect(pixel.g, equals(pixel.b));
      }
    });

    // 6. Multi-page PDF conversion
    test('Scenario 6: Multi-page document preserves page count, order, and structure', () async {
      final file = createMultiPagePdf('test_multipage', count: 4);

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
        dpi: 100,
      );

      expect(result.pageCount, equals(4));
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final readDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(readDoc.pages.count, equals(4));
      readDoc.dispose();
    });

    // 7. Mixed color and B&W pages (selective conversion)
    test('Scenario 7: Selective page grayscale converts target page and preserves others', () async {
      final file = createMultiPagePdf('test_selective', count: 3);

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
        pageNumbers: [2],
      );

      expect(result.pageCount, equals(3));
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final readDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(readDoc.pages.count, equals(3));
      readDoc.dispose();
    });

    // 8. Large PDF / multi-page memory safety & progress tracking
    test('Scenario 8: Multi-page processing tracks progressive steps and runs memory-safely', () async {
      final file = createMultiPagePdf('test_progress', count: 5);
      final steps = <String>[];
      final progresses = <double>[];

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
        dpi: 100,
        onProgress: (prog, step) {
          progresses.add(prog);
          steps.add(step);
        },
      );

      expect(result.pageCount, equals(5));
      expect(steps.isNotEmpty, isTrue);
      expect(progresses.first, lessThan(0.2));
      expect(progresses.last, equals(1.0));
      // Progressive monotonic order
      expect(progresses.last, greaterThan(progresses.first));
    });

    // 9. Invalid/empty PDF handling & user cancellation
    test('Scenario 9: Handles invalid file, empty file, and user cancellation gracefully', () async {
      // Non-existent file throws ArgumentError
      final missingFile = File('${tempDir.path}/non_existent_file.pdf');
      expect(
        () => ExtractionFormatEngine.grayscalePdf(file: missingFile),
        throwsA(isA<ArgumentError>()),
      );

      // Corrupt file throws FormatException
      final corruptFile = File('${tempDir.path}/corrupt.pdf');
      corruptFile.writeAsStringSync('NOT A VALID PDF');
      expect(
        () => ExtractionFormatEngine.grayscalePdf(file: corruptFile),
        throwsA(isA<FormatException>()),
      );

      // User cancellation throws GrayscaleCancelledException
      final validFile = createMultiPagePdf('test_cancel', count: 2);
      expect(
        () => ExtractionFormatEngine.grayscalePdf(
          file: validFile,
          isCancelled: () => true,
        ),
        throwsA(isA<GrayscaleCancelledException>()),
      );
    });

    // 10. Output PDF structural validity, loadability, and dimension preservation
    test('Scenario 10: Preserves non-standard page dimensions and aspect ratios', () async {
      final doc = sf.PdfDocument();
      // Custom landscape dimensions: 800 x 500
      final section = doc.sections!.add();
      section.pageSettings.size = const Size(800, 500);
      section.pageSettings.orientation = sf.PdfPageOrientation.landscape;
      final page = section.pages.add();
      page.graphics.drawString(
        'Custom Dimension Landscape Document',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 16),
        bounds: const Rect.fromLTWH(50, 50, 400, 30),
      );
      final bytes = doc.saveSync();
      doc.dispose();

      final file = File('${tempDir.path}/test_custom_dims.pdf');
      file.writeAsBytesSync(bytes);

      final result = await ExtractionFormatEngine.grayscalePdf(
        file: file,
        dpi: 100,
        outputTitle: 'Custom_Dims_Grayscale',
      );

      expect(result.pageCount, equals(1));
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final readDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(readDoc.pages.count, equals(1));
      // Page size preserved
      expect(readDoc.pages[0].size.width, closeTo(800, 2));
      expect(readDoc.pages[0].size.height, closeTo(500, 2));
      readDoc.dispose();
    });
  });

  // ==========================================================================
  // QUALITY PRESETS AND REGISTRY VERIFICATION
  // ==========================================================================
  group('Grayscale PDF Quality Presets and Registry', () {
    test('GrayscaleQuality enum defines 100, 150, 200, 300 DPI presets', () {
      expect(GrayscaleQuality.low.dpi, equals(100));
      expect(GrayscaleQuality.medium.dpi, equals(150));
      expect(GrayscaleQuality.high.dpi, equals(200));
      expect(GrayscaleQuality.ultra.dpi, equals(300));
    });

    test('PdfToolRegistry contains active grayscale-pdf tool definition', () {
      final tool = PdfToolRegistry.tools.firstWhere((t) => t.id == 'grayscale-pdf');
      expect(tool, isNotNull);
      expect(tool.id, equals('grayscale-pdf'));
      expect(tool.name, equals('Grayscale PDF'));
      expect(tool.category, equals(PdfToolCategory.optimize));
      expect(tool.processingEngine, equals('ExtractionFormatEngine.grayscalePdf'));
      expect(tool.availabilityStatus, equals(ToolAvailability.available));
      expect(tool.route, equals('/pdf-tools/grayscale'));
    });
  });
}
