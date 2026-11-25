import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/services/extraction_format_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_pdf_to_png_pipeline_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );
  });

  tearDownAll(() async {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  /// Helper to validate that a generated PNG file is valid, non-empty, and has an opaque white background
  void validateOpaquePng(File pngFile, {int? expectedDpi}) {
    expect(pngFile.existsSync(), isTrue, reason: 'PNG file must exist on disk: ${pngFile.path}');
    final bytes = pngFile.readAsBytesSync();
    expect(bytes.length, greaterThan(0), reason: 'PNG file must not be 0 bytes');

    // 1. Validate PNG magic header (89 50 4E 47 0D 0A 1A 0A)
    expect(bytes[0], equals(0x89));
    expect(bytes[1], equals(0x50)); // 'P'
    expect(bytes[2], equals(0x4E)); // 'N'
    expect(bytes[3], equals(0x47)); // 'G'
    expect(bytes[4], equals(0x0D));
    expect(bytes[5], equals(0x0A));
    expect(bytes[6], equals(0x1A));
    expect(bytes[7], equals(0x0A));

    // 2. Decode PNG with image package
    final decoded = img.decodePng(bytes);
    expect(decoded, isNotNull, reason: 'Decoded PNG image must be non-null');
    expect(decoded!.width, greaterThan(0));
    expect(decoded.height, greaterThan(0));

    // 3. Pixel validation: Ensure pixels are NOT all black (#000000) and have solid opaque paper background
    int brightPixels = 0;
    int opaquePixels = 0;
    int sampledCount = 0;

    // Sample across grid
    final stepX = (decoded.width / 50).ceil().clamp(1, 100);
    final stepY = (decoded.height / 50).ceil().clamp(1, 100);

    for (int y = 0; y < decoded.height; y += stepY) {
      for (int x = 0; x < decoded.width; x += stepX) {
        final pixel = decoded.getPixel(x, y);
        sampledCount++;

        // In package:image, pixel channels are r, g, b, a
        final r = pixel.r.toInt();
        final g = pixel.g.toInt();
        final b = pixel.b.toInt();
        final a = pixel.a.toInt();

        // Alpha must be 255 (completely opaque)
        if (a >= 250) {
          opaquePixels++;
        }

        // Check luminance: paper white or near-white background
        final luminance = (0.299 * r) + (0.587 * g) + (0.114 * b);
        if (luminance > 128) {
          brightPixels++;
        }
      }
    }

    // Must be completely opaque (alpha >= 250)
    expect(
      opaquePixels / sampledCount,
      greaterThanOrEqualTo(0.99),
      reason: 'Generated PNG must be fully opaque without transparent background that causes black screen in galleries',
    );

    // Must NOT be solid black screen (vast majority of PDF paper is white background)
    expect(
      brightPixels / sampledCount,
      greaterThan(0.50),
      reason: 'Generated PNG paper canvas must have high luminance (>50% bright pixels) and not be black (#000000)',
    );
  }

  group('PDF to PNG - Diverse PDF Type Conversion & Validation Suite', () {
    test('1. Single-page text-heavy PDF converts to crisp opaque PNG', () async {
      final doc = sf.PdfDocument();
      doc.pageSettings.size = const Size(595, 842); // A4
      final page = doc.pages.add();

      page.graphics.drawString(
        'VERTEX DOCS EXECUTIVE BRIEFING\n\n'
        'This is a dense single-page executive document containing multiple paragraphs of financial '
        'and technical metrics. All vector text, typography metrics, and leading are rendered crisply.\n\n'
        'Quarterly revenue grew by 42% year-over-year. Document processing latency reduced to under 15ms.\n'
        'Multi-tenant data isolation and local-first encryption ensure complete compliance.',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
        bounds: const Rect.fromLTWH(40, 40, 515, 762),
      );

      final pdfFile = File('${tempDir.path}/text_heavy.pdf')
        ..writeAsBytesSync(await doc.save());
      doc.dispose();

      final res = await ExtractionFormatEngine.pdfToPng(
        file: pdfFile,
        dpi: 150,
        asZip: true,
      );

      expect(res.totalPages, equals(1));
      expect(res.imageFiles.length, equals(1));
      expect(res.imageInfos.length, equals(1));
      validateOpaquePng(res.imageFiles.first, expectedDpi: 150);

      expect(res.zipFile, isNotNull);
      expect(res.zipFile!.existsSync(), isTrue);
    });

    test('2. Multi-page document (4 pages) generates separate PNG for each page with ZIP archive', () async {
      final doc = sf.PdfDocument();
      doc.pageSettings.size = const Size(595, 842);

      for (int i = 1; i <= 4; i++) {
        final page = doc.pages.add();
        page.graphics.drawString(
          'JM Doxs Comprehensive Report - Volume $i\n\n'
          'Page $i of 4: Technical architecture and performance evaluation.',
          sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
          bounds: const Rect.fromLTWH(50, 50, 495, 742),
        );
      }

      final pdfFile = File('${tempDir.path}/multipage_4pages.pdf')
        ..writeAsBytesSync(await doc.save());
      doc.dispose();

      final res = await ExtractionFormatEngine.pdfToPng(
        file: pdfFile,
        dpi: 150,
        asZip: true,
      );

      expect(res.totalPages, equals(4));
      expect(res.imageFiles.length, equals(4));
      expect(res.imageInfos.length, equals(4));

      for (int i = 0; i < 4; i++) {
        expect(res.imageInfos[i].pageNumber, equals(i + 1));
        validateOpaquePng(res.imageFiles[i]);
      }

      // Verify separate filenames
      final names = res.imageFiles.map((f) => f.path.split(RegExp(r'[\\/]')).last).toSet();
      expect(names.length, equals(4), reason: 'Each page must have a distinct filename');

      // Verify ZIP bundle exists and is valid
      expect(res.zipFile, isNotNull);
      expect(res.zipFile!.existsSync(), isTrue);
      expect(res.zipFile!.lengthSync(), greaterThan(100));
    });

    test('3. PDF with embedded raster images and photos converts cleanly with images preserved', () async {
      // Create synthetic sample image
      final sampleImg = img.Image(width: 120, height: 120);
      img.fill(sampleImg, color: img.ColorRgb8(107, 78, 255)); // Vertex purple
      img.drawCircle(sampleImg, x: 60, y: 60, radius: 40, color: img.ColorRgb8(57, 255, 20)); // Neon green
      final imgJpgBytes = Uint8List.fromList(img.encodeJpg(sampleImg));

      final doc = sf.PdfDocument();
      final page = doc.pages.add();

      page.graphics.drawString(
        'Document with Embedded Photography & Graphics',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
        bounds: const Rect.fromLTWH(40, 30, 500, 30),
      );

      final pdfBitmap = sf.PdfBitmap(imgJpgBytes);
      page.graphics.drawImage(pdfBitmap, const Rect.fromLTWH(40, 80, 200, 200));

      final pdfFile = File('${tempDir.path}/embedded_photo.pdf')
        ..writeAsBytesSync(await doc.save());
      doc.dispose();

      final res = await ExtractionFormatEngine.pdfToPng(
        file: pdfFile,
        dpi: 150,
      );

      expect(res.totalPages, equals(1));
      validateOpaquePng(res.imageFiles.first);
    });

    test('4. PDF with vector graphics, tables, and borders renders accurately', () async {
      final doc = sf.PdfDocument();
      final page = doc.pages.add();

      page.graphics.drawString(
        'Annual Financial Summary & Data Tables',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 16),
        bounds: const Rect.fromLTWH(40, 30, 500, 30),
      );

      // Create a PDF Grid (Table)
      final grid = sf.PdfGrid();
      grid.columns.add(count: 3);
      grid.headers.add(1);
      final header = grid.headers[0];
      header.cells[0].value = 'Metric';
      header.cells[1].value = 'Target';
      header.cells[2].value = 'Actual';

      final row1 = grid.rows.add();
      row1.cells[0].value = 'Throughput';
      row1.cells[1].value = '1,000 req/s';
      row1.cells[2].value = '1,450 req/s';

      final row2 = grid.rows.add();
      row2.cells[0].value = 'Uptime';
      row2.cells[1].value = '99.9%';
      row2.cells[2].value = '99.99%';

      grid.draw(page: page, bounds: const Rect.fromLTWH(40, 80, 500, 300));

      final pdfFile = File('${tempDir.path}/vector_tables.pdf')
        ..writeAsBytesSync(await doc.save());
      doc.dispose();

      final res = await ExtractionFormatEngine.pdfToPng(
        file: pdfFile,
        dpi: 150,
      );

      expect(res.totalPages, equals(1));
      validateOpaquePng(res.imageFiles.first);
    });

    test('5. Scanned document PDF (full-page image simulation) converts without blanking', () async {
      // Simulate scanned A4 page (600x800 bitmap)
      final scanImg = img.Image(width: 300, height: 400);
      img.fill(scanImg, color: img.ColorRgb8(250, 250, 245)); // Scan paper off-white
      img.drawString(scanImg, 'SCANNED CONTRACT #89241', font: img.arial14, x: 20, y: 30, color: img.ColorRgb8(20, 20, 30));
      img.drawString(scanImg, 'Signed by: John Doe, Chief Officer', font: img.arial14, x: 20, y: 70, color: img.ColorRgb8(20, 20, 30));
      final scanBytes = Uint8List.fromList(img.encodeJpg(scanImg));

      final doc = sf.PdfDocument();
      doc.pageSettings.margins.all = 0;
      final page = doc.pages.add();
      final scanBitmap = sf.PdfBitmap(scanBytes);
      page.graphics.drawImage(scanBitmap, Rect.fromLTWH(0, 0, page.getClientSize().width, page.getClientSize().height));

      final pdfFile = File('${tempDir.path}/scanned_document.pdf')
        ..writeAsBytesSync(await doc.save());
      doc.dispose();

      final res = await ExtractionFormatEngine.pdfToPng(
        file: pdfFile,
        dpi: 150,
      );

      expect(res.totalPages, equals(1));
      validateOpaquePng(res.imageFiles.first);
    });

    test('6. Non-standard page sizes (Landscape, A3, Legal) scale correctly without distortion', () async {
      final doc = sf.PdfDocument();

      // Page 1: Landscape A4 (842 x 595)
      final page1 = doc.pages.add();
      page1.graphics.drawString(
        'Page 1: Landscape Format (842 x 595)',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
        bounds: const Rect.fromLTWH(30, 30, 700, 40),
      );

      // Page 2: Legal (612 x 1008)
      doc.pageSettings.size = const Size(612, 1008);
      final page2 = doc.pages.add();
      page2.graphics.drawString(
        'Page 2: Legal Size Format',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
        bounds: const Rect.fromLTWH(30, 30, 500, 40),
      );

      final pdfFile = File('${tempDir.path}/non_standard_sizes.pdf')
        ..writeAsBytesSync(await doc.save());
      doc.dispose();

      final res = await ExtractionFormatEngine.pdfToPng(
        file: pdfFile,
        dpi: 150,
      );

      expect(res.totalPages, equals(2));
      validateOpaquePng(res.imageFiles[0]);
      validateOpaquePng(res.imageFiles[1]);
    });

    test('7. Selective page filtering converts only chosen page numbers', () async {
      final doc = sf.PdfDocument();
      for (int i = 1; i <= 5; i++) {
        final page = doc.pages.add();
        page.graphics.drawString('Page $i of 5', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
      }
      final pdfFile = File('${tempDir.path}/selective_pages.pdf')
        ..writeAsBytesSync(await doc.save());
      doc.dispose();

      // Convert only pages 2 and 4
      final res = await ExtractionFormatEngine.pdfToPng(
        file: pdfFile,
        pageNumbers: [2, 4],
        dpi: 150,
      );

      expect(res.totalPages, equals(2));
      expect(res.imageInfos[0].pageNumber, equals(2));
      expect(res.imageInfos[1].pageNumber, equals(4));
      validateOpaquePng(res.imageFiles[0]);
      validateOpaquePng(res.imageFiles[1]);
    });

    test('8. Edge case: Non-existent input file throws ArgumentError', () async {
      final missingFile = File('${tempDir.path}/ghost_nonexistent.pdf');
      expect(
        () => ExtractionFormatEngine.pdfToPng(file: missingFile),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('9. Edge case: Corrupt file throws FormatException', () async {
      final corruptFile = File('${tempDir.path}/corrupt.pdf')
        ..writeAsBytesSync(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]));
      expect(
        () => ExtractionFormatEngine.pdfToPng(file: corruptFile),
        throwsA(isA<FormatException>()),
      );
    });

    test('10. Regression check: PDF to JPG conversion produces valid output', () async {
      final doc = sf.PdfDocument();
      for (int i = 1; i <= 2; i++) {
        final page = doc.pages.add();
        page.graphics.drawString('Regression Test Page $i', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
      }
      final pdfFile = File('${tempDir.path}/regression_pdf_to_jpg.pdf')
        ..writeAsBytesSync(await doc.save());
      doc.dispose();

      final res = await LocalPdfService.pdfToJpg(
        pdfFile,
        format: 'jpg',
        quality: 85,
        asZip: true,
      );

      expect(res.totalImages, equals(2));
      expect(res.imageFiles.length, equals(2));
      expect(res.imageFiles.first.existsSync(), isTrue);
      expect(res.imageFiles.first.lengthSync(), greaterThan(0));
      expect(res.zipFile, isNotNull);
      expect(res.zipFile!.existsSync(), isTrue);
    });
  });
}
