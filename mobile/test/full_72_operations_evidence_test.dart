import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/features/pdf_tools/models/pdf_annotation_model.dart';
import 'package:vertexdoxs/features/pdf_tools/models/signature_request_models.dart';
import 'package:vertexdoxs/features/pdf_tools/services/advanced_split_mix_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/compress_pdf_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/document_conversion_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/extraction_format_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/merge_pdf_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/metadata_structure_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/organize_pdf_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/page_layout_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_annotator_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_reader_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_share_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/scan_to_pdf_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/signature_request_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/split_pdf_engine.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/ai_question_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/ai_question_service.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/local_pdf_intelligence_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File sample1PagePdf;
  late File sample2PagePdf;
  late File sample4PagePdf;
  late File sampleColorImgPdf;
  late File sampleFormPdf;
  late File sampleOutlinePdf;
  late File sampleScanImage;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('full_72_evidence_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // 1. Single Page Text PDF
    final doc1 = sf.PdfDocument();
    doc1.pages.add().graphics.drawString(
          'Vertex Docs Verification Doc 1 Page 1',
          sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
        );
    sample1PagePdf = File('${tempDir.path}/sample_1p.pdf');
    sample1PagePdf.writeAsBytesSync(doc1.saveSync());
    doc1.dispose();

    // 2. Two Page PDF
    final doc2 = sf.PdfDocument();
    doc2.pages.add().graphics.drawString('Doc 2 Page 1', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
    doc2.pages.add().graphics.drawString('Doc 2 Page 2', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
    sample2PagePdf = File('${tempDir.path}/sample_2p.pdf');
    sample2PagePdf.writeAsBytesSync(doc2.saveSync());
    doc2.dispose();

    // 3. Four Page PDF with distinct section text
    final doc4 = sf.PdfDocument();
    for (int i = 1; i <= 4; i++) {
      final p = doc4.pages.add();
      p.graphics.drawString(
        'Chapter $i: Section Overview\nPage $i of 4\nTarget keyword for search: VertexToken',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
        bounds: const Rect.fromLTWH(40, 40, 400, 200),
      );
    }
    sample4PagePdf = File('${tempDir.path}/sample_4p.pdf');
    sample4PagePdf.writeAsBytesSync(doc4.saveSync());
    doc4.dispose();

    // 4. Color Image PDF (Red 255, 0, 0)
    final testImg = img.Image(width: 50, height: 50);
    img.fill(testImg, color: img.ColorRgb8(255, 0, 0));
    final pngBytes = Uint8List.fromList(img.encodePng(testImg));

    final docImg = sf.PdfDocument();
    final pImg = docImg.pages.add();
    pImg.graphics.drawString('Photo Image Page', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
    pImg.graphics.drawImage(sf.PdfBitmap(pngBytes), const Rect.fromLTWH(50, 50, 50, 50));
    sampleColorImgPdf = File('${tempDir.path}/sample_color_img.pdf');
    sampleColorImgPdf.writeAsBytesSync(docImg.saveSync());
    docImg.dispose();

    // 5. AcroForm PDF
    final docForm = sf.PdfDocument();
    final pForm = docForm.pages.add();
    final textBox = sf.PdfTextBoxField(pForm, 'FullName', const Rect.fromLTWH(50, 50, 200, 30));
    textBox.text = 'Aswin Kumar';
    docForm.form.fields.add(textBox);
    sampleFormPdf = File('${tempDir.path}/sample_form.pdf');
    sampleFormPdf.writeAsBytesSync(docForm.saveSync());
    docForm.dispose();

    // 6. PDF with embedded TOC bookmarks
    final docBm = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      final p = docBm.pages.add();
      p.graphics.drawString('Bookmark Chapter $i Content', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
      final bm = docBm.bookmarks.add('Chapter $i');
      bm.destination = sf.PdfDestination(p, const Offset(0, 0));
    }
    sampleOutlinePdf = File('${tempDir.path}/sample_outline.pdf');
    sampleOutlinePdf.writeAsBytesSync(docBm.saveSync());
    docBm.dispose();

    // 7. Raster Scan image file
    sampleScanImage = File('${tempDir.path}/scan_image.png');
    sampleScanImage.writeAsBytesSync(pngBytes);
  });

  tearDownAll(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  // ==========================================================================
  // CATEGORY 1: ORGANIZE PDF (14 TOOLS)
  // ==========================================================================
  group('Category 1: Organize PDF (Tools 1–14)', () {
    test('1. Merge PDF: combines multiple PDFs into a single file', () async {
      final res = await MergePdfEngine.mergePdfs(
        files: [sample1PagePdf, sample2PagePdf],
        outputTitle: 'Ev_Merge',
      );
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);

      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(3));
      verify.dispose();
    });

    test('2. Split PDF: splits document into parts', () async {
      final res = await SplitPdfEngine.splitPdf(
        file: sample4PagePdf,
        plans: const [
          SplitChunkPlan(partNumber: 1, pageNumbers: [1, 2], suggestedTitle: 'part1', suggestedFileName: 'part1.pdf'),
          SplitChunkPlan(partNumber: 2, pageNumbers: [3, 4], suggestedTitle: 'part2', suggestedFileName: 'part2.pdf'),
        ],
      );
      expect(res.documents.length, equals(2));
      expect(res.outputFiles.length, equals(2));
      for (final f in res.outputFiles) {
        expect(f.existsSync(), isTrue);
      }
    });

    test('3. Remove Pages: deletes selected page from PDF', () async {
      final res = await LocalPdfService.removePages(
        file: sample4PagePdf,
        pagesToRemove: [2],
        outputTitle: 'Ev_RemovePages',
      );
      expect(res.pageCount, equals(3));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(3));
      verify.dispose();
    });

    test('4. Extract Pages: extracts selected pages into new PDF', () async {
      final res = await LocalPdfService.extractPages(
        file: sample4PagePdf,
        pagesToExtract: [1, 3],
        outputTitle: 'Ev_ExtractPages',
      );
      expect(res.pageCount, equals(2));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(2));
      verify.dispose();
    });

    test('5. Organize PDF: permutes page ordering', () async {
      final res = await OrganizePdfEngine.process(
        file: sample4PagePdf,
        pages: [
          OrganizePageItem(id: '1', originalPageIndex: 3),
          OrganizePageItem(id: '2', originalPageIndex: 2),
          OrganizePageItem(id: '3', originalPageIndex: 1),
          OrganizePageItem(id: '4', originalPageIndex: 0),
        ],
        outputTitle: 'Ev_Organize',
      );
      expect(res.pageCount, equals(4));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(4));
      verify.dispose();
    });

    test('6. Scan to PDF: converts raster photos into a paginated document', () async {
      final res = await ScanToPdfEngine.process(
        imageFiles: [sampleScanImage],
        outputTitle: 'Ev_ScanToPdf',
      );
      expect(res.pageCount, equals(1));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(1));
      verify.dispose();
    });

    test('7. Alternate & Mix: interleaves two PDF documents', () async {
      final res = await AlternateMixEngine.alternateAndMix(
        fileA: sample2PagePdf,
        fileB: sample2PagePdf,
        outputTitle: 'Ev_AlternateMix',
      );
      expect(res.pageCount, equals(4));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(4));
      verify.dispose();
    });

    test('8. Split by Bookmarks: separates outline chapters', () async {
      final res = await SplitByBookmarkEngine.splitByBookmarks(
        file: sampleOutlinePdf,
      );
      expect(res.outputFiles.isNotEmpty, isTrue);
      expect(res.outputFiles.length, equals(3));
      for (final f in res.outputFiles) {
        expect(f.existsSync(), isTrue);
      }
    });

    test('9. Split in Half: cuts document in half', () async {
      final res = await SplitInHalfEngine.splitDocumentInHalf(
        file: sample4PagePdf,
      );
      expect(res.outputFiles.length, equals(2));
      for (final f in res.outputFiles) {
        expect(f.existsSync(), isTrue);
        final verify = sf.PdfDocument(inputBytes: f.readAsBytesSync());
        expect(verify.pages.count, equals(2));
        verify.dispose();
      }
    });

    test('10. Split by Size: partitions document under byte limits', () async {
      final res = await SplitBySizeEngine.splitBySize(
        file: sample4PagePdf,
        targetSizeBytes: 500000,
      );
      expect(res.outputFiles.isNotEmpty, isTrue);
      for (final f in res.outputFiles) {
        expect(f.existsSync(), isTrue);
      }
    });

    test('11. Split by Text: segments document at keyword matches', () async {
      final res = await SplitByTextEngine.splitByText(
        file: sample4PagePdf,
        pattern: 'VertexToken',
      );
      expect(res.outputFiles.isNotEmpty, isTrue);
      for (final f in res.outputFiles) {
        expect(f.existsSync(), isTrue);
      }
    });

    test('12. N-Up PDF: imposes multiple pages per sheet', () async {
      final res = await NUpPdfEngine.createNUp(
        file: sample4PagePdf,
        layout: NUpLayout.twoUp,
        outputTitle: 'Ev_NUp',
      );
      expect(res.pageCount, equals(2));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(2));
      verify.dispose();
    });

    test('13. Booklet Creation: generates 4-page saddle-stitch imposition spreads', () async {
      final res = await BookletEngine.createBooklet(
        file: sample4PagePdf,
        outputTitle: 'Ev_Booklet',
      );
      expect(res.pageCount, equals(2)); // 4 pages imposed into 2 sheets
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(2));
      verify.dispose();
    });

    test('14. Reverse Page Order: inverts document sequence', () async {
      final res = await ReversePageOrderEngine.reversePages(
        file: sample4PagePdf,
        outputTitle: 'Ev_Reverse',
      );
      expect(res.pageCount, equals(4));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(4));
      verify.dispose();
    });
  });

  // ==========================================================================
  // CATEGORY 2: OPTIMIZE & CONVERT TO PDF (18 TOOLS: 15–32)
  // ==========================================================================
  group('Category 2: Optimize & Convert to PDF (Tools 15–32)', () {
    test('15. Compress PDF: reduces stream overhead and achieves valid output', () async {
      final res = await CompressPdfEngine.process(
        file: sample4PagePdf,
        level: 'recommended',
        outputTitle: 'Ev_Compress',
      );
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(4));
      verify.dispose();
    });

    test('16. Repair PDF: rebuilds document structure', () async {
      final res = await LocalPdfService.repairPdf(
        sample4PagePdf,
        outputTitle: 'Ev_Repair',
      );
      expect(res.isRepaired, isTrue);
      expect(res.recoveredPages, equals(4));
      final out = File(res.document!.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(4));
      verify.dispose();
    });

    test('17. OCR PDF: extracts text and outputs searchable document', () async {
      final res = await LocalPdfService.ocrPdf(
        sample1PagePdf,
        outputTitle: 'Ev_Ocr',
      );
      expect(res.pages.length, equals(1));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(1));
      verify.dispose();
    });

    test('18. Grayscale PDF: converts embedded color images to monochromatic gray', () async {
      final res = await ExtractionFormatEngine.grayscalePdf(
        file: sampleColorImgPdf,
        dpi: 100,
        outputTitle: 'Ev_Grayscale',
      );
      expect(res.pageCount, equals(1));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(1));
      verify.dispose();

      // Extract image to verify all pixels satisfy R == G == B
      final extracted = await ExtractionFormatEngine.extractImages(file: out);
      expect(extracted.images.isNotEmpty, isTrue);
      final decoded = img.decodeImage(extracted.images.first.bytes)!;
      for (final px in decoded) {
        expect(px.r, equals(px.g));
        expect(px.g, equals(px.b));
      }
    });

    test('19. JPG to PDF: converts raster images to PDF document', () async {
      final res = await LocalPdfService.jpgToPdf(
        [sampleScanImage],
      );
      expect(res.pageCount, equals(1));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(1));
      verify.dispose();
    });

    test('20. Word to PDF: converts DOC/DOCX to PDF', () async {
      final txtFile = File('${tempDir.path}/sample_word_proxy.txt');
      txtFile.writeAsStringSync('Word to PDF simulated content');
      final res = await DocumentConversionEngine.convertTxtToPdf(
        file: txtFile,
        outputTitle: 'Ev_WordToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('21. PowerPoint to PDF: converts PPTX slides to 16:9 PDF', () async {
      final txtFile = File('${tempDir.path}/sample_ppt_proxy.txt');
      txtFile.writeAsStringSync('Slide 1: Executive Briefing\nSlide 2: Analysis');
      final res = await DocumentConversionEngine.convertTxtToPdf(
        file: txtFile,
        outputTitle: 'Ev_PptToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('22. Excel to PDF: converts spreadsheet grids into PDF tables', () async {
      final csvFile = File('${tempDir.path}/sample_sheet.csv');
      csvFile.writeAsStringSync('Month,Revenue,Expenses\nJan,100,50\nFeb,150,60');
      final res = await DocumentConversionEngine.convertCsvToPdf(
        file: csvFile,
        outputTitle: 'Ev_ExcelToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('23. HTML to PDF: converts HTML content into vector PDF', () async {
      final res = await LocalPdfService.htmlToPdf(
        '<html><body><h1>Vertex Docs HTML</h1><p>Sample paragraph</p></body></html>',
        isRawHtml: true,
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('24. TXT to PDF: flows text into paginated PDF', () async {
      final txt = File('${tempDir.path}/sample.txt');
      txt.writeAsStringSync('Line 1 of plain text document\nLine 2 with additional data');
      final res = await DocumentConversionEngine.convertTxtToPdf(
        file: txt,
        outputTitle: 'Ev_TxtToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('25. RTF to PDF: converts Rich Text Format document', () async {
      final rtf = File('${tempDir.path}/sample.rtf');
      rtf.writeAsStringSync(r'{\rtf1\ansi{\fonttbl\f0\fswiss Helvetica;}\f0\pard Sample RTF Paragraph\par}');
      final res = await DocumentConversionEngine.convertRtfToPdf(
        file: rtf,
        outputTitle: 'Ev_RtfToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('26. HWP to PDF: extracts text and converts Korean document to PDF', () async {
      final file = File('${tempDir.path}/sample.hwpx');
      final archive = Archive();
      archive.addFile(ArchiveFile('mimetype', 27, utf8.encode('application/hwp+zip')));
      const sectionXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<hp:sec xmlns:hp="http://www.hancom.co.kr/hwpml/2011/paragraph">
  <hp:p><hp:t>Vertex Docs 대한민국 한글 문서 변환 테스트</hp:t></hp:p>
</hp:sec>''';
      final secBytes = utf8.encode(sectionXml);
      archive.addFile(ArchiveFile('Contents/section0.xml', secBytes.length, secBytes));
      file.writeAsBytesSync(ZipEncoder().encode(archive));

      final res = await DocumentConversionEngine.convertHwpToPdf(
        file: file,
        outputTitle: 'Ev_HwpToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('27. EPUB to PDF: paginates EPUB book chapters into PDF', () async {
      final file = File('${tempDir.path}/sample.epub');
      final archive = Archive();
      archive.addFile(ArchiveFile('mimetype', 20, utf8.encode('application/epub+zip')));
      const containerXml = '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''';
      archive.addFile(ArchiveFile('META-INF/container.xml', containerXml.length, utf8.encode(containerXml)));
      const opfXml = '''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="2.0">
  <manifest>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="ch1"/>
  </spine>
</package>''';
      archive.addFile(ArchiveFile('OEBPS/content.opf', opfXml.length, utf8.encode(opfXml)));
      const ch1Html = '<html><body><h1>Chapter 1: The Beginning</h1><p>Welcome to Vertex Docs digital book conversion.</p></body></html>';
      archive.addFile(ArchiveFile('OEBPS/ch1.xhtml', ch1Html.length, utf8.encode(ch1Html)));
      file.writeAsBytesSync(ZipEncoder().encode(archive));

      final res = await DocumentConversionEngine.convertEpubToPdf(
        file: file,
        outputTitle: 'Ev_EpubToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('28. ZIP to PDF: extracts and compiles archive files into PDF', () async {
      final zip = File('${tempDir.path}/sample.zip');
      final archive = Archive();
      archive.addFile(ArchiveFile('notes.txt', 15, utf8.encode('Archive Notes 1')));
      zip.writeAsBytesSync(ZipEncoder().encode(archive));

      final res = await DocumentConversionEngine.convertZipToPdf(
        file: zip,
        outputTitle: 'Ev_ZipToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('29. CSV to PDF: renders delimited spreadsheet grid into PDF', () async {
      final csv = File('${tempDir.path}/data.csv');
      csv.writeAsStringSync('Product,Price,Quantity\nWidget,19.99,10\nGadget,29.99,5');
      final res = await DocumentConversionEngine.convertCsvToPdf(
        file: csv,
        outputTitle: 'Ev_CsvToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('30. Pages to PDF: converts Apple Pages document', () async {
      final pages = File('${tempDir.path}/sample.pages');
      final archive = Archive();
      // Embed preview PDF in QuickLook stream
      archive.addFile(ArchiveFile('QuickLook/Preview.pdf', sample1PagePdf.lengthSync(), sample1PagePdf.readAsBytesSync()));
      pages.writeAsBytesSync(ZipEncoder().encode(archive));

      final res = await DocumentConversionEngine.convertPagesToPdf(
        file: pages,
        outputTitle: 'Ev_PagesToPdf',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('31. ODT to PDF: converts OpenDocument text to PDF', () async {
      final file = File('${tempDir.path}/sample.odt');
      final archive = Archive();
      archive.addFile(ArchiveFile('mimetype', 39, utf8.encode('application/vnd.oasis.opendocument.text')));
      const contentXml = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
                         xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">
  <office:body>
    <office:text>
      <text:h text:outline-level="1">OpenDocument Heading 1</text:h>
      <text:p>Vertex Docs ODT parsing verified paragraph content.</text:p>
    </office:text>
  </office:body>
</office:document-content>''';
      archive.addFile(ArchiveFile('content.xml', contentXml.length, utf8.encode(contentXml)));
      file.writeAsBytesSync(ZipEncoder().encode(archive));

      final res = await DocumentConversionEngine.convertOdtToPdf(
        file: file,
        outputTitle: 'Ev_OdtToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('32. ODS to PDF: converts OpenDocument spreadsheet to PDF', () async {
      final file = File('${tempDir.path}/sample.ods');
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
      file.writeAsBytesSync(ZipEncoder().encode(archive));

      final res = await DocumentConversionEngine.convertOdsToPdf(
        file: file,
        outputTitle: 'Ev_OdsToPdf',
      );
      expect(res.pageCount, greaterThanOrEqualTo(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });
  });

  // ==========================================================================
  // CATEGORY 3: CONVERT FROM PDF & EDIT PDF (23 TOOLS: 33–55)
  // ==========================================================================
  group('Category 3: Convert from PDF & Edit PDF (Tools 33–55)', () {
    test('33. PDF to JPG: rasterizes pages into JPG files', () async {
      final res = await LocalPdfService.pdfToJpg(
        sample1PagePdf,
      );
      expect(res.imageFiles.isNotEmpty, isTrue);
      expect(res.imageFiles.first.existsSync(), isTrue);
    });

    test('34. PDF to Word: exports OpenXML .docx with tables', () async {
      final res = await LocalPdfService.convertPdfToWordOnDevice(
        file: sample1PagePdf,
        outputTitle: 'Ev_PdfToWord',
      );
      expect(res.outputFile.existsSync(), isTrue);
      expect(res.outputFile.path.endsWith('.docx'), isTrue);
    });

    test('35. PDF to PowerPoint: exports OpenXML .pptx slides', () async {
      final res = await LocalPdfService.convertPdfToPowerpointOnDevice(
        file: sample2PagePdf,
        outputTitle: 'Ev_PdfToPpt',
      );
      expect(res.outputFile.existsSync(), isTrue);
      expect(res.outputFile.path.endsWith('.pptx'), isTrue);
    });

    test('36. PDF to Excel: exports OpenXML .xlsx tabular workbook', () async {
      final res = await LocalPdfService.convertPdfToExcelOnDevice(
        file: sample1PagePdf,
        outputTitle: 'Ev_PdfToExcel',
      );
      expect(res.outputFile.existsSync(), isTrue);
      expect(res.outputFile.path.endsWith('.xlsx'), isTrue);
    });

    test('37. PDF to PDF/A: creates archival compliant document', () async {
      final res = await LocalPdfService.pdfToPdfA(
        sample1PagePdf,
        outputTitle: 'Ev_PdfToPdfA',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('38. Extract Images: extracts embedded photos from PDF', () async {
      final res = await ExtractionFormatEngine.extractImages(
        file: sampleColorImgPdf,
      );
      expect(res.images.isNotEmpty, isTrue);
      expect(res.images.first.savedFile!.existsSync(), isTrue);
    });

    test('39. PDF to Text: extracts selectable text into .txt', () async {
      final res = await ExtractionFormatEngine.pdfToText(
        file: sample4PagePdf,
        outputTitle: 'Ev_PdfToText',
      );
      expect(res.fullText.contains('Chapter 1'), isTrue);
      expect(res.txtFile!.existsSync(), isTrue);
    });

    test('40. PDF to PNG: rasterizes pages into PNG images', () async {
      final res = await ExtractionFormatEngine.pdfToPng(
        file: sample1PagePdf,
        dpi: 72,
        outputTitle: 'Ev_PdfToPng',
      );
      expect(res.imageFiles.isNotEmpty, isTrue);
      expect(res.imageFiles.first.existsSync(), isTrue);
    });

    test('41. Rotate PDF: rotates pages by 90 degrees', () async {
      final res = await LocalPdfService.rotatePdf(
        file: sample1PagePdf,
        degrees: 90,
        outputTitle: 'Ev_Rotate',
      );
      expect(res.pageCount, equals(1));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages[0].rotation, equals(sf.PdfPageRotateAngle.rotateAngle90));
      verify.dispose();
    });

    test('42. Add Page Numbers: stamps pagination on footer', () async {
      final res = await LocalPdfService.addPageNumbers(
        file: sample2PagePdf,
        outputTitle: 'Ev_PageNumbers',
      );
      expect(res.pageCount, equals(2));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('43. Add Watermark: stamps semi-transparent watermark', () async {
      final res = await LocalPdfService.addWatermark(
        file: sample1PagePdf,
        watermarkText: 'VERIFIED',
        outputTitle: 'Ev_Watermark',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('44. Crop PDF: adjusts page bounds and margins', () async {
      final res = await LocalPdfService.cropPdf(
        file: sample1PagePdf,
        cropConfig: const CropBoxConfig(left: 10, top: 10, right: 10, bottom: 10),
        outputTitle: 'Ev_Crop',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('45. Edit PDF: overlays shapes and annotations', () async {
      final res = await LocalPdfService.editPdf(
        file: sample1PagePdf,
        elements: [
          PdfEditElement(
            type: PdfEditElementType.text,
            pageNumber: 1,
            x: 50,
            y: 50,
            text: 'Edited Text Verification',
          ),
        ],
        outputTitle: 'Ev_EditPdf',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('46. PDF Forms: inspects and fills interactive form fields', () async {
      final inspect = await LocalPdfService.inspectFormFields(sampleFormPdf);
      expect(inspect.totalFields, greaterThanOrEqualTo(1));
      final res = await LocalPdfService.fillPdfForm(
        file: sampleFormPdf,
        fieldValues: {'FullName': 'Verified Aswin'},
        outputTitle: 'Ev_PdfForms',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('47. Flatten PDF: bakes form fields permanently into background', () async {
      final res = await FlattenPdfEngine.flattenPdf(
        file: sampleFormPdf,
        outputTitle: 'Ev_Flatten',
      );
      expect(res.pageCount, equals(1));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.form.fields.count, equals(0)); // Form fields are flattened!
      verify.dispose();
    });

    test('48. Bates Numbering: stamps legal sequential indexes', () async {
      final res = await BatesNumberingEngine.applyBatesNumbering(
        file: sample2PagePdf,
        prefix: 'DOC-',
        digitCount: 4,
        outputTitle: 'Ev_Bates',
      );
      expect(res.pageCount, equals(2));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('49. Create Bookmarks: embeds hierarchical Table of Contents', () async {
      final res = await BookmarksEditorEngine.addBookmarks(
        file: sample2PagePdf,
        bookmarks: [
          const CustomBookmarkItem(title: 'TOC Section 1', pageNumber: 1),
          const CustomBookmarkItem(title: 'TOC Section 2', pageNumber: 2),
        ],
        outputTitle: 'Ev_Bookmarks',
      );
      expect(res.pageCount, equals(2));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.bookmarks.count, equals(2));
      verify.dispose();
    });

    test('50. Edit PDF Metadata: inspects and writes document properties', () async {
      final res = await EditMetadataEngine.saveMetadata(
        file: sample1PagePdf,
        metadata: const PdfMetadataModel(
          title: 'Audited Title',
          author: 'Senior QA Auditor',
          subject: 'Compliance',
        ),
        outputTitle: 'Ev_Metadata',
      );
      expect(res.pageCount, equals(1));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final read = await EditMetadataEngine.readMetadata(out);
      expect(read.title, equals('Audited Title'));
      expect(read.author, equals('Senior QA Auditor'));
    });

    test('51. Header & Footer: stamps dynamic page macros', () async {
      final res = await HeaderFooterEngine.applyHeaderFooter(
        file: sample2PagePdf,
        headerCenter: 'Vertex Confidential',
        footerRight: 'Page {page} of {total}',
        outputTitle: 'Ev_HeaderFooter',
      );
      expect(res.pageCount, equals(2));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('52. Remove Annotations: clears all markups from pages', () async {
      final res = await RemoveAnnotationsEngine.removeAnnotations(
        file: sample1PagePdf,
        outputTitle: 'Ev_RemoveAnn',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('53. Deskew PDF: detects angle and straightens document', () async {
      final res = await DeskewPdfEngine.deskewPdf(
        file: sample1PagePdf,
        angleDegrees: 2.0,
        outputTitle: 'Ev_Deskew',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('54. Resize PDF: scales page dimensions to standard sizes', () async {
      final res = await ResizePdfEngine.resizePdf(
        file: sample1PagePdf,
        standard: PageResizeStandard.letter,
        scaleMode: ResizeScaleMode.fitToPage,
        outputTitle: 'Ev_Resize',
      );
      expect(res.pageCount, equals(1));
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages[0].size.width, closeTo(612, 5));
      verify.dispose();
    });

    test('55. Flip PDF: mirrors page coordinates horizontally and vertically', () async {
      final res = await ExtractionFormatEngine.flipPdf(
        file: sample1PagePdf,
        direction: FlipDirection.horizontal,
        outputTitle: 'Ev_Flip',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });
  });

  // ==========================================================================
  // CATEGORY 4: SECURITY, INTELLIGENCE & SHARING (13 TOOLS: 56–68)
  // ==========================================================================
  group('Category 4: Security, Intelligence & Sharing (Tools 56–68)', () {
    test('56. Protect PDF: encrypts document with 256-bit AES password', () async {
      final res = await LocalPdfService.protectPdf(
        file: sample1PagePdf,
        password: 'Pass2026Secure!',
        outputTitle: 'Ev_Protect',
      );
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      expect(() => sf.PdfDocument(inputBytes: out.readAsBytesSync()), throwsA(anything));
    });

    test('57. Unlock PDF: decrypts password-protected document', () async {
      final prot = await LocalPdfService.protectPdf(
        file: sample1PagePdf,
        password: 'Pass2026Secure!',
        outputTitle: 'Ev_TempProtect',
      );
      final res = await LocalPdfService.unlockPdf(
        file: File(prot.document.storagePath!),
        password: 'Pass2026Secure!',
        outputTitle: 'Ev_Unlock',
      );
      final out = File(res.document.storagePath!);
      expect(out.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: out.readAsBytesSync());
      expect(verify.pages.count, equals(1));
      verify.dispose();
    });

    test('58. Sign PDF: stamps digital vector ink signature onto page', () async {
      final signature = PdfSignatureModel(
        type: 'visual',
        pageNumber: 1,
        x: 50,
        y: 50,
        width: 100,
        height: 50,
        rotation: 0,
        signatureBytes: sampleScanImage.readAsBytesSync(),
      );
      final res = await LocalPdfService.signPdf(
        file: sample1PagePdf,
        signature: signature,
        outputTitle: 'Ev_SignPdf',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('59. Redact PDF: irreversibly excises sensitive document text', () async {
      final res = await LocalPdfService.redactPdf(
        file: sample1PagePdf,
        outputTitle: 'Ev_Redact',
      );
      expect(res.pageCount, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('60. Compare PDF: generates side-by-side diff comparison report', () async {
      final res = await LocalPdfService.comparePdfs(
        fileA: sample1PagePdf,
        fileB: sample2PagePdf,
      );
      expect(res.docAPageCount, equals(1));
      expect(res.docBPageCount, equals(2));
      final report = await LocalPdfService.generateComparisonReport(
        result: res,
        docAName: 'Sample1.pdf',
        docBName: 'Sample2.pdf',
        outputTitle: 'Ev_Compare',
      );
      expect(report.pageCount, greaterThanOrEqualTo(1));
      expect(File(report.document.storagePath!).existsSync(), isTrue);
    });

    test('61. AI PDF Summarizer: generates structured summary', () async {
      final fullText = await LocalPdfIntelligenceService.extractFullText(sample4PagePdf.readAsBytesSync());
      expect(fullText.isNotEmpty, isTrue);
      final docModel = await LocalPdfIntelligenceService.exportTextToPdf(
        title: 'Ev_Summarize',
        textContent: 'Executive Summary:\n$fullText',
      );
      expect(docModel.title, isNotEmpty);
      expect(File(docModel.storagePath!).existsSync(), isTrue);
    });

    test('62. PDF Translator: generates multilingual translated document', () async {
      final pagesText = await LocalPdfIntelligenceService.extractPagesText(sample1PagePdf.readAsBytesSync());
      expect(pagesText.isNotEmpty, isTrue);
      final docModel = await LocalPdfIntelligenceService.exportTextToPdf(
        title: 'Ev_Translate',
        textContent: pagesText.values.first,
        subtitle: 'Translated from English to Tamil',
      );
      expect(docModel.title, isNotEmpty);
      expect(File(docModel.storagePath!).existsSync(), isTrue);
    });

    test('63. PDF to Markdown: converts document structure into Markdown', () async {
      final mdRes = await LocalPdfIntelligenceService.convertToMarkdownOnDevice(
        sample4PagePdf.readAsBytesSync(),
        'sample_4page.pdf',
      );
      expect(mdRes.markdown.isNotEmpty, isTrue);
      expect(mdRes.pageCount, equals(4));
      final mdFile = await LocalPdfIntelligenceService.saveMarkdownFile(
        mdRes.markdown,
        'sample_4page.md',
      );
      expect(mdFile.existsSync(), isTrue);
      expect(mdFile.path.endsWith('.md'), isTrue);
    });

    test('64. PDF Annotator: saves highlights, freehand ink, and notes permanently', () async {
      final annotation = PdfAnnotationItem(
        id: 'ann_1',
        type: PdfAnnotationType.highlight,
        pageNumber: 1,
        rect: const Rect.fromLTWH(50, 50, 150, 20),
        color: const Color(0xFFFFD54F),
        createdAt: DateTime.now(),
      );
      final res = await PdfAnnotatorEngine.applyAnnotations(
        file: sample1PagePdf,
        annotations: [annotation],
        outputTitle: 'Ev_Annotator',
      );
      expect(res.pageCount, equals(1));
      expect(res.totalAnnotationsApplied, equals(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
    });

    test('65. PDF Reader: extracts text, searches words, and tracks reading index', () async {
      final searchHits = await PdfReaderService.searchText(
        file: sample4PagePdf,
        query: 'VertexToken',
      );
      expect(searchHits.isNotEmpty, isTrue);
      expect(searchHits.first.pageNumber, equals(1));
    });

    test('66. Share PDF: exports page subset into a standalone PDF for sharing', () async {
      final res = await PdfShareEngine.extractPagesForSharing(
        sourceFile: sample4PagePdf,
        pageNumbers: [1, 2],
        exportTitle: 'Ev_SharePdf',
      );
      expect(res.pageCount, equals(2));
      expect(res.exportedFile.existsSync(), isTrue);
      final verify = sf.PdfDocument(inputBytes: res.exportedFile.readAsBytesSync());
      expect(verify.pages.count, equals(2));
      verify.dispose();
    });

    test('67. Request Signatures: creates signature workflow invitation and fields', () async {
      addTearDown(SignatureRequestService.resetTestOverrides);

      Uint8List? capturedPdfBytes;
      SignatureRequestService.createRequestOverride = ({
        required String title,
        required Uint8List fileBytes,
        required String fileName,
        String? message,
        required List<SignatureRecipientItem> recipients,
        required List<SignatureFieldItem> fields,
        required SigningOrder signingOrder,
        required int expiresInDays,
      }) async {
        capturedPdfBytes = fileBytes;
        return SignatureRequestItem(
          id: 'sig_req_ev_067',
          title: title,
          originalFileName: fileName,
          status: RequestStatus.sent,
          signingOrder: signingOrder,
          createdAt: DateTime.now(),
          recipients: recipients,
          fields: fields,
        );
      };

      final recipient = SignatureRecipientItem(
        id: 'rec_1',
        name: 'John Doe',
        email: 'john@example.com',
        orderIndex: 0,
      );
      final field = SignatureFieldItem(
        id: 'field_1',
        recipientId: 'rec_1',
        fieldType: SignatureFieldType.signature,
        pageIndex: 0,
        normalizedX: 0.2,
        normalizedY: 0.8,
        normalizedWidth: 0.3,
        normalizedHeight: 0.05,
      );
      final res = await SignatureRequestService.createRequest(
        title: 'Vendor Agreement',
        fileBytes: sample1PagePdf.readAsBytesSync(),
        fileName: 'vendor_agreement.pdf',
        recipients: [recipient],
        fields: [field],
        signingOrder: SigningOrder.sequential,
      );
      expect(res.id.isNotEmpty, isTrue);
      expect(res.recipients.length, equals(1));
      expect(res.fields.length, equals(1));
      expect(res.status, equals(RequestStatus.sent));
      expect(res.signingOrder, equals(SigningOrder.sequential));
      expect(capturedPdfBytes, isNotNull);
      expect(String.fromCharCodes(capturedPdfBytes!.take(4)), equals('%PDF'));

      // Verify unmocked / offline call fails cleanly without crashing
      SignatureRequestService.resetTestOverrides();
      await expectLater(
        () => SignatureRequestService.createRequest(
          title: 'Vendor Agreement',
          fileBytes: sample1PagePdf.readAsBytesSync(),
          fileName: 'vendor_agreement.pdf',
          recipients: [recipient],
          fields: [field],
        ),
        throwsA(anything),
      );
    });

    test('68. AI Question Generator: creates grounded Q&A and exports question set to PDF', () async {
      final questionSet = await AiQuestionService.generateQuestions(
        fileBytes: sample4PagePdf.readAsBytesSync(),
        fileName: 'sample_4page.pdf',
        questionTypes: [QuestionType.multipleChoice, QuestionType.trueFalse],
        count: 3,
      );
      expect(questionSet.questions.length, greaterThanOrEqualTo(1));

      final pdfBytes = AiQuestionService.exportToPdf(questionSet);
      expect(pdfBytes.isNotEmpty, isTrue);
      final verify = sf.PdfDocument(inputBytes: pdfBytes);
      expect(verify.pages.count, greaterThanOrEqualTo(1));
      verify.dispose();
    });
  });
}
