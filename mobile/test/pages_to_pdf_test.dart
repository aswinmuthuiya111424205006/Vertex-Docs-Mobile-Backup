import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/features/pdf_tools/services/document_conversion_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Uint8List sampleVectorPdfBytes;
  late Uint8List sampleImageBytes;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('pages_to_pdf_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create sample vector PDF bytes
    final doc = sf.PdfDocument();
    final page = doc.pages.add();
    page.graphics.drawString(
      'Verified Apple Pages Vector Preview Content',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
      bounds: const Rect.fromLTWH(20, 20, 400, 50),
    );
    sampleVectorPdfBytes = Uint8List.fromList(doc.saveSync());
    doc.dispose();

    // Create sample JPEG image bytes
    final image = img.Image(width: 100, height: 100);
    img.fill(image, color: img.ColorRgb8(0, 120, 215));
    sampleImageBytes = Uint8List.fromList(img.encodeJpg(image));
  });

  tearDownAll(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Apple Pages to PDF Conversion Tests', () {
    test('1. Extracts standard QuickLook/Preview.pdf from modern Pages ZIP package', () async {
      final file = File('${tempDir.path}/standard_preview.pages');
      final archive = Archive();
      archive.addFile(ArchiveFile('Index/Document.iwa', 12, utf8.encode('protobuf-data')));
      archive.addFile(ArchiveFile('QuickLook/Preview.pdf', sampleVectorPdfBytes.length, sampleVectorPdfBytes));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      final result = await DocumentConversionEngine.convertPagesToPdf(
        file: file,
        outputTitle: 'out_standard_pages',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(1));
      expect(result.sizeBytes, equals(sampleVectorPdfBytes.length));

      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      final extractedText = sf.PdfTextExtractor(pdfDoc).extractText();
      expect(extractedText, contains('Verified Apple Pages Vector Preview'));
      pdfDoc.dispose();
    });

    test('2. Extracts preview from alternate/case-insensitive location (QuickLook/preview.pdf or preview.pdf)', () async {
      final file = File('${tempDir.path}/alternate_preview.pages');
      final archive = Archive();
      archive.addFile(ArchiveFile('Metadata/DocumentMetadata.iwa', 8, utf8.encode('metadata')));
      archive.addFile(ArchiveFile('preview.pdf', sampleVectorPdfBytes.length, sampleVectorPdfBytes));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      final result = await DocumentConversionEngine.convertPagesToPdf(
        file: file,
        outputTitle: 'out_alternate_pages',
      );

      expect(result.pageCount, equals(1));
      expect(File(result.document.storagePath!).existsSync(), isTrue);
    });

    test('3. Assembles multi-page image previews (page_1.jpg, page_2.jpg) into multi-page PDF', () async {
      final file = File('${tempDir.path}/multipage_images.pages');
      final archive = Archive();
      archive.addFile(ArchiveFile('Index/Document.iwa', 10, utf8.encode('doc-iwa')));
      archive.addFile(ArchiveFile('QuickLook/page_1.jpg', sampleImageBytes.length, sampleImageBytes));
      archive.addFile(ArchiveFile('QuickLook/page_2.jpg', sampleImageBytes.length, sampleImageBytes));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      final result = await DocumentConversionEngine.convertPagesToPdf(
        file: file,
        outputTitle: 'out_multipage_images',
      );

      expect(result.pageCount, equals(2));
      final outFile = File(result.document.storagePath!);
      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(pdfDoc.pages.count, equals(2));
      pdfDoc.dispose();
    });

    test('4. Fallback to single Thumbnail.jpg when vector preview is absent', () async {
      final file = File('${tempDir.path}/thumbnail_fallback.pages');
      final archive = Archive();
      archive.addFile(ArchiveFile('Index/Document.iwa', 10, utf8.encode('doc-iwa')));
      archive.addFile(ArchiveFile('QuickLook/Thumbnail.jpg', sampleImageBytes.length, sampleImageBytes));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      final result = await DocumentConversionEngine.convertPagesToPdf(
        file: file,
        outputTitle: 'out_thumbnail_fallback',
      );

      expect(result.pageCount, equals(1));
      expect(File(result.document.storagePath!).existsSync(), isTrue);
    });

    test('5. Extracts preview from macOS directory bundle package (.pages folder)', () async {
      final dir = Directory('${tempDir.path}/macos_bundle.pages');
      await dir.create();
      final indexDir = Directory('${dir.path}/Index');
      await indexDir.create();
      await File('${indexDir.path}/Document.iwa').writeAsString('iwa-protobuf');

      final qlDir = Directory('${dir.path}/QuickLook');
      await qlDir.create();
      await File('${qlDir.path}/Preview.pdf').writeAsBytes(sampleVectorPdfBytes);

      final result = await DocumentConversionEngine.convertPagesToPdf(
        file: File(dir.path),
        outputTitle: 'out_dir_bundle',
      );

      expect(result.pageCount, equals(1));
      expect(File(result.document.storagePath!).existsSync(), isTrue);
    });

    test('6. Rejects modern Pages document missing preview with clear guidance', () async {
      final file = File('${tempDir.path}/no_preview.pages');
      final archive = Archive();
      archive.addFile(ArchiveFile('Index/Document.iwa', 10, utf8.encode('unreadable')));
      archive.addFile(ArchiveFile('Metadata/Properties.plist', 10, utf8.encode('properties')));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      expect(
        () async => await DocumentConversionEngine.convertPagesToPdf(file: file),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('does not contain an embedded QuickLook preview'),
              contains('File > Export To > PDF'),
            ),
          ),
        ),
      );
    });

    test('7. Rejects PDF file renamed with .pages extension without false claim', () async {
      final file = File('${tempDir.path}/renamed_pdf.pages');
      await file.writeAsBytes(sampleVectorPdfBytes);

      expect(
        () async => await DocumentConversionEngine.convertPagesToPdf(file: file),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('is a PDF document that has been renamed with a .pages extension'),
          ),
        ),
      );
    });

    test('8. Rejects non-Pages ZIP archive without claiming it is a Pages document', () async {
      final file = File('${tempDir.path}/generic_archive.pages');
      final archive = Archive();
      archive.addFile(ArchiveFile('notes.txt', 12, utf8.encode('Hello World!')));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      expect(
        () async => await DocumentConversionEngine.convertPagesToPdf(file: file),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('does not contain an Apple Pages document structure'),
          ),
        ),
      );
    });

    test('9. Rejects legacy pre-2013 binary/gzip Pages document with export instructions', () async {
      final file = File('${tempDir.path}/legacy_pre2013.pages');
      // GZIP magic bytes: 0x1F, 0x8B
      final legacyBytes = Uint8List.fromList([0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00]);
      await file.writeAsBytes(legacyBytes);

      expect(
        () async => await DocumentConversionEngine.convertPagesToPdf(file: file),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('Unsupported legacy Pages format (pre-2013)'),
              contains('Pre-2013 binary documents cannot be parsed on-device'),
              contains('Export To > PDF'),
            ),
          ),
        ),
      );
    });

    test('10. Rejects empty (0-byte) Pages file with clear download guidance', () async {
      final file = File('${tempDir.path}/empty.pages');
      await file.writeAsBytes([]);

      expect(
        () async => await DocumentConversionEngine.convertPagesToPdf(file: file),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('The selected Pages file is empty (0 bytes)'),
          ),
        ),
      );
    });

    test('11. Rejects corrupt or truncated ZIP data safely without crashing', () async {
      final file = File('${tempDir.path}/corrupt.pages');
      // PK header with corrupt payload
      final corruptBytes = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0xFF, 0x00, 0x12, 0x34]);
      await file.writeAsBytes(corruptBytes);

      expect(
        () async => await DocumentConversionEngine.convertPagesToPdf(file: file),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
