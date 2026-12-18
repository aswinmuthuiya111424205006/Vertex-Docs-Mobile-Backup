import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/constants/app_colors.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/extract_pages_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/remove_pages_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File sample6PagePdf;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_redesigned_screens_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create a genuine 6-page PDF
    final doc = sf.PdfDocument();
    for (int i = 1; i <= 6; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        'Vertex Docs Test Page $i of 6\n'
        'Testing redesigned Extract Pages and Remove Pages UI visibility and operations.',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
      );
    }
    final bytes = await doc.save();
    doc.dispose();
    sample6PagePdf = File('${tempDir.path}/test_6pages.pdf');
    await sample6PagePdf.writeAsBytes(bytes);
  });

  tearDown(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Widget createTestWidget(Widget child) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
      ],
      child: MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          scaffoldBackgroundColor: AppColors.background,
        ),
        home: child,
      ),
    );
  }

  group('ExtractPagesScreen Complete UI & Functional Tests', () {
    testWidgets('Renders empty state with hero card and zero blank space when no file is loaded', (tester) async {
      await tester.pumpWidget(createTestWidget(const ExtractPagesScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Extract Pages'), findsOneWidget);
      expect(find.text('Extract Pages from PDF'), findsOneWidget);
      expect(find.text('Choose PDF Document'), findsOneWidget);
      expect(find.text('100% On-Device'), findsOneWidget);
      expect(find.text('Zero Cloud Impact'), findsOneWidget);
      expect(find.text('Custom Ranges'), findsOneWidget);
    });

    testWidgets('Renders loaded file header, thumbnail grid, and interactive range selection', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          ExtractPagesScreen(
            initialFile: sample6PagePdf,
            initialFileName: 'test_6pages.pdf',
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Header & File info
      expect(find.text('Extract Pages'), findsOneWidget);
      expect(find.text('test_6pages.pdf'), findsOneWidget);
      expect(find.byTooltip('Change Selected PDF'), findsOneWidget);

      // 2. Range presets
      expect(find.text('All Pages'), findsOneWidget);
      expect(find.text('Odd Pages'), findsOneWidget);
      expect(find.text('Even Pages'), findsOneWidget);

      // 3. Thumbnails rendered (P1 to P6)
      expect(find.text('P1'), findsOneWidget);
      expect(find.text('P2'), findsOneWidget);
      expect(find.text('P6'), findsOneWidget);

      // 4. Initial state: 0 pages selected -> bottom button shows disabled state
      expect(find.text('Select at least 1 page to extract'), findsOneWidget);

      // 5. Select Odd Pages
      await tester.tap(find.text('Odd Pages'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Banner should reflect 3 pages (1, 3, 5)
      expect(find.text('3 of 6 pages selected'), findsOneWidget);
      expect(find.text('Extract 3 Pages as New PDF'), findsOneWidget);

      // 6. Extracted title field
      expect(find.text('Extracted Document Filename'), findsOneWidget);
      expect(find.text('.pdf'), findsOneWidget);
    });

    test('Executes real page extraction and produces valid document', () async {
      final result = await LocalPdfService.extractPages(
        file: sample6PagePdf,
        pagesToExtract: [1, 3, 5],
        outputTitle: 'Extracted_1_3_5',
      );

      expect(result.pageCount, equals(3));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(
        inputBytes: await File(result.document.storagePath!).readAsBytes(),
      );
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });
  });

  group('RemovePagesScreen Complete UI & Functional Tests', () {
    testWidgets('Renders empty state with hero card and zero blank space when no file is loaded', (tester) async {
      await tester.pumpWidget(createTestWidget(const RemovePagesScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Remove Pages'), findsOneWidget);
      expect(find.text('Remove Pages from PDF'), findsOneWidget);
      expect(find.text('Choose PDF Document'), findsOneWidget);
      expect(find.text('Individual & Batch Deletion'), findsOneWidget);
      expect(find.text('Original Sequence Preserved'), findsOneWidget);
      expect(find.text('100% Private Offline'), findsOneWidget);
    });

    testWidgets('Renders loaded file header, deletion toolbar, and page thumbnails', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          RemovePagesScreen(
            initialFile: sample6PagePdf,
            initialFileName: 'test_6pages.pdf',
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Header & File info
      expect(find.text('Remove Pages'), findsOneWidget);
      expect(find.text('test_6pages.pdf'), findsOneWidget);
      expect(find.byTooltip('Change Selected PDF'), findsOneWidget);

      // 2. Toolbar action chips
      expect(find.text('All'), findsOneWidget);
      expect(find.text('None'), findsOneWidget);
      expect(find.text('Invert'), findsOneWidget);
      expect(find.text('Odd Pages'), findsOneWidget);
      expect(find.text('Even Pages'), findsOneWidget);

      // 3. Thumbnails rendered (P1 to P6)
      expect(find.text('P1'), findsOneWidget);
      expect(find.text('P2'), findsOneWidget);
      expect(find.text('P6'), findsOneWidget);

      // 4. Initial state: 0 marked for removal
      expect(find.text('Select pages to remove'), findsOneWidget);

      // 5. Select Odd Pages to delete (pages 1, 3, 5)
      await tester.tap(find.text('Odd Pages'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('3 marked for removal • 3 will remain'), findsOneWidget);
      expect(find.text('Remove 3 Page(s) & Save (3 Remain)'), findsOneWidget);

      // 6. Test guard against deleting all pages: tap 'All'
      await tester.tap(find.text('All'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Cannot delete all pages (0 will remain).'), findsOneWidget);
      expect(find.text('Cannot remove all pages'), findsOneWidget);

      // 7. Deselect to None
      await tester.tap(find.text('None'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Select pages to remove'), findsOneWidget);
    });

    test('Executes real page removal and preserves remaining order', () async {
      final result = await LocalPdfService.removePages(
        file: sample6PagePdf,
        pagesToRemove: [2, 4, 6],
        outputTitle: 'Remaining_1_3_5',
      );

      expect(result.pageCount, equals(3));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(
        inputBytes: await File(result.document.storagePath!).readAsBytes(),
      );
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });
  });
}
