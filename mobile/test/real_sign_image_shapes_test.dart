import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/features/pdf_tools/models/pdf_operation_models.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/utils/signature_trimmer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('vertex_sign_img_shapes_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create a 3-page sample PDF
    final doc = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        'Vertex Docs Real Operations Test Document - Page $i\n'
        'This page verifies authentic PDF modifications for Sign, Images, and Shapes.',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
        bounds: const Rect.fromLTWH(40, 40, 500, 100),
      );
    }
    final bytes = await doc.save();
    doc.dispose();
    samplePdf = File('${tempDir.path}/sample_doc.pdf')..writeAsBytesSync(bytes);
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Future<Uint8List> createSyntheticPngBytes({int width = 80, int height = 80, Color color = Colors.red}) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
    final paint = Paint()..color = color;
    canvas.drawCircle(Offset(width / 2, height / 2), (width / 2) - 4, paint);
    final picture = recorder.endRecording();
    final img = await picture.toImage(width, height);
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  group('1. Signature Trimmer Tests', () {
    test('renders trimmed transparent PNG from valid drawn strokes', () async {
      final points = <Offset?>[
        const Offset(100, 100),
        const Offset(120, 110),
        const Offset(140, 105),
        const Offset(160, 120),
        null, // Stroke break
        const Offset(105, 130),
        const Offset(170, 130),
      ];

      final pngBytes = await SignatureTrimmer.renderTrimmedSignaturePng(
        points: points,
        strokeColor: const Color(0xFF1D4ED8),
        strokeWidth: 3.0,
        padding: 8.0,
      );

      expect(pngBytes, isNotNull);
      expect(pngBytes!.isNotEmpty, isTrue);
      // Verify PNG magic header: 0x89, 0x50, 0x4E, 0x47
      expect(pngBytes[0], 0x89);
      expect(pngBytes[1], 0x50);
      expect(pngBytes[2], 0x4E);
      expect(pngBytes[3], 0x47);
    });

    test('returns null for empty or single-point strokes', () async {
      final emptyResult = await SignatureTrimmer.renderTrimmedSignaturePng(
        points: [],
        strokeColor: Colors.black,
      );
      expect(emptyResult, isNull);

      final singlePointResult = await SignatureTrimmer.renderTrimmedSignaturePng(
        points: [const Offset(50, 50)],
        strokeColor: Colors.black,
      );
      expect(singlePointResult, isNull);
    });
  });

  group('2. Real PDF Sign Operation Tests', () {
    test('signs PDF with visual trimmed signature on target page', () async {
      final sigPng = await createSyntheticPngBytes(width: 120, height: 60, color: const Color(0xFF111827));

      final signatureModel = PdfSignatureModel(
        type: 'visual',
        pageNumber: 2,
        x: 150,
        y: 400,
        width: 150,
        height: 60,
        rotation: 0,
        signatureBytes: sigPng,
      );

      final result = await LocalPdfService.signPdf(
        file: samplePdf,
        signature: signatureModel,
        outputTitle: 'Test_Visual_Signed',
      );

      expect(result.pageCount, 3);
      expect(result.document.storagePath, isNotNull);
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);
      expect(await outFile.length(), greaterThan(0));

      // Reopen and inspect
      final verifyDoc = sf.PdfDocument(inputBytes: await outFile.readAsBytes());
      expect(verifyDoc.pages.count, 3);
      verifyDoc.dispose();
    });

    test('applies visual signature across all pages when applyToAllPages is true', () async {
      final sigPng = await createSyntheticPngBytes(width: 100, height: 40, color: const Color(0xFFEC4899));

      final signatureModel = PdfSignatureModel(
        type: 'visual',
        pageNumber: 1,
        applyToAllPages: true,
        x: 200,
        y: 650,
        width: 120,
        height: 45,
        rotation: 0,
        signatureBytes: sigPng,
        initials: 'V.D.',
      );

      final result = await LocalPdfService.signPdf(
        file: samplePdf,
        signature: signatureModel,
        outputTitle: 'Test_All_Pages_Signed',
      );

      expect(result.pageCount, 3);
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await outFile.readAsBytes());
      expect(verifyDoc.pages.count, 3);
      verifyDoc.dispose();
    });
  });

  group('3. Real PDF Add Images & Stamps Tests', () {
    test('embeds image overlay with custom opacity and rotation', () async {
      final imgBytes = await createSyntheticPngBytes(width: 90, height: 90, color: const Color(0xFF2563EB));

      final overlay = PdfImageOverlayModel(
        id: 'test_stamp_1',
        imageBytes: imgBytes,
        imageName: 'test_logo.png',
        pageNumber: 1,
        x: 100,
        y: 200,
        width: 120,
        height: 120,
        rotation: 90,
        opacity: 0.75,
        applyToAllPages: false,
      );

      final result = await LocalPdfService.addImagesToPdf(
        file: samplePdf,
        images: [overlay],
        outputTitle: 'Test_Embedded_Image',
      );

      expect(result.pageCount, 3);
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);
      expect(await outFile.length(), greaterThan(0));

      final verifyDoc = sf.PdfDocument(inputBytes: await outFile.readAsBytes());
      expect(verifyDoc.pages.count, 3);
      verifyDoc.dispose();
    });

    test('embeds image stamp on all pages when applyToAllPages is true', () async {
      final stampBytes = await createSyntheticPngBytes(width: 80, height: 80, color: const Color(0xFF10B981));

      final overlay = PdfImageOverlayModel(
        id: 'test_stamp_all',
        imageBytes: stampBytes,
        imageName: 'approved_stamp.png',
        pageNumber: 1,
        x: 400,
        y: 700,
        width: 80,
        height: 80,
        rotation: 0,
        opacity: 0.9,
        applyToAllPages: true,
      );

      final result = await LocalPdfService.addImagesToPdf(
        file: samplePdf,
        images: [overlay],
        outputTitle: 'Test_All_Pages_Image',
      );

      expect(result.pageCount, 3);
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await outFile.readAsBytes());
      expect(verifyDoc.pages.count, 3);
      verifyDoc.dispose();
    });
  });

  group('4. Real PDF Add Shapes Tests', () {
    test('renders vector rectangle, circle, line, and arrow into PDF', () async {
      final shapes = [
        const PdfShapeOverlayModel(
          id: 'shape_rect',
          type: ShapeType.rectangle,
          pageNumber: 1,
          x: 50,
          y: 200,
          width: 150,
          height: 90,
          strokeColor: Color(0xFFDC2626),
          strokeWidth: 2.5,
          fillMode: ShapeFillMode.transparent,
        ),
        const PdfShapeOverlayModel(
          id: 'shape_circle',
          type: ShapeType.circle,
          pageNumber: 1,
          x: 230,
          y: 200,
          width: 100,
          height: 100,
          strokeColor: Color(0xFF2563EB),
          strokeWidth: 3.0,
          fillMode: ShapeFillMode.lightTint, // 25% tint
        ),
        const PdfShapeOverlayModel(
          id: 'shape_line',
          type: ShapeType.line,
          pageNumber: 1,
          x: 50,
          y: 350,
          width: 280,
          height: 20,
          strokeColor: Color(0xFF111827),
          strokeWidth: 4.0,
        ),
        const PdfShapeOverlayModel(
          id: 'shape_arrow',
          type: ShapeType.arrow,
          pageNumber: 1,
          x: 50,
          y: 400,
          width: 250,
          height: 30,
          strokeColor: Color(0xFF10B981),
          strokeWidth: 3.0,
        ),
      ];

      final result = await LocalPdfService.addShapesToPdf(
        file: samplePdf,
        shapes: shapes,
        outputTitle: 'Test_Vector_Shapes',
      );

      expect(result.pageCount, 3);
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);
      expect(await outFile.length(), greaterThan(0));

      final verifyDoc = sf.PdfDocument(inputBytes: await outFile.readAsBytes());
      expect(verifyDoc.pages.count, 3);
      verifyDoc.dispose();
    });

    test('renders solid filled shapes across multiple pages', () async {
      final shape = const PdfShapeOverlayModel(
        id: 'shape_solid_rect',
        type: ShapeType.rectangle,
        pageNumber: 1,
        x: 100,
        y: 100,
        width: 180,
        height: 60,
        strokeColor: Color(0xFFEC4899),
        strokeWidth: 2.0,
        fillMode: ShapeFillMode.solid,
        applyToAllPages: true,
      );

      final result = await LocalPdfService.addShapesToPdf(
        file: samplePdf,
        shapes: [shape],
        outputTitle: 'Test_Solid_All_Pages_Shape',
      );

      expect(result.pageCount, 3);
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await outFile.readAsBytes());
      expect(verifyDoc.pages.count, 3);
      verifyDoc.dispose();
    });
  });
}
