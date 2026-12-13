import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/services/format_detection_service.dart';
import 'package:vertexdoxs/core/services/smart_share_export_service.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/editor/models/docx_document_model.dart';
import 'package:vertexdoxs/features/editor/services/docx_export_service.dart';
import 'package:vertexdoxs/features/editor/services/docx_import_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/offline_image_pdf_service.dart';
import 'package:vertexdoxs/features/preview/screens/office_document_viewer_screen.dart';
import 'package:vertexdoxs/shared/widgets/smart_share_export_sheet.dart';

Uint8List _makePngBytes({int w = 24, int h = 24}) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: img.ColorRgb8(27, 94, 32));
  return Uint8List.fromList(img.encodePng(image));
}

Future<File> _makeSamplePdf(Directory dir, String name, {int pages = 2}) async {
  final doc = sf.PdfDocument();
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
  final brush = sf.PdfSolidBrush(sf.PdfColor(0, 0, 0));
  for (int i = 0; i < pages; i++) {
    final page = doc.pages.add();
    page.graphics.drawString(
      'Vertex Export Page ${i + 1}\nCol1 | Col2\nRowA | 100',
      font,
      brush: brush,
      bounds: const Rect.fromLTWH(36, 40, 460, 120),
    );
  }
  final bytes = await doc.save();
  doc.dispose();
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

Future<File> _makeSampleDocx(Directory dir, String name) async {
  return DocxExportService.exportRichDocx(
    document: const DocxDocument(
      title: 'EOD Report',
      blocks: [
        DocxParagraphBlock(
          id: 'p1',
          headingLevel: 1,
          runs: [DocxRun(text: 'End of Day Summary', bold: true)],
        ),
        DocxParagraphBlock(
          id: 'p2',
          runs: [DocxRun(text: 'All deployment checks passed successfully.')],
        ),
      ],
    ),
    filePath: '${dir.path}/$name',
  );
}

Future<File> _makeSampleXlsx(Directory dir, String name) async {
  final archive = Archive();
  const contentTypes =
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>'
      '</Types>';
  const rels =
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';
  const wb =
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<sheets><sheet name="Sales" sheetId="1" r:id="rId1" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"/></sheets></workbook>';
  const wbRels =
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>'
      '</Relationships>';
  const ss =
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="2" uniqueCount="2">'
      '<si><t>Product</t></si><si><t>Revenue</t></si></sst>';
  const sheet =
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
      '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>'
      '<row r="2"><c r="A2" t="inlineStr"><is><t>Vertex Pro</t></is></c><c r="B2"><v>499</v></c></row>'
      '</sheetData></worksheet>';

  for (final e in {
    '[Content_Types].xml': contentTypes,
    '_rels/.rels': rels,
    'xl/workbook.xml': wb,
    'xl/_rels/workbook.xml.rels': wbRels,
    'xl/sharedStrings.xml': ss,
    'xl/worksheets/sheet1.xml': sheet,
  }.entries) {
    final b = utf8.encode(e.value);
    archive.addFile(ArchiveFile(e.key, b.length, b));
  }
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(ZipEncoder().encode(archive), flush: true);
  return f;
}

Future<File> _makeSamplePptx(Directory dir, String name) async {
  final archive = Archive();
  const contentTypes =
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>'
      '<Override PartName="/ppt/slides/slide1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>'
      '</Types>';
  const pres =
      '<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"/>';
  const slide1 =
      '<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" '
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
      '<p:cSld><p:spTree><p:sp><p:txBody>'
      '<a:p><a:r><a:t>Q4 Keynote Deck</a:t></a:r></a:p>'
      '<a:p><a:r><a:t>Mobile offline conversions active</a:t></a:r></a:p>'
      '</p:txBody></p:sp></p:spTree></p:cSld></p:sld>';
  for (final e in {
    '[Content_Types].xml': contentTypes,
    'ppt/presentation.xml': pres,
    'ppt/slides/slide1.xml': slide1,
  }.entries) {
    final b = utf8.encode(e.value);
    archive.addFile(ArchiveFile(e.key, b.length, b));
  }
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(ZipEncoder().encode(archive), flush: true);
  return f;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_smart_share_');
    SmartShareExportService.setTestCacheRoot(tempDir.path);
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => tempDir.path);

    OfflineImagePdfService.pageRasterOverride = (pdfBytes, pageIndex, dpi) async {
      final png = _makePngBytes(w: 20, h: 20);
      return PdfRasterPageData(width: 20, height: 20, encodedBytes: png);
    };
  });

  tearDown(() async {
    OfflineImagePdfService.pageRasterOverride = null;
    await SmartShareExportService.cleanupTemporaryCaches();
    SmartShareExportService.setTestCacheRoot(null);
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('FormatDetectionService', () {
    test('Detects mismatched extension safely & rejects corrupted bytes', () async {
      final mismatched = File('${tempDir.path}/disguised.pdf');
      await mismatched.writeAsBytes(_makePngBytes());
      final det = await FormatDetectionService.detectFile(mismatched);
      expect(det.detectedExtension, 'png');
      expect(det.hasExtensionMismatch, isTrue);
      expect(det.isValid, isTrue);

      final corrupt = File('${tempDir.path}/broken.docx');
      await corrupt.writeAsBytes([0x50, 0x4B, 0x03, 0x04, 0xFF, 0x00]);
      final detCorrupt = await FormatDetectionService.detectFile(corrupt);
      expect(detCorrupt.isValid, isFalse);

      final unsupportedBin = File('${tempDir.path}/raw.exe');
      await unsupportedBin.writeAsBytes([0x00, 0x4D, 0x5A, 0x00, 0x99]);
      final detUnsup = await FormatDetectionService.detectFile(unsupportedBin);
      expect(detUnsup.isValid, isFalse);
      expect(SmartShareExportService.getSupportedOptions(detUnsup), isEmpty);
    });
  });

  group('SmartShareExportService Conversions & Validation', () {
    test('1-3. DOCX sharing + PDF, TXT, HTML, ODT conversions preserve content & cleanup', () async {
      final docxFile = await _makeSampleDocx(tempDir, 'EOD_Report.docx');
      final origBytes = await docxFile.readAsBytes();
      final detected = await FormatDetectionService.detectFile(docxFile);
      expect(detected.detectedExtension, 'docx');

      final opts = SmartShareExportService.getSupportedOptions(detected)
          .map((o) => o.formatExt)
          .toList();
      expect(opts, equals(['docx', 'pdf', 'txt', 'html', 'odt']));

      // Original share
      final origRes = await SmartShareExportService.prepareExport(
        sourceFile: docxFile,
        detectedFormat: detected,
        config: const SmartExportConfig(
          targetExtension: 'docx',
          outputFileName: 'EOD_Report',
        ),
      );
      expect(origRes.outputFiles.first.path, docxFile.path);

      // DOCX -> PDF
      final pdfRes = await SmartShareExportService.prepareExport(
        sourceFile: docxFile,
        detectedFormat: detected,
        config: const SmartExportConfig(
          targetExtension: 'pdf',
          outputFileName: 'EOD_Report',
        ),
      );
      final pdfCheck = sf.PdfDocument(
        inputBytes: await pdfRes.outputFiles.first.readAsBytes(),
      );
      expect(pdfCheck.pages.count, greaterThanOrEqualTo(1));
      pdfCheck.dispose();

      // DOCX -> TXT, HTML, ODT
      for (final ext in const ['txt', 'html', 'odt']) {
        final r = await SmartShareExportService.prepareExport(
          sourceFile: docxFile,
          detectedFormat: detected,
          config: SmartExportConfig(
            targetExtension: ext,
            outputFileName: 'EOD_Report',
          ),
        );
        expect(await r.outputFiles.first.exists(), isTrue);
      }

      // Original intact & cleanup removes temp caches
      expect(await docxFile.readAsBytes(), equals(origBytes));
      await SmartShareExportService.cleanupTemporaryCaches();
      expect(await pdfRes.outputFiles.first.exists(), isFalse);
    });

    test('4-6. PDF sharing + DOCX, PNG, JPG & TXT conversions', () async {
      final pdfFile = await _makeSamplePdf(tempDir, 'report.pdf', pages: 2);
      final detected = await FormatDetectionService.detectFile(pdfFile);
      expect(detected.detectedExtension, 'pdf');

      final docxRes = await SmartShareExportService.prepareExport(
        sourceFile: pdfFile,
        detectedFormat: detected,
        config: const SmartExportConfig(
          targetExtension: 'docx',
          outputFileName: 'report',
        ),
      );
      final reimported = await DocxImportService.importRichDocxFile(
        docxRes.outputFiles.first,
      );
      expect(reimported.plainText, contains('Vertex Export Page 1'));

      final pngRes = await SmartShareExportService.prepareExport(
        sourceFile: pdfFile,
        detectedFormat: detected,
        config: const SmartExportConfig(
          targetExtension: 'png',
          outputFileName: 'report',
          pageNumbers: [1],
          dpi: 150,
        ),
      );
      expect(pngRes.outputFiles.length, 1);
      expect(img.decodePng(await pngRes.outputFiles.first.readAsBytes()), isNotNull);

      final jpgRes = await SmartShareExportService.prepareExport(
        sourceFile: pdfFile,
        detectedFormat: detected,
        config: const SmartExportConfig(
          targetExtension: 'jpg',
          outputFileName: 'report',
          pageNumbers: [2],
          jpegQuality: 80,
        ),
      );
      expect(jpgRes.outputFiles.length, 1);
      expect(img.decodeJpg(await jpgRes.outputFiles.first.readAsBytes()), isNotNull);

      final txtRes = await SmartShareExportService.prepareExport(
        sourceFile: pdfFile,
        detectedFormat: detected,
        config: const SmartExportConfig(
          targetExtension: 'txt',
          outputFileName: 'report',
        ),
      );
      expect(await txtRes.outputFiles.first.readAsString(), contains('Vertex Export Page'));
    });

    test('7-9. Images (multi-image PDF + PNG->JPG), XLSX->PDF/CSV & PPTX->PDF/PNG', () async {
      final img1 = File('${tempDir.path}/photo1.png')..writeAsBytesSync(_makePngBytes());
      final img2 = File('${tempDir.path}/photo2.png')..writeAsBytesSync(_makePngBytes());
      final imgDetected = await FormatDetectionService.detectFile(img1);

      final multiPdfRes = await SmartShareExportService.prepareExport(
        sourceFile: img1,
        detectedFormat: imgDetected,
        config: SmartExportConfig(
          targetExtension: 'pdf',
          outputFileName: 'album',
          extraImagesForMultiPdf: [img2],
        ),
      );
      final albumDoc = sf.PdfDocument(
        inputBytes: await multiPdfRes.outputFiles.first.readAsBytes(),
      );
      expect(albumDoc.pages.count, 2);
      albumDoc.dispose();

      final jpgConv = await SmartShareExportService.prepareExport(
        sourceFile: img1,
        detectedFormat: imgDetected,
        config: const SmartExportConfig(
          targetExtension: 'jpg',
          outputFileName: 'photo1_converted',
        ),
      );
      expect(img.decodeJpg(await jpgConv.outputFiles.first.readAsBytes()), isNotNull);

      // XLSX -> PDF & CSV
      final xlsx = await _makeSampleXlsx(tempDir, 'sales.xlsx');
      final xlsxDetected = await FormatDetectionService.detectFile(xlsx);
      expect(xlsxDetected.detectedExtension, 'xlsx');

      final xlsxPdf = await SmartShareExportService.prepareExport(
        sourceFile: xlsx,
        detectedFormat: xlsxDetected,
        config: const SmartExportConfig(
          targetExtension: 'pdf',
          outputFileName: 'sales',
        ),
      );
      final salesDoc = sf.PdfDocument(
        inputBytes: await xlsxPdf.outputFiles.first.readAsBytes(),
      );
      expect(salesDoc.pages.count, greaterThanOrEqualTo(1));
      salesDoc.dispose();

      final xlsxCsv = await SmartShareExportService.prepareExport(
        sourceFile: xlsx,
        detectedFormat: xlsxDetected,
        config: const SmartExportConfig(
          targetExtension: 'csv',
          outputFileName: 'sales',
        ),
      );
      final csvText = await xlsxCsv.outputFiles.first.readAsString();
      expect(csvText, contains('Product,Revenue'));
      expect(csvText, contains('Vertex Pro,499'));

      // PPTX -> PDF & PNG
      final pptx = await _makeSamplePptx(tempDir, 'deck.pptx');
      final pptxDetected = await FormatDetectionService.detectFile(pptx);
      expect(pptxDetected.detectedExtension, 'pptx');

      final pptxPdf = await SmartShareExportService.prepareExport(
        sourceFile: pptx,
        detectedFormat: pptxDetected,
        config: const SmartExportConfig(
          targetExtension: 'pdf',
          outputFileName: 'deck',
        ),
      );
      expect(await pptxPdf.outputFiles.first.exists(), isTrue);

      final pptxPng = await SmartShareExportService.prepareExport(
        sourceFile: pptx,
        detectedFormat: pptxDetected,
        config: const SmartExportConfig(
          targetExtension: 'png',
          outputFileName: 'deck',
        ),
      );
      expect(img.decodePng(await pptxPng.outputFiles.first.readAsBytes()), isNotNull);
    });
  });

  group('SmartShareExportSheet & OfficeDocumentViewerScreen UI', () {
    testWidgets('Sheet converts DOCX to PDF and invokes native Share', (tester) async {
      late File docxFile;
      await tester.runAsync(() async {
        docxFile = await _makeSampleDocx(tempDir, 'Client_Brief.docx');
      });

      ShareParams? capturedShare;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => SmartShareExportSheet.show(
                    ctx,
                    file: docxFile,
                    title: 'Client_Brief',
                    testShareInvoker: (params) async {
                      capturedShare = params;
                      return const ShareResult(
                        'com.whatsapp',
                        ShareResultStatus.success,
                      );
                    },
                  ),
                  child: const Text('Open Share'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Share'));
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }

      expect(find.text('Share & Export'), findsOneWidget);
      expect(find.byKey(const ValueKey('smart_share_opt_docx')), findsOneWidget);
      expect(find.byKey(const ValueKey('smart_share_opt_pdf')), findsOneWidget);
      expect(find.byKey(const ValueKey('smart_share_opt_html')), findsOneWidget);
      expect(find.byKey(const ValueKey('smart_share_opt_odt')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('smart_share_opt_pdf')));
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('smart_share_primary_btn')),
      );
      await tester.tap(find.byKey(const ValueKey('smart_share_primary_btn')));
      await tester.pump();

      for (int i = 0; i < 60; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 30));
        if (capturedShare != null) break;
      }

      expect(capturedShare, isNotNull);
      expect(capturedShare!.files!.first.path, endsWith('.pdf'));
    });

    testWidgets('OfficeDocumentViewerScreen opens XLSX and exposes Smart Share button', (
      tester,
    ) async {
      late File xlsx;
      await tester.runAsync(() async {
        xlsx = await _makeSampleXlsx(tempDir, 'Ledger.xlsx');
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            home: OfficeDocumentViewerScreen(file: xlsx, title: 'Ledger'),
          ),
        ),
      );
      for (int i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }

      expect(find.text('Vertex Pro'), findsOneWidget);
      expect(find.byKey(const ValueKey('office_viewer_share_btn')), findsOneWidget);
    });
  });
}
