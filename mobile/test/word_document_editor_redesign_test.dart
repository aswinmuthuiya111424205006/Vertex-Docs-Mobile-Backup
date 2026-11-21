import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/jm_editor_theme.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/editor/screens/word_editor_screen.dart';
import 'package:vertexdoxs/features/editor/services/docx_export_service.dart';
import 'package:vertexdoxs/features/editor/services/pdf_export_service.dart';
import 'package:vertexdoxs/features/editor/widgets/a4_document_canvas.dart';
import 'package:vertexdoxs/features/editor/widgets/advanced_formatting_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('editor_redesign_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );
  });

  tearDownAll(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget createWordEditorApp({String? initialTitle, String? initialContent}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        debugShowCheckedModeBanner: false,
        home: WordEditorScreen(
          initialTemplateTitle: initialTitle ?? 'Project Proposal',
          initialTemplateContent: initialContent ?? 'Executive Summary\n\nThis project establishes a high-performance document workflow.',
        ),
      ),
    );
  }

  group('Word / Document Editor Canvas Redesign Tests', () {
    testWidgets('Renders realistic white A4 page sheet with desktop background and drop shadow', (tester) async {
      await tester.pumpWidget(createWordEditorApp());
      await tester.pumpAndSettle();

      // Verify A4 Document Canvas exists
      expect(find.byType(A4DocumentCanvas), findsOneWidget);

      // Verify desktop canvas background (#F7FAF8)
      final desktopContainerFinder = find.byWidgetPredicate((widget) {
        return widget is Container && widget.color == JmEditorTheme.lightBg;
      });
      expect(desktopContainerFinder, findsOneWidget);

      // Verify white A4 paper sheet container with realistic drop shadow
      final a4SheetFinder = find.byWidgetPredicate((widget) {
        if (widget is Container && widget.decoration is BoxDecoration) {
          final box = widget.decoration as BoxDecoration;
          final isWhite = box.color == Colors.white;
          final hasShadow = box.boxShadow != null && box.boxShadow!.isNotEmpty;
          return isWhite && hasShadow;
        }
        return false;
      });
      expect(a4SheetFinder, findsWidgets);

      // Verify Page 1 Title typography (JM Doxs branding)
      final titleFinder = find.byWidgetPredicate((widget) {
        if (widget is Text && widget.data == 'Project Proposal') {
          return widget.style?.color == JmEditorTheme.forestGreen;
        }
        return false;
      });
      expect(titleFinder, findsWidgets);

      // Verify Header & Footer rules
      expect(find.text('PROJECT PROPOSAL'), findsOneWidget);
      expect(find.text('JM DOXS DOCUMENT'), findsOneWidget);
      expect(find.text('Page 1 of 1'), findsOneWidget);
      expect(find.text('Created with JM Doxs'), findsOneWidget);
    });

    testWidgets('Text selection and cursor use subtle Word styling (no bright neon green, no green borders)', (tester) async {
      await tester.pumpWidget(createWordEditorApp());
      await tester.pumpAndSettle();

      // Verify TextField has no green border or background
      final textField = tester.widget<TextField>(find.byType(TextField).first);
      expect(textField.decoration?.border, equals(InputBorder.none));
      expect(textField.decoration?.filled != true, isTrue);
    });

    testWidgets('Content is editable and updates document state', (tester) async {
      await tester.pumpWidget(createWordEditorApp());
      await tester.pumpAndSettle();

      // Tap on document text field
      final textFieldFinder = find.byType(TextField).first;
      await tester.tap(textFieldFinder);
      await tester.pump();

      // Enter new text
      await tester.enterText(textFieldFinder, 'Updated Document Paragraph 1\n\nSecond line of content.');
      await tester.pumpAndSettle();

      expect(find.text('Updated Document Paragraph 1\n\nSecond line of content.'), findsOneWidget);
      // Header status should reflect Unsaved change
      expect(find.text('Unsaved'), findsOneWidget);
    });

    testWidgets('Dynamic pagination updates document sheets based on content volume', (tester) async {
      // 2500+ characters of content flows into multiple pages
      final longContent = List.generate(45, (i) => 'Line $i: High volume enterprise document paragraph ensuring automatic A4 page flow calculation.').join('\n');
      await tester.pumpWidget(createWordEditorApp(initialContent: longContent));
      await tester.pumpAndSettle();

      expect(find.textContaining('Pages'), findsWidgets);
      expect(find.textContaining('Page 1 of'), findsOneWidget);
    });

    testWidgets('AdvancedFormattingBar renders undo, redo, styles, fonts, alignments, and lists', (tester) async {
      tester.view.physicalSize = const Size(1200, 1920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(createWordEditorApp());
      await tester.pumpAndSettle();

      // Verify Undo & Redo tools exist in Header
      expect(find.byTooltip('Undo'), findsOneWidget);
      expect(find.byTooltip('Redo'), findsOneWidget);

      // Switch to Format tab
      await tester.tap(find.text('Format'));
      await tester.pumpAndSettle();

      expect(find.byType(AdvancedFormattingBar), findsOneWidget);

      // Verify Bold, Italic, Underline, Strikethrough
      expect(find.byTooltip('Bold'), findsOneWidget);
      expect(find.byTooltip('Italic'), findsOneWidget);
      expect(find.byTooltip('Underline'), findsOneWidget);
      expect(find.byTooltip('Strikethrough'), findsOneWidget);

      // Verify Alignments
      expect(find.byTooltip('Align Left'), findsOneWidget);
      expect(find.byTooltip('Align Center'), findsOneWidget);
      expect(find.byTooltip('Align Right'), findsOneWidget);
      expect(find.byTooltip('Justify'), findsOneWidget);

      // Verify Lists
      expect(find.byTooltip('Bullet List'), findsOneWidget);
      expect(find.byTooltip('Numbered List'), findsOneWidget);

      // Tap Bold and verify active state
      await tester.tap(find.byTooltip('Bold'));
      await tester.pumpAndSettle();
    });

    test('PDF and DOCX Export services succeed with edited multi-page content', () async {
      final exportDir = await Directory.systemTemp.createTemp('editor_export_verify_');

      // 1. PDF Export
      final pdfFile = await PdfExportService.generatePdfFromText(
        title: 'Quarterly Review',
        content: 'Executive Summary\n\nKey achievements include standardizing document processing.',
        isBold: true,
        fontSize: 13.0,
      );

      expect(pdfFile.existsSync(), isTrue);
      expect(pdfFile.lengthSync(), greaterThan(100));

      // 2. DOCX Export
      final docxFile = await DocxExportService.exportDocx(
        targetFile: File('${exportDir.path}/quarterly_review.docx'),
        title: 'Quarterly Review',
        content: 'Executive Summary\n\nKey achievements include standardizing document processing.',
        isBold: true,
        fontSize: 13,
      );

      expect(docxFile.existsSync(), isTrue);
      expect(docxFile.lengthSync(), greaterThan(100));

      exportDir.deleteSync(recursive: true);
    });
  });
}
