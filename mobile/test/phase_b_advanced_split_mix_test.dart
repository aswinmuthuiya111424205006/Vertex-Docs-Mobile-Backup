import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/services/advanced_split_mix_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  sf.PdfFont getFont() => sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('vertex_phase_b_test_');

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

  Future<File> createTestPdf({
    required String name,
    required int pageCount,
    List<String>? pageTexts,
    List<Map<String, dynamic>>? bookmarks,
    Size? pageSize,
  }) async {
    final doc = sf.PdfDocument();
    if (pageSize != null) {
      if (pageSize.width > pageSize.height) {
        doc.pageSettings.orientation = sf.PdfPageOrientation.landscape;
      }
      doc.pageSettings.size = pageSize;
    }

    final createdPages = <sf.PdfPage>[];
    for (int i = 1; i <= pageCount; i++) {
      final page = doc.pages.add();
      createdPages.add(page);
      final text = (pageTexts != null && i - 1 < pageTexts.length)
          ? pageTexts[i - 1]
          : 'Document $name - Page $i';
      page.graphics.drawString(
        text,
        getFont(),
        bounds: const Rect.fromLTWH(20, 20, 400, 40),
      );
    }

    if (bookmarks != null) {
      for (final bmData in bookmarks) {
        final title = bmData['title'] as String;
        final pageIdx = (bmData['pageIndex'] as int) - 1;
        final bm = doc.bookmarks.add(title);
        bm.destination = sf.PdfDestination(createdPages[pageIdx], const Offset(0, 0));
      }
    }

    final file = File('${tempDir.path}/$name');
    final bytes = await doc.save();
    await file.writeAsBytes(bytes, flush: true);
    doc.dispose();
    return file;
  }

  group('Phase B - 1. Alternate & Mix Engine Tests', () {
    test('previewSequence generates correct interleaved pattern', () {
      final seq = AlternateMixEngine.previewSequence(
        countA: 3,
        countB: 3,
        reverseA: false,
        reverseB: false,
      );
      expect(seq, equals(['A1', 'B1', 'A2', 'B2', 'A3', 'B3']));
    });

    test('previewSequence supports reverse B for duplex scanners', () {
      final seq = AlternateMixEngine.previewSequence(
        countA: 3,
        countB: 3,
        reverseA: false,
        reverseB: true,
      );
      expect(seq, equals(['A1', 'B3', 'A2', 'B2', 'A3', 'B1']));
    });

    test('previewSequence supports unmatched page strategies (append, blank, drop)', () {
      final appendSeq = AlternateMixEngine.previewSequence(
        countA: 3,
        countB: 1,
        unmatched: UnmatchedPageBehavior.append,
      );
      expect(appendSeq, equals(['A1', 'B1', 'A2', 'A3']));

      final blankSeq = AlternateMixEngine.previewSequence(
        countA: 3,
        countB: 1,
        unmatched: UnmatchedPageBehavior.alternateBlank,
      );
      expect(blankSeq, equals(['A1', 'B1', 'A2', 'Blank', 'A3', 'Blank']));

      final dropSeq = AlternateMixEngine.previewSequence(
        countA: 3,
        countB: 1,
        unmatched: UnmatchedPageBehavior.drop,
      );
      expect(dropSeq, equals(['A1', 'B1', 'A2', 'A3']));
    });

    test('alternateAndMix creates a valid merged PDF file', () async {
      final fileA = await createTestPdf(name: 'fronts.pdf', pageCount: 2);
      final fileB = await createTestPdf(name: 'backs.pdf', pageCount: 2);

      final result = await AlternateMixEngine.alternateAndMix(
        fileA: fileA,
        fileB: fileB,
        reverseB: false,
      );

      expect(result.pageCount, equals(4));
      expect(result.sizeBytes, greaterThan(0));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: File(result.document.storagePath!).readAsBytesSync());
      expect(verifyDoc.pages.count, equals(4));
      verifyDoc.dispose();
    });
  });

  group('Phase B - 2. Split by Bookmarks Engine Tests', () {
    test('extractBookmarks extracts outline titles and page numbers', () async {
      final file = await createTestPdf(
        name: 'bookmarked_manual.pdf',
        pageCount: 6,
        bookmarks: [
          {'title': 'Chapter 1: Intro', 'pageIndex': 1},
          {'title': 'Chapter 2: Setup', 'pageIndex': 3},
          {'title': 'Chapter 3: Advanced', 'pageIndex': 5},
        ],
      );

      final bookmarks = await SplitByBookmarkEngine.extractBookmarks(file);
      expect(bookmarks.length, equals(3));
      expect(bookmarks[0].title, equals('Chapter 1: Intro'));
      expect(bookmarks[0].pageNumber, equals(1));
      expect(bookmarks[1].title, equals('Chapter 2: Setup'));
      expect(bookmarks[1].pageNumber, equals(3));
      expect(bookmarks[2].title, equals('Chapter 3: Advanced'));
      expect(bookmarks[2].pageNumber, equals(5));
    });

    test('splitByBookmarks creates segmented files for each chapter', () async {
      final file = await createTestPdf(
        name: 'bookmarked_doc.pdf',
        pageCount: 5,
        bookmarks: [
          {'title': 'Part A', 'pageIndex': 1},
          {'title': 'Part B', 'pageIndex': 3},
        ],
      );

      final result = await SplitByBookmarkEngine.splitByBookmarks(
        file: file,
        targetLevel: 1,
      );

      expect(result.documents.length, equals(2));
      // Part A has pages 1 to 2
      final doc1 = sf.PdfDocument(inputBytes: File(result.documents[0].storagePath!).readAsBytesSync());
      expect(doc1.pages.count, equals(2));
      doc1.dispose();

      // Part B has pages 3 to 5 (3 pages)
      final doc2 = sf.PdfDocument(inputBytes: File(result.documents[1].storagePath!).readAsBytesSync());
      expect(doc2.pages.count, equals(3));
      doc2.dispose();
    });
  });

  group('Phase B - 3. Split in Half Engine Tests', () {
    test('splitDocumentInHalf splits document evenly into Part 1 and Part 2', () async {
      final file = await createTestPdf(name: 'doc_4p.pdf', pageCount: 4);

      final result = await SplitInHalfEngine.splitDocumentInHalf(file: file);
      expect(result.documents.length, equals(2));

      final part1 = sf.PdfDocument(inputBytes: File(result.documents[0].storagePath!).readAsBytesSync());
      expect(part1.pages.count, equals(2));
      part1.dispose();

      final part2 = sf.PdfDocument(inputBytes: File(result.documents[1].storagePath!).readAsBytesSync());
      expect(part2.pages.count, equals(2));
      part2.dispose();
    });

    test('splitPagesInHalf (vertical cut) doubles page count for 2-up spreads', () async {
      final file = await createTestPdf(
        name: 'booklet_spread.pdf',
        pageCount: 2,
        pageSize: const Size(600, 400),
      );

      final result = await SplitInHalfEngine.splitPagesInHalf(
        file: file,
        isVertical: true,
      );

      expect(result.pageCount, equals(4)); // 2 original pages * 2 = 4 cut pages
      final cutDoc = sf.PdfDocument(inputBytes: File(result.document.storagePath!).readAsBytesSync());
      expect(cutDoc.pages.count, equals(4));
      // Each cut page width should be approximately 300
      expect(cutDoc.pages[0].size.width, closeTo(300, 1.0));
      cutDoc.dispose();
    });

    test('splitPagesInHalf (horizontal cut) bisects top and bottom halves', () async {
      final file = await createTestPdf(
        name: 'horizontal_slides.pdf',
        pageCount: 1,
        pageSize: const Size(400, 600),
      );

      final result = await SplitInHalfEngine.splitPagesInHalf(
        file: file,
        isVertical: false,
      );

      expect(result.pageCount, equals(2)); // 1 page -> 2 halves
      final cutDoc = sf.PdfDocument(inputBytes: File(result.document.storagePath!).readAsBytesSync());
      expect(cutDoc.pages.count, equals(2));
      // Each cut page height should be approximately 300
      expect(cutDoc.pages[0].size.height, closeTo(300, 1.0));
      cutDoc.dispose();
    });
  });

  group('Phase B - 4. Split by Size Engine Tests', () {
    test('splitBySize partitions pages into chunks under target size limit', () async {
      final file = await createTestPdf(name: 'multi_size.pdf', pageCount: 10);
      final fileSize = file.lengthSync();

      // Set target size to half the document size
      final targetSize = (fileSize * 0.6).round();
      final result = await SplitBySizeEngine.splitBySize(
        file: file,
        targetSizeBytes: targetSize,
      );

      expect(result.documents.length, greaterThanOrEqualTo(2));
      int totalExtractedPages = 0;
      for (final doc in result.documents) {
        final d = sf.PdfDocument(inputBytes: File(doc.storagePath!).readAsBytesSync());
        totalExtractedPages += d.pages.count;
        d.dispose();
      }
      expect(totalExtractedPages, equals(10));
    });
  });

  group('Phase B - 5. Split by Text Engine Tests', () {
    test('findTextMatches finds pages containing target keyword', () async {
      final file = await createTestPdf(
        name: 'invoices_batch.pdf',
        pageCount: 4,
        pageTexts: [
          'Invoice #1001 for Client Alpha',
          'Details of services and items',
          'Invoice #1002 for Client Beta',
          'Invoice #1003 for Client Gamma',
        ],
      );

      final matches = await SplitByTextEngine.findTextMatches(
        file: file,
        pattern: 'Invoice',
      );

      expect(matches.length, equals(3));
      expect(matches[0].pageNumber, equals(1));
      expect(matches[1].pageNumber, equals(3));
      expect(matches[2].pageNumber, equals(4));
    });

    test('splitByText separates document at matching pages', () async {
      final file = await createTestPdf(
        name: 'invoices_split.pdf',
        pageCount: 4,
        pageTexts: [
          'Invoice #101 Page 1',
          'Service details and itemized hours',
          'Invoice #102 Page 1',
          'Invoice #103 Page 1',
        ],
      );

      final result = await SplitByTextEngine.splitByText(
        file: file,
        pattern: 'Invoice',
      );

      expect(result.documents.length, equals(3));
      // Part 1: Pages 1 and 2 (Invoice 101)
      final doc1 = sf.PdfDocument(inputBytes: File(result.documents[0].storagePath!).readAsBytesSync());
      expect(doc1.pages.count, equals(2));
      doc1.dispose();

      // Part 2: Page 3 (Invoice 102)
      final doc2 = sf.PdfDocument(inputBytes: File(result.documents[1].storagePath!).readAsBytesSync());
      expect(doc2.pages.count, equals(1));
      doc2.dispose();

      // Part 3: Page 4 (Invoice 103)
      final doc3 = sf.PdfDocument(inputBytes: File(result.documents[2].storagePath!).readAsBytesSync());
      expect(doc3.pages.count, equals(1));
      doc3.dispose();
    });
  });
}
