import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/models/pdf_annotation_model.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_annotator_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_annotator_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File deepLearningPdf;
  late File landscapePdf;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('vertex_annotator_render_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async => tempDir.path,
        );

    // 1. Synthetic 2-page Basic_Deep_Learning_Notes.pdf
    deepLearningPdf = File('${tempDir.path}/Basic_Deep_Learning_Notes.pdf');
    final doc = sf.PdfDocument();
    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
    for (var i = 1; i <= 2; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        'Basic Deep Learning Notes - Page $i\n'
        'Backpropagation updates weights using gradient descent.\n'
        'Activation functions: ReLU, Sigmoid, Softmax.',
        font,
        bounds: const Rect.fromLTWH(40, 40, 500, 200),
      );
    }
    await deepLearningPdf.writeAsBytes(doc.saveSync());
    doc.dispose();

    // 2. Landscape multi-page PDF
    landscapePdf = File('${tempDir.path}/landscape_notes.pdf');
    final lDoc = sf.PdfDocument();
    final lFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
    lDoc.pageSettings.orientation = sf.PdfPageOrientation.landscape;
    for (var i = 1; i <= 3; i++) {
      final p = lDoc.pages.add();
      p.graphics.drawString(
        'Landscape Slide $i',
        lFont,
        bounds: const Rect.fromLTWH(50, 50, 400, 100),
      );
    }
    await landscapePdf.writeAsBytes(lDoc.saveSync());
    lDoc.dispose();
  });

  tearDownAll(() {
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  group('PdfCoordinateTransform', () {
    test('round-trips canvas and PDF coordinates for A4 and Landscape', () {
      const a4 = Size(595, 842);
      const canvasA4 = Size(297.5, 421);
      final pdfPt = PdfCoordinateTransform.canvasToPdf(
        const Offset(100, 200),
        canvasA4,
        a4,
      );
      expect(pdfPt.dx, closeTo(200, 0.01));
      expect(pdfPt.dy, closeTo(400, 0.01));

      final backToCanvas = PdfCoordinateTransform.pdfToCanvas(
        pdfPt,
        canvasA4,
        a4,
      );
      expect(backToCanvas.dx, closeTo(100, 0.01));
      expect(backToCanvas.dy, closeTo(200, 0.01));

      const landscape = Size(842, 595);
      const canvasLand = Size(421, 297.5);
      final landRect = PdfCoordinateTransform.rectCanvasToPdf(
        const Rect.fromLTWH(20, 30, 100, 50),
        canvasLand,
        landscape,
      );
      expect(landRect.left, closeTo(40, 0.01));
      expect(landRect.top, closeTo(60, 0.01));
      expect(landRect.width, closeTo(200, 0.01));
      expect(landRect.height, closeTo(100, 0.01));
    });

    test('transforms zoomed screen coordinates accurately', () {
      final canvasPt = PdfCoordinateTransform.zoomedScreenToCanvas(
        const Offset(250, 350),
        zoom: 2.0,
        panOffset: const Offset(50, 50),
      );
      expect(canvasPt.dx, closeTo(100, 0.01));
      expect(canvasPt.dy, closeTo(150, 0.01));

      final screenPt = PdfCoordinateTransform.canvasToZoomedScreen(
        canvasPt,
        zoom: 2.0,
        panOffset: const Offset(50, 50),
      );
      expect(screenPt.dx, closeTo(250, 0.01));
      expect(screenPt.dy, closeTo(350, 0.01));
    });
  });

  Future<void> pumpUntilPageReady(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      if (find.byType(InteractiveViewer).evaluate().isNotEmpty &&
          find.byType(Image).evaluate().isNotEmpty) {
        return;
      }
      if (find.text('Choose Another PDF').evaluate().isNotEmpty) {
        return;
      }
    }
  }

  group('PdfAnnotatorScreen Rendering & Tools', () {
    testWidgets(
      'renders PDF page image layer under annotation overlay and supports page navigation',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: PdfAnnotatorScreen(
              initialFile: deepLearningPdf,
              initialFileName: 'Basic_Deep_Learning_Notes.pdf',
            ),
          ),
        );
        await pumpUntilPageReady(tester);

        expect(find.text('Page 1 of 2'), findsOneWidget);
        expect(find.text('100%'), findsOneWidget);

        // Layer 1 (Image) and Layer 2 (CustomPaint) must both exist in the page stack
        expect(find.byType(Image), findsOneWidget);
        expect(find.byType(InteractiveViewer), findsOneWidget);

        // Navigate to Page 2
        await tester.tap(find.byTooltip('Next Page'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Page 2 of 2'), findsOneWidget);
        expect(find.byType(Image), findsOneWidget);

        // Navigate back to Page 1
        await tester.tap(find.byTooltip('Previous Page'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Page 1 of 2'), findsOneWidget);
      },
    );

    testWidgets(
      'shows clear error state instead of blank white page when PDF is missing',
      (tester) async {
        final missingFile = File('${tempDir.path}/missing_file.pdf');
        await tester.pumpWidget(
          MaterialApp(
            home: PdfAnnotatorScreen(
              initialFile: missingFile,
              initialFileName: 'missing_file.pdf',
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.textContaining('could not be found'), findsOneWidget);
        expect(find.text('Choose Another PDF'), findsOneWidget);
      },
    );

    testWidgets(
      'adds highlight, undo/redo, clear page, and zoom controls work',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: PdfAnnotatorScreen(
              initialFile: deepLearningPdf,
              initialFileName: 'Basic_Deep_Learning_Notes.pdf',
            ),
          ),
        );
        await pumpUntilPageReady(tester);

        // Tap center of the rendered PDF page to add a highlight (default tool)
        final viewer = find.byType(InteractiveViewer);
        await tester.tapAt(tester.getCenter(viewer));
        await tester.pump();

        expect(find.text('1 markups on page 1 (1 total)'), findsOneWidget);
        expect(find.text('Save Annotated Copy (1)'), findsOneWidget);

        // Undo
        await tester.tap(find.byTooltip('Undo'));
        await tester.pump();
        expect(find.text('0 markups on page 1 (0 total)'), findsOneWidget);

        // Redo
        await tester.tap(find.byTooltip('Redo'));
        await tester.pump();
        expect(find.text('1 markups on page 1 (1 total)'), findsOneWidget);

        // Zoom In
        await tester.tap(find.byTooltip('Zoom In'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        expect(find.text('150%'), findsOneWidget);

        // Clear Page
        await tester.tap(find.text('Clear Page'));
        await tester.pump();
        expect(find.text('0 markups on page 1 (0 total)'), findsOneWidget);
      },
    );
  });

  group('PdfAnnotatorEngine Export & Reopen Verification', () {
    test('preserves original PDF bytes, embeds annotations cleanly, and reopens without duplication', () async {
      final Uint8List originalBytes = deepLearningPdf.readAsBytesSync();

      final annotations = [
        PdfAnnotationItem(
          id: 'h1',
          type: PdfAnnotationType.highlight,
          pageNumber: 1,
          rect: const Rect.fromLTWH(40, 40, 220, 18),
          color: const Color(0xFFFFD54F),
          createdAt: DateTime.now(),
        ),
        PdfAnnotationItem(
          id: 'r1',
          type: PdfAnnotationType.rectangle,
          pageNumber: 1,
          rect: const Rect.fromLTWH(60, 80, 140, 50),
          color: const Color(0xFF10B981),
          strokeWidth: 3.0,
          createdAt: DateTime.now(),
        ),
        PdfAnnotationItem(
          id: 'a1',
          type: PdfAnnotationType.arrow,
          pageNumber: 1,
          rect: Rect.zero,
          points: const [Offset(80, 150), Offset(220, 190)],
          color: const Color(0xFFEF4444),
          strokeWidth: 3.0,
          createdAt: DateTime.now(),
        ),
      ];

      final res1 = await PdfAnnotatorEngine.applyAnnotations(
        file: deepLearningPdf,
        annotations: annotations,
        outputTitle: 'Deep_Learning_Annotated',
      );

      // Original file untouched
      expect(deepLearningPdf.readAsBytesSync(), equals(originalBytes));
      expect(res1.totalAnnotationsApplied, equals(3));
      expect(res1.pageCount, equals(2));

      // Reopen with Syncfusion PdfDocument and verify text + annotations
      final outFile1 = File(res1.document.storagePath!);
      final reopened = sf.PdfDocument(inputBytes: outFile1.readAsBytesSync());
      expect(reopened.pages.count, equals(2));
      expect(reopened.pages[0].annotations.count, equals(3));
      final text = sf.PdfTextExtractor(reopened)
          .extractText(startPageIndex: 0, endPageIndex: 0);
      expect(text, contains('Basic Deep Learning Notes'));
      reopened.dispose();

      // Consecutive save produces a distinct non-colliding file
      final res2 = await PdfAnnotatorEngine.applyAnnotations(
        file: deepLearningPdf,
        annotations: annotations,
        outputTitle: 'Deep_Learning_Annotated',
      );
      expect(
        res2.document.storagePath,
        isNot(equals(res1.document.storagePath)),
      );
    });

    test(
      'preserves landscape page dimensions across multi-page export',
      () async {
        final res = await PdfAnnotatorEngine.applyAnnotations(
          file: landscapePdf,
          annotations: [
            PdfAnnotationItem(
              id: 'land_rect',
              type: PdfAnnotationType.rectangle,
              pageNumber: 2,
              rect: const Rect.fromLTWH(50, 50, 200, 80),
              color: const Color(0xFF06B6D4),
              createdAt: DateTime.now(),
            ),
          ],
          outputTitle: 'Landscape_Annotated',
        );

        final outDoc = sf.PdfDocument(
          inputBytes: File(res.document.storagePath!).readAsBytesSync(),
        );
        expect(outDoc.pages.count, equals(3));
        expect(
          outDoc.pages[1].size.width,
          greaterThan(outDoc.pages[1].size.height),
        );
        expect(outDoc.pages[1].annotations.count, equals(1));
        outDoc.dispose();
      },
    );

    test('annotates real test_pdfs fixtures when present', () async {
      final fixtures = [
        'test_pdfs/table_heavy.pdf',
        'test_pdfs/sample_6p.pdf',
        'test_pdfs/photo_heavy.pdf',
      ];
      for (final rel in fixtures) {
        final f = File(rel);
        if (!f.existsSync()) continue;
        final res = await PdfAnnotatorEngine.applyAnnotations(
          file: f,
          annotations: [
            PdfAnnotationItem(
              id: 'fx_${f.uri.pathSegments.last}',
              type: PdfAnnotationType.highlight,
              pageNumber: 1,
              rect: const Rect.fromLTWH(40, 40, 180, 20),
              createdAt: DateTime.now(),
            ),
          ],
        );
        expect(res.totalAnnotationsApplied, equals(1));
        final outDoc = sf.PdfDocument(
          inputBytes: File(res.document.storagePath!).readAsBytesSync(),
        );
        expect(outDoc.pages[0].annotations.count, greaterThanOrEqualTo(1));
        outDoc.dispose();
      }
    });
  });
}
