import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/utils/page_range_parser.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/extract_pages_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/organize_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/remove_pages_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/scan_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/split_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File sample3PagePdf;
  late File sample5PagePdf;
  late File sampleImageJpg;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_p2_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create 3-Page PDF
    final doc3 = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      doc3.pages.add().graphics.drawString(
            '3-Page PDF - Page $i',
            sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          );
    }
    sample3PagePdf = File('${tempDir.path}/sample_3p.pdf');
    await sample3PagePdf.writeAsBytes(await doc3.save());
    doc3.dispose();

    // Create 5-Page PDF
    final doc5 = sf.PdfDocument();
    for (int i = 1; i <= 5; i++) {
      doc5.pages.add().graphics.drawString(
            '5-Page PDF - Page $i',
            sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          );
    }
    sample5PagePdf = File('${tempDir.path}/sample_5p.pdf');
    await sample5PagePdf.writeAsBytes(await doc5.save());
    doc5.dispose();

    // Create minimal 1x1 image
    sampleImageJpg = File('${tempDir.path}/test_img.png');
    await sampleImageJpg.writeAsBytes(
      Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00,
        0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00,
        0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63,
        0x60, 0x60, 0x60, 0x60, 0x00, 0x00, 0x00, 0x05, 0x00, 0x01, 0xA7,
        0x35, 0xD4, 0xCB, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44,
        0xAE, 0x42, 0x60, 0x82,
      ]),
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('PageRangeParser Unit Tests', () {
    test('Parses valid comma-separated ranges', () {
      final pages = PageRangeParser.parse('1-3, 5', 5);
      expect(pages, equals([1, 2, 3, 5]));
    });

    test('Parses multi-part groups for splitting', () {
      final groups = PageRangeParser.parseGroups('1-2, 3-5', 5);
      expect(groups.length, equals(2));
      expect(groups[0], equals([1, 2]));
      expect(groups[1], equals([3, 4, 5]));
    });

    test('Validates range bounds and syntax', () {
      expect(PageRangeParser.validate('1-3, 5', 5), isNull);
      expect(PageRangeParser.validate('6-7', 5), isNotNull);
      expect(PageRangeParser.validate('4-2', 5), isNotNull);
      expect(PageRangeParser.validate('', 5), isNotNull);
    });

    test('Formats pages into compact range string', () {
      expect(PageRangeParser.format([1, 2, 3, 5]), equals('1-3, 5'));
      expect(PageRangeParser.format([1, 2]), equals('1-2'));
      expect(PageRangeParser.format([4]), equals('4'));
    });
  });

  group('Phase 2 On-Device Core PDF Processing Engine Tests', () {
    test('1. Remove Pages: removes designated pages and preserves remaining order', () async {
      final result = await LocalPdfService.removePages(
        file: sample3PagePdf,
        pagesToRemove: [2],
        outputTitle: 'P2_Remove_Test',
      );

      expect(result.pageCount, equals(2));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(
        inputBytes: await File(result.document.storagePath!).readAsBytes(),
      );
      expect(verifyDoc.pages.count, equals(2));
      verifyDoc.dispose();
    });

    test('1. Remove Pages: throws when attempting to remove all pages', () async {
      expect(
        () => LocalPdfService.removePages(
          file: sample3PagePdf,
          pagesToRemove: [1, 2, 3],
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('2. Extract Pages: extracts selected pages into new consolidated PDF', () async {
      final result = await LocalPdfService.extractPages(
        file: sample5PagePdf,
        pagesToExtract: [1, 3, 5],
        outputTitle: 'P2_Extract_Test',
      );

      expect(result.pageCount, equals(3));
      final verifyDoc = sf.PdfDocument(
        inputBytes: await File(result.document.storagePath!).readAsBytes(),
      );
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });

    test('3. Organize PDF: reorders, rotates, and deletes designated pages', () async {
      final specs = [
        OrganizePageItem(originalPageIndex: 2, rotation: 90), // Page 3 rotated 90
        OrganizePageItem(originalPageIndex: 0, rotation: 0),  // Page 1
        OrganizePageItem(originalPageIndex: 1, isDeleted: true), // Page 2 deleted
      ];

      final result = await LocalPdfService.organizePdf(
        file: sample3PagePdf,
        pages: specs,
        outputTitle: 'P2_Organize_Test',
      );

      expect(result.pageCount, equals(2));
      final verifyDoc = sf.PdfDocument(
        inputBytes: await File(result.document.storagePath!).readAsBytes(),
      );
      expect(verifyDoc.pages.count, equals(2));
      expect(verifyDoc.pages[0].rotation, equals(sf.PdfPageRotateAngle.rotateAngle90));
      verifyDoc.dispose();
    });

    test('4. Scan to PDF: converts images into a valid multi-page PDF', () async {
      final result = await LocalPdfService.scanToPdf(
        imageFiles: [sampleImageJpg, sampleImageJpg],
        outputTitle: 'P2_Scan_Test',
        fitToA4: true,
      );

      expect(result.pageCount, equals(2));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(
        inputBytes: await File(result.document.storagePath!).readAsBytes(),
      );
      expect(verifyDoc.pages.count, equals(2));
      verifyDoc.dispose();
    });

    test('5. Split PDF by Ranges: creates separate PDF documents for each range', () async {
      final results = await LocalPdfService.splitPdfByRanges(
        file: sample5PagePdf,
        rangeString: '1-2, 3-5',
        outputTitle: 'P2_Range_Split',
      );

      expect(results.length, equals(2));
      final part1 = sf.PdfDocument(inputBytes: await File(results[0].storagePath!).readAsBytes());
      expect(part1.pages.count, equals(2));
      part1.dispose();

      final part2 = sf.PdfDocument(inputBytes: await File(results[1].storagePath!).readAsBytes());
      expect(part2.pages.count, equals(3));
      part2.dispose();
    });
  });

  group('Phase 2 UI Screens Rendering Tests', () {
    Widget createTestApp(Widget child) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          home: child,
        ),
      );
    }

    testWidgets('SplitPdfScreen renders with initial file', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          SplitPdfScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.widgetWithText(AppBar, 'Split PDF'), findsOneWidget);
      expect(find.text('Every Page'), findsOneWidget);
      expect(find.text('Page Ranges'), findsOneWidget);
      expect(find.text('Select Pages'), findsOneWidget);
      expect(find.text('Split PDF (3 parts)'), findsOneWidget);
    });

    testWidgets('RemovePagesScreen renders with initial file', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          RemovePagesScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Remove Pages'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('None'), findsOneWidget);
      expect(find.text('Invert'), findsOneWidget);
    });

    testWidgets('ExtractPagesScreen renders range input and thumbnails', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          ExtractPagesScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Extract Pages'), findsOneWidget);
      expect(find.text('All Pages'), findsOneWidget);
      expect(find.text('Odd Pages'), findsOneWidget);
      expect(find.text('Even Pages'), findsOneWidget);
    });

    testWidgets('OrganizePdfScreen renders page toolbar and actions', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          OrganizePdfScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Organize PDF'), findsOneWidget);
      expect(find.text('Rotate All'), findsOneWidget);
      expect(find.text('Organized Document Title'), findsOneWidget);
    });

    testWidgets('ScanToPdfScreen renders capture and gallery controls', (tester) async {
      await tester.pumpWidget(
        createTestApp(const ScanToPdfScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Scan to PDF'), findsOneWidget);
      expect(find.text('Take Photo'), findsOneWidget);
      expect(find.text('Add Gallery'), findsOneWidget);
      expect(find.text('No Scanned Pages Yet'), findsOneWidget);
    });
  });
}
