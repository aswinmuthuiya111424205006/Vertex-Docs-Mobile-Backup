import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/organize_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/organize_pdf_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;
  late File samplePdfB;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('organize_pdf_test_');

    // Create Sample PDF A (3 pages with text)
    final docA = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      final page = docA.pages.add();
      page.graphics.drawString(
        'Page $i Content of Doc A',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 18),
        bounds: const Rect.fromLTWH(50, 50, 400, 50),
      );
    }
    final bytesA = await docA.save();
    docA.dispose();
    samplePdf = File('${tempDir.path}/sample_a.pdf');
    await samplePdf.writeAsBytes(bytesA);

    // Create Sample PDF B (2 pages with text)
    final docB = sf.PdfDocument();
    for (int i = 1; i <= 2; i++) {
      final page = docB.pages.add();
      page.graphics.drawString(
        'Page $i Content of Doc B',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 18),
        bounds: const Rect.fromLTWH(50, 50, 400, 50),
      );
    }
    final bytesB = await docB.save();
    docB.dispose();
    samplePdfB = File('${tempDir.path}/sample_b.pdf');
    await samplePdfB.writeAsBytes(bytesB);
  });

  tearDownAll(() async {
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  group('OrganizePdfEngine Validation & Structural Analysis Tests', () {
    test('1. Validates valid multi-page PDF with correct metrics', () async {
      final validation = await OrganizePdfEngine.validatePdf(samplePdf);
      expect(validation.isValid, isTrue);
      expect(validation.pageCount, equals(3));
      expect(validation.sizeBytes, greaterThan(0));
      expect(validation.isEncrypted, isFalse);
      expect(validation.isCorrupted, isFalse);
      expect(validation.errorMessage, isNull);
    });

    test('2. Validates non-existent file gracefully', () async {
      final nonExistent = File('${tempDir.path}/ghost_file.pdf');
      final validation = await OrganizePdfEngine.validatePdf(nonExistent);
      expect(validation.isValid, isFalse);
      expect(validation.errorMessage, contains('does not exist'));
    });

    test('3. Validates empty (0-byte) file', () async {
      final emptyFile = File('${tempDir.path}/empty.pdf');
      await emptyFile.writeAsBytes([]);
      final validation = await OrganizePdfEngine.validatePdf(emptyFile);
      expect(validation.isValid, isFalse);
      expect(validation.errorMessage, contains('empty'));
    });

    test('4. Validates corrupt / non-PDF file header', () async {
      final corruptFile = File('${tempDir.path}/corrupt.pdf');
      await corruptFile.writeAsString('THIS IS NOT A VALID PDF FILE AT ALL');
      final validation = await OrganizePdfEngine.validatePdf(corruptFile);
      expect(validation.isValid, isFalse);
      expect(validation.isCorrupted, isTrue);
      expect(validation.errorMessage, contains('%PDF'));
    });

    test('5. InspectPages returns correct page dimensions and initial rotations', () async {
      final details = await OrganizePdfEngine.inspectPages(samplePdf);
      expect(details.length, equals(3));
      for (int i = 0; i < details.length; i++) {
        expect(details[i].index, equals(i));
        expect(details[i].originalPageIndex, equals(i));
        expect(details[i].rotation, equals(0));
        expect(details[i].width, greaterThan(0));
        expect(details[i].height, greaterThan(0));
      }
    });
  });

  group('Real PDF Page Operations & Output Verification Tests', () {
    test('1. Reorder Pages: Changes actual PDF page sequence', () async {
      // Reorder 3 pages: [0, 1, 2] -> [2, 0, 1]
      final items = [
        OrganizePageItem(originalPageIndex: 2, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 0, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 1, sourceFile: samplePdf),
      ];

      final result = await OrganizePdfEngine.process(
        file: samplePdf,
        pages: items,
        outputTitle: 'reordered_output',
      );

      expect(result.pageCount, equals(3));
      final outputFile = File(result.document.storagePath!);
      expect(await outputFile.exists(), isTrue);

      final outDoc = sf.PdfDocument(inputBytes: await outputFile.readAsBytes());
      expect(outDoc.pages.count, equals(3));

      // Extract and verify text order
      final extractor = sf.PdfTextExtractor(outDoc);
      final textPage1 = extractor.extractText(startPageIndex: 0, endPageIndex: 0);
      final textPage2 = extractor.extractText(startPageIndex: 1, endPageIndex: 1);
      final textPage3 = extractor.extractText(startPageIndex: 2, endPageIndex: 2);
      outDoc.dispose();

      expect(textPage1, contains('Page 3 Content of Doc A'));
      expect(textPage2, contains('Page 1 Content of Doc A'));
      expect(textPage3, contains('Page 2 Content of Doc A'));
    });

    test('2. Rotate Pages: Applies genuine rotation to output pages', () async {
      final items = [
        OrganizePageItem(originalPageIndex: 0, rotation: 90, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 1, rotation: 180, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 2, rotation: 270, sourceFile: samplePdf),
      ];

      final result = await OrganizePdfEngine.process(
        file: samplePdf,
        pages: items,
        outputTitle: 'rotated_output',
      );

      final outputFile = File(result.document.storagePath!);
      final outDoc = sf.PdfDocument(inputBytes: await outputFile.readAsBytes());
      expect(outDoc.pages.count, equals(3));

      expect(outDoc.pages[0].rotation, equals(sf.PdfPageRotateAngle.rotateAngle90));
      expect(outDoc.pages[1].rotation, equals(sf.PdfPageRotateAngle.rotateAngle180));
      expect(outDoc.pages[2].rotation, equals(sf.PdfPageRotateAngle.rotateAngle270));
      outDoc.dispose();
    });

    test('3. Duplicate Pages: Generates identical duplicate pages in output', () async {
      final items = [
        OrganizePageItem(originalPageIndex: 0, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 0, isDuplicate: true, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 1, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 2, sourceFile: samplePdf),
      ];

      final result = await OrganizePdfEngine.process(
        file: samplePdf,
        pages: items,
        outputTitle: 'duplicated_output',
      );

      expect(result.pageCount, equals(4));
      final outputFile = File(result.document.storagePath!);
      final outDoc = sf.PdfDocument(inputBytes: await outputFile.readAsBytes());
      expect(outDoc.pages.count, equals(4));

      final extractor = sf.PdfTextExtractor(outDoc);
      final p1 = extractor.extractText(startPageIndex: 0, endPageIndex: 0);
      final p2 = extractor.extractText(startPageIndex: 1, endPageIndex: 1);
      outDoc.dispose();

      expect(p1, contains('Page 1 Content of Doc A'));
      expect(p2, contains('Page 1 Content of Doc A'));
    });

    test('4. Delete Pages: Permanently removes selected pages from output', () async {
      // Keep only page 0 and page 2; delete page 1
      final items = [
        OrganizePageItem(originalPageIndex: 0, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 1, isDeleted: true, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 2, sourceFile: samplePdf),
      ];

      final result = await OrganizePdfEngine.process(
        file: samplePdf,
        pages: items,
        outputTitle: 'deleted_output',
      );

      expect(result.pageCount, equals(2));
      final outputFile = File(result.document.storagePath!);
      final outDoc = sf.PdfDocument(inputBytes: await outputFile.readAsBytes());
      expect(outDoc.pages.count, equals(2));

      final extractor = sf.PdfTextExtractor(outDoc);
      final p1 = extractor.extractText(startPageIndex: 0, endPageIndex: 0);
      final p2 = extractor.extractText(startPageIndex: 1, endPageIndex: 1);
      outDoc.dispose();

      expect(p1, contains('Page 1 Content of Doc A'));
      expect(p2, contains('Page 3 Content of Doc A'));
    });

    test('5. Extract Pages: Exports designated pages into separate PDF', () async {
      final selected = [
        OrganizePageItem(originalPageIndex: 0, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 2, sourceFile: samplePdf),
      ];

      final result = await OrganizePdfEngine.extractPages(
        file: samplePdf,
        selectedPages: selected,
        outputTitle: 'extracted_output',
      );

      expect(result.pageCount, equals(2));
      final outputFile = File(result.document.storagePath!);
      final outDoc = sf.PdfDocument(inputBytes: await outputFile.readAsBytes());
      expect(outDoc.pages.count, equals(2));

      final extractor = sf.PdfTextExtractor(outDoc);
      final text = extractor.extractText();
      outDoc.dispose();

      expect(text, contains('Page 1 Content of Doc A'));
      expect(text, contains('Page 3 Content of Doc A'));
      expect(text, isNot(contains('Page 2 Content of Doc A')));
    });

    test('6. Insert Pages: Merges pages from a secondary PDF into custom positions', () async {
      // Sequence: Doc A (Page 1) -> Doc B (Page 1) -> Doc B (Page 2) -> Doc A (Page 2)
      final items = [
        OrganizePageItem(originalPageIndex: 0, sourceFile: samplePdf, sourceFileName: 'sample_a.pdf'),
        OrganizePageItem(originalPageIndex: 0, sourceFile: samplePdfB, sourceFileName: 'sample_b.pdf'),
        OrganizePageItem(originalPageIndex: 1, sourceFile: samplePdfB, sourceFileName: 'sample_b.pdf'),
        OrganizePageItem(originalPageIndex: 1, sourceFile: samplePdf, sourceFileName: 'sample_a.pdf'),
      ];

      final result = await OrganizePdfEngine.process(
        file: samplePdf,
        pages: items,
        outputTitle: 'inserted_output',
      );

      expect(result.pageCount, equals(4));
      final outputFile = File(result.document.storagePath!);
      final outDoc = sf.PdfDocument(inputBytes: await outputFile.readAsBytes());
      expect(outDoc.pages.count, equals(4));

      final extractor = sf.PdfTextExtractor(outDoc);
      final p1 = extractor.extractText(startPageIndex: 0, endPageIndex: 0);
      final p2 = extractor.extractText(startPageIndex: 1, endPageIndex: 1);
      final p3 = extractor.extractText(startPageIndex: 2, endPageIndex: 2);
      final p4 = extractor.extractText(startPageIndex: 3, endPageIndex: 3);
      outDoc.dispose();

      expect(p1, contains('Page 1 Content of Doc A'));
      expect(p2, contains('Page 1 Content of Doc B'));
      expect(p3, contains('Page 2 Content of Doc B'));
      expect(p4, contains('Page 2 Content of Doc A'));
    });

    test('7. Combined Complex Organization: Reorder, Rotate, Duplicate, and Multi-Source', () async {
      final items = [
        OrganizePageItem(originalPageIndex: 1, rotation: 90, sourceFile: samplePdfB),
        OrganizePageItem(originalPageIndex: 2, rotation: 180, sourceFile: samplePdf),
        OrganizePageItem(originalPageIndex: 2, isDuplicate: true, sourceFile: samplePdf),
      ];

      final result = await OrganizePdfEngine.process(
        file: samplePdf,
        pages: items,
        outputTitle: 'complex_organized',
      );

      expect(result.pageCount, equals(3));
      final outputFile = File(result.document.storagePath!);
      final outDoc = sf.PdfDocument(inputBytes: await outputFile.readAsBytes());
      expect(outDoc.pages.count, equals(3));
      expect(outDoc.pages[0].rotation, equals(sf.PdfPageRotateAngle.rotateAngle90));
      expect(outDoc.pages[1].rotation, equals(sf.PdfPageRotateAngle.rotateAngle180));
      outDoc.dispose();
    });

    test('8. Large PDF Processing: Efficiently processes 20-page document', () async {
      final largeDoc = sf.PdfDocument();
      for (int i = 1; i <= 20; i++) {
        final page = largeDoc.pages.add();
        page.graphics.drawString(
          'Large Doc Page $i',
          sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
          bounds: const Rect.fromLTWH(50, 50, 300, 30),
        );
      }
      final largeBytes = await largeDoc.save();
      largeDoc.dispose();
      final largeFile = File('${tempDir.path}/large_20p.pdf');
      await largeFile.writeAsBytes(largeBytes);

      // Reorder reverse 20 pages
      final items = List.generate(
        20,
        (i) => OrganizePageItem(originalPageIndex: 19 - i, sourceFile: largeFile),
      );

      final result = await OrganizePdfEngine.process(
        file: largeFile,
        pages: items,
        outputTitle: 'large_reversed',
      );

      expect(result.pageCount, equals(20));
      final outputFile = File(result.document.storagePath!);
      final outDoc = sf.PdfDocument(inputBytes: await outputFile.readAsBytes());
      expect(outDoc.pages.count, equals(20));

      final extractor = sf.PdfTextExtractor(outDoc);
      final firstPage = extractor.extractText(startPageIndex: 0, endPageIndex: 0);
      final lastPage = extractor.extractText(startPageIndex: 19, endPageIndex: 19);
      outDoc.dispose();

      expect(firstPage, contains('Large Doc Page 20'));
      expect(lastPage, contains('Large Doc Page 1'));
    });
  });

  group('OrganizePdfScreen Widget & UI Interaction Tests', () {
    Widget buildTestScreen({File? file, String? fileName}) {
      return ChangeNotifierProvider(
        create: (_) => DocumentProvider(),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: OrganizePdfScreen(
            initialFile: file,
            initialFileName: fileName,
          ),
        ),
      );
    }

    testWidgets('1. Renders DocumentPickerHeroCard when no initial file is supplied', (tester) async {
      await tester.pumpWidget(buildTestScreen());
      await tester.pumpAndSettle();

      expect(find.text('Organize PDF'), findsOneWidget);
      expect(find.text('Select PDF to Organize'), findsOneWidget);
      expect(find.text('Select PDF Document'), findsOneWidget);
    });

    testWidgets('2. Loads document and renders metrics, toolbar, and thumbnails', (tester) async {
      await tester.pumpWidget(buildTestScreen(file: samplePdf, fileName: 'sample_a.pdf'));
      await tester.pumpAndSettle();

      expect(find.text('sample_a.pdf'), findsOneWidget);
      expect(find.text('Document Organization Metrics'), findsOneWidget);
      expect(find.text('Active Pages'), findsOneWidget);
      expect(find.text('3 pages total'), findsOneWidget);
      expect(find.text('Insert Pages'), findsOneWidget);
      expect(find.text('Select All'), findsOneWidget);
      expect(find.text('Rotate All'), findsOneWidget);

      // Page numbers are rendered
      expect(find.text('#1'), findsOneWidget);
      expect(find.text('#2'), findsOneWidget);
      expect(find.text('#3'), findsOneWidget);

      // Bottom bar
      expect(find.textContaining('Save 3 Pages as PDF'), findsOneWidget);
    });

    testWidgets('3. Select All and Deselect All updates selection state', (tester) async {
      await tester.pumpWidget(buildTestScreen(file: samplePdf, fileName: 'sample_a.pdf'));
      await tester.pumpAndSettle();

      // Tap Select All
      await tester.tap(find.text('Select All'));
      await tester.pumpAndSettle();

      expect(find.text('3 of 3 pages selected'), findsOneWidget);
      expect(find.text('Rotate (3)'), findsOneWidget);
      expect(find.text('Duplicate (3)'), findsOneWidget);
      expect(find.text('Extract (3)'), findsOneWidget);
      expect(find.text('Delete (3)'), findsOneWidget);

      // Tap Deselect All
      await tester.tap(find.text('Deselect All'));
      await tester.pumpAndSettle();

      expect(find.text('3 pages total'), findsOneWidget);
    });

    testWidgets('4. Delete button triggers confirmation dialog before deleting', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildTestScreen(file: samplePdf, fileName: 'sample_a.pdf'));
      await tester.pumpAndSettle();

      // Tap Select All
      await tester.tap(find.text('Select All'));
      await tester.pumpAndSettle();

      // Tap Delete (3)
      await tester.tap(find.text('Delete (3)'));
      await tester.pumpAndSettle();

      // Verify cannot delete all pages warning
      expect(find.textContaining('Cannot delete all pages'), findsOneWidget);

      // Deselect all, then tap single card delete
      await tester.tap(find.text('Deselect All'));
      await tester.pumpAndSettle();

      // Tap mini delete on card #1
      final deleteButtons = find.byIcon(Icons.delete_outline_rounded);
      expect(deleteButtons, findsWidgets);
      await tester.tap(deleteButtons.first);
      await tester.pumpAndSettle();

      // Verify confirmation dialog appears
      expect(find.text('Delete Page?'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      // Tap Cancel
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('#1'), findsOneWidget);
      expect(find.text('#2'), findsOneWidget);
      expect(find.text('#3'), findsOneWidget);
    });

    testWidgets('5. Undo and Redo buttons reflect history stack', (tester) async {
      await tester.pumpWidget(buildTestScreen(file: samplePdf, fileName: 'sample_a.pdf'));
      await tester.pumpAndSettle();

      // Rotate all
      await tester.tap(find.text('Rotate All'));
      await tester.pumpAndSettle();

      // 90° should be visible on cards
      expect(find.text('90°'), findsNWidgets(3));

      // Tap Undo
      final undoBtn = find.byTooltip('Undo');
      expect(undoBtn, findsOneWidget);
      await tester.tap(undoBtn);
      await tester.pumpAndSettle();

      // Rotations are restored to 0°
      expect(find.text('90°'), findsNothing);

      // Tap Redo
      final redoBtn = find.byTooltip('Redo');
      expect(redoBtn, findsOneWidget);
      await tester.tap(redoBtn);
      await tester.pumpAndSettle();

      // Rotations re-applied
      expect(find.text('90°'), findsNWidgets(3));
    });
  });
}
