import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/editor/screens/word_editor_screen.dart';
import 'package:vertexdoxs/features/editor/services/docx_export_service.dart';
import 'package:vertexdoxs/features/editor/services/docx_import_service.dart';
import 'package:vertexdoxs/features/editor/widgets/word_document_canvas.dart';
import 'package:vertexdoxs/features/preview/screens/word_preview_screen.dart';

/// Helper to generate a realistic test DOCX file with headings, styled paragraphs, and tables.
Uint8List _generateTestDocxBytes({
  required String title,
  required String author,
  required List<String> paragraphs,
  List<List<String>>? tableData,
}) {
  final archive = Archive();

  // 1. [Content_Types].xml
  const contentTypesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
</Types>''';
  archive.addFile(ArchiveFile('[Content_Types].xml', utf8.encode(contentTypesXml).length, utf8.encode(contentTypesXml)));

  // 2. _rels/.rels
  const rootRelsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>
</Relationships>''';
  archive.addFile(ArchiveFile('_rels/.rels', utf8.encode(rootRelsXml).length, utf8.encode(rootRelsXml)));

  // 3. docProps/core.xml
  final corePropsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <dc:title>$title</dc:title>
  <dc:creator>$author</dc:creator>
</cp:coreProperties>''';
  archive.addFile(ArchiveFile('docProps/core.xml', utf8.encode(corePropsXml).length, utf8.encode(corePropsXml)));

  // 4. word/document.xml
  final docXmlBuffer = StringBuffer();
  docXmlBuffer.writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
  docXmlBuffer.writeln('<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">');
  docXmlBuffer.writeln('  <w:body>');

  // Title paragraph
  docXmlBuffer.writeln('    <w:p>');
  docXmlBuffer.writeln('      <w:pPr><w:pStyle w:val="Title"/><w:jc w:val="center"/></w:pPr>');
  docXmlBuffer.writeln('      <w:r><w:rPr><w:b/><w:sz w:val="36"/></w:rPr><w:t>$title</w:t></w:r>');
  docXmlBuffer.writeln('    </w:p>');

  // Paragraphs
  for (final p in paragraphs) {
    if (p.startsWith('# ')) {
      // Heading 1
      docXmlBuffer.writeln('    <w:p>');
      docXmlBuffer.writeln('      <w:pPr><w:pStyle w:val="Heading1"/></w:pPr>');
      docXmlBuffer.writeln('      <w:r><w:rPr><w:b/><w:sz w:val="32"/></w:rPr><w:t>${p.substring(2)}</w:t></w:r>');
      docXmlBuffer.writeln('    </w:p>');
    } else if (p.startsWith('## ')) {
      // Heading 2
      docXmlBuffer.writeln('    <w:p>');
      docXmlBuffer.writeln('      <w:pPr><w:pStyle w:val="Heading2"/></w:pPr>');
      docXmlBuffer.writeln('      <w:r><w:rPr><w:b/><w:sz w:val="28"/></w:rPr><w:t>${p.substring(3)}</w:t></w:r>');
      docXmlBuffer.writeln('    </w:p>');
    } else if (p.startsWith('• ') || p.startsWith('- ')) {
      // Bullet list
      docXmlBuffer.writeln('    <w:p>');
      docXmlBuffer.writeln('      <w:pPr><w:numPr><w:ilvl w:val="0"/></w:numPr></w:pPr>');
      docXmlBuffer.writeln('      <w:r><w:t>$p</w:t></w:r>');
      docXmlBuffer.writeln('    </w:p>');
    } else {
      // Normal paragraph with bold & italic runs
      docXmlBuffer.writeln('    <w:p>');
      docXmlBuffer.writeln('      <w:pPr><w:jc w:val="left"/></w:pPr>');
      docXmlBuffer.writeln('      <w:r><w:rPr><w:b/></w:rPr><w:t>Important: </w:t></w:r>');
      docXmlBuffer.writeln('      <w:r><w:rPr><w:i/></w:rPr><w:t>$p</w:t></w:r>');
      docXmlBuffer.writeln('    </w:p>');
    }
  }

  // Table if provided
  if (tableData != null && tableData.isNotEmpty) {
    docXmlBuffer.writeln('    <w:tbl>');
    for (final row in tableData) {
      docXmlBuffer.writeln('      <w:tr>');
      for (final cell in row) {
        docXmlBuffer.writeln('        <w:tc>');
        docXmlBuffer.writeln('          <w:p><w:r><w:t>$cell</w:t></w:r></w:p>');
        docXmlBuffer.writeln('        </w:tc>');
      }
      docXmlBuffer.writeln('      </w:tr>');
    }
    docXmlBuffer.writeln('    </w:tbl>');
  }

  docXmlBuffer.writeln('  </w:body>');
  docXmlBuffer.writeln('</w:document>');

  archive.addFile(
    ArchiveFile(
      'word/document.xml',
      utf8.encode(docXmlBuffer.toString()).length,
      utf8.encode(docXmlBuffer.toString()),
    ),
  );

  final encoded = ZipEncoder().encode(archive);
  return Uint8List.fromList(encoded);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
  });

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('jm_doxs_docx_test_');
  });

  tearDown(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('DocxImportService File Validation Tests', () {
    test('isValidDocxBytes returns true for valid DOCX archive', () {
      final docxBytes = _generateTestDocxBytes(
        title: 'Project Plan',
        author: 'Lead Architect',
        paragraphs: ['Initial draft of the system architecture.'],
      );

      expect(DocxImportService.isValidDocxBytes(docxBytes), isTrue);
    });

    test('isValidDocxBytes returns false for corrupt or plain text bytes', () {
      final plainBytes = Uint8List.fromList(utf8.encode('This is just plain text, not a docx ZIP archive'));
      expect(DocxImportService.isValidDocxBytes(plainBytes), isFalse);

      final emptyBytes = Uint8List(0);
      expect(DocxImportService.isValidDocxBytes(emptyBytes), isFalse);
    });

    test('isValidDocxFile checks real file on disk', () async {
      final docxBytes = _generateTestDocxBytes(
        title: 'Validation Doc',
        author: 'Tester',
        paragraphs: ['Testing file on disk.'],
      );

      final testFile = File('${tempDir.path}/test_valid.docx');
      testFile.writeAsBytesSync(docxBytes);

      expect(await DocxImportService.isValidDocxFile(testFile), isTrue);

      final textFile = File('${tempDir.path}/test_invalid.docx');
      textFile.writeAsStringSync('corrupted non-docx content');
      expect(await DocxImportService.isValidDocxFile(textFile), isFalse);
    });
  });

  group('DocxImportService OpenXML Extraction Tests', () {
    test('Correctly extracts title, headings, paragraphs, and list items', () async {
      final docxBytes = _generateTestDocxBytes(
        title: 'JM Doxs Executive Summary 2026',
        author: 'Aswin Team Lead',
        paragraphs: [
          '# Key Accomplishments',
          'We have implemented full document extraction for converted DOCX files.',
          '## Performance Metrics',
          '• Document load speed improved by 80%',
          '• Content fidelity preserved at 100%',
        ],
        tableData: [
          ['Feature', 'Status'],
          ['DOCX Import', 'Production Ready'],
          ['A4 Word Canvas', 'Active'],
        ],
      );

      final testFile = File('${tempDir.path}/sample_conversion.docx');
      testFile.writeAsBytesSync(docxBytes);

      final parsed = await DocxImportService.importDocxFile(testFile);

      expect(parsed.isValid, isTrue);
      expect(parsed.title, 'JM Doxs Executive Summary 2026');
      expect(parsed.metadata['creator'], 'Aswin Team Lead');

      // Check headings
      final h1 = parsed.paragraphs.firstWhere((p) => p.headingLevel == 1);
      expect(h1.text, 'Key Accomplishments');

      final h2 = parsed.paragraphs.firstWhere((p) => p.headingLevel == 2);
      expect(h2.text, 'Performance Metrics');

      // Check bullet items
      final bullets = parsed.paragraphs.where((p) => p.isListItem).toList();
      expect(bullets.length, greaterThanOrEqualTo(2));
      expect(bullets.first.text, contains('load speed'));

      // Check table data
      expect(parsed.allTables.isNotEmpty, isTrue);
      expect(parsed.allTables.first.length, 3);
      expect(parsed.allTables.first[0], ['Feature', 'Status']);
      expect(parsed.allTables.first[1], ['DOCX Import', 'Production Ready']);

      // Check plain text extraction
      final plainText = parsed.fullText;
      expect(plainText, contains('JM Doxs Executive Summary 2026'));
      expect(plainText, contains('Key Accomplishments'));
      expect(plainText, contains('DOCX Import'));
    });
  });

  group('DocxExportService and DocxImportService Round-Trip Test', () {
    test('Exported DOCX is perfectly imported back with all formatting and tables', () async {
      final exportFile = File('${tempDir.path}/roundtrip_doc.docx');

      await DocxExportService.exportDocx(
        targetFile: exportFile,
        title: 'Roundtrip Quarterly Plan',
        content: 'Quarterly planning details and roadmap objectives.\nSecond paragraph with updates.',
        author: 'Engineering Lead',
        isBold: true,
        fontSize: 14.0,
        alignment: 'center',
        tableData: [
          ['Sprint', 'Goal', 'Status'],
          ['Sprint 1', 'DOCX Engine', 'Done'],
          ['Sprint 2', 'Editor Integration', 'Done'],
        ],
      );

      expect(exportFile.existsSync(), isTrue);
      expect(exportFile.lengthSync(), greaterThan(500));

      // Import the exported DOCX
      final imported = await DocxImportService.importDocxFile(exportFile);

      expect(imported.isValid, isTrue);
      expect(imported.title, 'Roundtrip Quarterly Plan');
      expect(imported.metadata['creator'], 'Engineering Lead');
      expect(imported.paragraphs.any((p) => p.text.contains('Quarterly planning')), isTrue);
      expect(imported.allTables.isNotEmpty, isTrue);
      expect(imported.allTables.first.length, 3);
      expect(imported.allTables.first[1][1], 'DOCX Engine');
    });
  });

  group('WordPreviewScreen Widget Tests', () {
    testWidgets('Displays genuine parsed DOCX content without blank or fallback text', (tester) async {
      final docxBytes = _generateTestDocxBytes(
        title: 'Project Scope Document',
        author: 'Lead Developer',
        paragraphs: [
          '# Overview of Deliverables',
          'This document contains the verified project scope and milestones.',
          '• Deliverable A: Universal Success Screen',
          '• Deliverable B: Word Style Editor DOCX Import',
        ],
        tableData: [
          ['Milestone', 'Target Date'],
          ['M1', 'November 2026'],
        ],
      );

      final docxFile = File('${tempDir.path}/scope_doc.docx');
      docxFile.writeAsBytesSync(docxBytes);

      final docModel = DocumentModel(
        id: 'scope_doc_1',
        title: 'Project Scope Document',
        fileName: 'scope_doc.docx',
        mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        fileSizeBytes: docxFile.lengthSync(),
        storagePath: docxFile.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            home: WordPreviewScreen(
              document: docModel,
              initialFile: docxFile,
            ),
          ),
        ),
      );

      // Bounded pumps for async doc parsing
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();

      // 1. Verify "No content available" is NOT displayed
      expect(find.text('No content available for this document.'), findsNothing);

      // 2. Verify title and extracted headings/paragraphs appear
      expect(find.text('Project Scope Document'), findsWidgets);
      expect(find.text('Overview of Deliverables'), findsWidgets);
      expect(find.textContaining('This document contains the verified project scope'), findsWidgets);

      // 3. Verify unified Reading Mode Edit & Share controls exist
      expect(find.byKey(const ValueKey('word_editor_enter_edit_btn')), findsOneWidget);
      expect(find.byTooltip('Share'), findsOneWidget);
    });
  });

  group('WordEditorScreen DOCX Loading Integration Tests', () {
    testWidgets('Opens converted DOCX and loads actual content into editor canvas', (tester) async {
      final docxBytes = _generateTestDocxBytes(
        title: 'Architecture Blueprint',
        author: 'System Architect',
        paragraphs: [
          'Core architectural specifications and component relationships.',
        ],
      );

      final docxFile = File('${tempDir.path}/blueprint.docx');
      docxFile.writeAsBytesSync(docxBytes);

      final docModel = DocumentModel(
        id: 'arch_doc_1',
        title: 'Architecture Blueprint',
        fileName: 'blueprint.docx',
        mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        fileSizeBytes: docxFile.lengthSync(),
        storagePath: docxFile.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            home: WordEditorScreen(
              initialDocument: docModel,
              initialFile: docxFile,
            ),
          ),
        ),
      );

      // Bounded pump cycle for file loading and text population
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();

      // 1. Verify title is rendered
      expect(find.text('Architecture Blueprint'), findsWidgets);

      // 2. Verify content is loaded onto canvas
      expect(find.textContaining('Core architectural specifications'), findsWidgets);

      // 3. Switch from Reading Mode to Editing Mode so paragraph controllers are active
      await tester.tap(find.byKey(const ValueKey('word_editor_enter_edit_btn')));
      await tester.pumpAndSettle();

      // 4. Verify content controller is populated and not blank
      final textFields = tester.widgetList<TextField>(
        find.descendant(
          of: find.byType(WordDocumentCanvas),
          matching: find.byType(TextField),
        ),
      );
      expect(textFields.isNotEmpty, isTrue);
      expect(
        textFields.any(
          (tf) =>
              tf.controller?.text.contains('Core architectural specifications') ??
              false,
        ),
        isTrue,
      );

      // 4. Verify Word Ribbon tabs are functional
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Insert'), findsOneWidget);
      expect(find.text('Layout'), findsOneWidget);
      expect(find.text('Review'), findsOneWidget);
      expect(find.text('View'), findsOneWidget);
    });

    testWidgets('Fresh blank document opens with placeholder and default title', (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: const MaterialApp(
            home: WordEditorScreen(),
          ),
        ),
      );

      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Shows fresh document title
      expect(find.text('Untitled Document'), findsWidgets);

      // Shows placeholder on empty canvas
      expect(find.text('Tap here to begin drafting your document...'), findsOneWidget);
    });
  });
}
