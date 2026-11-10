import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/services/merge_pdf_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  sf.PdfFont getFont() => sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('vertex_merge_test_');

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

  group('MergePdfEngine Unit & Intelligent Features Tests', () {
    test('1. Merges two one-page PDFs into single 2-page document', () async {
      // Create doc1 (1 page)
      final doc1 = sf.PdfDocument();
      doc1.pages.add().graphics.drawString('Doc 1 Page 1', getFont());
      final file1 = File('${tempDir.path}/doc1.pdf')..writeAsBytesSync(await doc1.save());
      doc1.dispose();

      // Create doc2 (1 page)
      final doc2 = sf.PdfDocument();
      doc2.pages.add().graphics.drawString('Doc 2 Page 1', getFont());
      final file2 = File('${tempDir.path}/doc2.pdf')..writeAsBytesSync(await doc2.save());
      doc2.dispose();

      final result = await MergePdfEngine.mergePdfs(
        files: [file1, file2],
        outputTitle: 'Merged_Two_Single_Pages',
      );

      expect(result.telemetry.inputFilesCount, equals(2));
      expect(result.telemetry.inputPagesCount, equals(2));
      expect(result.telemetry.outputPageCount, equals(2));
      expect(result.outputFile.existsSync(), isTrue);
      expect(await result.outputFile.length(), greaterThan(0));

      final verify = sf.PdfDocument(inputBytes: result.outputFile.readAsBytesSync());
      expect(verify.pages.count, equals(2));
      verify.dispose();
    });

    test('2. Merges multiple PDFs with different page counts and preserves page sizes', () async {
      // Doc A: 2 pages of A4 (595.28 x 841.89)
      final docA = sf.PdfDocument();
      docA.pageSettings.size = sf.PdfPageSize.a4;
      docA.pages.add().graphics.drawString('Page A1 (A4)', getFont());
      docA.pages.add().graphics.drawString('Page A2 (A4)', getFont());
      final fileA = File('${tempDir.path}/docA.pdf')..writeAsBytesSync(await docA.save());
      docA.dispose();

      // Doc B: 3 pages of Letter (612 x 792)
      final docB = sf.PdfDocument();
      docB.pageSettings.size = sf.PdfPageSize.letter;
      docB.pages.add().graphics.drawString('Page B1 (Letter)', getFont());
      docB.pages.add().graphics.drawString('Page B2 (Letter)', getFont());
      docB.pages.add().graphics.drawString('Page B3 (Letter)', getFont());
      final fileB = File('${tempDir.path}/docB.pdf')..writeAsBytesSync(await docB.save());
      docB.dispose();

      final result = await MergePdfEngine.mergePdfs(
        files: [fileA, fileB],
        outputTitle: 'Multi_Format_Merge',
      );

      expect(result.telemetry.outputPageCount, equals(5));

      final verify = sf.PdfDocument(inputBytes: result.outputFile.readAsBytesSync());
      expect(verify.pages.count, equals(5));

      // Page 1 should be A4 width ~595
      expect((verify.pages[0].size.width - 595.28).abs(), lessThan(2));
      // Page 3 should be Letter width ~612
      expect((verify.pages[2].size.width - 612).abs(), lessThan(2));
      verify.dispose();
    });

    test('3. Handles portrait and landscape mixed orientations seamlessly', () async {
      // Doc Portrait
      final docP = sf.PdfDocument();
      docP.pageSettings.orientation = sf.PdfPageOrientation.portrait;
      docP.pages.add().graphics.drawString('Portrait Page', getFont());
      final fileP = File('${tempDir.path}/portrait.pdf')..writeAsBytesSync(await docP.save());
      docP.dispose();

      // Doc Landscape
      final docL = sf.PdfDocument();
      docL.pageSettings.orientation = sf.PdfPageOrientation.landscape;
      docL.pageSettings.size = sf.PdfPageSize.a4;
      docL.pages.add().graphics.drawString('Landscape Page', getFont());
      final fileL = File('${tempDir.path}/landscape.pdf')..writeAsBytesSync(await docL.save());
      docL.dispose();

      final analysis = await MergePdfEngine.analyzeDocumentSet([fileP, fileL]);
      expect(analysis.hasMixedOrientations, isTrue);

      final result = await MergePdfEngine.mergePdfs(
        files: [fileP, fileL],
        outputTitle: 'Mixed_Orientations_Result',
      );

      expect(result.telemetry.outputPageCount, equals(2));
      final verify = sf.PdfDocument(inputBytes: result.outputFile.readAsBytesSync());
      // Page 1 is Portrait
      final p1 = verify.pages[0];
      final isP1Rot = p1.rotation == sf.PdfPageRotateAngle.rotateAngle90 || p1.rotation == sf.PdfPageRotateAngle.rotateAngle270;
      final effW1 = isP1Rot ? p1.size.height : p1.size.width;
      final effH1 = isP1Rot ? p1.size.width : p1.size.height;
      expect(effH1, greaterThan(effW1));

      // Page 2 is Landscape
      final p2 = verify.pages[1];
      final isP2Rot = p2.rotation == sf.PdfPageRotateAngle.rotateAngle90 || p2.rotation == sf.PdfPageRotateAngle.rotateAngle270;
      final effW2 = isP2Rot ? p2.size.height : p2.size.width;
      final effH2 = isP2Rot ? p2.size.width : p2.size.height;
      expect(effW2, greaterThan(effH2));
      verify.dispose();
    });

    test('4. Rejects empty input list or list with fewer than 2 files', () async {
      expect(
        () => MergePdfEngine.mergePdfs(files: []),
        throwsA(isA<MergePdfException>()),
      );

      final dummyFile = File('${tempDir.path}/single.pdf')..writeAsBytesSync([1, 2, 3]);
      expect(
        () => MergePdfEngine.mergePdfs(files: [dummyFile]),
        throwsA(isA<MergePdfException>()),
      );
    });

    test('5. Rejects corrupted or non-PDF files with specific diagnostic error', () async {
      final validDoc = sf.PdfDocument();
      validDoc.pages.add().graphics.drawString('Valid PDF', getFont());
      final validFile = File('${tempDir.path}/valid.pdf')..writeAsBytesSync(await validDoc.save());
      validDoc.dispose();

      final corruptFile = File('${tempDir.path}/corrupt.pdf')..writeAsStringSync('NOT A PDF PAYLOAD');

      expect(
        () => MergePdfEngine.mergePdfs(files: [validFile, corruptFile]),
        throwsA(predicate((e) =>
            e is MergePdfException &&
            e.toString().contains('corrupted or not a valid PDF'))),
      );
    });

    test('6. Handles password-protected encrypted PDF with valid password', () async {
      // Normal PDF
      final doc1 = sf.PdfDocument();
      doc1.pages.add().graphics.drawString('Unprotected Page', getFont());
      final file1 = File('${tempDir.path}/unprot.pdf')..writeAsBytesSync(await doc1.save());
      doc1.dispose();

      // Protected PDF
      final doc2 = sf.PdfDocument();
      doc2.security.userPassword = 'SecretPassword123';
      doc2.security.ownerPassword = 'AdminPassword456';
      doc2.security.encryptionOptions = sf.PdfEncryptionOptions.encryptAllContents;
      doc2.security.algorithm = sf.PdfEncryptionAlgorithm.aesx256Bit;
      doc2.pages.add().graphics.drawString('Protected Page Secret Content', getFont());
      final file2 = File('${tempDir.path}/protected.pdf')..writeAsBytesSync(await doc2.save());
      doc2.dispose();

      // Analysis identifies encryption
      final analysis = await MergePdfEngine.analyzeSingleDocument(file2);
      expect(analysis.isEncrypted, isTrue);

      // Merge fails without password
      expect(
        () => MergePdfEngine.mergePdfs(files: [file1, file2]),
        throwsA(isA<MergePdfException>()),
      );

      // Merge succeeds with valid password
      final result = await MergePdfEngine.mergePdfs(
        files: [file1, file2],
        passwords: {file2.path: 'SecretPassword123'},
        outputTitle: 'Unlocked_Merge_Result',
      );

      expect(result.telemetry.outputPageCount, equals(2));
      final verify = sf.PdfDocument(inputBytes: result.outputFile.readAsBytesSync());
      expect(verify.pages.count, equals(2));
      verify.dispose();
    });

    test('7. Detects duplicate pages across documents and allows exclusion', () async {
      // Document 1 with page X
      final doc1 = sf.PdfDocument();
      doc1.pages.add().graphics.drawString('Unique Introduction Page 1', getFont());
      doc1.pages.add().graphics.drawString('Shared Terms and Conditions Page', getFont());
      final file1 = File('${tempDir.path}/contract_v1.pdf')..writeAsBytesSync(await doc1.save());
      doc1.dispose();

      // Document 2 with exact duplicate of Shared Terms and Conditions
      final doc2 = sf.PdfDocument();
      doc2.pages.add().graphics.drawString('Shared Terms and Conditions Page', getFont());
      doc2.pages.add().graphics.drawString('Unique Signature Page 2', getFont());
      final file2 = File('${tempDir.path}/contract_v2.pdf')..writeAsBytesSync(await doc2.save());
      doc2.dispose();

      final analysis = await MergePdfEngine.analyzeDocumentSet([file1, file2]);
      expect(analysis.duplicateCandidates.isNotEmpty, isTrue);
      expect(analysis.duplicateCandidates.first.targetFileName, equals('contract_v2.pdf'));
      expect(analysis.duplicateCandidates.first.targetPageIndex, equals(1));

      // Merge with duplicate omitted (target page: file index 1, page 1 -> key '1-1')
      final result = await MergePdfEngine.mergePdfs(
        files: [file1, file2],
        excludedPageKeys: {'1-1'},
        outputTitle: 'Deduplicated_Merge',
      );

      // 4 input pages minus 1 omitted duplicate = exactly 3 output pages
      expect(result.telemetry.inputPagesCount, equals(4));
      expect(result.telemetry.duplicatesOmitted, equals(1));
      expect(result.telemetry.outputPageCount, equals(3));

      final verify = sf.PdfDocument(inputBytes: result.outputFile.readAsBytesSync());
      expect(verify.pages.count, equals(3));
      verify.dispose();
    });

    test('8. Recommends natural ordering for numbered document filenames', () async {
      final dummyDoc = sf.PdfDocument();
      dummyDoc.pages.add().graphics.drawString('Sample', getFont());
      final bytes = await dummyDoc.save();
      dummyDoc.dispose();

      final file3 = File('${tempDir.path}/report_part_3.pdf')..writeAsBytesSync(bytes);
      final file1 = File('${tempDir.path}/report_part_1.pdf')..writeAsBytesSync(bytes);
      final file2 = File('${tempDir.path}/report_part_2.pdf')..writeAsBytesSync(bytes);

      // Given in non-natural order [part 3, part 1, part 2]
      final analysis = await MergePdfEngine.analyzeDocumentSet([file3, file1, file2]);
      expect(analysis.recommendation, isNotNull);
      // Recommended indices should point to [part 1 (index 1), part 2 (index 2), part 3 (index 0)]
      expect(analysis.recommendation!.recommendedFileIndices, equals([1, 2, 0]));
    });

    test('9. Real PDF Multi-Document Sequence Verification (PDF B, A, C -> B1, B2, A1, A2, C1)', () async {
      // PDF A: pages A1 and A2
      final docA = sf.PdfDocument();
      docA.pages.add().graphics.drawString('Content-Marker: Page A1', getFont());
      docA.pages.add().graphics.drawString('Content-Marker: Page A2', getFont());
      final fileA = File('${tempDir.path}/PDF_A.pdf')..writeAsBytesSync(await docA.save());
      docA.dispose();

      // PDF B: pages B1 and B2
      final docB = sf.PdfDocument();
      docB.pages.add().graphics.drawString('Content-Marker: Page B1', getFont());
      docB.pages.add().graphics.drawString('Content-Marker: Page B2', getFont());
      final fileB = File('${tempDir.path}/PDF_B.pdf')..writeAsBytesSync(await docB.save());
      docB.dispose();

      // PDF C: page C1
      final docC = sf.PdfDocument();
      docC.pages.add().graphics.drawString('Content-Marker: Page C1', getFont());
      final fileC = File('${tempDir.path}/PDF_C.pdf')..writeAsBytesSync(await docC.save());
      docC.dispose();

      // Merge in exact requested order: B, A, C
      final result = await MergePdfEngine.mergePdfs(
        files: [fileB, fileA, fileC],
        outputTitle: 'BAC_Order_Verified',
      );

      // Output must be exactly 5 pages
      expect(result.telemetry.outputPageCount, equals(5));

      final verify = sf.PdfDocument(inputBytes: result.outputFile.readAsBytesSync());
      expect(verify.pages.count, equals(5));

      final extractor = sf.PdfTextExtractor(verify);
      final p1Text = extractor.extractText(startPageIndex: 0, endPageIndex: 0);
      final p2Text = extractor.extractText(startPageIndex: 1, endPageIndex: 1);
      final p3Text = extractor.extractText(startPageIndex: 2, endPageIndex: 2);
      final p4Text = extractor.extractText(startPageIndex: 3, endPageIndex: 3);
      final p5Text = extractor.extractText(startPageIndex: 4, endPageIndex: 4);
      verify.dispose();

      // Verify exact page sequence: B1, B2, A1, A2, C1
      expect(p1Text, contains('Content-Marker: Page B1'));
      expect(p2Text, contains('Content-Marker: Page B2'));
      expect(p3Text, contains('Content-Marker: Page A1'));
      expect(p4Text, contains('Content-Marker: Page A2'));
      expect(p5Text, contains('Content-Marker: Page C1'));
    });

    test('10. Batch merge successfully combines multiple distinct groups', () async {
      final doc = sf.PdfDocument();
      doc.pages.add().graphics.drawString('Batch Page', getFont());
      final f1 = File('${tempDir.path}/batch_f1.pdf')..writeAsBytesSync(await doc.save());
      final f2 = File('${tempDir.path}/batch_f2.pdf')..writeAsBytesSync(await doc.save());
      final f3 = File('${tempDir.path}/batch_f3.pdf')..writeAsBytesSync(await doc.save());
      final f4 = File('${tempDir.path}/batch_f4.pdf')..writeAsBytesSync(await doc.save());
      doc.dispose();

      final batchResults = await MergePdfEngine.batchMerge(
        batches: [
          [f1, f2],
          [f3, f4],
        ],
        batchTitles: ['Group_Alpha', 'Group_Beta'],
      );

      expect(batchResults.length, equals(2));
      expect(batchResults[0].telemetry.outputPageCount, equals(2));
      expect(batchResults[1].telemetry.outputPageCount, equals(2));
      expect(batchResults[0].document.title, equals('Group_Alpha'));
      expect(batchResults[1].document.title, equals('Group_Beta'));
    });
  });
}
