import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/compress_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/excel_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/html_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/jpg_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/ocr_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_to_excel_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_to_jpg_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_to_pdfa_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_to_powerpoint_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_to_word_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/powerpoint_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/repair_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/word_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File sample3PagePdf;
  late File sampleImage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_p3_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create 3-Page sample PDF with rich text
    final doc3 = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      doc3.pages.add().graphics.drawString(
            'Vertex Docs Phase 3 Test Suite - Document Sample Page $i with extensive textual contents for evaluation.',
            sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          );
    }
    sample3PagePdf = File('${tempDir.path}/sample_3p.pdf');
    await sample3PagePdf.writeAsBytes(await doc3.save());
    doc3.dispose();

    // Create valid 1x1 PNG image
    sampleImage = File('${tempDir.path}/sample_image.png');
    await sampleImage.writeAsBytes(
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

  Widget createTestApp(Widget screen) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
      ],
      child: MaterialApp(
        home: screen,
      ),
    );
  }

  group('Phase 3 Local PDF Optimization & Conversion Engine Tests', () {
    test('1. Compress PDF: reports telemetry and handles size reduction accurately', () async {
      final originalLength = await sample3PagePdf.length();
      final result = await LocalPdfService.compressPdfWithTelemetry(
        sample3PagePdf,
        level: 'medium',
        outputTitle: 'Test_Compressed',
      );

      expect(result.originalSizeBytes, equals(originalLength));
      expect(result.compressedSizeBytes, isPositive);
      expect(File(result.document.storagePath!).existsSync(), isTrue);
      // Compression report should not lie if file was already compact
      if (result.isReduced) {
        expect(result.reductionPercentage, greaterThan(0));
      } else {
        expect(result.reductionPercentage, equals(0));
      }
    });

    test('2. Repair PDF: recovers header/trailer and validates structure', () async {
      final validBytes = await sample3PagePdf.readAsBytes();
      // Locate %%EOF in validBytes and strip only %%EOF
      final validString = String.fromCharCodes(validBytes);
      final eofIndex = validString.lastIndexOf('%%EOF');
      final corruptBytes = Uint8List.fromList(validBytes.sublist(0, eofIndex));
      final corruptFile = File('${tempDir.path}/damaged.pdf');
      await corruptFile.writeAsBytes(corruptBytes);

      final repairResult = await LocalPdfService.repairPdf(
        corruptFile,
        outputTitle: 'Repaired_Test',
      );

      expect(repairResult.isRepaired, isTrue);
      expect(repairResult.recoveredPages, equals(3));
      expect(repairResult.repairsApplied, isNotEmpty);
      expect(File(repairResult.document!.storagePath!).existsSync(), isTrue);
    });

    test('3. Repair PDF: rejects irreparably corrupted binary file', () async {
      final junkFile = File('${tempDir.path}/junk.pdf');
      await junkFile.writeAsBytes(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]));

      final repairResult = await LocalPdfService.repairPdf(junkFile);
      expect(repairResult.isRepaired, isFalse);
      expect(repairResult.recoveredPages, equals(0));
      expect(repairResult.error, isNotNull);
    });

    test('4. OCR PDF: extracts text and detects word counts', () async {
      final ocrResult = await LocalPdfService.ocrPdf(
        sample3PagePdf,
        language: 'eng',
        outputTitle: 'OCR_Test',
      );

      expect(ocrResult.pages.length, equals(3));
      expect(ocrResult.totalWords, greaterThan(0));
      expect(ocrResult.document, isNotNull);
      expect(File(ocrResult.document.storagePath!).existsSync(), isTrue);
    });

    test('5. JPG to PDF: converts images into multi-page PDF', () async {
      final result = await LocalPdfService.jpgToPdf(
        [sampleImage, sampleImage],
        orientation: 'portrait',
        pageSize: 'a4',
        margins: 'small',
        outputTitle: 'Images_Test',
      );

      expect(result.pageCount, equals(2));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(
        inputBytes: await File(result.document.storagePath!).readAsBytes(),
      );
      expect(verifyDoc.pages.count, equals(2));
      verifyDoc.dispose();
    });

    test('6. HTML to PDF: converts raw HTML into PDF document', () async {
      const sampleHtml = '<h1>Invoice</h1><p>Customer: John Doe</p><p>Total: \$150.00</p>';
      final result = await LocalPdfService.htmlToPdf(
        sampleHtml,
        isRawHtml: true,
        pageSize: 'a4',
        outputTitle: 'Html_Invoice_Test',
      );

      expect(result.pageCount, equals(1));
      expect(File(result.document.storagePath!).existsSync(), isTrue);
    });

    test('7. HTML to PDF: blocks local file SSRF attacks', () async {
      const exploitHtml = '<iframe src="file:///etc/passwd"></iframe>';
      expect(
        () => LocalPdfService.htmlToPdf(
          exploitHtml,
          isRawHtml: true,
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('8. PDF to JPG: exports pages and packages zip archive', () async {
      final result = await LocalPdfService.pdfToJpg(
        sample3PagePdf,
        format: 'jpg',
        quality: 85,
        asZip: true,
      );

      expect(result.totalImages, equals(3));
      expect(result.imageFiles.length, equals(3));
      expect(result.zipFile, isNotNull);
      expect(result.zipFile!.existsSync(), isTrue);
    });

    test('9. PDF to PDF/A: creates archival standard ISO-compliant PDF', () async {
      final result = await LocalPdfService.pdfToPdfA(
        sample3PagePdf,
        conformance: 'PDF/A-1b',
        outputTitle: 'PDFA_Archival_Test',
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

  group('Phase 3 Dedicated UI Screen Widget Tests', () {
    testWidgets('1. CompressPdfScreen renders controls & presets', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          CompressPdfScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Compress PDF'), findsAtLeast(1));
      expect(find.text('Select Compression Level'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Compress PDF'), findsOneWidget);
    });

    testWidgets('2. RepairPdfScreen renders diagnosis controls', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          RepairPdfScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Repair PDF'), findsAtLeast(1));
      expect(find.text('Attempt PDF Repair'), findsOneWidget);
    });

    testWidgets('3. OcrPdfScreen renders language selector & actions', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          OcrPdfScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(OcrPdfScreen), findsOneWidget);
      expect(find.textContaining('OCR'), findsAtLeast(1));
    });

    testWidgets('4. JpgToPdfScreen renders image list & layout settings', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          JpgToPdfScreen(
            initialImages: [sampleImage],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('JPG to PDF'), findsAtLeast(1));
      expect(find.textContaining('Image(s) to PDF'), findsOneWidget);
    });

    testWidgets('5. WordToPdfScreen renders conversion interface', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          const WordToPdfScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Word to PDF'), findsAtLeast(1));
      expect(find.text('Select Word Document'), findsOneWidget);
    });

    testWidgets('6. PowerpointToPdfScreen renders conversion interface', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          const PowerpointToPdfScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('PowerPoint to PDF'), findsAtLeast(1));
      expect(find.text('Select PowerPoint Presentation'), findsOneWidget);
    });

    testWidgets('7. ExcelToPdfScreen renders conversion interface & settings', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          const ExcelToPdfScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Excel to PDF'), findsAtLeast(1));
      expect(find.text('Select Excel Spreadsheet'), findsOneWidget);
    });

    testWidgets('8. HtmlToPdfScreen renders tabbed editor and options', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          const HtmlToPdfScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('HTML to PDF'), findsAtLeast(1));
      expect(find.text('Render HTML to PDF'), findsOneWidget);
    });

    testWidgets('9. PdfToJpgScreen renders format selector & zip switch', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          PdfToJpgScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('PDF to JPG'), findsAtLeast(1));
      expect(find.textContaining('Convert'), findsOneWidget);
    });

    testWidgets('10. PdfToWordScreen renders conversion interface', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          PdfToWordScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('PDF to Word'), findsAtLeast(1));
      expect(find.text('Convert to Editable DOCX'), findsOneWidget);
    });

    testWidgets('11. PdfToPowerpointScreen renders conversion interface', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          PdfToPowerpointScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('PDF to PowerPoint'), findsAtLeast(1));
      expect(find.textContaining('PPTX'), findsOneWidget);
    });

    testWidgets('12. PdfToExcelScreen renders conversion interface', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          PdfToExcelScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('PDF to Excel'), findsAtLeast(1));
      expect(find.text('Extract Tables to Excel (.xlsx)'), findsOneWidget);
    });

    testWidgets('13. PdfToPdfaScreen renders standard picker and conversion button', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          PdfToPdfAScreen(
            initialFile: sample3PagePdf,
            initialFileName: 'sample_3p.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('PDF to PDF/A'), findsAtLeast(1));
      expect(find.text('Convert to PDF/A-1b Archival Standard'), findsOneWidget);
    });
  });
}
