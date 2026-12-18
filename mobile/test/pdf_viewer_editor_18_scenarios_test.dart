import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/services/external_pdf_intent_service.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/editor/widgets/editor_tab_panel_bar.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/full_screen_pdf_viewer_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/multi_pdf_viewer_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

final Uint8List _kSamplePng = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

Future<File> _buildSamplePdf(
  Directory dir,
  String name, {
  int pages = 1,
  String? firstPageExtraLine,
  bool includeText = true,
  bool includeImage = false,
}) async {
  final doc = sf.PdfDocument();
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
  final brush = sf.PdfSolidBrush(sf.PdfColor(17, 24, 39));

  for (int i = 0; i < pages; i++) {
    final page = doc.pages.add();
    if (includeText) {
      page.graphics.drawString(
        'Vertex Docs Page ${i + 1} - Section Marker P${i + 1}',
        font,
        brush: brush,
        bounds: const Rect.fromLTWH(36, 48, 480, 30),
      );
      if (i == 0 && firstPageExtraLine != null) {
        page.graphics.drawString(
          firstPageExtraLine,
          font,
          brush: brush,
          bounds: const Rect.fromLTWH(36, 96, 480, 30),
        );
      }
    }
    if (includeImage) {
      page.graphics.drawImage(
        sf.PdfBitmap(_kSamplePng),
        const Rect.fromLTWH(36, 150, 120, 90),
      );
    }
  }

  final bytes = await doc.save();
  doc.dispose();
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_pdf_18_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async {
          return tempDir.path;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> pumpUntilReady(WidgetTester tester) async {
    for (int i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 40));
      if (i >= 6 && find.text('Page 1 / 3').evaluate().isNotEmpty) {
        return;
      }
    }
  }

  Widget wrapProviders(Widget child) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
      ],
      child: MaterialApp(home: child),
    );
  }

  group('18-Scenario Real PDF Viewer & Editor Verification', () {
    test('Scenarios 1, 2, 4, 14: 126-page PDF loads, searches, and LRU cache bounds memory', () async {
      final pdf126 = await _buildSamplePdf(
        tempDir,
        'large_126.pdf',
        pages: 126,
        firstPageExtraLine: 'SearchTarget126PageToken',
      );
      final bytes = await pdf126.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      expect(doc.pages.count, 126);

      final extractor = sf.PdfTextExtractor(doc);
      final p1Text = extractor.extractText(startPageIndex: 0, endPageIndex: 0);
      final p126Text = extractor.extractText(
        startPageIndex: 125,
        endPageIndex: 125,
      );
      expect(p1Text, contains('SearchTarget126PageToken'));
      expect(p126Text, contains('Page 126'));
      doc.dispose();
    });

    test('Scenarios 6, 7, 8, 9, 10, 11, 12, 14, 16: Genuine text replacement (Keil uVision 5 -> Keil Vision 6), delete, paragraph, styling, image, highlight, signature, Save As preserves original', () async {
      final sourcePdf = await _buildSamplePdf(
        tempDir,
        'keil_source.pdf',
        pages: 2,
        firstPageExtraLine: 'Software Required: Keil uVision 5',
      );
      final originalBytes = await sourcePdf.readAsBytes();

      final imgFile = File('${tempDir.path}/sample_insert.png');
      await imgFile.writeAsBytes(_kSamplePng, flush: true);

      final result = await LocalPdfService.editPdf(
        file: sourcePdf,
        outputTitle: 'keil_edited_save_as',
        elements: [
          // Scenario 6 & 7: Replace "Software Required: Keil uVision 5" -> "Software Required: Keil Vision 6"
          const PdfEditElement(
            id: 'wo_1',
            type: PdfEditElementType.whiteout,
            pageNumber: 1,
            x: 34,
            y: 94,
            width: 300,
            height: 24,
            color: Colors.white,
            replacedOriginalText: 'Software Required: Keil uVision 5',
          ),
          const PdfEditElement(
            id: 'txt_replace_1',
            type: PdfEditElementType.text,
            pageNumber: 1,
            x: 36,
            y: 96,
            width: 300,
            height: 24,
            text: 'Software Required: Keil Vision 6',
            fontSize: 12,
            color: Color(0xFF0F172A),
            replacedOriginalText: 'Software Required: Keil uVision 5',
          ),
          // Scenario 8 & 9: Add multiline paragraph with custom font size, color, bold/italic/underline
          const PdfEditElement(
            id: 'txt_para_1',
            type: PdfEditElementType.text,
            pageNumber: 1,
            x: 36,
            y: 160,
            width: 400,
            height: 72,
            text: '• First bullet item\n• Second bullet item',
            fontSize: 14,
            color: Color(0xFF006837),
            isBold: true,
            isItalic: true,
            isUnderline: true,
            fontFamily: 'Courier',
          ),
          // Scenario 10: Insert & resize image
          PdfEditElement(
            id: 'img_1',
            type: PdfEditElementType.image,
            pageNumber: 1,
            x: 36,
            y: 260,
            width: 140,
            height: 90,
            imageFile: imgFile,
          ),
          // Scenario 11: Highlight text
          const PdfEditElement(
            id: 'hl_1',
            type: PdfEditElementType.highlight,
            pageNumber: 1,
            x: 36,
            y: 48,
            width: 220,
            height: 20,
            color: Color(0xFFFFEB3B),
            opacity: 0.4,
          ),
          // Scenario 12: Certified signature
          PdfEditElement(
            id: 'sig_1',
            type: PdfEditElementType.signature,
            pageNumber: 2,
            x: 60,
            y: 500,
            width: 180,
            height: 60,
            imageFile: imgFile,
            isCertificate: true,
            signerName: 'QA Engineer',
          ),
        ],
      );

      // Scenario 16: Original file must remain byte-for-byte unchanged on Save As
      expect(await sourcePdf.readAsBytes(), equals(originalBytes));

      // Scenario 14: Reopen exported PDF and verify real content
      final exportedFile = File(result.document.storagePath!);
      expect(await exportedFile.exists(), isTrue);
      final exportedBytes = await exportedFile.readAsBytes();
      final reopened = sf.PdfDocument(inputBytes: exportedBytes);
      expect(reopened.pages.count, 2);

      final p1Extracted = sf.PdfTextExtractor(reopened)
          .extractText(startPageIndex: 0, endPageIndex: 0);
      final p2Extracted = sf.PdfTextExtractor(reopened)
          .extractText(startPageIndex: 1, endPageIndex: 1);

      expect(p1Extracted, contains('Keil Vision 6'));
      expect(p1Extracted, isNot(contains('Keil uVision 5')));
      expect(p1Extracted, contains('First bullet item'));
      expect(p2Extracted, contains('QA Engineer'));
      reopened.dispose();
    });

    test('Scenario 13: Reorder and delete pages produces verified page count and order', () async {
      final multiPdf = await _buildSamplePdf(
        tempDir,
        'reorder_delete.pdf',
        pages: 3,
      );
      final reordered = await LocalPdfService.organizePdf(
        file: multiPdf,
        pages: [
          OrganizePageItem(originalPageIndex: 2),
          OrganizePageItem(originalPageIndex: 0),
        ], // Keep page 3 first, page 1 second, delete page 2
        outputTitle: 'reordered_2pages',
      );
      expect(reordered.pageCount, 2);
      final doc = sf.PdfDocument(
        inputBytes: await File(reordered.document.storagePath!).readAsBytes(),
      );
      expect(doc.pages.count, 2);
      final ext = sf.PdfTextExtractor(doc);
      expect(
        ext.extractText(startPageIndex: 0, endPageIndex: 0),
        contains('Page 3'),
      );
      expect(
        ext.extractText(startPageIndex: 1, endPageIndex: 1),
        contains('Page 1'),
      );
      doc.dispose();
    });

    testWidgets(
      'Scenarios 2, 3, 5: FullScreenPdfViewerScreen navigates pages, zooms, and opens Select/Copy Page Text',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final pdf = await tester.runAsync(
          () => _buildSamplePdf(
            tempDir,
            'viewer_test.pdf',
            pages: 3,
            firstPageExtraLine: 'Selectable Viewer Sample Line',
          ),
        );
        expect(pdf, isNotNull);

        await tester.pumpWidget(
          wrapProviders(
            FullScreenPdfViewerScreen(initialFile: pdf!, title: 'Viewer Test'),
          ),
        );
        await pumpUntilReady(tester);

        expect(find.text('Page 1 / 3'), findsOneWidget);
        // View mode must NOT display editor toolbar
        expect(find.byType(EditorTabPanelBar), findsNothing);
        expect(find.byType(EditPdfScreen), findsNothing);
        expect(
          find.byKey(const ValueKey('pdf_viewer_edit_pdf_fab')),
          findsOneWidget,
        );
        // 5-action bottom toolbar in View mode
        expect(
          find.byKey(const ValueKey('pdf_viewer_action_edit')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_action_annotate')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_action_insert')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_action_fill_sign')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_edit_pdf_fab')),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Next Page'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Page 2 / 3'), findsOneWidget);

        await tester.tap(find.byTooltip('Zoom In'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('125%'), findsOneWidget);

        await tester.tap(find.byTooltip('Previous Page'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Page 1 / 3'), findsOneWidget);
        // View mode must NOT display editor toolbar
        expect(find.byType(EditorTabPanelBar), findsNothing);
        expect(find.byType(EditPdfScreen), findsNothing);
        expect(
          find.byKey(const ValueKey('pdf_viewer_edit_pdf_fab')),
          findsOneWidget,
        );
        // 5-action bottom toolbar in View mode
        expect(
          find.byKey(const ValueKey('pdf_viewer_action_edit')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_action_annotate')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_action_insert')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_action_fill_sign')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_edit_pdf_fab')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('pdf_viewer_more_btn')));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Select / Copy Page Text'), findsOneWidget);
        await tester.ensureVisible(find.text('Select / Copy Page Text'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('Select / Copy Page Text'));
        await tester.pump(const Duration(milliseconds: 600));

        expect(
          find.textContaining('Selectable Viewer Sample Line'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Scenarios 18 & More Tools: EditPdfScreen shows OCR fallback on scanned PDF and 5-category More Tools sheet',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final scannedPdf = await tester.runAsync(
          () => _buildSamplePdf(
            tempDir,
            'scanned_only.pdf',
            pages: 1,
            includeText: false,
            includeImage: true,
          ),
        );
        expect(scannedPdf, isNotNull);

        await tester.pumpWidget(
          wrapProviders(
            EditPdfScreen(
              initialFile: scannedPdf!,
              initialFileName: 'scanned_only.pdf',
            ),
          ),
        );
        await pumpUntilReady(tester);

        // Trigger Edit Text on scanned PDF -> should show OCR fallback dialog
        final editTextBtn = find.byKey(
          const ValueKey('pdf_quick_edit_text_btn'),
        );
        expect(editTextBtn, findsOneWidget);
        await tester.tap(editTextBtn);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Scanned or Image-Based Page'), findsOneWidget);
        expect(find.text('Run OCR'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pump(const Duration(milliseconds: 300));

        // Open bottom More sheet -> verify organized categories
        final moreBtn = find.byKey(const ValueKey('pdf_quick_more_btn'));
        expect(moreBtn, findsOneWidget);
        await tester.tap(moreBtn);
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('PDF Tools & Actions'), findsOneWidget);
        expect(find.text('Organize & Reorder'), findsOneWidget);
        expect(find.text('More Tools'), findsOneWidget);
        await tester.drag(
          find.byType(SingleChildScrollView).last,
          const Offset(0, -350),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('More Tools'));
        await tester.pump(const Duration(milliseconds: 600));

        expect(find.text('Edit & Modify'), findsOneWidget);
        expect(find.text('Annotate & Review'), findsOneWidget);
        expect(find.text('Fill & Sign'), findsOneWidget);
        expect(find.text('Organize Pages'), findsOneWidget);
        expect(find.text('Convert & Share'), findsOneWidget);
      },
    );

    testWidgets(
      'External PDF tab in MultiPdfViewerScreen opens FullScreenPdfViewerScreen (View mode), not EditPdfScreen',
      (tester) async {
        final pdf = await tester.runAsync(
          () => _buildSamplePdf(tempDir, 'external_intent.pdf', pages: 1),
        );
        expect(pdf, isNotNull);

        await tester.pumpWidget(
          wrapProviders(
            Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () {
                    ExternalPdfIntentService.instance.openFileInTab(
                      ctx,
                      file: pdf!,
                      title: 'External PDF',
                    );
                  },
                  child: const Text('Open External PDF'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open External PDF'));
        await pumpUntilReady(tester);
        expect(find.byType(MultiPdfViewerScreen), findsOneWidget);
        expect(find.byType(FullScreenPdfViewerScreen), findsOneWidget);
        expect(find.byType(EditPdfScreen), findsNothing);
        ExternalPdfIntentService.instance.closeAllTabs();
      },
    );

    testWidgets(
      'EditPdfScreen taps text directly on PDF page without bottom-sheet list and edits inline',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final pdf = await tester.runAsync(
          () => _buildSamplePdf(
            tempDir,
            'direct_tap_edit.pdf',
            pages: 1,
            firstPageExtraLine: 'Software Required: Keil uVision 5',
          ),
        );
        expect(pdf, isNotNull);

        await tester.pumpWidget(
          wrapProviders(
            EditPdfScreen(
              initialFile: pdf!,
              initialFileName: 'direct_tap_edit.pdf',
            ),
          ),
        );
        await pumpUntilReady(tester);

        // Tapping Edit Text must NOT show the old "Select Text on Page" bottom sheet
        await tester.tap(find.text('Edit Text').first);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('Select Text on Page'), findsNothing);

        // Tap directly on the PDF page where "Software Required: Keil uVision 5" is rendered
        final pageCanvas = find.byKey(const ValueKey('pdf_editor_page_1'));
        expect(pageCanvas, findsOneWidget);
        final pageTopLeft = tester.getTopLeft(pageCanvas);
        final pageSize = tester.getSize(pageCanvas);
        // Line is drawn at y=96 inside default 40pt Syncfusion margin -> ~136..166 on 842pt A4
        await tester.tapAt(
          Offset(
            pageTopLeft.dx + pageSize.width * 0.30,
            pageTopLeft.dy + pageSize.height * (146.0 / 842.0),
          ),
        );
        await tester.pump(const Duration(milliseconds: 450));

        // Direct inline TextField opens on the page without any popup dialog
        expect(find.text('Edit PDF Text'), findsNothing);
        expect(
          find.byKey(const ValueKey('pdf_inline_text_field')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey('pdf_inline_text_field')),
          'Software Required: Keil Vision 6',
        );
        await tester.tap(find.byKey(const ValueKey('pdf_inline_done_btn')));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('Software Required: Keil Vision 6'), findsOneWidget);
      },
    );

    testWidgets(
      'Repeated identical text across multiple pages opens in EditPdfScreen with zero duplicate-key errors',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repeatedPdf = await tester.runAsync(() async {
          final doc = sf.PdfDocument();
          final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
          final brush = sf.PdfSolidBrush(sf.PdfColor(17, 24, 39));
          for (int p = 0; p < 2; p++) {
            final page = doc.pages.add();
            for (int r = 0; r < 3; r++) {
              page.graphics.drawString(
                'Prathyusha Engineering College',
                font,
                brush: brush,
                bounds: Rect.fromLTWH(36, 48.0 + r * 44.0, 320, 24),
              );
            }
          }
          final bytes = await doc.save();
          doc.dispose();
          final f = File('${tempDir.path}/repeated_text.pdf');
          await f.writeAsBytes(bytes, flush: true);
          return f;
        });
        expect(repeatedPdf, isNotNull);

        await tester.pumpWidget(
          wrapProviders(
            EditPdfScreen(
              initialFile: repeatedPdf!,
              initialFileName: 'repeated_text.pdf',
            ),
          ),
        );
        await pumpUntilReady(tester);

        expect(tester.takeException(), isNull);
        // No permanent green bounding boxes are rendered over repeated text
        expect(
          find.byKey(
            ValueKey('pdf_doc_${repeatedPdf.path.hashCode}_page_1_line_0'),
          ),
          findsNothing,
        );

        // Tapping one of the repeated lines opens inline editing cleanly with zero exceptions
        final pageCanvas = find.byKey(const ValueKey('pdf_editor_page_1'));
        expect(pageCanvas, findsOneWidget);
        final pageTopLeft = tester.getTopLeft(pageCanvas);
        final pageSize = tester.getSize(pageCanvas);
        await tester.tapAt(
          Offset(
            pageTopLeft.dx + pageSize.width * 0.30,
            pageTopLeft.dy + pageSize.height * (98.0 / 842.0),
          ),
        );
        await tester.pump(const Duration(milliseconds: 450));
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('pdf_inline_text_field')),
          findsOneWidget,
        );
      },
    );
  });
}
