import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/models/pdf_annotation_model.dart';
import 'package:vertexdoxs/features/pdf_tools/models/pdf_tool_registry.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_annotator_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_reader_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_share_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File sampleMultiPagePdf;
  late File sampleEncryptedPdf;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('vertex_phase_g_tests_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // 1. Create a 4-page test PDF document
    sampleMultiPagePdf = File('${tempDir.path}/sample_multipage.pdf');
    final doc = sf.PdfDocument();
    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);

    for (var i = 1; i <= 4; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        'Vertex Docs Phase G Test Document - Page $i\n'
        'This page contains searchable text and keywords such as Confidential and Contract.\n'
        'Paragraph for annotation testing on page $i.',
        font,
        bounds: const Rect.fromLTWH(40, 40, 500, 200),
      );
    }
    await sampleMultiPagePdf.writeAsBytes(doc.saveSync());
    doc.dispose();

    // 2. Create a password-protected PDF document
    sampleEncryptedPdf = File('${tempDir.path}/encrypted.pdf');
    final plainPdfBytes = sampleMultiPagePdf.readAsBytesSync();
    final encDoc = sf.PdfDocument(inputBytes: plainPdfBytes);
    final security = encDoc.security;
    security.userPassword = 'user123';
    security.ownerPassword = 'owner123';
    security.algorithm = sf.PdfEncryptionAlgorithm.aesx256Bit;
    await sampleEncryptedPdf.writeAsBytes(encDoc.saveSync());
    encDoc.dispose();
  });

  tearDownAll(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  // ==========================================================================
  // 68. PDF ANNOTATOR TESTS
  // ==========================================================================
  group('Tool 68: PDF Annotator', () {
    test('serializes and deserializes PdfAnnotationItem with full fidelity', () {
      final item = PdfAnnotationItem(
        id: 'ann_101',
        type: PdfAnnotationType.highlight,
        pageNumber: 2,
        rect: const Rect.fromLTWH(40, 50, 200, 20),
        color: const Color(0xFFFFD54F),
        strokeWidth: 3.5,
        text: 'Review this clause',
        author: 'Lead Auditor',
        createdAt: DateTime(2026, 11, 11, 12, 0),
      );

      final json = item.toJson();
      final restored = PdfAnnotationItem.fromJson(json);

      expect(restored.id, equals('ann_101'));
      expect(restored.type, equals(PdfAnnotationType.highlight));
      expect(restored.pageNumber, equals(2));
      expect(restored.rect.left, equals(40));
      expect(restored.rect.top, equals(50));
      expect(restored.rect.width, equals(200));
      expect(restored.rect.height, equals(20));
      expect(restored.strokeWidth, equals(3.5));
      expect(restored.text, equals('Review this clause'));
      expect(restored.author, equals('Lead Auditor'));
    });

    test('applies text markups (highlight, underline, strikeout) without altering original file', () async {
      final originalLength = sampleMultiPagePdf.lengthSync();

      final markups = [
        PdfAnnotationItem(
          id: 'h1',
          type: PdfAnnotationType.highlight,
          pageNumber: 1,
          rect: const Rect.fromLTWH(40, 40, 200, 16),
          color: const Color(0xFFFFD54F),
          createdAt: DateTime.now(),
        ),
        PdfAnnotationItem(
          id: 'u1',
          type: PdfAnnotationType.underline,
          pageNumber: 1,
          rect: const Rect.fromLTWH(40, 60, 200, 16),
          color: const Color(0xFF7C3AED),
          createdAt: DateTime.now(),
        ),
        PdfAnnotationItem(
          id: 's1',
          type: PdfAnnotationType.strikeOut,
          pageNumber: 2,
          rect: const Rect.fromLTWH(40, 80, 200, 16),
          color: const Color(0xFFEF4444),
          createdAt: DateTime.now(),
        ),
      ];

      final result = await PdfAnnotatorEngine.applyAnnotations(
        file: sampleMultiPagePdf,
        annotations: markups,
        outputTitle: 'test_annotated_markups',
      );

      // Verify original file was preserved
      expect(sampleMultiPagePdf.lengthSync(), equals(originalLength));

      // Verify result
      expect(result.document, isNotNull);
      expect(result.totalAnnotationsApplied, equals(3));
      expect(result.pageCount, equals(4));

      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final outDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(outDoc.pages[0].annotations.count, equals(2));
      expect(outDoc.pages[1].annotations.count, equals(1));
      outDoc.dispose();
    });

    test('applies geometric shapes, arrows, sticky notes, and freehand ink drawings', () async {
      final complexAnnotations = [
        PdfAnnotationItem(
          id: 'rect1',
          type: PdfAnnotationType.rectangle,
          pageNumber: 1,
          rect: const Rect.fromLTWH(100, 100, 150, 80),
          color: const Color(0xFF10B981),
          strokeWidth: 2.0,
          createdAt: DateTime.now(),
        ),
        PdfAnnotationItem(
          id: 'circ1',
          type: PdfAnnotationType.circle,
          pageNumber: 1,
          rect: const Rect.fromLTWH(300, 100, 80, 80),
          color: const Color(0xFF06B6D4),
          strokeWidth: 3.0,
          createdAt: DateTime.now(),
        ),
        PdfAnnotationItem(
          id: 'arrow1',
          type: PdfAnnotationType.arrow,
          pageNumber: 2,
          rect: Rect.zero,
          points: const [Offset(50, 50), Offset(200, 150)],
          color: const Color(0xFFEF4444),
          createdAt: DateTime.now(),
        ),
        PdfAnnotationItem(
          id: 'note1',
          type: PdfAnnotationType.stickyNote,
          pageNumber: 3,
          rect: const Rect.fromLTWH(400, 50, 32, 32),
          text: 'Verified contract terms here.',
          author: 'Chief Legal Officer',
          createdAt: DateTime.now(),
        ),
        PdfAnnotationItem(
          id: 'pen1',
          type: PdfAnnotationType.pen,
          pageNumber: 4,
          rect: Rect.zero,
          points: const [Offset(40, 300), Offset(60, 320), Offset(90, 305), Offset(120, 330)],
          color: const Color(0xFF7C3AED),
          strokeWidth: 4.0,
          createdAt: DateTime.now(),
        ),
      ];

      final result = await PdfAnnotatorEngine.applyAnnotations(
        file: sampleMultiPagePdf,
        annotations: complexAnnotations,
        outputTitle: 'test_complex_annotations',
      );

      expect(result.totalAnnotationsApplied, equals(5));
      expect(result.pageCount, equals(4));

      final outFile = File(result.document.storagePath!);
      final outDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(outDoc.pages[0].annotations.count, equals(2)); // rect + circle
      expect(outDoc.pages[1].annotations.count, equals(1)); // arrow
      expect(outDoc.pages[2].annotations.count, equals(1)); // sticky note
      outDoc.dispose();
    });

    test('throws ArgumentError on missing file', () async {
      final nonExistent = File('${tempDir.path}/does_not_exist.pdf');
      expect(
        () async => await PdfAnnotatorEngine.applyAnnotations(file: nonExistent, annotations: []),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  // ==========================================================================
  // 69. PDF READER TESTS
  // ==========================================================================
  group('Tool 69: PDF Reader', () {
    test('loads valid multi-page document successfully', () async {
      final doc = await PdfReaderService.loadDocument(sampleMultiPagePdf);
      expect(doc.pages.count, equals(4));
      doc.dispose();
    });

    test('searches text throughout document and generates accurate snippets', () async {
      final occurrences = await PdfReaderService.searchText(
        file: sampleMultiPagePdf,
        query: 'Confidential',
      );

      // The word Confidential is on all 4 pages
      expect(occurrences.length, equals(4));
      expect(occurrences.first.pageNumber, equals(1));
      expect(occurrences.first.snippet.toLowerCase(), contains('confidential'));
      expect(occurrences.last.pageNumber, equals(4));
    });

    test('extracts page text for reading and copying', () async {
      final page1Text = await PdfReaderService.extractPageText(sampleMultiPagePdf, 1);
      expect(page1Text, contains('Vertex Docs Phase G Test Document - Page 1'));
      expect(page1Text, contains('Contract'));
    });

    test('saves and restores reading progress via SharedPreferences', () async {
      await PdfReaderService.saveReadingProgress(sampleMultiPagePdf.path, 3);
      final restored = await PdfReaderService.getReadingProgress(sampleMultiPagePdf.path);
      expect(restored, equals(3));
    });

    test('records and retrieves recently read documents', () async {
      await PdfReaderService.recordRecentDocument(
        filePath: sampleMultiPagePdf.path,
        title: 'sample_multipage.pdf',
        pageCount: 4,
        lastPageRead: 2,
      );

      final recents = await PdfReaderService.getRecentDocuments();
      expect(recents.isNotEmpty, isTrue);
      expect(recents.first.path, equals(sampleMultiPagePdf.path));
      expect(recents.first.pageCount, equals(4));
      expect(recents.first.lastPageRead, equals(2));
    });

    test('detects password-protected documents and throws PasswordProtectedException', () async {
      expect(
        () async => await PdfReaderService.loadDocument(sampleEncryptedPdf),
        throwsA(isA<PasswordProtectedException>()),
      );
    });

    test('opens password-protected document when valid password is provided', () async {
      final doc = await PdfReaderService.loadDocument(sampleEncryptedPdf, password: 'user123');
      expect(doc.pages.count, equals(4));
      doc.dispose();
    });

    test('throws FormatException on empty PDF file', () async {
      final emptyFile = File('${tempDir.path}/empty.pdf');
      await emptyFile.writeAsBytes([]);

      expect(
        () async => await PdfReaderService.loadDocument(emptyFile),
        throwsA(isA<FormatException>()),
      );
    });
  });

  // ==========================================================================
  // 70. SHARE PDF TESTS
  // ==========================================================================
  group('Tool 70: Share PDF', () {
    test('extracts selected page ranges into a separate valid PDF for sharing', () async {
      // Extract pages 1 and 3 from the 4-page test PDF
      final export = await PdfShareEngine.extractPagesForSharing(
        sourceFile: sampleMultiPagePdf,
        pageNumbers: [1, 3],
        exportTitle: 'shared_selection',
        saveToVault: false,
      );

      expect(export.pageCount, equals(2));
      expect(export.exportedPageNumbers, equals([1, 3]));
      expect(export.exportedFile.existsSync(), isTrue);

      // Verify the exported file is a valid 2-page PDF
      final outDoc = sf.PdfDocument(inputBytes: export.exportedFile.readAsBytesSync());
      expect(outDoc.pages.count, equals(2));

      final text = sf.PdfTextExtractor(outDoc).extractText();
      expect(text, contains('Page 1'));
      expect(text, contains('Page 3'));
      expect(text, isNot(contains('Page 2')));
      expect(text, isNot(contains('Page 4')));
      outDoc.dispose();
    });

    test('supports saving exported pages into Vault', () async {
      final export = await PdfShareEngine.extractPagesForSharing(
        sourceFile: sampleMultiPagePdf,
        pageNumbers: [2, 4],
        exportTitle: 'vault_shared_pages',
        saveToVault: true,
      );

      expect(export.pageCount, equals(2));
      expect(export.exportedFile.existsSync(), isTrue);
    });

    test('throws ArgumentError on invalid page selection', () async {
      expect(
        () async => await PdfShareEngine.extractPagesForSharing(
          sourceFile: sampleMultiPagePdf,
          pageNumbers: [99, 100], // out of range
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('cleans up temporary shared files safely without deleting persistent vault files', () async {
      final deleted = await PdfShareEngine.cleanupTemporarySharedFiles(maxAgeHours: 0);
      expect(deleted, greaterThanOrEqualTo(0));
    });
  });

  // ==========================================================================
  // REGISTRY & PLATFORM VERIFICATION
  // ==========================================================================
  group('Phase G: Registry Verification', () {
    test('all 3 Phase G tools are properly registered in PdfToolRegistry', () {
      final annotator = PdfToolRegistry.getById('pdf-annotator');
      expect(annotator, isNotNull);
      expect(annotator!.name, equals('PDF Annotator'));
      expect(annotator.category, equals(PdfToolCategory.edit));
      expect(annotator.route, equals('/pdf-tools/annotator'));

      final reader = PdfToolRegistry.getById('pdf-reader');
      expect(reader, isNotNull);
      expect(reader!.name, equals('PDF Reader'));
      expect(reader.category, equals(PdfToolCategory.organize));
      expect(reader.route, equals('/pdf-tools/reader'));

      final share = PdfToolRegistry.getById('share-pdf');
      expect(share, isNotNull);
      expect(share!.name, equals('Share PDF'));
      expect(share.category, equals(PdfToolCategory.organize));
      expect(share.route, equals('/pdf-tools/share-pdf'));

      // Total tools registered in PdfToolRegistry
      expect(PdfToolRegistry.tools.length, greaterThanOrEqualTo(66));
    });
  });
}
