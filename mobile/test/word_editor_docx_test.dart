import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/editor/controllers/rich_paragraph_controller.dart';
import 'package:vertexdoxs/features/editor/models/docx_document_model.dart';
import 'package:vertexdoxs/features/editor/screens/word_editor_screen.dart';
import 'package:vertexdoxs/features/editor/services/docx_export_service.dart';
import 'package:vertexdoxs/features/editor/services/docx_import_service.dart';
import 'package:vertexdoxs/features/editor/services/pdf_export_service.dart';
import 'package:vertexdoxs/features/editor/services/word_document_sync_service.dart';
import 'package:vertexdoxs/features/editor/widgets/word_document_canvas.dart';

// Minimal valid 1x1 PNG bytes
final Uint8List _samplePngBytes = Uint8List.fromList([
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_word_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('OOXML Rich DOCX Engine & Roundtrip', () {
    test('1-4 & 10. Normal DOCX, tables, images, headers/footers & lossless roundtrip', () async {
      final originalDoc = DocxDocument(
        title: 'Quarterly Report',
        author: 'Aswin',
        headerText: 'Vertex Confidential',
        footerText: 'Footer Note',
        showPageNumbers: true,
        pageSettings: const DocxPageSettings(
          pageSize: DocxPageSize.letter,
          orientation: DocxOrientation.portrait,
          marginTopPt: 54,
          marginBottomPt: 54,
          marginLeftPt: 54,
          marginRightPt: 54,
          pageBorderStyle: DocxBorderStyle.single,
          pageBorderColorHex: '1B5E20',
        ),
        preservedArchiveEntries: {
          'customXml/item1.xml': utf8.encode('<customTag>keep-me</customTag>'),
        },
        blocks: [
          const DocxParagraphBlock(
            id: 'p1',
            headingLevel: 1,
            alignment: DocxAlignment.center,
            runs: [
              DocxRun(
                text: 'Executive Summary',
                fontFamily: 'Georgia',
                fontSize: 20,
                bold: true,
                textColorHex: '1B5E20',
              ),
            ],
          ),
          const DocxParagraphBlock(
            id: 'p2',
            listType: DocxListType.bullet,
            indentLevel: 1,
            runs: [
              DocxRun(text: 'Revenue grew ', fontFamily: 'Arial', fontSize: 12),
              DocxRun(
                text: '24%',
                bold: true,
                italic: true,
                underline: true,
                highlightColorHex: 'FEF08A',
              ),
              DocxRun(text: ' via '),
              DocxRun(
                text: 'Vertex Portal',
                underline: true,
                textColorHex: '1D4ED8',
                hyperlinkUrl: 'https://example.com/portal',
              ),
            ],
          ),
          const DocxTableBlock(
            id: 't1',
            rows: [
              [
                DocxTableCell(
                  isHeader: true,
                  backgroundColorHex: 'EDF3EF',
                  paragraphs: [
                    DocxParagraphBlock(
                      id: 'c1',
                      runs: [DocxRun(text: 'Quarter', bold: true)],
                    ),
                  ],
                ),
                DocxTableCell(
                  isHeader: true,
                  backgroundColorHex: 'EDF3EF',
                  paragraphs: [
                    DocxParagraphBlock(
                      id: 'c2',
                      runs: [DocxRun(text: 'Amount', bold: true)],
                    ),
                  ],
                ),
              ],
              [
                DocxTableCell(
                  paragraphs: [
                    DocxParagraphBlock(
                      id: 'c3',
                      runs: [DocxRun(text: 'Q1')],
                    ),
                  ],
                ),
                DocxTableCell(
                  paragraphs: [
                    DocxParagraphBlock(
                      id: 'c4',
                      runs: [DocxRun(text: '\$120k')],
                    ),
                  ],
                ),
              ],
            ],
          ),
          DocxImageBlock(
            id: 'img1',
            imageBytes: _samplePngBytes,
            fileName: 'chart.png',
            widthPt: 200,
            heightPt: 120,
          ),
          const DocxPageBreakBlock(id: 'pb1'),
          const DocxUnknownBlock(
            id: 'unk1',
            rawXml: '<w:sdt><w:sdtContent/></w:sdt>',
            summaryLabel: 'Content Control',
          ),
        ],
      );

      final outFile = await DocxExportService.exportRichDocx(
        document: originalDoc,
        filePath: '${tempDir.path}/quarterly_report.docx',
      );
      expect(await outFile.exists(), isTrue);

      // Verify ZIP structure is genuine OpenXML
      final archive = ZipDecoder().decodeBytes(await outFile.readAsBytes());
      final names = archive.files.map((f) => f.name).toSet();
      expect(names, contains('[Content_Types].xml'));
      expect(names, contains('word/document.xml'));
      expect(names, contains('word/_rels/document.xml.rels'));
      expect(names, contains('word/styles.xml'));
      expect(names, contains('word/numbering.xml'));
      expect(names, contains('word/header1.xml'));
      expect(names, contains('word/footer1.xml'));
      expect(names, contains('word/media/image1.png'));
      expect(names, contains('customXml/item1.xml'));

      // Re-import & verify fidelity
      final reimported = await DocxImportService.importRichDocxFile(outFile);
      expect(reimported.title, 'Quarterly Report');
      expect(reimported.author, 'Aswin');
      expect(reimported.headerText, contains('Vertex Confidential'));
      expect(reimported.footerText, contains('Footer Note'));
      expect(reimported.showPageNumbers, isTrue);
      expect(reimported.pageSettings.pageSize, DocxPageSize.letter);
      expect(reimported.pageSettings.pageBorderStyle, DocxBorderStyle.single);
      expect(
        reimported.preservedArchiveEntries.containsKey('customXml/item1.xml'),
        isTrue,
      );

      final paras = reimported.blocks.whereType<DocxParagraphBlock>().toList();
      expect(paras.first.headingLevel, 1);
      expect(paras.first.alignment, DocxAlignment.center);
      expect(paras.first.runs.first.bold, isTrue);
      expect(paras.first.runs.first.fontFamily, 'Georgia');

      expect(paras[1].listType, DocxListType.bullet);
      expect(
        paras[1].runs.any(
          (r) => r.hyperlinkUrl == 'https://example.com/portal',
        ),
        isTrue,
      );

      final tables = reimported.blocks.whereType<DocxTableBlock>().toList();
      expect(tables.length, 1);
      expect(tables.first.rows.length, 2);
      expect(tables.first.rows[1][1].plainText, '\$120k');

      final images = reimported.blocks.whereType<DocxImageBlock>().toList();
      expect(images.length, 1);
      expect(images.first.imageBytes, equals(_samplePngBytes));

      expect(reimported.blocks.whereType<DocxPageBreakBlock>().length, 1);
      expect(reimported.blocks.whereType<DocxUnknownBlock>().length, 1);
    });

    test('5. Large multi-page DOCX pagination', () {
      final blocks = List.generate(
        70,
        (i) => DocxParagraphBlock(
          id: 'p_$i',
          runs: [
            DocxRun(
              text:
                  'Paragraph $i: Vertex Docs mobile rich editor pagination check across multiple A4 pages with realistic line wrapping.',
            ),
          ],
        ),
      );
      final doc = DocxDocument(title: 'Large Doc', blocks: blocks);
      final pages = WordDocumentCanvas.paginateBlocks(doc);
      expect(pages.length, greaterThan(1));
    });

    test('6-7. RichParagraphController selection formatting & text diff', () {
      final ctrl = RichParagraphController(
        runs: const [DocxRun(text: 'Hello World')],
      );
      ctrl.selection = const TextSelection(baseOffset: 6, extentOffset: 11);
      final styled = ctrl.applyRunTransform(
        (r) => r.copyWith(bold: true, fontFamily: 'Arial', fontSize: 16),
      );
      expect(styled.length, 2);
      expect(styled[0].text, 'Hello ');
      expect(styled[0].bold, isFalse);
      expect(styled[1].text, 'World');
      expect(styled[1].bold, isTrue);
      expect(styled[1].fontFamily, 'Arial');
      expect(styled[1].fontSize, 16);

      // Simulate typing at end
      ctrl.value = const TextEditingValue(
        text: 'Hello World!',
        selection: TextSelection.collapsed(offset: 12),
      );
      final afterType = ctrl.reconcileTextChange();
      expect(afterType.map((r) => r.text).join(), 'Hello World!');
    });

    test('11. Export rich DOCX to valid PDF file', () async {
      final doc = DocxDocument(
        title: 'PDF Export Check',
        headerText: 'Header',
        footerText: 'Footer',
        showPageNumbers: true,
        blocks: [
          const DocxParagraphBlock(
            id: 'p1',
            headingLevel: 1,
            runs: [DocxRun(text: 'Invoice Title', bold: true)],
          ),
          DocxImageBlock(
            id: 'img1',
            imageBytes: _samplePngBytes,
            fileName: 'logo.png',
          ),
        ],
      );
      final pdfFile = await PdfExportService.generatePdfFromRichDocument(
        document: doc,
        outputPath: '${tempDir.path}/exported.pdf',
      );
      expect(await pdfFile.exists(), isTrue);
      final bytes = await pdfFile.readAsBytes();
      expect(utf8.decode(bytes.take(5).toList()), '%PDF-');
    });

    test(
      '12. Offline pending sync queue & legacy .doc safe read-only import',
      () async {
        final docPath = '${tempDir.path}/legacy_note.doc';
        final docFile = File(docPath);
        await docFile.writeAsBytes(
          utf8.encode('Legacy binary doc readable paragraph content here.'),
        );

        final parsed = await DocxImportService.importRichDocxFile(docFile);
        expect(parsed.isLegacyDoc, isTrue);
        expect(parsed.sourceFormat, 'doc');
        expect(parsed.plainText, contains('Legacy binary doc readable'));

        await WordDocumentSyncService.markPendingSync(docPath);
        expect(await WordDocumentSyncService.isPendingSync(docPath), isTrue);
        await WordDocumentSyncService.clearPendingSync(docPath);
        expect(await WordDocumentSyncService.isPendingSync(docPath), isFalse);
      },
    );
  });

  group('WordEditorScreen Reading -> Editing UI Workflow', () {
    testWidgets(
      'Opens DOCX in Reading Mode, switches to Editing Mode, and uses Ribbon',
      (tester) async {
        late File sampleFile;
        late List<int> originalBytes;
        await tester.runAsync(() async {
          sampleFile = await DocxExportService.exportRichDocx(
            document: DocxDocument(
              title: 'Contract Draft',
              blocks: const [
                DocxParagraphBlock(
                  id: 'p1',
                  runs: [DocxRun(text: 'Initial contract body text.')],
                ),
              ],
            ),
            filePath: '${tempDir.path}/contract_draft.docx',
          );
          originalBytes = await sampleFile.readAsBytes();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: MaterialApp(
              home: WordEditorScreen(
                initialFile: sampleFile,
                initialMode: WordEditorMode.reading,
              ),
            ),
          ),
        );
        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
        }
        await tester.pump(const Duration(milliseconds: 50));

        // Reading Mode active: Edit & Share buttons visible, Ribbon hidden, file untouched
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          find.byKey(const ValueKey('word_editor_enter_edit_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('word_viewer_share_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('word_reading_zoom_bar')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('word_ribbon_tab_home')),
          findsNothing,
        );
        expect(
          find.textContaining('Initial contract body text.'),
          findsOneWidget,
        );
        final currentBytes = await tester.runAsync(
          () => sampleFile.readAsBytes(),
        );
        expect(currentBytes, equals(originalBytes));

        // Tap Edit to enter Editing Mode
        await tester.tap(
          find.byKey(const ValueKey('word_editor_enter_edit_btn')),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // 5-tab Ribbon is visible
        expect(
          find.byKey(const ValueKey('word_ribbon_tab_home')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('word_ribbon_tab_insert')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('word_ribbon_tab_layout')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('word_ribbon_tab_review')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('word_ribbon_tab_view')),
          findsOneWidget,
        );

        // Toggle Bold on Home tab
        await tester.tap(find.byKey(const ValueKey('ribbon_bold_btn')));
        await tester.pump();

        // Switch to Review tab and open Find & Replace
        await tester.tap(find.byKey(const ValueKey('word_ribbon_tab_review')));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.byKey(const ValueKey('ribbon_find_replace_btn')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const ValueKey('word_find_input')), findsOneWidget);
      },
    );
  });
}
