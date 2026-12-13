import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/constants/app_colors.dart';
import 'package:vertexdoxs/core/services/external_pdf_intent_service.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/editor/models/docx_document_model.dart';
import 'package:vertexdoxs/features/editor/screens/word_editor_screen.dart';
import 'package:vertexdoxs/features/editor/services/docx_export_service.dart';
import 'package:vertexdoxs/features/editor/services/docx_import_service.dart';
import 'package:vertexdoxs/features/editor/widgets/word_document_canvas.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/multi_pdf_viewer_screen.dart';

/// Tiny valid 1x1 PNG (RGBA) for OOXML image embedding tests.
final Uint8List _sample1x1Png = Uint8List.fromList(<int>[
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

Uint8List _buildComplexRealDocx({bool includeHeaderFooter = true}) {
  final archive = Archive();

  void addUtf8(String path, String xml) {
    final bytes = utf8.encode(xml);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  addUtf8(
    '[Content_Types].xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  <Override PartName="/word/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>
  <Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/>
</Types>''',
  );

  addUtf8(
    '_rels/.rels',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''',
  );

  addUtf8(
    'word/theme/theme1.xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Office">
  <a:themeElements>
    <a:clrScheme name="Office">
      <a:dk1><a:srgbClr val="111827"/></a:dk1>
      <a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>
      <a:accent1><a:srgbClr val="1D4ED8"/></a:accent1>
      <a:accent2><a:srgbClr val="9333EA"/></a:accent2>
    </a:clrScheme>
    <a:fontScheme name="Office">
      <a:majorFont><a:latin typeface="Georgia"/></a:majorFont>
      <a:minorFont><a:latin typeface="Calibri"/></a:minorFont>
    </a:fontScheme>
  </a:themeElements>
</a:theme>''',
  );

  addUtf8(
    'word/styles.xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults>
    <w:rPrDefault>
      <w:rPr>
        <w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/>
        <w:sz w:val="22"/>
        <w:color w:val="1F2937"/>
      </w:rPr>
    </w:rPrDefault>
    <w:pPrDefault>
      <w:pPr>
        <w:spacing w:after="160" w:line="276" w:lineRule="auto"/>
      </w:pPr>
    </w:pPrDefault>
  </w:docDefaults>
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
    <w:name w:val="Normal"/>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading1">
    <w:name w:val="heading 1"/>
    <w:basedOn w:val="Normal"/>
    <w:pPr><w:spacing w:before="240" w:after="80"/></w:pPr>
    <w:rPr>
      <w:rFonts w:ascii="Georgia"/>
      <w:b w:val="0"/>
      <w:color w:val="1D4ED8" w:themeColor="accent1"/>
      <w:sz w:val="36"/>
    </w:rPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading2">
    <w:name w:val="heading 2"/>
    <w:basedOn w:val="Heading1"/>
    <w:rPr>
      <w:sz w:val="28"/>
      <w:i/>
    </w:rPr>
  </w:style>
  <w:style w:type="table" w:styleId="TableNormal">
    <w:name w:val="Normal Table"/>
    <w:tblPr>
      <w:tblBorders>
        <w:top w:val="none" w:sz="0"/>
        <w:left w:val="none" w:sz="0"/>
        <w:bottom w:val="none" w:sz="0"/>
        <w:right w:val="none" w:sz="0"/>
        <w:insideH w:val="none" w:sz="0"/>
        <w:insideV w:val="none" w:sz="0"/>
      </w:tblBorders>
    </w:tblPr>
  </w:style>
</w:styles>''',
  );

  addUtf8(
    'word/numbering.xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:abstractNum w:abstractNumId="1">
    <w:lvl w:ilvl="0">
      <w:start w:val="1"/>
      <w:numFmt w:val="decimal"/>
      <w:lvlText w:val="%1."/>
    </w:lvl>
    <w:lvl w:ilvl="1">
      <w:start w:val="1"/>
      <w:numFmt w:val="lowerLetter"/>
      <w:lvlText w:val="%2)"/>
    </w:lvl>
  </w:abstractNum>
  <w:abstractNum w:abstractNumId="2">
    <w:lvl w:ilvl="0">
      <w:numFmt w:val="bullet"/>
      <w:lvlText w:val="•"/>
    </w:lvl>
  </w:abstractNum>
  <w:num w:numId="10"><w:abstractNumId w:val="1"/></w:num>
  <w:num w:numId="20"><w:abstractNumId w:val="2"/></w:num>
</w:numbering>''',
  );

  addUtf8(
    'word/_rels/document.xml.rels',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rImg1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/image1.png"/>
  ${includeHeaderFooter ? '''
  <Relationship Id="rHdr1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>
  <Relationship Id="rFtr1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>''' : ''}
</Relationships>''',
  );

  archive.addFile(
    ArchiveFile('word/media/image1.png', _sample1x1Png.length, _sample1x1Png),
  );

  if (includeHeaderFooter) {
    addUtf8(
      'word/header1.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:p>
    <w:pPr><w:jc w:val="right"/></w:pPr>
    <w:r><w:rPr><w:color w:val="4B5563"/></w:rPr><w:t>Executive Summary Header</w:t></w:r>
  </w:p>
</w:hdr>''',
    );

    addUtf8(
      'word/footer1.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:p>
    <w:pPr><w:jc w:val="center"/></w:pPr>
    <w:r><w:rPr><w:color w:val="6B7280"/></w:rPr><w:t>Confidential Client Copy</w:t></w:r>
  </w:p>
</w:ftr>''',
    );
  }

  addUtf8(
    'word/document.xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
            xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
            xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"
            xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
            xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">
  <w:body>
    <w:p>
      <w:pPr><w:pStyle w:val="Heading1"/><w:jc w:val="center"/></w:pPr>
      <w:r><w:t>Quarter 4 Business Review</w:t></w:r>
    </w:p>
    <w:p>
      <w:pPr><w:pStyle w:val="Heading2"/></w:pPr>
      <w:r><w:t>Inherited Blue Italic Subheading</w:t></w:r>
    </w:p>
    <w:p>
      <w:pPr><w:ind w:left="360"/></w:pPr>
      <w:r><w:t>Normal body paragraph stays unbolded and dark grey, while </w:t></w:r>
      <w:r><w:rPr><w:b/><w:color w:val="B91C1C"/></w:rPr><w:t>bold crimson highlight</w:t></w:r>
      <w:r><w:rPr><w:i/><w:u w:val="single"/><w:highlight w:val="yellow"/></w:rPr><w:t> and italic yellow note</w:t></w:r>
      <w:r><w:t> remain inline.</w:t></w:r>
    </w:p>
    <w:p>
      <w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="10"/></w:numPr></w:pPr>
      <w:r><w:t>First numbered item</w:t></w:r>
    </w:p>
    <w:p>
      <w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="10"/></w:numPr></w:pPr>
      <w:r><w:t>Second numbered item</w:t></w:r>
    </w:p>
    <w:p>
      <w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="20"/></w:numPr></w:pPr>
      <w:r><w:t>Independent bullet item</w:t></w:r>
    </w:p>
    <w:tbl>
      <w:tblPr>
        <w:tblBorders>
          <w:top w:val="single" w:sz="6" w:color="334155"/>
          <w:left w:val="single" w:sz="6" w:color="334155"/>
          <w:bottom w:val="single" w:sz="6" w:color="334155"/>
          <w:right w:val="single" w:sz="6" w:color="334155"/>
          <w:insideH w:val="single" w:sz="4" w:color="CBD5E1"/>
          <w:insideV w:val="single" w:sz="4" w:color="CBD5E1"/>
        </w:tblBorders>
      </w:tblPr>
      <w:tblGrid>
        <w:gridCol w:w="4320"/>
        <w:gridCol w:w="2880"/>
      </w:tblGrid>
      <w:tr>
        <w:trPr><w:tblHeader/></w:trPr>
        <w:tc>
          <w:tcPr><w:shd w:fill="DBEAFE"/></w:tcPr>
          <w:p><w:r><w:rPr><w:b/><w:color w:val="1E3A8A"/></w:rPr><w:t>Department</w:t></w:r></w:p>
        </w:tc>
        <w:tc>
          <w:tcPr><w:shd w:fill="DBEAFE"/></w:tcPr>
          <w:p><w:r><w:rPr><w:b/><w:color w:val="1E3A8A"/></w:rPr><w:t>Revenue</w:t></w:r></w:p>
        </w:tc>
      </w:tr>
      <w:tr>
        <w:tc><w:p><w:r><w:t>Engineering</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:rPr><w:color w:val="7C3AED"/></w:rPr><w:t>120K</w:t></w:r></w:p></w:tc>
      </w:tr>
    </w:tbl>
    <w:tbl>
      <w:tblPr><w:tblStyle w:val="TableNormal"/></w:tblPr>
      <w:tr>
        <w:tc><w:p><w:r><w:t>Borderless layout left</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>Borderless layout right</w:t></w:r></w:p></w:tc>
      </w:tr>
    </w:tbl>
    <w:p>
      <w:r>
        <w:drawing>
          <wp:inline>
            <wp:extent cx="1905000" cy="952500"/>
            <a:graphic><a:graphicData><pic:pic><pic:blipFill><a:blip r:embed="rImg1"/></pic:blipFill></pic:pic></a:graphicData></a:graphic>
          </wp:inline>
        </w:drawing>
      </w:r>
    </w:p>
    <w:p>
      <w:pPr><w:pageBreakBefore/></w:pPr>
      <w:r><w:t>Page Two Opening Paragraph</w:t></w:r>
    </w:p>
    <w:sectPr>
      ${includeHeaderFooter ? '<w:headerReference w:type="default" r:id="rHdr1"/><w:footerReference w:type="default" r:id="rFtr1"/>' : ''}
      <w:pgSz w:w="11906" w:h="16838"/>
      <w:pgMar w:top="1080" w:right="1080" w:bottom="1080" w:left="1440"/>
    </w:sectPr>
  </w:body>
</w:document>''',
  );

  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Widget _wrapWithProviders(Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
      ChangeNotifierProvider<DocumentProvider>(
        create: (_) => DocumentProvider(),
      ),
    ],
    child: MaterialApp(theme: AppTheme.lightTheme, home: child),
  );
}

List<InlineSpan> _collectSpans(InlineSpan root) {
  final out = <InlineSpan>[root];
  if (root is TextSpan && root.children != null) {
    for (final c in root.children!) {
      out.addAll(_collectSpans(c));
    }
  }
  return out;
}

TextSpan? _findSpanContaining(WidgetTester tester, String needle) {
  for (final st in tester.widgetList<SelectableText>(
    find.byType(SelectableText),
  )) {
    final root = st.textSpan;
    if (root != null) {
      for (final span in _collectSpans(root)) {
        if (span is TextSpan && (span.text ?? '').contains(needle)) {
          return span;
        }
      }
    }
  }
  for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
    for (final span in _collectSpans(rt.text)) {
      if (span is TextSpan && (span.text ?? '').contains(needle)) {
        return span;
      }
    }
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDir = await Directory.systemTemp.createTemp('vertex_word_fidelity_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
    ExternalPdfIntentService.instance.resetForTesting();
  });

  tearDown(() async {
    ExternalPdfIntentService.instance.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Real DOCX Import, Style Preservation & Export Roundtrip', () {
    test('preserves styles.xml, theme1.xml colors, lists, tables, images, headers/footers & multi-page breaks', () async {
      final bytes = _buildComplexRealDocx(includeHeaderFooter: true);
      final doc = DocxImportService.importRichDocxBytes(
        bytes,
        fallbackTitle: 'Quarterly_Review',
      );

      // Theme & styles resolution
      final h1 = doc.blocks[0] as DocxParagraphBlock;
      expect(h1.headingLevel, 1);
      expect(h1.hasResolvedHeadingStyle, isTrue);
      expect(h1.runs.first.bold, isFalse); // explicit <w:b w:val="0"/>
      expect(h1.runs.first.textColorHex, '1D4ED8');
      expect(h1.runs.first.fontFamily, 'Georgia');
      expect(h1.runs.first.fontSize, 18.0);
      expect(h1.alignment, DocxAlignment.center);

      final h2 = doc.blocks[1] as DocxParagraphBlock;
      expect(h2.headingLevel, 2);
      expect(h2.runs.first.italic, isTrue);
      expect(h2.runs.first.textColorHex, '1D4ED8'); // inherited from Heading1

      final body = doc.blocks[2] as DocxParagraphBlock;
      expect(body.indentLeftPt, closeTo(18.0, 0.1));
      expect(body.runs[0].bold, isFalse);
      expect(body.runs[0].textColorHex, '1F2937');
      expect(body.runs[1].bold, isTrue);
      expect(body.runs[1].textColorHex, 'B91C1C');
      expect(body.runs[2].italic, isTrue);
      expect(body.runs[2].underline, isTrue);
      expect(body.runs[2].highlightColorHex, 'FEF08A');

      // Separate list counters (numbered vs bullet)
      final list1 = doc.blocks[3] as DocxParagraphBlock;
      final list2 = doc.blocks[4] as DocxParagraphBlock;
      final bullet = doc.blocks[5] as DocxParagraphBlock;
      expect(list1.listType, DocxListType.numbered);
      expect(list1.numId, '10');
      expect(list2.listType, DocxListType.numbered);
      expect(bullet.listType, DocxListType.bullet);
      expect(bullet.numId, '20');

      // Bordered table with gridCol widths, shading & header row + borderless TableNormal
      final borderedTable = doc.blocks[6] as DocxTableBlock;
      expect(borderedTable.showBorders, isTrue);
      expect(borderedTable.columnWidthsPt, [216.0, 144.0]);
      expect(borderedTable.rows[0][0].isHeader, isTrue);
      expect(borderedTable.rows[0][0].backgroundColorHex, 'DBEAFE');
      expect(
        borderedTable.rows[1][1].paragraphs.first.runs.first.textColorHex,
        '7C3AED',
      );

      final borderlessTable = doc.blocks[7] as DocxTableBlock;
      expect(borderlessTable.showBorders, isFalse);
      expect(borderlessTable.rows[0][0].isHeader, isFalse);

      // Image
      final image = doc.blocks[8] as DocxImageBlock;
      expect(image.imageBytes, isNotEmpty);
      expect(image.widthPt, closeTo(150.0, 0.1));
      expect(image.heightPt, closeTo(75.0, 0.1));

      // Multi-page break
      final p2 = doc.blocks[9] as DocxParagraphBlock;
      expect(p2.pageBreakBefore, isTrue);
      final pages = WordDocumentCanvas.paginateBlocks(doc);
      expect(pages.length, 2);

      // Header & footer resolved from sectPr
      expect(doc.headerText, 'Executive Summary Header');
      expect(doc.headerAlignment, DocxAlignment.right);
      expect(doc.footerText, 'Confidential Client Copy');
      expect(doc.footerAlignment, DocxAlignment.center);
      expect(doc.showPageNumbers, isFalse);

      // Export -> re-import roundtrip preservation
      final exportedPath = '${tempDir.path}/roundtrip.docx';
      final exportedFile = await DocxExportService.exportRichDocx(
        document: doc,
        filePath: exportedPath,
      );
      final reimported = await DocxImportService.importRichDocxFile(
        exportedFile,
      );
      final reH1 = reimported.blocks[0] as DocxParagraphBlock;
      expect(reH1.runs.first.bold, isFalse);
      expect(reH1.runs.first.textColorHex, '1D4ED8');
      final reBordered = reimported.blocks[6] as DocxTableBlock;
      expect(reBordered.showBorders, isTrue);
      expect(reBordered.rows[0][0].backgroundColorHex, 'DBEAFE');
      final reBorderless = reimported.blocks[7] as DocxTableBlock;
      expect(reBorderless.showBorders, isFalse);
      expect(reimported.headerText, 'Executive Summary Header');
      expect(reimported.footerText, 'Confidential Client Copy');
    });
  });

  group('Word Viewer Rendering Fidelity & Zoom Controls', () {
    testWidgets(
      'renders normal text without fake green/bold, preserves heading colors, tables without green row-0, no phantom footers, and zooms smoothly',
      (tester) async {
        final docxFile = File('${tempDir.path}/Client_Proposal.docx');
        await tester.runAsync(
          () async => docxFile.writeAsBytes(
            _buildComplexRealDocx(includeHeaderFooter: false),
          ),
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            WordEditorScreen(
              initialFile: docxFile,
              originalFileName: 'Client_Proposal.docx',
              initialMode: WordEditorMode.reading,
            ),
          ),
        );

        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pumpAndSettle();

        // Toolbar displays clean original filename, Edit, Share, More
        expect(find.text('Client_Proposal.docx'), findsWidgets);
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

        // No phantom "Page 1 of 2" footer when DOCX defines no footer
        expect(find.textContaining('Page 1 of'), findsNothing);

        // Heading 1 respects explicit non-bold blue (#1D4ED8), NOT green
        final h1Span = _findSpanContaining(tester, 'Quarter 4 Business Review');
        expect(h1Span, isNotNull);
        expect(h1Span!.style?.color, const Color(0xFF1D4ED8));
        expect(h1Span.style?.fontWeight, FontWeight.normal);

        // Normal body text is NEVER forced bold or green
        final bodySpan = _findSpanContaining(tester, 'Normal body paragraph');
        expect(bodySpan, isNotNull);
        expect(bodySpan!.style?.fontWeight, FontWeight.normal);
        expect(bodySpan.style?.color, isNot(AppColors.primary));
        expect(bodySpan.style?.color, isNot(const Color(0xFF003B20)));

        // Inline styled crimson bold & yellow highlight italic spans
        final crimsonSpan = _findSpanContaining(
          tester,
          'bold crimson highlight',
        );
        expect(crimsonSpan?.style?.fontWeight, FontWeight.bold);
        expect(crimsonSpan?.style?.color, const Color(0xFFB91C1C));

        final yellowSpan = _findSpanContaining(tester, 'italic yellow note');
        expect(yellowSpan?.style?.fontStyle, FontStyle.italic);
        expect(yellowSpan?.style?.backgroundColor, const Color(0xFFFEF08A));

        // Embedded image rendered
        expect(find.byType(Image), findsOneWidget);

        // List markers separated: 1. , 2. , •
        expect(find.text('1. '), findsOneWidget);
        expect(find.text('2. '), findsOneWidget);
        final list1Widget = tester.widget<Text>(find.text('1. '));
        expect(list1Widget.style?.color, isNot(AppColors.primary));
        expect(list1Widget.style?.color, isNot(const Color(0xFF003B20)));

        // Table cell colors preserved (no hardcoded green #EDF3EF row 0)
        final deptSpan = _findSpanContaining(tester, 'Department');
        expect(deptSpan?.style?.color, const Color(0xFF1E3A8A));
        expect(deptSpan?.style?.fontWeight, FontWeight.bold);
        final revSpan = _findSpanContaining(tester, '120K');
        expect(revSpan?.style?.color, const Color(0xFF7C3AED));

        // Zoom In & Reset work cleanly
        expect(find.text('100%'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('word_reading_zoom_in_btn')),
        );
        await tester.pump();
        expect(find.text('115%'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('word_reading_zoom_reset_btn')),
        );
        await tester.pump();
        expect(find.text('100%'), findsOneWidget);

        // Multi-page Page 2 content present
        expect(
          find.textContaining('Page Two Opening Paragraph'),
          findsOneWidget,
        );
      },
    );
  });

  group('External WhatsApp DOCX Intent Integration', () {
    testWidgets(
      'opens WhatsApp DOCX inside MultiPdfViewerScreen using unified WordEditorScreen with clean filename and original formatting',
      (tester) async {
        final cacheDir = Directory('${tempDir.path}/external_pdfs');
        await tester.runAsync(() => cacheDir.create(recursive: true));
        final cachedExternalDocx = File(
          '${cacheDir.path}/1733999000000_ext1_Internship_Agreement.docx',
        );
        await tester.runAsync(
          () async => cachedExternalDocx.writeAsBytes(
            _buildComplexRealDocx(includeHeaderFooter: true),
          ),
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>(
                create: (_) => AuthProvider(),
              ),
              ChangeNotifierProvider<DocumentProvider>(
                create: (_) => DocumentProvider(),
              ),
            ],
            child: MaterialApp(
              navigatorKey: ExternalPdfIntentService.navigatorKey,
              home: const Scaffold(body: SizedBox.shrink()),
            ),
          ),
        );
        await tester.pump();
        ExternalPdfIntentService.instance.markNavigationReady();

        await tester.runAsync(
          () => ExternalPdfIntentService.instance.handleIncomingPayload({
            'filePath': cachedExternalDocx.path,
            'fileName': 'Internship Agreement.docx',
            'mimeType': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            'fileSizeBytes': cachedExternalDocx.lengthSync(),
            'sourceAction': 'android.intent.action.VIEW',
            'sourceUri': 'content://com.whatsapp.provider.media/item/42',
            'eventId': 'wa_docx_42',
          }),
        );

        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pumpAndSettle();

        // Unified MultiPdfViewerScreen -> WordEditorScreen (no legacy WordPreviewScreen)
        expect(find.byType(MultiPdfViewerScreen), findsOneWidget);
        expect(find.byType(WordEditorScreen), findsOneWidget);
        expect(find.text('Save to Vertex Docs'), findsOneWidget);
        expect(find.text('Internship Agreement.docx'), findsWidgets);

        // Preserves actual header & footer across both rendered pages
        expect(find.text('Executive Summary Header'), findsNWidgets(2));
        expect(find.text('Confidential Client Copy'), findsNWidgets(2));
      },
    );

    testWidgets(
      'edits in Editing Mode, saves genuine .docx, and preserves OOXML formatting on reopen',
      (tester) async {
        final docxFile = File('${tempDir.path}/Editable_Report.docx');
        await tester.runAsync(
          () async => docxFile.writeAsBytes(
            _buildComplexRealDocx(includeHeaderFooter: true),
          ),
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            WordEditorScreen(
              initialFile: docxFile,
              originalFileName: 'Editable_Report.docx',
              initialMode: WordEditorMode.reading,
            ),
          ),
        );
        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pumpAndSettle();

        // Enter Editing Mode from toolbar
        await tester.tap(
          find.byKey(const ValueKey('word_editor_enter_edit_btn')),
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(
          find.byKey(const ValueKey('word_ribbon_tab_home')),
          findsOneWidget,
        );

        // Modify the Heading 1 paragraph text field cleanly
        final firstField = find.byType(TextField).first;
        await tester.enterText(firstField, 'Updated Quarter 4 Summary');
        await tester.pump(const Duration(milliseconds: 100));

        // Save to .docx via toolbar Save button
        await tester.tap(find.text('Save'));
        for (int i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }

        // Re-read saved .docx bytes from disk and verify genuine OOXML formatting survived
        final reloaded = await tester.runAsync(
          () => DocxImportService.importRichDocxFile(docxFile),
        );
        expect(reloaded, isNotNull);
        final savedHeading = reloaded!.blocks.first as DocxParagraphBlock;
        expect(savedHeading.plainText, 'Updated Quarter 4 Summary');
        expect(savedHeading.runs.first.textColorHex, '1D4ED8');
        expect(savedHeading.runs.first.bold, isFalse);
        expect(reloaded.headerText, 'Executive Summary Header');
        expect(reloaded.footerText, 'Confidential Client Copy');
      },
    );

    testWidgets(
      'supports double-tap, pinch-to-zoom, Fit Width/Page, and Full-Screen viewing in Reading Mode',
      (tester) async {
        tester.view.physicalSize = const Size(400, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final docxFile = File('${tempDir.path}/EOD_Zoom_Test.docx');
        await tester.runAsync(
          () async => docxFile.writeAsBytes(
            _buildComplexRealDocx(includeHeaderFooter: true),
          ),
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            WordEditorScreen(
              initialFile: docxFile,
              originalFileName: 'EOD_Report.docx',
              initialMode: WordEditorMode.reading,
            ),
          ),
        );
        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pumpAndSettle();

        expect(find.text('100%'), findsOneWidget);

        // Fit Page & Fit Width controls work
        await tester.tap(
          find.byKey(const ValueKey('word_reading_fit_page_btn')),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('word_reading_fit_width_btn')),
        );
        await tester.pump();
        expect(find.text('100%'), findsOneWidget);

        // Double-tap zooms in to 200%, second double-tap returns to 100%
        final canvasCenter = tester.getCenter(find.byType(WordDocumentCanvas));
        await tester.tapAt(canvasCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(canvasCenter);
        await tester.pumpAndSettle();
        expect(find.text('200%'), findsOneWidget);

        await tester.tapAt(canvasCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(canvasCenter);
        await tester.pumpAndSettle();
        expect(find.text('100%'), findsOneWidget);

        // Two-finger pinch-to-zoom scales document cleanly
        final p1 = TestPointer(1);
        final p2 = TestPointer(2);
        await tester.sendEventToBinding(
          p1.down(canvasCenter + const Offset(-20, 0)),
        );
        await tester.sendEventToBinding(
          p2.down(canvasCenter + const Offset(20, 0)),
        );
        await tester.sendEventToBinding(
          p1.move(canvasCenter + const Offset(-60, 0)),
        );
        await tester.sendEventToBinding(
          p2.move(canvasCenter + const Offset(60, 0)),
        );
        await tester.sendEventToBinding(p1.up());
        await tester.sendEventToBinding(p2.up());
        await tester.pump();
        expect(find.text('100%'), findsNothing);

        // Reset back to 100%
        await tester.tap(
          find.byKey(const ValueKey('word_reading_zoom_reset_btn')),
        );
        await tester.pump();
        expect(find.text('100%'), findsOneWidget);

        // Full-Screen hides header bar and provides Exit Full Screen pill
        await tester.tap(
          find.byKey(const ValueKey('word_reading_fullscreen_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('word_exit_fullscreen_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('word_editor_enter_edit_btn')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey('word_exit_fullscreen_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('word_editor_enter_edit_btn')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'editing mode removes unwanted rounded TextField outlines under AppTheme, supports table edits + undo/redo, and persists changes across reopen',
      (tester) async {
        final eodFile = File('${tempDir.path}/EOD_Engineering_Report.docx');
        await tester.runAsync(
          () async => eodFile.writeAsBytes(
            _buildComplexRealDocx(includeHeaderFooter: true),
          ),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        await tester.pumpWidget(
          _wrapWithProviders(
            WordEditorScreen(
              key: UniqueKey(),
              initialFile: eodFile,
              originalFileName: 'EOD_Engineering_Report.docx',
              initialMode: WordEditorMode.reading,
            ),
          ),
        );
        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pumpAndSettle();

        // Enter Editing Mode
        await tester.tap(
          find.byKey(const ValueKey('word_editor_enter_edit_btn')),
        );
        await tester.pumpAndSettle();

        // Verify ALL document TextFields inside WordDocumentCanvas have NO rounded outlines
        final canvasFields = tester.widgetList<TextField>(
          find.descendant(
            of: find.byType(WordDocumentCanvas),
            matching: find.byType(TextField),
          ),
        );
        expect(canvasFields, isNotEmpty);
        for (final tf in canvasFields) {
          expect(tf.decoration?.filled, isFalse);
          expect(tf.decoration?.border, InputBorder.none);
          expect(tf.decoration?.enabledBorder, InputBorder.none);
          expect(tf.decoration?.focusedBorder, InputBorder.none);
        }

        // Edit a table cell ("Engineering" -> "Platform") then Undo & Redo
        final deptDataCell = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.key is ValueKey<String> &&
              (w.key as ValueKey<String>).value.startsWith('cell_') &&
              w.controller?.text == 'Engineering',
        );
        expect(deptDataCell, findsOneWidget);
        await tester.enterText(deptDataCell, 'Platform Team');
        await tester.pump();
        expect(find.text('Platform Team'), findsOneWidget);

        // Undo table cell edit -> reverts back to Engineering
        await tester.tap(find.byTooltip('Undo'));
        await tester.pump();
        expect(find.text('Engineering'), findsOneWidget);
        expect(find.text('Platform Team'), findsNothing);

        // Redo table cell edit -> restores Platform Team
        await tester.tap(find.byTooltip('Redo'));
        await tester.pump();
        expect(find.text('Platform Team'), findsOneWidget);

        // Save, unmount, and reopen in fresh WordEditorScreen
        await tester.tap(find.text('Save'));
        for (int i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        await tester.pumpWidget(
          _wrapWithProviders(
            WordEditorScreen(
              key: UniqueKey(),
              initialFile: eodFile,
              originalFileName: 'EOD_Engineering_Report.docx',
              initialMode: WordEditorMode.reading,
            ),
          ),
        );
        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pumpAndSettle();

        expect(_findSpanContaining(tester, 'Platform Team'), isNotNull);
        expect(
          _findSpanContaining(
            tester,
            'Quarter 4 Business Review',
          )?.style?.color,
          const Color(0xFF1D4ED8),
        );
        expect(find.text('Executive Summary Header'), findsNWidgets(2));
      },
    );
  });
}
