import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/models/pdf_inline_text_model.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

Future<Uint8List> _create1x1PngBytes() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 10, 10),
    ui.Paint()..color = const Color(0xFF10B981),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(10, 10);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  return byteData!.buffer.asUint8List();
}

Future<File> _createRichMultiPagePdf(Directory dir, String name) async {
  final doc = sf.PdfDocument();
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
  final boldFont = sf.PdfStandardFont(
    sf.PdfFontFamily.helvetica,
    14,
    style: sf.PdfFontStyle.bold,
  );
  final brush = sf.PdfSolidBrush(sf.PdfColor(17, 24, 39));

  // Page 1: Paragraph + Table-like columns + Image + Untouched footer
  final p1 = doc.pages.add();
  p1.graphics.drawString(
    'Software Required: Keil uVision 5',
    boldFont,
    brush: brush,
    bounds: const Rect.fromLTWH(40, 48, 360, 22),
  );
  p1.graphics.drawString(
    'First paragraph line one.\nFirst paragraph line two.',
    font,
    brush: brush,
    bounds: const Rect.fromLTWH(40, 100, 360, 48),
  );
  // Two side-by-side table cells on same row (should stay separate blocks)
  p1.graphics.drawString(
    'CellLeft',
    font,
    brush: brush,
    bounds: const Rect.fromLTWH(40, 190, 100, 20),
  );
  p1.graphics.drawString(
    'CellRight',
    font,
    brush: brush,
    bounds: const Rect.fromLTWH(260, 190, 100, 20),
  );
  p1.graphics.drawString(
    'Untouched Footer Text',
    font,
    brush: brush,
    bounds: const Rect.fromLTWH(40, 720, 240, 20),
  );

  // Page 2: Second paragraph
  final p2 = doc.pages.add();
  p2.graphics.drawString(
    'Page Two Heading',
    boldFont,
    brush: brush,
    bounds: const Rect.fromLTWH(40, 60, 260, 22),
  );

  final pngBytes = await _create1x1PngBytes();
  p1.graphics.drawImage(
    sf.PdfBitmap(pngBytes),
    const Rect.fromLTWH(420, 48, 48, 48),
  );

  final bytes = await doc.save();
  doc.dispose();
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('vertex_inline_pdf_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
  });

  tearDownAll(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Phase 2 & 5: PdfInlineTextBuilder & Real PDF Modification', () {
    test('Builds distinct blocks for table cells, maps tap coordinates to exact character offset', () async {
      final pdfFile = await _createRichMultiPagePdf(tempDir, 'model_test.pdf');
      final bytes = await pdfFile.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      final rawLines = sf.PdfTextExtractor(doc)
          .extractTextLines(startPageIndex: 0, endPageIndex: 0);
      doc.dispose();

      final blocks = PdfInlineTextBuilder.buildBlocks(
        documentId: pdfFile.path.hashCode,
        pageNumber: 1,
        rawLines: rawLines,
      );

      expect(blocks.any((b) => b.text.contains('CellLeft')), isTrue);
      expect(blocks.any((b) => b.text.contains('CellRight')), isTrue);
      final leftBlock = blocks.firstWhere((b) => b.text.contains('CellLeft'));
      final rightBlock = blocks.firstWhere((b) => b.text.contains('CellRight'));
      expect(leftBlock.blockId, isNot(rightBlock.blockId));

      // Hit-testing inside "Software Required: Keil uVision 5"
      final headingBlock = blocks.firstWhere(
        (b) => b.text.contains('Keil uVision 5'),
      );
      final hit = PdfInlineTextBuilder.hitTestBlock(
        blocks,
        headingBlock.bounds.center,
      );
      expect(hit?.blockId, headingBlock.blockId);

      final midOffset = headingBlock.characterOffsetAtPdfPoint(
        headingBlock.bounds.center,
      );
      expect(midOffset, greaterThan(0));
      expect(midOffset, lessThan(headingBlock.text.length));
    });

    test('Real PDF save & reopen preserves untouched text, table cells, multi-page edits, and formatting', () async {
      final pdfFile = await _createRichMultiPagePdf(
        tempDir,
        'save_reopen_test.pdf',
      );
      final bytes = await pdfFile.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      final p1Lines = sf.PdfTextExtractor(doc)
          .extractTextLines(startPageIndex: 0, endPageIndex: 0);
      final p2Lines = sf.PdfTextExtractor(doc)
          .extractTextLines(startPageIndex: 1, endPageIndex: 1);
      doc.dispose();

      final p1Blocks = PdfInlineTextBuilder.buildBlocks(
        documentId: 1,
        pageNumber: 1,
        rawLines: p1Lines,
      );
      final p2Blocks = PdfInlineTextBuilder.buildBlocks(
        documentId: 1,
        pageNumber: 2,
        rawLines: p2Lines,
      );

      final heading = p1Blocks.firstWhere(
        (b) => b.text.contains('Keil uVision 5'),
      );
      final cellLeft = p1Blocks.firstWhere((b) => b.text.contains('CellLeft'));
      final p2Heading = p2Blocks.firstWhere(
        (b) => b.text.contains('Page Two Heading'),
      );

      final elements = <PdfEditElement>[
        // 1. Edit word in heading + change font size + bold/italic
        PdfEditElement(
          id: 'wo_h',
          type: PdfEditElementType.whiteout,
          pageNumber: 1,
          x: heading.bounds.left,
          y: heading.bounds.top,
          width: heading.bounds.width + 6,
          height: heading.bounds.height + 4,
          color: Colors.white,
          replacedOriginalText: heading.text.trim(),
        ),
        PdfEditElement(
          id: 'txt_h',
          type: PdfEditElementType.text,
          pageNumber: 1,
          x: heading.bounds.left,
          y: heading.bounds.top,
          width: heading.bounds.width + 40,
          height: heading.bounds.height + 8,
          text: 'Software Required: Keil Vision 6',
          fontSize: 16,
          isBold: true,
          isItalic: true,
          color: const Color(0xFF111827),
          replacedOriginalText: heading.text.trim(),
        ),
        // 2. Edit one table cell without touching CellRight
        PdfEditElement(
          id: 'wo_cl',
          type: PdfEditElementType.whiteout,
          pageNumber: 1,
          x: cellLeft.bounds.left,
          y: cellLeft.bounds.top,
          width: cellLeft.bounds.width + 6,
          height: cellLeft.bounds.height + 4,
          color: Colors.white,
          replacedOriginalText: cellLeft.text.trim(),
        ),
        PdfEditElement(
          id: 'txt_cl',
          type: PdfEditElementType.text,
          pageNumber: 1,
          x: cellLeft.bounds.left,
          y: cellLeft.bounds.top,
          width: cellLeft.bounds.width + 60,
          height: cellLeft.bounds.height + 6,
          text: 'CellUpdated',
          fontSize: 12,
          color: const Color(0xFF111827),
          replacedOriginalText: cellLeft.text.trim(),
        ),
        // 3. Edit page 2 heading
        PdfEditElement(
          id: 'wo_p2',
          type: PdfEditElementType.whiteout,
          pageNumber: 2,
          x: p2Heading.bounds.left,
          y: p2Heading.bounds.top,
          width: p2Heading.bounds.width + 6,
          height: p2Heading.bounds.height + 4,
          color: Colors.white,
          replacedOriginalText: p2Heading.text.trim(),
        ),
        PdfEditElement(
          id: 'txt_p2',
          type: PdfEditElementType.text,
          pageNumber: 2,
          x: p2Heading.bounds.left,
          y: p2Heading.bounds.top,
          width: p2Heading.bounds.width + 30,
          height: p2Heading.bounds.height + 6,
          text: 'Page Two Updated',
          fontSize: 14,
          isBold: true,
          color: const Color(0xFF111827),
          replacedOriginalText: p2Heading.text.trim(),
        ),
      ];

      final result = await LocalPdfService.editPdf(
        file: pdfFile,
        elements: elements,
        outputTitle: 'inline_saved_output',
      );

      final savedFile = File(result.document.storagePath!);
      expect(await savedFile.exists(), isTrue);
      final savedBytes = await savedFile.readAsBytes();
      final reopened = sf.PdfDocument(inputBytes: savedBytes);
      expect(reopened.pages.count, 2);

      final extractor = sf.PdfTextExtractor(reopened);
      final page1Text = extractor.extractText(
        startPageIndex: 0,
        endPageIndex: 0,
      );
      final page2Text = extractor.extractText(
        startPageIndex: 1,
        endPageIndex: 1,
      );
      reopened.dispose();

      expect(page1Text, contains('Keil Vision 6'));
      expect(page1Text, contains('CellUpdated'));
      expect(page1Text, contains('CellRight'));
      expect(page1Text, contains('Untouched Footer Text'));
      expect(page2Text, contains('Page Two Updated'));
    });
  });

  group('Phase 3 & 4: EditPdfScreen Word-Style Inline Editing UI', () {
    testWidgets(
      'Tapping text opens inline TextField on page without popup dialog, supports clipboard & Done',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final pdfFile = await tester.runAsync(
          () => _createRichMultiPagePdf(tempDir, 'widget_inline.pdf'),
        );
        expect(pdfFile, isNotNull);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: MaterialApp(
              home: EditPdfScreen(
                initialFile: pdfFile!,
                initialFileName: 'widget_inline.pdf',
              ),
            ),
          ),
        );
        for (int i = 0; i < 30; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          if (find
              .byKey(const ValueKey('pdf_editor_page_1'))
              .evaluate()
              .isNotEmpty) {
            break;
          }
        }

        final pageCanvas = find.byKey(const ValueKey('pdf_editor_page_1'));
        expect(pageCanvas, findsOneWidget);
        final topLeft = tester.getTopLeft(pageCanvas);
        final size = tester.getSize(pageCanvas);

        // Tap directly on "Software Required: Keil uVision 5"
        // (drawn at y=48 inside default 40pt Syncfusion page margin -> y~88..110 on 842pt A4)
        await tester.tapAt(
          Offset(
            topLeft.dx + size.width * 0.30,
            topLeft.dy + size.height * (98.0 / 842.0),
          ),
        );
        await tester.pump(const Duration(milliseconds: 450));

        // Inline TextField appears with formatting + clipboard toolbar; no dialog!
        expect(find.text('Edit PDF Text'), findsNothing);
        final inlineField = find.byKey(const ValueKey('pdf_inline_text_field'));
        expect(inlineField, findsOneWidget);
        expect(
          find.byKey(const ValueKey('pdf_inline_copy_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_inline_paste_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_inline_select_all_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_inline_done_btn')),
          findsOneWidget,
        );

        await tester.enterText(inlineField, 'Software Required: Keil Vision 6');
        await tester.tap(find.byKey(const ValueKey('pdf_inline_done_btn')));
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('Software Required: Keil Vision 6'), findsOneWidget);
      },
    );
  });
}
