import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/compare_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/protect_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/redact_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/sign_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/unlock_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File sampleDoc;
  late File sampleDocIdentical;
  late File sampleDocModified;
  late Uint8List samplePngBytes;

  setUpAll(() async {
    // Generate a simple valid 10x10 PNG byte array for signature tests
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 40, 40));
    final paint = Paint()..color = const Color(0xFF101638);
    canvas.drawCircle(const Offset(20, 20), 15, paint);
    final picture = recorder.endRecording();
    final image = await picture.toImage(40, 40);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    samplePngBytes = byteData!.buffer.asUint8List();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_p5_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // 1. Baseline Document
    final doc1 = sf.PdfDocument();
    doc1.documentInformation.title = 'Confidential Baseline Document';
    doc1.documentInformation.author = 'Vertex Security Officer';
    final p1 = doc1.pages.add();
    p1.graphics.drawString(
      'This is a confidential Vertex Docs document containing SECRET_TOKEN and legal terms.',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    final p2 = doc1.pages.add();
    p2.graphics.drawString(
      'Page two text with additional instructions and appendix information.',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    sampleDoc = File('${tempDir.path}/sample_baseline.pdf');
    await sampleDoc.writeAsBytes(await doc1.save());
    doc1.dispose();

    // 2. Identical Copy
    final doc2 = sf.PdfDocument();
    final p2_1 = doc2.pages.add();
    p2_1.graphics.drawString(
      'This is a confidential Vertex Docs document containing SECRET_TOKEN and legal terms.',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    final p2_2 = doc2.pages.add();
    p2_2.graphics.drawString(
      'Page two text with additional instructions and appendix information.',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    sampleDocIdentical = File('${tempDir.path}/sample_identical.pdf');
    await sampleDocIdentical.writeAsBytes(await doc2.save());
    doc2.dispose();

    // 3. Modified Revision
    final doc3 = sf.PdfDocument();
    final p3_1 = doc3.pages.add();
    p3_1.graphics.drawString(
      'This is a revised Vertex Docs document containing PUBLIC_TOKEN and legal updates.',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    final p3_2 = doc3.pages.add();
    p3_2.graphics.drawString(
      'Page two text with additional instructions and appendix information.',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    sampleDocModified = File('${tempDir.path}/sample_modified.pdf');
    await sampleDocModified.writeAsBytes(await doc3.save());
    doc3.dispose();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  // =========================================================================
  // UNIT TESTS: PDF SECURITY ENGINE
  // =========================================================================

  group('Phase 5: LocalPdfService Security Engine Tests', () {
    test('1. Protect PDF with AES-256 and verify password enforcement', () async {
      const password = 'SuperSecretPassword123!';
      final result = await LocalPdfService.protectPdf(
        file: sampleDoc,
        userPassword: password,
        allowPrinting: true,
        allowCopying: false,
        outputTitle: 'Test_Protected',
      );

      expect(result.document.storagePath, isNotNull);
      final protectedFile = File(result.document.storagePath!);
      expect(await protectedFile.exists(), isTrue);

      final protectedBytes = await protectedFile.readAsBytes();

      // Opening without password must fail
      expect(
        () => sf.PdfDocument(inputBytes: protectedBytes),
        throwsA(anything),
      );

      // Opening with correct password must succeed
      final openedDoc = sf.PdfDocument(inputBytes: protectedBytes, password: password);
      expect(openedDoc.pages.count, equals(2));
      openedDoc.dispose();
    });

    test('2. Unlock protected PDF with valid password removes encryption', () async {
      const password = 'CorrectPassword999';
      final protResult = await LocalPdfService.protectPdf(
        file: sampleDoc,
        userPassword: password,
        outputTitle: 'ForUnlock',
      );

      final protFile = File(protResult.document.storagePath!);
      final unlockResult = await LocalPdfService.unlockPdf(
        file: protFile,
        password: password,
        outputTitle: 'CleanUnlocked',
      );

      final unlockedFile = File(unlockResult.document.storagePath!);
      expect(await unlockedFile.exists(), isTrue);

      // Opening the unlocked file without password MUST now succeed cleanly
      final openedDoc = sf.PdfDocument(inputBytes: await unlockedFile.readAsBytes());
      expect(openedDoc.pages.count, equals(2));
      openedDoc.dispose();
    });

    test('3. Unlock protected PDF with incorrect password throws friendly exception', () async {
      const correctPass = 'RealPassword1';
      final protResult = await LocalPdfService.protectPdf(
        file: sampleDoc,
        userPassword: correctPass,
        outputTitle: 'ForWrongPass',
      );

      final protFile = File(protResult.document.storagePath!);
      expect(
        () => LocalPdfService.unlockPdf(file: protFile, password: 'WrongPassword'),
        throwsA(
          predicate((e) => e.toString().toLowerCase().contains('incorrect password')),
        ),
      );
    });

    test('4. Sign PDF with visual bitmap signature and initials', () async {
      final sigModel = PdfSignatureModel(
        type: 'visual',
        pageNumber: 1,
        x: 50,
        y: 150,
        width: 120,
        height: 40,
        signatureBytes: samplePngBytes,
        initials: 'V.D.',
      );

      final result = await LocalPdfService.signPdf(
        file: sampleDoc,
        signature: sigModel,
        outputTitle: 'Test_Signed',
      );

      final signedFile = File(result.document.storagePath!);
      expect(await signedFile.exists(), isTrue);

      final doc = sf.PdfDocument(inputBytes: await signedFile.readAsBytes());
      expect(doc.pages.count, equals(2));
      doc.dispose();
    });

    test('5. Sign PDF with digital type rejects missing/invalid certificate', () async {
      final sigModel = const PdfSignatureModel(
        type: 'digital',
        pageNumber: 1,
        certificateBytes: null,
      );

      expect(
        () => LocalPdfService.signPdf(file: sampleDoc, signature: sigModel),
        throwsA(
          predicate((e) => e.toString().contains('certificate file is required')),
        ),
      );
    });

    test('6. Redact PDF search query purges text from stream and sanitizes metadata', () async {
      final result = await LocalPdfService.redactPdf(
        file: sampleDoc,
        searchQuery: 'SECRET_TOKEN',
        sanitizeMetadata: true,
        outputTitle: 'Test_Redacted',
      );

      expect(result.redactedOccurrences, greaterThanOrEqualTo(1));
      expect(result.metadataSanitized, isTrue);

      final redactedFile = File(result.document.storagePath!);
      final bytes = await redactedFile.readAsBytes();

      // Verify that sf.PdfTextExtractor CANNOT extract the redacted text
      final doc = sf.PdfDocument(inputBytes: bytes);
      final extractedText = sf.PdfTextExtractor(doc).extractText();
      expect(extractedText.contains('SECRET_TOKEN'), isFalse);

      // Verify metadata title and author were sanitized
      expect(doc.documentInformation.title.isEmpty, isTrue);
      expect(doc.documentInformation.author.isEmpty, isTrue);
      doc.dispose();
    });

    test('7. Redact PDF with coordinate bounding box', () async {
      final result = await LocalPdfService.redactPdf(
        file: sampleDoc,
        regions: [
          const RedactionBox(pageNumber: 1, x: 40, y: 100, width: 250, height: 30),
        ],
        outputTitle: 'Test_BoxRedacted',
      );

      expect(result.redactedOccurrences, equals(1));
      final redactedFile = File(result.document.storagePath!);
      expect(await redactedFile.exists(), isTrue);
    });

    test('8. Compare PDF identifies identical documents with 100% similarity', () async {
      final result = await LocalPdfService.comparePdfs(
        fileA: sampleDoc,
        fileB: sampleDocIdentical,
      );

      expect(result.isIdentical, isTrue);
      expect(result.similarityPercentage, equals(100.0));
      expect(result.totalAdditions, equals(0));
      expect(result.totalDeletions, equals(0));
      expect(result.pageComparisons.length, equals(2));
      expect(result.pageComparisons[0].hasDifferences, isFalse);
    });

    test('9. Compare PDF detects additions and deletions between revisions', () async {
      final result = await LocalPdfService.comparePdfs(
        fileA: sampleDoc,
        fileB: sampleDocModified,
      );

      expect(result.isIdentical, isFalse);
      expect(result.similarityPercentage, lessThan(100.0));
      expect(result.totalAdditions, greaterThan(0));
      expect(result.totalDeletions, greaterThan(0));
      expect(result.pageComparisons[0].hasDifferences, isTrue);
      expect(result.pageComparisons[1].hasDifferences, isFalse);
    });

    test('10. Generate comparison report produces exportable report PDF', () async {
      final compResult = await LocalPdfService.comparePdfs(
        fileA: sampleDoc,
        fileB: sampleDocModified,
      );

      final reportResult = await LocalPdfService.generateComparisonReport(
        result: compResult,
        docAName: 'Baseline.pdf',
        docBName: 'Revision.pdf',
        outputTitle: 'Test_Comparison_Report',
      );

      final reportFile = File(reportResult.document.storagePath!);
      expect(await reportFile.exists(), isTrue);

      final doc = sf.PdfDocument(inputBytes: await reportFile.readAsBytes());
      expect(doc.pages.count, greaterThanOrEqualTo(1));
      final text = sf.PdfTextExtractor(doc).extractText();
      expect(text.contains('Comparison Report'), isTrue);
      expect(text.contains('Baseline'), isTrue);
      doc.dispose();
    });
  });

  // =========================================================================
  // WIDGET TESTS: 5 PHASE 5 SCREENS
  // =========================================================================

  Widget createTestWidget(Widget child) {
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

  group('Phase 5: Flutter UI Screens Widget Tests', () {
    testWidgets('11. ProtectPdfScreen renders password fields & permission toggles', (tester) async {
      await tester.pumpWidget(createTestWidget(ProtectPdfScreen(initialFile: sampleDoc, initialFileName: 'Sample.pdf')));
      await tester.pumpAndSettle();

      expect(find.text('Protect PDF'), findsWidgets);
      expect(find.text('AES-256 Standard Encryption'), findsOneWidget);
      expect(find.text('Document Password Settings'), findsOneWidget);
      expect(find.text('Allow High-Quality Printing'), findsOneWidget);
      expect(find.text('Encrypt & Protect PDF'), findsOneWidget);
    });

    testWidgets('12. UnlockPdfScreen renders password prompt & decryption badge', (tester) async {
      await tester.pumpWidget(createTestWidget(UnlockPdfScreen(initialFile: sampleDoc, initialFileName: 'Sample.pdf')));
      await tester.pumpAndSettle();

      expect(find.text('Unlock PDF'), findsWidgets);
      expect(find.text('Authorized PDF Decryption'), findsOneWidget);
      expect(find.text('Enter Document Password'), findsOneWidget);
      expect(find.text('Unlock & Save Unencrypted Copy'), findsOneWidget);
    });

    testWidgets('13. SignPdfScreen renders visual vs digital tabs', (tester) async {
      await tester.pumpWidget(createTestWidget(SignPdfScreen(initialFile: sampleDoc, initialFileName: 'Sample.pdf')));
      await tester.pumpAndSettle();

      expect(find.text('Sign PDF'), findsWidgets);
      expect(find.text('Visual E-Signature'), findsOneWidget);
      expect(find.text('Digital Certificate (X.509)'), findsOneWidget);
      expect(find.text('Draw Signature'), findsOneWidget);
      expect(find.textContaining('Signature Position'), findsOneWidget);
    });

    testWidgets('14. RedactPdfScreen renders warning banner and mode selector', (tester) async {
      await tester.pumpWidget(createTestWidget(RedactPdfScreen(initialFile: sampleDoc, initialFileName: 'Sample.pdf')));
      await tester.pumpAndSettle();

      expect(find.text('Redact PDF'), findsWidgets);
      expect(find.text('Irreversible Confidential Redaction'), findsOneWidget);
      expect(find.text('Search & Redact'), findsOneWidget);
      expect(find.text('Coordinate Box'), findsOneWidget);
      expect(find.text('Target Text Search Query'), findsOneWidget);
      expect(find.text('Sanitize Document Metadata'), findsOneWidget);
      expect(find.text('Apply Permanent Redaction'), findsOneWidget);
    });

    testWidgets('15. ComparePdfScreen renders baseline vs revision pickers', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          ComparePdfScreen(
            initialFileA: sampleDoc,
            initialFileNameA: 'Baseline.pdf',
            initialFileB: sampleDocModified,
            initialFileNameB: 'Modified.pdf',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Compare PDF Documents'), findsWidgets);
      expect(find.text('Document A (Baseline)'), findsOneWidget);
      expect(find.text('Document B (Revision)'), findsOneWidget);
      expect(find.text('Compare Documents'), findsOneWidget);
    });
  });
}
