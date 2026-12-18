import 'dart:io';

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

Future<File> _createEodReportPdf(Directory dir, String name) async {
  final doc = sf.PdfDocument();
  final headingFont = sf.PdfStandardFont(
    sf.PdfFontFamily.helvetica,
    11,
    style: sf.PdfFontStyle.bold,
  );
  final bodyFont = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 10);
  final brush = sf.PdfSolidBrush(sf.PdfColor(17, 24, 39));

  final page = doc.pages.add();
  double y = 20;

  void addSection(String heading, String body) {
    page.graphics.drawString(
      heading,
      headingFont,
      brush: brush,
      bounds: Rect.fromLTWH(24, y, 460, 14),
    );
    y += 15;
    page.graphics.drawString(
      body,
      bodyFont,
      brush: brush,
      bounds: Rect.fromLTWH(24, y, 460, 26),
    );
    y += 32;
  }

  addSection('1. Daily Summary', 'Completed core sprint deliverables on time.');
  addSection(
    '2. Completed Tasks',
    'Deployed backend migration and API checks.',
  );
  addSection('3. Code Reviews', 'Reviewed three pull requests for mobile.');
  addSection(
    '4. Tasks In Progress',
    'Finalizing PDF inline editor bounds and layout preservation.',
  );
  addSection('5. Blockers & Risks', 'No active blockers reported today.');
  addSection('6. Next Steps', 'Run physical device verification tomorrow.');
  addSection('7. Sign-off', 'Prepared by Engineering Team.');

  // Table-like summary row below sections
  page.graphics.drawString(
    'Metric',
    headingFont,
    brush: brush,
    bounds: const Rect.fromLTWH(24, 380, 120, 14),
  );
  page.graphics.drawString(
    'Status: Green',
    bodyFont,
    brush: brush,
    bounds: const Rect.fromLTWH(200, 380, 140, 14),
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
    tempDir = await Directory.systemTemp.createTemp('vertex_eod_overlap_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
  });

  tearDownAll(() async {
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  group('EOD Report Overlap, Separation & Save Integrity', () {
    test('Keeps bold headings separate from adjacent body paragraphs and preserves sections 5, 6, 7 on edit & save', () async {
      final pdfFile = await _createEodReportPdf(tempDir, 'eod_report.pdf');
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

      final sec4Heading = blocks.firstWhere(
        (b) => b.text.contains('4. Tasks In Progress'),
      );
      final sec4Body = blocks.firstWhere(
        (b) => b.text.contains('Finalizing PDF inline editor'),
      );
      // Heading and body must NOT be merged into the same block
      expect(sec4Heading.blockId, isNot(sec4Body.blockId));
      expect(sec4Heading.isBold, isTrue);
      expect(sec4Body.isBold, isFalse);

      // Edit a word in section 4 body, save, reopen, verify sections 5, 6, 7 & table remain intact
      final saved = await LocalPdfService.editPdf(
        file: pdfFile,
        outputTitle: 'eod_edited',
        elements: [
          PdfEditElement(
            id: 'wo_s4',
            type: PdfEditElementType.whiteout,
            pageNumber: 1,
            x: sec4Body.bounds.left,
            y: sec4Body.bounds.top,
            width: sec4Body.bounds.width + 1,
            height: sec4Body.bounds.height + 1,
            color: Colors.white,
            replacedOriginalText: sec4Body.text.trim(),
          ),
          PdfEditElement(
            id: 'txt_s4',
            type: PdfEditElementType.text,
            pageNumber: 1,
            x: sec4Body.bounds.left,
            y: sec4Body.bounds.top,
            width: sec4Body.bounds.width + 2,
            height: sec4Body.bounds.height + 2,
            text: 'Finalizing PDF word editor bounds and layout preservation.',
            fontSize: sec4Body.fontSize,
            color: const Color(0xFF111827),
            replacedOriginalText: sec4Body.text.trim(),
          ),
        ],
      );

      final reopenedBytes = await File(saved.document.storagePath!)
          .readAsBytes();
      final reopened = sf.PdfDocument(inputBytes: reopenedBytes);
      final fullText = sf.PdfTextExtractor(reopened)
          .extractText(startPageIndex: 0, endPageIndex: 0);
      reopened.dispose();

      expect(fullText, contains('Finalizing PDF word editor'));
      expect(fullText, isNot(contains('Finalizing PDF inline editor')));
      expect(fullText, contains('4. Tasks In Progress'));
      expect(fullText, contains('5. Blockers & Risks'));
      expect(fullText, contains('No active blockers reported today.'));
      expect(fullText, contains('6. Next Steps'));
      expect(fullText, contains('Run physical device verification tomorrow.'));
      expect(fullText, contains('7. Sign-off'));
      expect(fullText, contains('Prepared by Engineering Team.'));
      expect(fullText, contains('Status: Green'));
    });
  });

  group('EditPdfScreen Floating Toolbar & Collision Warning', () {
    testWidgets(
      'Hides floating green toolbar during inline editing and warns on long-text collision',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(800, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final pdfFile = await tester.runAsync(
          () => _createEodReportPdf(tempDir, 'eod_widget.pdf'),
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
                initialFileName: 'eod_widget.pdf',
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

        // Section 4 body is at y = 20 + 3*47 + 15 = 176 (+40 Syncfusion margin = ~216..236 on 842pt A4)
        await tester.tapAt(
          Offset(
            topLeft.dx + size.width * 0.25,
            topLeft.dy + size.height * (224.0 / 842.0),
          ),
        );
        await tester.pump(const Duration(milliseconds: 450));

        // Inline TextField opens, and floating toolbar is hidden so it never covers text!
        final inlineField = find.byKey(const ValueKey('pdf_inline_text_field'));
        expect(inlineField, findsOneWidget);
        expect(find.byKey(const ValueKey('pdf_elem_edit_btn')), findsNothing);

        // Entering an overly long paragraph triggers collision warning instead of silently overlapping section 5
        await tester.enterText(
          inlineField,
          'This is a much longer replacement sentence that wraps onto multiple lines and exceeds the original paragraph bounds in section four of the EOD report.',
        );
        await tester.pump();
        expect(
          find.textContaining('exceeds original paragraph bounds'),
          findsOneWidget,
        );

        // Finish inline edit cleanly
        await tester.tap(find.byKey(const ValueKey('pdf_inline_done_btn')));
        await tester.pump(const Duration(milliseconds: 250));
        expect(inlineField, findsNothing);
      },
    );
  });
}
