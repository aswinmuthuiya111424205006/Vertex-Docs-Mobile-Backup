import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/features/pdf_tools/models/pdf_tool_registry.dart';
import 'package:vertexdoxs/features/pdf_tools/services/document_conversion_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('phase_f_test_');
  });

  tearDownAll(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  // ==========================================================================
  // 59. TXT TO PDF TESTS
  // ==========================================================================
  group('Tool 59: TXT to PDF', () {
    test('converts plain text file to paginated PDF with valid structure', () async {
      final file = File('${tempDir.path}/sample.txt');
      final sampleText = List.generate(
        150,
        (i) => 'Line ${i + 1}: Vertex Docs Mobile plain text document conversion test line with detailed paragraphs.',
      ).join('\n');
      await file.writeAsString(sampleText);

      final result = await DocumentConversionEngine.convertTxtToPdf(
        file: file,
        fontSize: 11.0,
        fontPreset: TxtFontFamilyPreset.helvetica,
        pageSize: DocumentPageSizePreset.a4,
        outputTitle: 'test_txt_out',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, greaterThanOrEqualTo(2));
      expect(result.sizeBytes, greaterThan(0));

      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(pdfDoc.pages.count, equals(result.pageCount));
      final text = sf.PdfTextExtractor(pdfDoc).extractText();
      expect(text, contains('Vertex Docs Mobile'));
      expect(text, contains('Line 1:'));
      pdfDoc.dispose();
    });

    test('supports Courier monospace font and landscape orientation', () async {
      final file = File('${tempDir.path}/code_sample.log');
      await file.writeAsString('2026-11-11 [INFO] Vertex Docs Conversion Service Initialized.\n[OK] Ready.');

      final result = await DocumentConversionEngine.convertTxtToPdf(
        file: file,
        fontSize: 10.0,
        fontPreset: TxtFontFamilyPreset.courier,
        orientation: DocumentOrientationPreset.landscape,
        outputTitle: 'test_log_out',
      );

      expect(result.pageCount, equals(1));
      final outFile = File(result.document.storagePath!);
      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(pdfDoc.pages[0].size.width, greaterThan(pdfDoc.pages[0].size.height)); // Landscape
      pdfDoc.dispose();
    });

    test('throws FormatException on empty text file', () async {
      final emptyFile = File('${tempDir.path}/empty.txt');
      await emptyFile.writeAsString('');

      expect(
        () async => await DocumentConversionEngine.convertTxtToPdf(file: emptyFile),
        throwsA(isA<FormatException>()),
      );
    });
  });

  // ==========================================================================
  // 60. RTF TO PDF TESTS
  // ==========================================================================
  group('Tool 60: RTF to PDF', () {
    test('converts standard RTF document into paginated PDF preserving paragraphs', () async {
      final file = File('${tempDir.path}/sample.rtf');
      const sampleRtf = r'''{\rtf1\ansi\ansicpg1252\deff0\deflang1033{\fonttbl{\f0\fswiss\fcharset0 Helvetica;}}
{\colortbl ;\red107\green78\blue255;}
\viewkind4\uc1\pard\f0\fs24\b Vertex Docs RTF Document\b0\par
This is a standard paragraph with \i italicized text\i0  and formatted runs.\par
Second paragraph with unicode \u233? accent character and hex \'e9 character.\par
}''';
      await file.writeAsString(sampleRtf);

      final result = await DocumentConversionEngine.convertRtfToPdf(
        file: file,
        outputTitle: 'test_rtf_out',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, greaterThanOrEqualTo(1));

      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      final text = sf.PdfTextExtractor(pdfDoc).extractText();
      expect(text, contains('Vertex Docs RTF Document'));
      expect(text, contains('standard paragraph'));
      pdfDoc.dispose();
    });

    test('throws FormatException on non-RTF content', () async {
      final invalidFile = File('${tempDir.path}/invalid.rtf');
      await invalidFile.writeAsString('NOT_AN_RTF_DOCUMENT');

      expect(
        () async => await DocumentConversionEngine.convertRtfToPdf(file: invalidFile),
        throwsA(isA<FormatException>()),
      );
    });
  });

  // ==========================================================================
  // 61. HWP TO PDF TESTS
  // ==========================================================================
  group('Tool 61: HWP to PDF', () {
    test('converts HWPX Open XML document containing Korean paragraphs', () async {
      final file = File('${tempDir.path}/sample.hwpx');

      // Create genuine HWPX ZIP container with Contents/section0.xml
      final archive = Archive();
      archive.addFile(ArchiveFile('mimetype', 27, utf8.encode('application/hwp+zip')));

      const sectionXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<hp:sec xmlns:hp="http://www.hancom.co.kr/hwpml/2011/paragraph">
  <hp:p><hp:t>Vertex Docs 대한민국 한글 문서 변환 테스트</hp:t></hp:p>
  <hp:p><hp:t>한글 워드 프로세서 HWPX 오픈 XML 규격 파싱이 정상적으로 수행되었습니다.</hp:t></hp:p>
</hp:sec>''';
      final secBytes = utf8.encode(sectionXml);
      archive.addFile(ArchiveFile('Contents/section0.xml', secBytes.length, secBytes));

      final zipBytes = ZipEncoder().encode(archive);
      await file.writeAsBytes(zipBytes);

      final result = await DocumentConversionEngine.convertHwpToPdf(
        file: file,
        outputTitle: 'test_hwpx_out',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, greaterThanOrEqualTo(1));

      final outFile = File(result.document.storagePath!);
      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      final text = sf.PdfTextExtractor(pdfDoc).extractText();
      expect(text, contains('Vertex Docs'));
      expect(text, contains('HWPX'));
      pdfDoc.dispose();
    });

    test('rejects ancient or corrupted non-HWP files with clear error notice', () async {
      final corruptFile = File('${tempDir.path}/corrupt.hwp');
      await corruptFile.writeAsString('ANCIENT_UNSUPPORTED_HWP_OR_CORRUPT');

      expect(
        () async => await DocumentConversionEngine.convertHwpToPdf(file: corruptFile),
        throwsA(isA<FormatException>()),
      );
    });
  });

  // ==========================================================================
  // 62. EPUB TO PDF TESTS
  // ==========================================================================
  group('Tool 62: EPUB to PDF', () {
    test('converts multi-chapter EPUB book preserving chapter spine order', () async {
      final file = File('${tempDir.path}/sample.epub');

      final archive = Archive();
      archive.addFile(ArchiveFile('mimetype', 20, utf8.encode('application/epub+zip')));

      // META-INF/container.xml
      const containerXml = '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''';
      archive.addFile(ArchiveFile('META-INF/container.xml', containerXml.length, utf8.encode(containerXml)));

      // OEBPS/content.opf
      const opfXml = '''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="2.0">
  <manifest>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch2" href="ch2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="ch1"/>
    <itemref idref="ch2"/>
  </spine>
</package>''';
      archive.addFile(ArchiveFile('OEBPS/content.opf', opfXml.length, utf8.encode(opfXml)));

      // OEBPS/ch1.xhtml
      const ch1Html = '<html><body><h1>Chapter 1: The Beginning</h1><p>Welcome to Vertex Docs digital book conversion.</p></body></html>';
      archive.addFile(ArchiveFile('OEBPS/ch1.xhtml', ch1Html.length, utf8.encode(ch1Html)));

      // OEBPS/ch2.xhtml
      const ch2Html = '<html><body><h1>Chapter 2: Advanced Rendering</h1><p>All chapters are sequenced in spine order.</p></body></html>';
      archive.addFile(ArchiveFile('OEBPS/ch2.xhtml', ch2Html.length, utf8.encode(ch2Html)));

      final zipBytes = ZipEncoder().encode(archive);
      await file.writeAsBytes(zipBytes);

      final result = await DocumentConversionEngine.convertEpubToPdf(
        file: file,
        outputTitle: 'test_epub_out',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, greaterThanOrEqualTo(2));

      final outFile = File(result.document.storagePath!);
      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      final text = sf.PdfTextExtractor(pdfDoc).extractText();
      expect(text, contains('Chapter 1'));
      expect(text, contains('Welcome to Vertex Docs'));
      expect(text, contains('Chapter 2'));
      pdfDoc.dispose();
    });

    test('throws FormatException on corrupt EPUB missing container.xml', () async {
      final file = File('${tempDir.path}/corrupt.epub');
      final archive = Archive();
      archive.addFile(ArchiveFile('dummy.txt', 5, utf8.encode('dummy')));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      expect(
        () async => await DocumentConversionEngine.convertEpubToPdf(file: file),
        throwsA(isA<FormatException>()),
      );
    });
  });

  // ==========================================================================
  // 63. ZIP TO PDF TESTS
  // ==========================================================================
  group('Tool 63: ZIP to PDF', () {
    test('extracts and combines supported image and text files into a single PDF', () async {
      final file = File('${tempDir.path}/docs.zip');

      final archive = Archive();
      const txt = 'Vertex Docs extracted notes from archive.';
      archive.addFile(ArchiveFile('notes.txt', txt.length, utf8.encode(txt)));

      // Add 2x2 sample image
      final sampleImg = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x72, 0xB6, 0x0D,
        0x24, 0x00, 0x00, 0x00, 0x15, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
        0x1F, 0xC4, 0x0C, 0x0C, 0x00, 0x00, 0x18, 0x05,
        0x01, 0x05, 0x36, 0x54, 0x6A, 0xD4, 0x00, 0x00,
        0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42,
        0x60, 0x82,
      ]);
      archive.addFile(ArchiveFile('photo.png', sampleImg.length, sampleImg));

      await file.writeAsBytes(ZipEncoder().encode(archive));

      final items = await DocumentConversionEngine.inspectZipArchive(file);
      expect(items.length, equals(2));
      expect(items.every((i) => i.isSupported), isTrue);

      final result = await DocumentConversionEngine.convertZipToPdf(
        file: file,
        outputTitle: 'test_zip_out',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, greaterThanOrEqualTo(2));
    });

    test('blocks path traversal attacks (../) and throws SecurityException', () async {
      final maliciousFile = File('${tempDir.path}/malicious.zip');

      final archive = Archive();
      archive.addFile(ArchiveFile('../../etc/passwd', 10, utf8.encode('root:x:0:0')));
      await maliciousFile.writeAsBytes(ZipEncoder().encode(archive));

      expect(
        () async => await DocumentConversionEngine.inspectZipArchive(maliciousFile),
        throwsA(isA<SecurityException>()),
      );
    });
  });

  // ==========================================================================
  // 64. CSV TO PDF TESTS
  // ==========================================================================
  group('Tool 64: CSV to PDF', () {
    test('inspects CSV and auto-detects delimiter, header, and column counts', () async {
      final file = File('${tempDir.path}/sales.csv');
      const csvData = '''Product,Quarter,Units,Revenue,Status
Vertex Mobile Pro,Q1,1500,\$15000,Active
Vertex Enterprise,Q1,350,\$35000,Active
OCR Intelligence,Q2,900,\$9000,Beta''';
      await file.writeAsString(csvData);

      final inspection = await DocumentConversionEngine.inspectCsvFile(file);
      expect(inspection.delimiter, equals(','));
      expect(inspection.totalRows, equals(4));
      expect(inspection.totalColumns, equals(5));
      expect(inspection.headers, contains('Product'));
      expect(inspection.headers, contains('Revenue'));

      final result = await DocumentConversionEngine.convertCsvToPdf(
        file: file,
        hasHeaderRow: true,
        outputTitle: 'test_csv_out',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, greaterThanOrEqualTo(1));

      final outFile = File(result.document.storagePath!);
      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      final text = sf.PdfTextExtractor(pdfDoc).extractText();
      expect(text, contains('Vertex Mobile Pro'));
      expect(text, contains('Revenue'));
      pdfDoc.dispose();
    });

    test('supports TSV tab-delimited spreadsheets with quote escaping', () async {
      final file = File('${tempDir.path}/data.tsv');
      const tsvData = 'ID\tDescription\tAmount\n1\t"Item with \t tab"\t100.50\n2\tStandard\t200.00';
      await file.writeAsString(tsvData);

      final inspection = await DocumentConversionEngine.inspectCsvFile(file);
      expect(inspection.delimiter, equals('\t'));

      final result = await DocumentConversionEngine.convertCsvToPdf(
        file: file,
        outputTitle: 'test_tsv_out',
      );
      expect(result.pageCount, equals(1));
    });
  });

  // ==========================================================================
  // 65. PAGES TO PDF TESTS
  // ==========================================================================
  group('Tool 65: Pages to PDF', () {
    test('extracts genuine Apple QuickLook vector preview from Pages document', () async {
      final file = File('${tempDir.path}/report.pages');

      // Create dummy vector PDF for QuickLook/Preview.pdf
      final innerDoc = sf.PdfDocument();
      final p = innerDoc.pages.add();
      p.graphics.drawString(
        'Apple Pages Vector Preview Report',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 16),
      );
      final innerPdfBytes = innerDoc.saveSync();
      innerDoc.dispose();

      final archive = Archive();
      archive.addFile(ArchiveFile('QuickLook/Preview.pdf', innerPdfBytes.length, innerPdfBytes));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      final result = await DocumentConversionEngine.convertPagesToPdf(
        file: file,
        outputTitle: 'test_pages_out',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, equals(1));

      final outFile = File(result.document.storagePath!);
      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      final text = sf.PdfTextExtractor(pdfDoc).extractText();
      expect(text, contains('Apple Pages Vector Preview'));
      pdfDoc.dispose();
    });

    test('throws FormatException when Pages archive lacks preview streams', () async {
      final file = File('${tempDir.path}/no_preview.pages');
      final archive = Archive();
      archive.addFile(ArchiveFile('Index/Document.iwa', 10, utf8.encode('unreadable')));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      expect(
        () async => await DocumentConversionEngine.convertPagesToPdf(file: file),
        throwsA(isA<FormatException>()),
      );
    });
  });

  // ==========================================================================
  // 66. ODT TO PDF TESTS
  // ==========================================================================
  group('Tool 66: ODT to PDF', () {
    test('converts OpenDocument Text file preserving headings and paragraphs', () async {
      final file = File('${tempDir.path}/document.odt');

      final archive = Archive();
      archive.addFile(ArchiveFile('mimetype', 39, utf8.encode('application/vnd.oasis.opendocument.text')));

      const contentXml = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
                         xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">
  <office:body>
    <office:text>
      <text:h text:outline-level="1">OpenDocument Heading 1</text:h>
      <text:p>Vertex Docs ODT parsing verified paragraph content.</text:p>
      <text:p>Second paragraph with multi-line text flow.</text:p>
    </office:text>
  </office:body>
</office:document-content>''';
      archive.addFile(ArchiveFile('content.xml', contentXml.length, utf8.encode(contentXml)));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      final result = await DocumentConversionEngine.convertOdtToPdf(
        file: file,
        outputTitle: 'test_odt_out',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, greaterThanOrEqualTo(1));

      final outFile = File(result.document.storagePath!);
      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      final text = sf.PdfTextExtractor(pdfDoc).extractText();
      expect(text, contains('OpenDocument Heading 1'));
      expect(text, contains('Vertex Docs ODT'));
      pdfDoc.dispose();
    });
  });

  // ==========================================================================
  // 67. ODS TO PDF TESTS
  // ==========================================================================
  group('Tool 67: ODS to PDF', () {
    test('converts OpenDocument Spreadsheet file into multi-sheet tabular PDF', () async {
      final file = File('${tempDir.path}/sheet.ods');

      final archive = Archive();
      archive.addFile(ArchiveFile('mimetype', 46, utf8.encode('application/vnd.oasis.opendocument.spreadsheet')));

      const contentXml = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
                         xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0"
                         xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">
  <office:body>
    <office:spreadsheet>
      <table:table table:name="Financials">
        <table:table-row>
          <table:table-cell><text:p>Metric</text:p></table:table-cell>
          <table:table-cell><text:p>Value</text:p></table:table-cell>
        </table:table-row>
        <table:table-row>
          <table:table-cell><text:p>ARR</text:p></table:table-cell>
          <table:table-cell><text:p>\$1,200,000</text:p></table:table-cell>
        </table:table-row>
      </table:table>
    </office:spreadsheet>
  </office:body>
</office:document-content>''';
      archive.addFile(ArchiveFile('content.xml', contentXml.length, utf8.encode(contentXml)));
      await file.writeAsBytes(ZipEncoder().encode(archive));

      final sheets = await DocumentConversionEngine.inspectOdsFile(file);
      expect(sheets.length, equals(1));
      expect(sheets.first.name, equals('Financials'));

      final result = await DocumentConversionEngine.convertOdsToPdf(
        file: file,
        outputTitle: 'test_ods_out',
      );

      expect(result.document, isNotNull);
      expect(result.pageCount, greaterThanOrEqualTo(1));

      final outFile = File(result.document.storagePath!);
      final pdfDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      final text = sf.PdfTextExtractor(pdfDoc).extractText();
      expect(text, contains('Financials'));
      expect(text, contains('ARR'));
      pdfDoc.dispose();
    });
  });

  // ==========================================================================
  // PHASE F: REGISTRY INTEGRITY VERIFICATION
  // ==========================================================================
  group('Phase F: Registry Verification', () {
    test('all 9 Phase F conversion tools are registered in PdfToolRegistry', () {
      final tools = PdfToolRegistry.tools;

      final phaseFToolIds = [
        'txt-to-pdf',
        'rtf-to-pdf',
        'hwp-to-pdf',
        'epub-to-pdf',
        'zip-to-pdf',
        'csv-to-pdf',
        'pages-to-pdf',
        'odt-to-pdf',
        'ods-to-pdf',
      ];

      for (final id in phaseFToolIds) {
        final tool = tools.firstWhere((t) => t.id == id, orElse: () => throw StateError('Tool $id missing!'));
        expect(tool.category, equals(PdfToolCategory.convertToPdf));
        expect(tool.route, equals('/pdf-tools/$id'));
      }

      // 54 previous tools + 9 Phase F tools = 63 total tools in PdfToolRegistry
      expect(tools.length, greaterThanOrEqualTo(63));
    });
  });
}
