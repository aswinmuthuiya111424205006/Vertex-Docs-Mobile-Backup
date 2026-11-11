import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/features/pdf_tools/models/pdf_tool_registry.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late File samplePdf;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('vertex_conv_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create a real multi-page PDF with headings, paragraphs, and tabular lines
    final doc = sf.PdfDocument();

    // Page 1
    final page1 = doc.pages.add();
    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
    page1.graphics.drawString('VERTEX QUARTERLY FINANCIAL REPORT:\nRevenue Growth: \$4.2M\nOperating Margin: 28%', font);

    // Page 2: Table data
    final page2 = doc.pages.add();
    page2.graphics.drawString('Q1 Data\nProduct\tUnits\tPrice\nVertexPro\t1500\t\$49\nCloudVault\t3200\t\$99', font);

    samplePdf = File('${tempDir.path}/sample_invoice.pdf');
    await samplePdf.writeAsBytes(await doc.save());
    doc.dispose();
  });

  tearDownAll(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Genuine On-Device Office Conversions Test Suite', () {
    test('1. PDF to Word (DOCX) produces genuine OpenXML package with extracted text', () async {
      final result = await LocalPdfService.convertPdfToWordOnDevice(
        file: samplePdf,
        outputTitle: 'Financial_Report',
      );

      expect(result.outputFile.existsSync(), isTrue);
      expect(result.format, equals('docx'));
      expect(result.metricCount, greaterThan(0));
      expect(result.document.fileName, equals('Financial_Report.docx'));

      // Validate ZIP / OpenXML structure
      final bytes = await result.outputFile.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      final hasContentTypes = archive.files.any((f) => f.name == '[Content_Types].xml');
      final hasDocRels = archive.files.any((f) => f.name == '_rels/.rels');
      final hasDocXml = archive.files.any((f) => f.name == 'word/document.xml');

      expect(hasContentTypes, isTrue);
      expect(hasDocRels, isTrue);
      expect(hasDocXml, isTrue);

      final docXmlFile = archive.files.firstWhere((f) => f.name == 'word/document.xml');
      final xmlString = String.fromCharCodes(docXmlFile.content as List<int>);
      expect(xmlString, contains('VERTEX QUARTERLY FINANCIAL REPORT'));
      expect(xmlString, contains('Revenue Growth'));
    });

    test('2. PDF to Excel (XLSX) produces genuine OpenXML spreadsheet with rows & columns', () async {
      final result = await LocalPdfService.convertPdfToExcelOnDevice(
        file: samplePdf,
        outputTitle: 'Financial_Data',
      );

      expect(result.outputFile.existsSync(), isTrue);
      expect(result.format, equals('xlsx'));
      expect(result.metricCount, greaterThan(0));
      expect(result.document.fileName, equals('Financial_Data.xlsx'));

      // Validate ZIP / OpenXML spreadsheet structure
      final bytes = await result.outputFile.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      final hasContentTypes = archive.files.any((f) => f.name == '[Content_Types].xml');
      final hasWorkbook = archive.files.any((f) => f.name == 'xl/workbook.xml');
      final hasSheet1 = archive.files.any((f) => f.name == 'xl/worksheets/sheet1.xml');

      expect(hasContentTypes, isTrue);
      expect(hasWorkbook, isTrue);
      expect(hasSheet1, isTrue);

      final sheetXmlFile = archive.files.firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml');
      final sheetString = String.fromCharCodes(sheetXmlFile.content as List<int>);
      expect(sheetString, contains('VertexPro'));
      expect(sheetString, contains('CloudVault'));
    });

    test('3. PDF to PowerPoint (PPTX) produces genuine OpenXML 16:9 slides', () async {
      final result = await LocalPdfService.convertPdfToPowerpointOnDevice(
        file: samplePdf,
        outputTitle: 'Executive_Slides',
      );

      expect(result.outputFile.existsSync(), isTrue);
      expect(result.format, equals('pptx'));
      expect(result.metricCount, equals(2)); // 2 pages -> 2 slides
      expect(result.document.fileName, equals('Executive_Slides.pptx'));

      // Validate ZIP / OpenXML presentation structure
      final bytes = await result.outputFile.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      final hasContentTypes = archive.files.any((f) => f.name == '[Content_Types].xml');
      final hasPresentation = archive.files.any((f) => f.name == 'ppt/presentation.xml');
      final hasSlide1 = archive.files.any((f) => f.name == 'ppt/slides/slide1.xml');
      final hasSlide2 = archive.files.any((f) => f.name == 'ppt/slides/slide2.xml');

      expect(hasContentTypes, isTrue);
      expect(hasPresentation, isTrue);
      expect(hasSlide1, isTrue);
      expect(hasSlide2, isTrue);

      final slide1File = archive.files.firstWhere((f) => f.name == 'ppt/slides/slide1.xml');
      final slide1String = String.fromCharCodes(slide1File.content as List<int>);
      expect(slide1String, contains('VERTEX QUARTERLY FINANCIAL REPORT'));
    });

    test('4. Word to PDF (DOCX -> PDF) parses OpenXML paragraphs and renders multi-page PDF', () async {
      // Use the generated DOCX from test 1
      final docxFile = File('${tempDir.path}/vault_documents/Financial_Report.docx');
      expect(docxFile.existsSync(), isTrue);

      final result = await LocalPdfService.convertWordToPdfOnDevice(
        file: docxFile,
        outputTitle: 'Financial_Report_From_Docx',
      );

      final outPdf = File(result.document.storagePath!);
      expect(outPdf.existsSync(), isTrue);
      expect(result.pageCount, greaterThanOrEqualTo(1));
      expect(result.sizeBytes, greaterThan(0));

      final pdfBytes = await outPdf.readAsBytes();
      expect(pdfBytes.sublist(0, 5), equals([0x25, 0x50, 0x44, 0x46, 0x2D])); // %PDF-

      // Verify reopenable by Syncfusion PDF reader
      final loadedDoc = sf.PdfDocument(inputBytes: pdfBytes);
      expect(loadedDoc.pages.count, equals(result.pageCount));
      loadedDoc.dispose();
    });

    test('5. Excel to PDF (XLSX -> PDF) parses OpenXML worksheet grid and renders PDF table', () async {
      // Use the generated XLSX from test 2
      final xlsxFile = File('${tempDir.path}/vault_documents/Financial_Data.xlsx');
      expect(xlsxFile.existsSync(), isTrue);

      final result = await LocalPdfService.convertExcelToPdfOnDevice(
        file: xlsxFile,
        outputTitle: 'Financial_Data_From_Xlsx',
        orientation: 'landscape',
      );

      final outPdf = File(result.document.storagePath!);
      expect(outPdf.existsSync(), isTrue);
      expect(result.pageCount, greaterThanOrEqualTo(1));
      expect(result.sizeBytes, greaterThan(0));

      final pdfBytes = await outPdf.readAsBytes();
      expect(pdfBytes.sublist(0, 5), equals([0x25, 0x50, 0x44, 0x46, 0x2D])); // %PDF-

      final loadedDoc = sf.PdfDocument(inputBytes: pdfBytes);
      expect(loadedDoc.pages.count, equals(result.pageCount));
      loadedDoc.dispose();
    });

    test('6. PowerPoint to PDF (PPTX -> PDF) parses slides and renders 16:9 presentation PDF', () async {
      // Use the generated PPTX from test 3
      final pptxFile = File('${tempDir.path}/vault_documents/Executive_Slides.pptx');
      expect(pptxFile.existsSync(), isTrue);

      final result = await LocalPdfService.convertPowerpointToPdfOnDevice(
        file: pptxFile,
        outputTitle: 'Executive_Slides_From_Pptx',
      );

      final outPdf = File(result.document.storagePath!);
      expect(outPdf.existsSync(), isTrue);
      expect(result.pageCount, greaterThanOrEqualTo(1));
      expect(result.sizeBytes, greaterThan(0));

      final pdfBytes = await outPdf.readAsBytes();
      expect(pdfBytes.sublist(0, 5), equals([0x25, 0x50, 0x44, 0x46, 0x2D])); // %PDF-

      final loadedDoc = sf.PdfDocument(inputBytes: pdfBytes);
      expect(loadedDoc.pages.count, equals(result.pageCount));
      loadedDoc.dispose();
    });

    test('7. Centralized 33-Tool Registry contains all 7 categories and complete metadata', () {
      final allTools = PdfToolRegistry.tools;
      expect(allTools.length, greaterThanOrEqualTo(33));

      // Category counts verification
      final organizeTools = PdfToolRegistry.getByCategory(PdfToolCategory.organize);
      final optimizeTools = PdfToolRegistry.getByCategory(PdfToolCategory.optimize);
      final convertToPdfTools = PdfToolRegistry.getByCategory(PdfToolCategory.convertToPdf);
      final convertFromPdfTools = PdfToolRegistry.getByCategory(PdfToolCategory.convertFromPdf);
      final editTools = PdfToolRegistry.getByCategory(PdfToolCategory.edit);
      final securityTools = PdfToolRegistry.getByCategory(PdfToolCategory.security);
      final intelligenceTools = PdfToolRegistry.getByCategory(PdfToolCategory.intelligence);

      expect(organizeTools.length, greaterThanOrEqualTo(6), reason: 'Organize PDF must have at least 6 tools');
      expect(optimizeTools.length, greaterThanOrEqualTo(3), reason: 'Optimize PDF must have at least 3 tools');
      expect(convertToPdfTools.length, greaterThanOrEqualTo(5), reason: 'Convert to PDF must have at least 5 tools');
      expect(convertFromPdfTools.length, greaterThanOrEqualTo(5), reason: 'Convert from PDF must have at least 5 tools');
      expect(editTools.length, greaterThanOrEqualTo(6), reason: 'Edit PDF must have at least 6 tools');
      expect(securityTools.length, greaterThanOrEqualTo(5), reason: 'PDF Security must have at least 5 tools');
      expect(intelligenceTools.length, greaterThanOrEqualTo(3), reason: 'PDF Intelligence must have at least 3 tools');

      // Verify combined convert tab
      final unifiedConvertTools = PdfToolRegistry.getByCategory(PdfToolCategory.convert);
      expect(unifiedConvertTools.length, greaterThanOrEqualTo(10));

      // Metadata validity on all 33 tools
      for (final tool in allTools) {
        expect(tool.id.isNotEmpty, isTrue);
        expect(tool.name.isNotEmpty, isTrue);
        expect(tool.categoryName.isNotEmpty, isTrue);
        expect(tool.description.isNotEmpty, isTrue);
        expect(tool.inputExtensions.isNotEmpty, isTrue);
        expect(tool.outputExtensions.isNotEmpty, isTrue);
        expect(tool.processingEngine.isNotEmpty, isTrue);
        expect(tool.route.startsWith('/'), isTrue);
      }
    });
  });
}
