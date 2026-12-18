import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/editor/screens/word_editor_screen.dart';
import 'package:vertexdoxs/features/editor/services/docx_export_service.dart';
import 'package:vertexdoxs/features/editor/services/pdf_export_service.dart';
import 'package:vertexdoxs/features/editor/widgets/editor_header_bar.dart';
import 'package:vertexdoxs/features/editor/widgets/editor_tab_panel_bar.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/pdf_page_thumbnails_sheet.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/pdf_search_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DocxExportService Tests', () {
    test('Generates valid OpenXML DOCX archive with styling and tables', () async {
      final tempDir = await Directory.systemTemp.createTemp('docx_test');
      final targetFile = File('${tempDir.path}/test_export.docx');

      final tableData = [
        ['Header 1', 'Header 2'],
        ['Row 1 Col 1', 'Row 1 Col 2'],
      ];

      await DocxExportService.exportDocx(
        targetFile: targetFile,
        title: 'Executive Summary',
        content: 'This is a high-priority enterprise document generated inside JM Doxs.',
        author: 'Lead Architect',
        fontSize: 14.0,
        isBold: true,
        isItalic: false,
        alignment: 'center',
        tableData: tableData,
      );

      expect(await targetFile.exists(), isTrue);
      final bytes = await targetFile.readAsBytes();
      expect(bytes.isNotEmpty, isTrue);

      // Verify ZIP archive contents
      final archive = ZipDecoder().decodeBytes(bytes);
      final fileNames = archive.files.map((f) => f.name).toList();
      expect(fileNames, contains('[Content_Types].xml'));
      expect(fileNames, contains('_rels/.rels'));
      expect(fileNames, contains('word/document.xml'));

      final docXmlFile = archive.findFile('word/document.xml');
      expect(docXmlFile, isNotNull);
      final docXml = utf8.decode(docXmlFile!.content as List<int>);
      expect(docXml, contains('Executive Summary'));
      expect(docXml, contains('high-priority enterprise document'));
      expect(docXml, contains('Header 1'));
      expect(docXml, contains('Row 1 Col 1'));

      await tempDir.delete(recursive: true);
    });
  });

  group('PdfExportService Tests', () {
    test('Exports styled PDF with headers, footers, watermarks, and tables', () async {
      final tableData = [
        ['Quarter', 'Revenue'],
        ['Q1', '\$100,000'],
      ];

      final file = await PdfExportService.generatePdfFromText(
        title: 'Financial Q1 Report',
        content: 'Confidential corporate financial disclosure statement.',
        fontSize: 12.0,
        alignment: 'left',
        watermarkText: 'CONFIDENTIAL',
        headerText: 'JM Vertex Corporation',
        footerText: 'Page 1 of 1',
        tableData: tableData,
      );

      expect(await file.exists(), isTrue);
      final bytes = await file.readAsBytes();
      expect(bytes.length, greaterThan(100));

      // Verify valid PDF header
      final header = String.fromCharCodes(bytes.sublist(0, 4));
      expect(header, equals('%PDF'));

      final doc = sf.PdfDocument(inputBytes: bytes);
      expect(doc.pages.count, greaterThanOrEqualTo(1));
      doc.dispose();
    });
  });

  group('PDF Stream Sanitization & Redaction Tests', () {
    test('purgeTextFromPdfBytes permanently scrubs targeted sensitive query', () {
      final original = 'SensitiveSecretKey12345OtherDataHere';
      final rawBytes = Uint8List.fromList(utf8.encode(original));

      final purged = LocalPdfService.purgeTextFromPdfBytes(rawBytes, 'SensitiveSecretKey12345');
      final purgedStr = utf8.decode(purged);

      expect(purgedStr.contains('SensitiveSecretKey12345'), isFalse);
      expect(purgedStr.contains('OtherDataHere'), isTrue);
    });
  });

  group('Editor UI Widgets Tests', () {
    testWidgets('EditorHeaderBar renders title, save badges, and triggers callbacks', (tester) async {
      bool undoTapped = false;
      bool saveTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: EditorHeaderBar(
              title: 'Project Roadmap',
              onTitleChanged: (_) {},
              saveStatus: EditorSaveStatus.saved,
              canUndo: true,
              canRedo: false,
              onUndo: () => undoTapped = true,
              onRedo: () {},
              onSave: () => saveTapped = true,
              onBackPressed: () {},
            ),
            body: const SizedBox(),
          ),
        ),
      );

      expect(find.text('Project Roadmap'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

      await tester.tap(find.byTooltip('Undo'));
      expect(undoTapped, isTrue);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      expect(saveTapped, isTrue);
    });

    testWidgets('EditorTabPanelBar renders standard panels and switches tabs', (tester) async {
      EditorTab currentTab = EditorTab.home;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (ctx, setState) => EditorTabPanelBar(
                activeTab: currentTab,
                onTabSelected: (t) => setState(() => currentTab = t),
                isPdfMode: true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Format'), findsOneWidget);
      expect(find.text('Insert'), findsOneWidget);

      await tester.tap(find.text('Format'));
      await tester.pumpAndSettle();
      expect(currentTab, equals(EditorTab.format));
    });

    testWidgets('PdfSearchBar handles query input, navigation, and dismissal', (tester) async {
      final controller = TextEditingController(text: 'invoice');
      bool prevTapped = false;
      bool nextTapped = false;
      bool closed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PdfSearchBar(
              controller: controller,
              totalMatches: 5,
              currentMatchIndex: 1,
              onQueryChanged: (_) {},
              onPreviousMatch: () => prevTapped = true,
              onNextMatch: () => nextTapped = true,
              onClose: () => closed = true,
            ),
          ),
        ),
      );

      expect(find.text('2 of 5'), findsOneWidget);

      await tester.tap(find.byTooltip('Next match'));
      expect(nextTapped, isTrue);

      await tester.tap(find.byTooltip('Previous match'));
      expect(prevTapped, isTrue);

      await tester.tap(find.byTooltip('Close search'));
      expect(closed, isTrue);
    });

    testWidgets('PdfPageThumbnailsSheet displays page items and operations', (tester) async {
      tester.view.physicalSize = const Size(1000, 1000);
      addTearDown(tester.view.resetPhysicalSize);

      bool page2Selected = false;
      bool rotateTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              width: 800,
              child: PdfPageThumbnailsSheet(
                totalPages: 3,
                currentPage: 1,
                rasterCache: const {},
                pageRotations: const {},
                onPageSelected: (p) => page2Selected = (p == 2),
                onRotatePage: (_) => rotateTapped = true,
                onDeletePage: (_) {},
                onDuplicatePage: (_) {},
                onAddPage: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Page Manager (3 Pages)'), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(find.text('Page 3'), findsOneWidget);

      await tester.tap(find.text('Page 2'));
      expect(page2Selected, isTrue);

      await tester.tap(find.byIcon(Icons.rotate_right_rounded).first);
      expect(rotateTapped, isTrue);
    });
  });

  group('Full Screens Smoke Tests', () {
    testWidgets('WordEditorScreen builds with A4 canvas, header, and 8 tool tabs', (tester) async {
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

      await tester.pump();

      expect(find.text('Untitled Document'), findsWidgets);
      expect(find.widgetWithText(EditorHeaderBar, 'Untitled Document'), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Insert'), findsOneWidget);
      expect(find.text('Layout'), findsOneWidget);
      expect(find.text('Review'), findsOneWidget);
      expect(find.text('View'), findsOneWidget);
      expect(find.byType(WordEditorScreen), findsOneWidget);
    });

    testWidgets('EditPdfScreen builds with picker hero card when initial file is null', (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: const MaterialApp(
            home: EditPdfScreen(),
          ),
        ),
      );

      await tester.pump();

      expect(find.text('JM Doxs In-App PDF Editor'), findsOneWidget);
      expect(find.text('Select PDF Document'), findsOneWidget);
      expect(find.byType(EditPdfScreen), findsOneWidget);
    });
  });
}
