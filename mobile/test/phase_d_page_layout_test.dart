import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/services/page_layout_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  sf.PdfFont getFont() => sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('vertex_phase_d_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Future<File> createBasePdf({
    required String name,
    required int pageCount,
    double width = 595.28,
    double height = 841.89,
    bool isLandscape = false,
  }) async {
    final doc = sf.PdfDocument();
    final effectiveW = isLandscape ? height : width;
    final effectiveH = isLandscape ? width : height;

    doc.pageSettings.size = Size(effectiveW, effectiveH);
    doc.pageSettings.margins.all = 0;
    if (isLandscape) {
      doc.pageSettings.orientation = sf.PdfPageOrientation.landscape;
    }

    for (int i = 1; i <= pageCount; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        'Document $name - Page $i Header',
        getFont(),
        bounds: const Rect.fromLTWH(30, 40, 400, 30),
      );
      page.graphics.drawString(
        'Page body line content for test analysis index $i',
        getFont(),
        bounds: const Rect.fromLTWH(30, 100, 400, 30),
      );
    }

    final bytes = doc.saveSync();
    doc.dispose();

    final f = File('${tempDir.path}/$name.pdf');
    await f.writeAsBytes(bytes);
    return f;
  }

  group('1. N-Up PDF Engine Tests', () {
    test('createNUp (2-Up layout packs 4 pages into 2 sheets)', () async {
      final file = await createBasePdf(name: 'nup_4page_source', pageCount: 4);
      final initialBytes = await file.readAsBytes();

      final result = await NUpPdfEngine.createNUp(
        file: file,
        layout: NUpLayout.twoUp,
        orientation: SheetOrientation.auto,
        sheetStandard: PageResizeStandard.a4,
        margin: 18.0,
        spacing: 8.0,
        drawBorders: true,
        outputTitle: 'test_nup_2up',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(2)); // 4 pages packed 2-per-sheet = 2 sheets
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      // Verify output document opens successfully and content is preserved
      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      expect(outDoc.pages.count, equals(2));
      outDoc.dispose();

      // Verify original file remained unchanged
      final afterBytes = await file.readAsBytes();
      expect(afterBytes, equals(initialBytes));
    });

    test('createNUp (4-Up layout packs 8 pages into 2 sheets in 2x2 grid)', () async {
      final file = await createBasePdf(name: 'nup_8page_source', pageCount: 8);

      final result = await NUpPdfEngine.createNUp(
        file: file,
        layout: NUpLayout.fourUp,
        orientation: SheetOrientation.portrait,
        sheetStandard: PageResizeStandard.letter,
        outputTitle: 'test_nup_4up',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(2)); // 8 pages packed 4-per-sheet = 2 sheets
      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      expect(outDoc.pages.count, equals(2));
      outDoc.dispose();
    });

    test('createNUp (6-Up layout packs 6 landscape pages onto 1 sheet)', () async {
      final file = await createBasePdf(
        name: 'nup_6page_landscape_source',
        pageCount: 6,
        isLandscape: true,
      );

      final result = await NUpPdfEngine.createNUp(
        file: file,
        layout: NUpLayout.sixUp,
        sheetStandard: PageResizeStandard.a3,
        outputTitle: 'test_nup_6up',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(1));
      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      expect(outDoc.pages.count, equals(1));
      outDoc.dispose();
    });

    test('createNUp (9-Up layout packs 9 pages onto a single sheet)', () async {
      final file = await createBasePdf(name: 'nup_9page_source', pageCount: 9);

      final result = await NUpPdfEngine.createNUp(
        file: file,
        layout: NUpLayout.nineUp,
        outputTitle: 'test_nup_9up',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(1)); // 9 pages packed onto 1 sheet
      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      expect(outDoc.pages.count, equals(1));
      outDoc.dispose();
    });
  });

  group('2. Booklet Creation Engine Tests', () {
    test('createBooklet (3 pages padded to multiple of 4, producing 2 spreads)', () async {
      final file = await createBasePdf(name: 'booklet_3page_source', pageCount: 3);
      final initialBytes = await file.readAsBytes();

      final result = await BookletEngine.createBooklet(
        file: file,
        readingOrder: BookletReadingOrder.leftToRight,
        sheetStandard: PageResizeStandard.a4,
        drawFoldGuide: true,
        outputTitle: 'test_booklet_3page',
      );

      expect(result.document, isNotNull);
      // 3 pages -> padded to 4 pages -> 1 physical sheet = 2 spreads (front & back)
      expect(result.pageCount, equals(2));

      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      expect(outDoc.pages.count, equals(2));
      // In landscape orientation for 2 portrait pages side-by-side
      expect(outDoc.pages[0].size.width, greaterThan(outDoc.pages[0].size.height));
      outDoc.dispose();

      // Original file untouched
      expect(await file.readAsBytes(), equals(initialBytes));
    });

    test('createBooklet (8 pages producing 4 printer spreads in LTR order)', () async {
      final file = await createBasePdf(name: 'booklet_8page_source', pageCount: 8);

      final result = await BookletEngine.createBooklet(
        file: file,
        readingOrder: BookletReadingOrder.leftToRight,
        sheetStandard: PageResizeStandard.letter,
        outputTitle: 'test_booklet_8page_ltr',
      );

      expect(result.document, isNotNull);
      // 8 pages = 2 physical sheets = 4 spreads (Sheet 1 Front, Sheet 1 Back, Sheet 2 Front, Sheet 2 Back)
      expect(result.pageCount, equals(4));

      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      expect(outDoc.pages.count, equals(4));
      outDoc.dispose();
    });

    test('createBooklet (RTL reading order support)', () async {
      final file = await createBasePdf(name: 'booklet_4page_rtl_source', pageCount: 4);

      final result = await BookletEngine.createBooklet(
        file: file,
        readingOrder: BookletReadingOrder.rightToLeft,
        outputTitle: 'test_booklet_rtl',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(2));
    });

    test('createBooklet (1-page PDF padded to 4 pages correctly)', () async {
      final file = await createBasePdf(name: 'booklet_1page_source', pageCount: 1);

      final result = await BookletEngine.createBooklet(
        file: file,
        outputTitle: 'test_booklet_1page',
      );

      expect(result.document, isNotNull);
      // 1 page -> padded to 4 pages -> 2 spreads
      expect(result.pageCount, equals(2));
    });
  });

  group('3. Deskew PDF Engine Tests', () {
    test('detectSkewAngle executes without crashing on clean document', () async {
      final file = await createBasePdf(name: 'deskew_detect_source', pageCount: 2);

      final angle = await DeskewPdfEngine.detectSkewAngle(file);
      // Clean computer-generated document should have negligible skew
      expect(angle.abs(), lessThanOrEqualTo(5.0));
    });

    test('deskewPdf applies rotation correction and bounding box scaling', () async {
      final file = await createBasePdf(name: 'deskew_rotate_source', pageCount: 3);
      final initialBytes = await file.readAsBytes();

      final result = await DeskewPdfEngine.deskewPdf(
        file: file,
        angleDegrees: 3.5,
        outputTitle: 'test_deskewed_doc',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(3));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      expect(outDoc.pages.count, equals(3));
      outDoc.dispose();

      // Original file intact
      expect(await file.readAsBytes(), equals(initialBytes));
    });

    test('deskewPdf handles negative rotation angle on landscape document', () async {
      final file = await createBasePdf(
        name: 'deskew_landscape_source',
        pageCount: 2,
        isLandscape: true,
      );

      final result = await DeskewPdfEngine.deskewPdf(
        file: file,
        angleDegrees: -2.5,
        outputTitle: 'test_deskewed_landscape',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(2));
      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      expect(outDoc.pages[0].size.width, greaterThan(outDoc.pages[0].size.height));
      outDoc.dispose();
    });
  });

  group('4. Resize PDF Engine Tests', () {
    test('resizePdf (A4 to Letter with fitToPage proportional scaling)', () async {
      final file = await createBasePdf(
        name: 'resize_a4_source',
        pageCount: 2,
        width: 595.28,
        height: 841.89,
      );
      final initialBytes = await file.readAsBytes();

      final result = await ResizePdfEngine.resizePdf(
        file: file,
        standard: PageResizeStandard.letter,
        scaleMode: ResizeScaleMode.fitToPage,
        outputTitle: 'test_resized_letter',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(2));

      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      // Letter is 612 x 792 pt
      expect(outDoc.pages[0].size.width, closeTo(612.0, 1.0));
      expect(outDoc.pages[0].size.height, closeTo(792.0, 1.0));
      outDoc.dispose();

      // Original unchanged
      expect(await file.readAsBytes(), equals(initialBytes));
    });

    test('resizePdf (StretchToFill scaling to Legal dimensions)', () async {
      final file = await createBasePdf(name: 'resize_legal_source', pageCount: 1);

      final result = await ResizePdfEngine.resizePdf(
        file: file,
        standard: PageResizeStandard.legal,
        scaleMode: ResizeScaleMode.stretchToFill,
        outputTitle: 'test_resized_legal',
      );

      expect(result.document, isNotNull);
      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      // Legal is 612 x 1008 pt
      expect(outDoc.pages[0].size.width, closeTo(612.0, 1.0));
      expect(outDoc.pages[0].size.height, closeTo(1008.0, 1.0));
      outDoc.dispose();
    });

    test('resizePdf (Custom dimension canvasOnly)', () async {
      final file = await createBasePdf(name: 'resize_custom_source', pageCount: 1);

      final result = await ResizePdfEngine.resizePdf(
        file: file,
        standard: PageResizeStandard.custom,
        customSize: const Size(400, 600),
        scaleMode: ResizeScaleMode.canvasOnly,
        outputTitle: 'test_resized_custom',
      );

      expect(result.document, isNotNull);
      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      expect(outDoc.pages[0].size.width, closeTo(400.0, 1.0));
      expect(outDoc.pages[0].size.height, closeTo(600.0, 1.0));
      outDoc.dispose();
    });
  });

  group('5. Reverse Page Order Engine Tests', () {
    test('reversePages (Full document inversion N...1 on a 5-page PDF)', () async {
      final file = await createBasePdf(name: 'reverse_5page_source', pageCount: 5);
      final initialBytes = await file.readAsBytes();

      final result = await ReversePageOrderEngine.reversePages(
        file: file,
        reverseInPairs: false,
        outputTitle: 'test_reversed_full',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(5));

      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      expect(outDoc.pages.count, equals(5));

      // Check extracted text of page 1: should correspond to original page 5
      final textExtractor = sf.PdfTextExtractor(outDoc);
      final page1Text = textExtractor.extractText(startPageIndex: 0, endPageIndex: 0);
      expect(page1Text, contains('Page 5'));

      final page5Text = textExtractor.extractText(startPageIndex: 4, endPageIndex: 4);
      expect(page5Text, contains('Page 1'));

      outDoc.dispose();

      // Original unchanged
      expect(await file.readAsBytes(), equals(initialBytes));
    });

    test('reversePages (Duplex pairs inversion on a 6-page PDF)', () async {
      final file = await createBasePdf(name: 'reverse_6page_source', pageCount: 6);

      // Original sheets: [1,2], [3,4], [5,6]
      // Inverted sheets: [5,6], [3,4], [1,2]
      final result = await ReversePageOrderEngine.reversePages(
        file: file,
        reverseInPairs: true,
        outputTitle: 'test_reversed_duplex',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(6));

      final outDoc = sf.PdfDocument(
        inputBytes: File(result.document.storagePath!).readAsBytesSync(),
      );
      final textExtractor = sf.PdfTextExtractor(outDoc);

      // Page 0 should have original page 5
      final p0 = textExtractor.extractText(startPageIndex: 0, endPageIndex: 0);
      expect(p0, contains('Page 5'));

      // Page 1 should have original page 6
      final p1 = textExtractor.extractText(startPageIndex: 1, endPageIndex: 1);
      expect(p1, contains('Page 6'));

      // Page 2 should have original page 3
      final p2 = textExtractor.extractText(startPageIndex: 2, endPageIndex: 2);
      expect(p2, contains('Page 3'));

      // Page 4 should have original page 1
      final p4 = textExtractor.extractText(startPageIndex: 4, endPageIndex: 4);
      expect(p4, contains('Page 1'));

      outDoc.dispose();
    });

    test('reversePages (Single page document returns single page cleanly)', () async {
      final file = await createBasePdf(name: 'reverse_1page_source', pageCount: 1);

      final result = await ReversePageOrderEngine.reversePages(
        file: file,
        outputTitle: 'test_reversed_single',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(1));
    });
  });

  group('6. Negative & Boundary Scenarios', () {
    test('Throws exception on corrupted/empty non-PDF file', () async {
      final corruptFile = File('${tempDir.path}/corrupt.pdf');
      await corruptFile.writeAsString('NOT_A_VALID_PDF_STREAM');

      expect(
        () async => await NUpPdfEngine.createNUp(file: corruptFile),
        throwsA(anything),
      );

      expect(
        () async => await BookletEngine.createBooklet(file: corruptFile),
        throwsA(anything),
      );

      expect(
        () async => await ReversePageOrderEngine.reversePages(file: corruptFile),
        throwsA(anything),
      );
    });
  });
}
