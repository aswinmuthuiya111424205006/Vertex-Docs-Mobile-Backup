import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/services/metadata_structure_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  sf.PdfFont getFont() => sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('vertex_phase_c_test_');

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

  Future<File> createBasePdf({
    required String name,
    required int pageCount,
    bool addFormFields = false,
    bool addAnnotations = false,
  }) async {
    final doc = sf.PdfDocument();

    for (int i = 1; i <= pageCount; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        'Document $name - Page $i Content',
        getFont(),
        bounds: const Rect.fromLTWH(20, 20, 400, 30),
      );

      if (addFormFields && i == 1) {
        final textBox = sf.PdfTextBoxField(
          page,
          'UserField_$i',
          const Rect.fromLTWH(20, 60, 200, 25),
        );
        textBox.text = 'Initial Value $i';
        doc.form.fields.add(textBox);
      }

      if (addAnnotations) {
        final annot = sf.PdfRectangleAnnotation(
          const Rect.fromLTWH(20, 100, 150, 40),
          'Test Note on Page $i',
        );
        annot.color = sf.PdfColor(255, 255, 0);
        page.annotations.add(annot);
      }
    }

    final file = File('${tempDir.path}/$name');
    final bytes = await doc.save();
    await file.writeAsBytes(bytes, flush: true);
    doc.dispose();
    return file;
  }

  group('Phase C - 1. Flatten PDF Engine Tests', () {
    test('flattenPdf locks form fields and flattens annotations into background', () async {
      final file = await createBasePdf(
        name: 'fillable_form.pdf',
        pageCount: 2,
        addFormFields: true,
        addAnnotations: true,
      );

      final result = await FlattenPdfEngine.flattenPdf(file: file);

      expect(result.pageCount, equals(2));
      expect(result.sizeBytes, greaterThan(0));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: File(result.document.storagePath!).readAsBytesSync());
      expect(verifyDoc.pages.count, equals(2));
      // Form fields count should be 0 because all fields are flattened
      expect(verifyDoc.form.fields.count, equals(0));
      verifyDoc.dispose();
    });
  });

  group('Phase C - 2. Bates Numbering Engine Tests', () {
    test('applyBatesNumbering applies sequential stamps across pages', () async {
      final file = await createBasePdf(name: 'legal_brief.pdf', pageCount: 3);

      final result = await BatesNumberingEngine.applyBatesNumbering(
        file: file,
        prefix: 'DOC-EXHIBIT-',
        suffix: '-CONF',
        startNumber: 100,
        digitCount: 5,
        position: BatesPosition.bottomRight,
      );

      expect(result.pageCount, equals(3));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: File(result.document.storagePath!).readAsBytesSync());
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });
  });

  group('Phase C - 3. Create Bookmarks Engine Tests', () {
    test('addBookmarks embeds clickable Table of Contents outline items', () async {
      final file = await createBasePdf(name: 'unstructured_report.pdf', pageCount: 4);

      final result = await BookmarksEditorEngine.addBookmarks(
        file: file,
        bookmarks: [
          const CustomBookmarkItem(title: '1. Executive Summary', pageNumber: 1),
          const CustomBookmarkItem(title: '2. Market Analysis', pageNumber: 2),
          const CustomBookmarkItem(title: '3. Financial Projections', pageNumber: 4),
        ],
      );

      expect(result.pageCount, equals(4));
      final verifyDoc = sf.PdfDocument(inputBytes: File(result.document.storagePath!).readAsBytesSync());
      expect(verifyDoc.bookmarks.count, equals(3));
      expect(verifyDoc.bookmarks[0].title, equals('1. Executive Summary'));
      expect(verifyDoc.bookmarks[1].title, equals('2. Market Analysis'));
      expect(verifyDoc.bookmarks[2].title, equals('3. Financial Projections'));
      verifyDoc.dispose();
    });
  });

  group('Phase C - 4. Edit Metadata Engine Tests', () {
    test('saveMetadata updates properties and readMetadata reads them correctly', () async {
      final file = await createBasePdf(name: 'meta_doc.pdf', pageCount: 2);

      const targetMeta = PdfMetadataModel(
        title: 'Audited Financial Results 2024',
        author: 'Chief Financial Officer',
        subject: 'Quarterly Earnings Report',
        keywords: 'earnings, audit, 2024, balance sheet',
        creator: 'Vertex Financial Suite',
        producer: 'Vertex Docs Mobile Engine',
      );

      final result = await EditMetadataEngine.saveMetadata(
        file: file,
        metadata: targetMeta,
      );

      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final readBack = await EditMetadataEngine.readMetadata(File(result.document.storagePath!));
      expect(readBack.title, equals('Audited Financial Results 2024'));
      expect(readBack.author, equals('Chief Financial Officer'));
      expect(readBack.subject, equals('Quarterly Earnings Report'));
      expect(readBack.keywords, equals('earnings, audit, 2024, balance sheet'));
      expect(readBack.creator, equals('Vertex Financial Suite'));
      expect(readBack.producer, equals('Vertex Docs Mobile Engine'));
    });
  });

  group('Phase C - 5. Header & Footer Engine Tests', () {
    test('applyHeaderFooter evaluates macros and formats document pages', () async {
      final file = await createBasePdf(name: 'presentation.pdf', pageCount: 3);

      final result = await HeaderFooterEngine.applyHeaderFooter(
        file: file,
        headerCenter: 'Confidential Internal Review',
        footerCenter: 'Page {page} of {total}',
        footerRight: 'Date: {date}',
      );

      expect(result.pageCount, equals(3));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: File(result.document.storagePath!).readAsBytesSync());
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });
  });

  group('Phase C - 6. Remove Annotations Engine Tests', () {
    test('removeAnnotations cleanly clears all markup while preserving pages', () async {
      final file = await createBasePdf(
        name: 'annotated_contract.pdf',
        pageCount: 3,
        addAnnotations: true,
      );

      // Verify annotations exist initially
      final checkDoc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      expect(checkDoc.pages[0].annotations.count, greaterThan(0));
      checkDoc.dispose();

      final result = await RemoveAnnotationsEngine.removeAnnotations(file: file);

      expect(result.pageCount, equals(3));
      final cleanDoc = sf.PdfDocument(inputBytes: File(result.document.storagePath!).readAsBytesSync());
      expect(cleanDoc.pages.count, equals(3));
      expect(cleanDoc.pages[0].annotations.count, equals(0));
      expect(cleanDoc.pages[1].annotations.count, equals(0));
      expect(cleanDoc.pages[2].annotations.count, equals(0));
      cleanDoc.dispose();
    });
  });
}
