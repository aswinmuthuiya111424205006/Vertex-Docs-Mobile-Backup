import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/services/split_pdf_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  sf.PdfFont getFont() => sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('vertex_split_test_');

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

  /// Helper to generate a multi-page test PDF file
  Future<File> createTestPdf({
    required String name,
    required int pageCount,
    Size? pageSize,
  }) async {
    final doc = sf.PdfDocument();
    if (pageSize != null) {
      doc.pageSettings.size = pageSize;
    }
    for (int i = 1; i <= pageCount; i++) {
      final page = doc.pages.add();
      page.graphics.drawString('Test File: $name - Page $i', getFont());
    }
    final file = File('${tempDir.path}/$name');
    final bytes = await doc.save();
    await file.writeAsBytes(bytes, flush: true);
    doc.dispose();
    return file;
  }

  group('SplitPdfEngine Analysis & Planning Unit Tests', () {
    test('1. analyzePdf correctly extracts page count, dimensions, and format', () async {
      final file = await createTestPdf(
        name: 'test_a4_5p.pdf',
        pageCount: 5,
        pageSize: sf.PdfPageSize.a4,
      );

      final analysis = await SplitPdfEngine.analyzePdf(file: file);

      expect(analysis.isValid, isTrue);
      expect(analysis.pageCount, equals(5));
      expect(analysis.pages.length, equals(5));
      expect(analysis.pages.first.pageIndex, equals(1));
      expect(analysis.pages.first.formatDescription, equals('A4'));
      expect(analysis.isEncrypted, isFalse);
    });

    test('2. planChunks generates accurate plans for everyPage mode', () {
      final plans = SplitPdfEngine.planChunks(
        totalPages: 4,
        baseTitle: 'Invoice',
        strategy: SplitStrategy.everyPage,
      );

      expect(plans.length, equals(4));
      expect(plans[0].pageNumbers, equals([1]));
      expect(plans[0].suggestedFileName, equals('Invoice_Page_1.pdf'));
      expect(plans[3].pageNumbers, equals([4]));
      expect(plans[3].suggestedFileName, equals('Invoice_Page_4.pdf'));
    });

    test('3. planChunks generates accurate plans for customRanges mode', () {
      final plans = SplitPdfEngine.planChunks(
        totalPages: 8,
        baseTitle: 'Report',
        strategy: SplitStrategy.customRanges,
        rangeString: '1-2, 3-5, 6-8',
      );

      expect(plans.length, equals(3));
      expect(plans[0].pageNumbers, equals([1, 2]));
      expect(plans[0].suggestedFileName, equals('Report_Part_1_pages_1-2.pdf'));
      expect(plans[1].pageNumbers, equals([3, 4, 5]));
      expect(plans[1].suggestedFileName, equals('Report_Part_2_pages_3-5.pdf'));
      expect(plans[2].pageNumbers, equals([6, 7, 8]));
      expect(plans[2].suggestedFileName, equals('Report_Part_3_pages_6-8.pdf'));
    });

    test('4. planChunks generates accurate plans for fixedInterval mode', () {
      // 5 pages with fixed interval = 2 -> [1, 2], [3, 4], [5]
      final plans = SplitPdfEngine.planChunks(
        totalPages: 5,
        baseTitle: 'Contract',
        strategy: SplitStrategy.fixedInterval,
        fixedInterval: 2,
      );

      expect(plans.length, equals(3));
      expect(plans[0].pageNumbers, equals([1, 2]));
      expect(plans[1].pageNumbers, equals([3, 4]));
      expect(plans[2].pageNumbers, equals([5]));
    });

    test('5. planChunks handles selectedPages mode', () {
      final plans = SplitPdfEngine.planChunks(
        totalPages: 6,
        baseTitle: 'Presentation',
        strategy: SplitStrategy.selectedPages,
        selectedPages: [2, 5],
      );

      expect(plans.length, equals(2));
      expect(plans[0].pageNumbers, equals([2]));
      expect(plans[0].suggestedFileName, equals('Presentation_Page_2.pdf'));
      expect(plans[1].pageNumbers, equals([5]));
      expect(plans[1].suggestedFileName, equals('Presentation_Page_5.pdf'));
    });
  });

  group('SplitPdfEngine Real Execution & Verification Tests', () {
    test('6. Splits 5-page PDF into 5 individual single-page files and verifies disk output', () async {
      final sourceFile = await createTestPdf(
        name: 'source_5pages.pdf',
        pageCount: 5,
      );

      final plans = SplitPdfEngine.planChunks(
        totalPages: 5,
        baseTitle: 'Split5',
        strategy: SplitStrategy.everyPage,
      );

      final progressSteps = <String>[];
      final result = await SplitPdfEngine.splitPdf(
        file: sourceFile,
        plans: plans,
        onProgress: (p, step) => progressSteps.add(step),
      );

      expect(result.documents.length, equals(5));
      expect(result.outputFiles.length, equals(5));
      expect(result.telemetry.totalInputPages, equals(5));
      expect(result.telemetry.totalOutputFiles, equals(5));
      expect(result.telemetry.durationMs, greaterThanOrEqualTo(0));
      expect(progressSteps, isNotEmpty);

      // Verify each individual part on disk
      for (int i = 0; i < 5; i++) {
        final partFile = result.outputFiles[i];
        expect(partFile.existsSync(), isTrue);
        expect(await partFile.length(), greaterThan(0));

        final doc = sf.PdfDocument(inputBytes: await partFile.readAsBytes());
        expect(doc.pages.count, equals(1));
        doc.dispose();

        expect(result.documents[i].fileName, equals('Split5_Page_${i + 1}.pdf'));
      }
    });

    test('7. Splits 6-page PDF by custom ranges "1-2, 3-5, 6" into 3 valid multi-page parts', () async {
      final sourceFile = await createTestPdf(
        name: 'source_6pages.pdf',
        pageCount: 6,
      );

      final plans = SplitPdfEngine.planChunks(
        totalPages: 6,
        baseTitle: 'CustomRangeDoc',
        strategy: SplitStrategy.customRanges,
        rangeString: '1-2, 3-5, 6',
      );

      final result = await SplitPdfEngine.splitPdf(
        file: sourceFile,
        plans: plans,
      );

      expect(result.documents.length, equals(3));
      expect(result.outputFiles.length, equals(3));

      // Part 1: pages 1-2
      final doc1 = sf.PdfDocument(inputBytes: await result.outputFiles[0].readAsBytes());
      expect(doc1.pages.count, equals(2));
      doc1.dispose();

      // Part 2: pages 3-5
      final doc2 = sf.PdfDocument(inputBytes: await result.outputFiles[1].readAsBytes());
      expect(doc2.pages.count, equals(3));
      doc2.dispose();

      // Part 3: page 6
      final doc3 = sf.PdfDocument(inputBytes: await result.outputFiles[2].readAsBytes());
      expect(doc3.pages.count, equals(1));
      doc3.dispose();
    });

    test('8. Splits 6-page PDF with fixed interval = 2 into 3 equal parts', () async {
      final sourceFile = await createTestPdf(
        name: 'source_fixed_interval.pdf',
        pageCount: 6,
      );

      final plans = SplitPdfEngine.planChunks(
        totalPages: 6,
        baseTitle: 'IntervalDoc',
        strategy: SplitStrategy.fixedInterval,
        fixedInterval: 2,
      );

      final result = await SplitPdfEngine.splitPdf(
        file: sourceFile,
        plans: plans,
      );

      expect(result.documents.length, equals(3));
      for (final file in result.outputFiles) {
        final doc = sf.PdfDocument(inputBytes: await file.readAsBytes());
        expect(doc.pages.count, equals(2));
        doc.dispose();
      }
    });

    test('9. Operation cancellation aborts cleanly when isCancelled returns true', () async {
      final sourceFile = await createTestPdf(
        name: 'source_cancel.pdf',
        pageCount: 5,
      );

      final plans = SplitPdfEngine.planChunks(
        totalPages: 5,
        baseTitle: 'CancelDoc',
        strategy: SplitStrategy.everyPage,
      );

      expect(
        () async => await SplitPdfEngine.splitPdf(
          file: sourceFile,
          plans: plans,
          isCancelled: () => true,
        ),
        throwsA(isA<Exception>()),
      );
    });
  });
}
