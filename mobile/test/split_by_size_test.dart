import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:archive/archive.dart';

import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/split_by_size_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/split_by_size_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  sf.PdfFont getFont() => sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('vertex_split_by_size_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  File createTestPdfSync({
    required String name,
    required int pageCount,
    List<String>? pageTexts,
    bool injectHeavyContentOnPage = false,
    int heavyPageNumber = 1,
  }) {
    final doc = sf.PdfDocument();
    doc.pageSettings.margins.all = 0;

    for (int i = 1; i <= pageCount; i++) {
      final page = doc.pages.add();
      final text = (pageTexts != null && i - 1 < pageTexts.length)
          ? pageTexts[i - 1]
          : 'Document $name - Page $i with distinct content paragraph.';
      page.graphics.drawString(
        text,
        getFont(),
        bounds: const Rect.fromLTWH(20, 20, 500, 40),
      );

      // Inject extra content to make a specific page noticeably heavier
      if (injectHeavyContentOnPage && i == heavyPageNumber) {
        for (int k = 0; k < 200; k++) {
          page.graphics.drawString(
            'Heavy Content Line $k: Vertex Docs High Density Page Stream Representation Alpha Beta Gamma Delta Epsilon.',
            getFont(),
            bounds: Rect.fromLTWH(20, 70 + (k * 3.0), 500, 20),
          );
        }
      }
    }

    final bytes = doc.saveSync();
    doc.dispose();

    final file = File('${tempDir.path}/$name.pdf');
    file.writeAsBytesSync(bytes, flush: true);
    return file;
  }

  Future<File> createTestPdf({
    required String name,
    required int pageCount,
    List<String>? pageTexts,
    bool injectHeavyContentOnPage = false,
    int heavyPageNumber = 1,
  }) async {
    return createTestPdfSync(
      name: name,
      pageCount: pageCount,
      pageTexts: pageTexts,
      injectHeavyContentOnPage: injectHeavyContentOnPage,
      heavyPageNumber: heavyPageNumber,
    );
  }

  group('SplitBySizeEngine Unit Tests', () {
    test('1. Document smaller than target size produces single part projection', () async {
      final file = await createTestPdf(name: 'small_doc', pageCount: 3);
      final fileSize = file.lengthSync();

      // Target size 10 MB (much larger than the ~3 KB test PDF)
      final plan = await SplitBySizeEngine.calculatePlan(
        file: file,
        targetSizeBytes: 10 * 1024 * 1024,
      );

      expect(plan.totalPages, equals(3));
      expect(plan.originalSizeBytes, equals(fileSize));
      expect(plan.projectedParts.length, equals(1));
      expect(plan.projectedParts.first.startPage, equals(1));
      expect(plan.projectedParts.first.endPage, equals(3));
      expect(plan.hasOversizedPages, isFalse);
    });

    test('2. Document larger than target size is partitioned into consecutive chunks', () async {
      final file = await createTestPdf(name: 'multipage_doc', pageCount: 10);
      final fileSize = file.lengthSync();

      // Set target limit small enough (e.g. ~fileSize / 3) to force 3+ parts
      final targetLimit = (fileSize / 3).round();
      final plan = await SplitBySizeEngine.calculatePlan(
        file: file,
        targetSizeBytes: targetLimit,
      );

      expect(plan.totalPages, equals(10));
      expect(plan.projectedParts.length, greaterThanOrEqualTo(2));

      // Verify consecutive page ranges without gaps or overlaps
      int expectedStart = 1;
      for (final part in plan.projectedParts) {
        expect(part.startPage, equals(expectedStart));
        expect(part.endPage, greaterThanOrEqualTo(part.startPage));
        expectedStart = part.endPage + 1;
      }
      expect(expectedStart - 1, equals(10));
    });

    test('3. Single oversized page is flagged honestly without crash or silent compression', () async {
      // Create a 4-page PDF where page 2 has heavy text content
      final file = await createTestPdf(
        name: 'oversized_page_doc',
        pageCount: 4,
        injectHeavyContentOnPage: true,
        heavyPageNumber: 2,
      );

      // Measure page 2 slice size
      final estimates = await SplitBySizeEngine.inspectPageSizes(file);
      final page2Size = estimates[1].estimatedSizeBytes;

      // Set target size slightly below page 2 size, but above normal pages
      final targetLimit = page2Size - 200;

      final plan = await SplitBySizeEngine.calculatePlan(
        file: file,
        targetSizeBytes: targetLimit,
      );

      expect(plan.hasOversizedPages, isTrue);
      expect(plan.singleOversizedPages, contains(2));

      // Part containing page 2 should be marked as isSingleOversizedPage
      final partForPage2 = plan.projectedParts.firstWhere((p) => p.startPage <= 2 && p.endPage >= 2);
      expect(partForPage2.startPage, equals(2));
      expect(partForPage2.endPage, equals(2));
      expect(partForPage2.isSingleOversizedPage, isTrue);
    });

    test('4. splitBySize execution generates valid standalone PDF documents in Local Vault', () async {
      final file = await createTestPdf(name: 'exec_split_doc', pageCount: 6);
      final fileSize = file.lengthSync();
      final targetLimit = (fileSize / 2).round();

      final result = await SplitBySizeEngine.splitBySize(
        file: file,
        targetSizeBytes: targetLimit,
        outputTitle: 'TestSplitResult',
      );

      expect(result.totalInputPages, equals(6));
      expect(result.outputFiles.length, greaterThanOrEqualTo(2));
      expect(result.documents.length, equals(result.outputFiles.length));
      expect(result.parts.length, equals(result.outputFiles.length));

      // Verify each generated file exists and is a valid readable PDF
      int totalAccountedPages = 0;
      for (final outFile in result.outputFiles) {
        expect(outFile.existsSync(), isTrue);
        final doc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
        totalAccountedPages += doc.pages.count;
        doc.dispose();
      }
      expect(totalAccountedPages, equals(6));
    });

    test('5. splitBySize packages all generated parts into a valid ZIP archive', () async {
      final file = await createTestPdf(name: 'zip_test_doc', pageCount: 4);
      final fileSize = file.lengthSync();
      final targetLimit = (fileSize / 2).round();

      final result = await SplitBySizeEngine.splitBySize(
        file: file,
        targetSizeBytes: targetLimit,
        outputTitle: 'ZipArchiveDoc',
      );

      expect(result.zipFile, isNotNull);
      expect(result.zipFile!.existsSync(), isTrue);

      final zipBytes = await result.zipFile!.readAsBytes();
      final archive = ZipDecoder().decodeBytes(zipBytes);

      // Verify all output files are present inside the zip archive
      expect(archive.files.length, equals(result.outputFiles.length));
      for (final f in result.outputFiles) {
        final expectedName = f.path.split(RegExp(r'[\\/]')).last;
        expect(archive.files.any((af) => af.name == expectedName), isTrue);
      }
    });

    test('6. splitBySize preserves original document fidelity without compression or alteration', () async {
      final file = await createTestPdf(
        name: 'fidelity_test_doc',
        pageCount: 3,
        pageTexts: [
          'Unique Fidelity Alpha Text 12345',
          'Unique Fidelity Beta Text 67890',
          'Unique Fidelity Gamma Text 99999',
        ],
      );

      final result = await SplitBySizeEngine.splitBySize(
        file: file,
        targetSizeBytes: 10 * 1024 * 1024,
        outputTitle: 'FidelityCheck',
      );

      // Original source file must never be modified or deleted
      expect(file.existsSync(), isTrue);
      expect(result.outputFiles.length, equals(1));

      // Check extracted text from output part
      final outDoc = sf.PdfDocument(inputBytes: result.outputFiles.first.readAsBytesSync());
      expect(outDoc.pages.count, equals(3));
      final extractor = sf.PdfTextExtractor(outDoc);
      final extractedAll = extractor.extractText();
      outDoc.dispose();

      expect(extractedAll.contains('Unique Fidelity Alpha Text 12345'), isTrue);
      expect(extractedAll.contains('Unique Fidelity Beta Text 67890'), isTrue);
      expect(extractedAll.contains('Unique Fidelity Gamma Text 99999'), isTrue);
    });

    test('7. Edge Cases: Empty file and non-existent file throw clear exceptions', () async {
      final emptyFile = File('${tempDir.path}/empty.pdf');
      await emptyFile.writeAsBytes([]);

      expect(
        () => SplitBySizeEngine.splitBySize(file: emptyFile, targetSizeBytes: 1024),
        throwsA(isA<Exception>()),
      );

      final nonExistentFile = File('${tempDir.path}/does_not_exist.pdf');
      expect(
        () => SplitBySizeEngine.splitBySize(file: nonExistentFile, targetSizeBytes: 1024),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('SplitBySizeScreen UI & Separation from Compressor Tests', () {
    testWidgets('8. SplitBySizeScreen displays dedicated UI and NO compressor terminology/icons', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final testFile = createTestPdfSync(name: 'ui_test_doc', pageCount: 5);

      final docProvider = DocumentProvider();
      docProvider.updateSubscriptionStatus(false, 'FREE');

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(useMaterial3: true),
            home: MultiProvider(
              providers: [
                ChangeNotifierProvider<DocumentProvider>.value(value: docProvider),
                ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
              ],
              child: SplitBySizeScreen(
                initialFile: testFile,
                initialFileName: 'ui_test_doc.pdf',
              ),
            ),
          ),
        );
        await Future.delayed(const Duration(milliseconds: 250));
      });

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Verify Header and Title
      expect(find.text('Split by Size'), findsWidgets);

      // Verify no compressor terminology is present
      expect(find.textContaining('Compress', findRichText: true), findsNothing);
      expect(find.textContaining('Quality Slider', findRichText: true), findsNothing);
      expect(find.textContaining('Reduce Quality', findRichText: true), findsNothing);
      expect(find.byIcon(Icons.compress_rounded), findsNothing);

      // Verify presets: 1 MB, 2 MB, 5 MB, 10 MB, 25 MB
      expect(find.text('1 MB'), findsOneWidget);
      expect(find.text('2 MB'), findsOneWidget);
      expect(find.text('5 MB'), findsOneWidget);
      expect(find.text('10 MB'), findsOneWidget);
      expect(find.text('25 MB'), findsOneWidget);

      // Verify Custom Target Size TextField
      expect(find.text('Custom Target Size'), findsOneWidget);

      // Verify Page Distribution Preview section
      expect(find.text('Page Distribution Preview'), findsOneWidget);
      expect(find.text('Current Document Size'), findsOneWidget);
      expect(find.text('Total Pages'), findsOneWidget);

      // Verify Bottom Action Bar uses call_split icon and split label
      expect(find.byIcon(Icons.call_split_rounded), findsWidgets);
      expect(find.textContaining('Split into', findRichText: true), findsOneWidget);
    });
  });
}
