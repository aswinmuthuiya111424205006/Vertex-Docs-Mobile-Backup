import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/crop_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/page_numbers_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_forms_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/rotate_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/watermark_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File sample3PagePdf;
  late File sampleAcroFormPdf;
  late File sampleImage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_p4_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create 3-Page sample PDF
    final doc3 = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      final page = doc3.pages.add();
      page.graphics.drawString(
        'Vertex Docs Phase 4 Test Suite - Page $i Sample Content for Verification.',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
      );
    }
    sample3PagePdf = File('${tempDir.path}/sample_3p.pdf');
    await sample3PagePdf.writeAsBytes(await doc3.save());
    doc3.dispose();

    // Create Sample PDF with AcroForm fields
    final formDoc = sf.PdfDocument();
    final formPage = formDoc.pages.add();
    formPage.graphics.drawString(
      'AcroForm Interactive Test Document',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
    );

    // Text box field
    final textBox = sf.PdfTextBoxField(
      formPage,
      'full_name',
      const Rect.fromLTWH(50, 100, 200, 25),
    );
    textBox.text = 'Initial Name';
    formDoc.form.fields.add(textBox);

    // Checkbox field
    final checkBox = sf.PdfCheckBoxField(
      formPage,
      'agree_terms',
      const Rect.fromLTWH(50, 140, 20, 20),
    );
    checkBox.isChecked = false;
    formDoc.form.fields.add(checkBox);

    sampleAcroFormPdf = File('${tempDir.path}/sample_form.pdf');
    await sampleAcroFormPdf.writeAsBytes(await formDoc.save());
    formDoc.dispose();

    // Create valid 1x1 PNG image
    sampleImage = File('${tempDir.path}/sample_stamp.png');
    await sampleImage.writeAsBytes(
      Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00,
        0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00,
        0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63,
        0x60, 0x60, 0x60, 0x60, 0x00, 0x00, 0x00, 0x05, 0x00, 0x01, 0xA7,
        0x35, 0xD4, 0xCB, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44,
        0xAE, 0x42, 0x60, 0x82,
      ]),
    );
  });

  tearDown(() async {
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  Widget createTestApp(Widget screen) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
      ],
      child: MaterialApp(
        home: screen,
      ),
    );
  }

  group('Phase 4: Advanced PDF Editing Engine Unit Tests', () {
    test('1. Rotate PDF: applies individual and custom page rotations non-destructively', () async {
      final rotations = {1: 90, 2: 180, 3: 270};
      final result = await LocalPdfService.rotatePdfAdvanced(
        file: sample3PagePdf,
        perPageRotation: rotations,
        outputTitle: 'Rotated_Test',
      );

      final resultFile = File(result.document.storagePath!);
      expect(await resultFile.exists(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await resultFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(3));
      expect(verifyDoc.pages[0].rotation, equals(sf.PdfPageRotateAngle.rotateAngle90));
      expect(verifyDoc.pages[1].rotation, equals(sf.PdfPageRotateAngle.rotateAngle180));
      expect(verifyDoc.pages[2].rotation, equals(sf.PdfPageRotateAngle.rotateAngle270));
      verifyDoc.dispose();
    });

    test('2. Add Page Numbers: stamps formatted pagination in designated quadrant', () async {
      const config = PageNumberConfig(
        position: PageNumberPosition.bottomCenter,
        format: 'Page {n} of {total}',
        startNumber: 1,
        fontSize: 10,
        color: Color(0xFF17172B),
        margin: 30,
        pages: [1, 2],
      );

      final result = await LocalPdfService.addPageNumbersAdvanced(
        file: sample3PagePdf,
        config: config,
        outputTitle: 'Numbered_Test',
      );

      final resultFile = File(result.document.storagePath!);
      expect(await resultFile.exists(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await resultFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });

    test('3. Add Watermark: stamps semi-transparent text watermark across target pages', () async {
      const config = WatermarkConfig(
        isImage: false,
        text: 'CONFIDENTIAL DRAFT',
        fontSize: 36,
        color: Color(0xFFE5484D),
        opacity: 0.35,
        rotationDegrees: 45,
        pages: [1, 2, 3],
      );

      final result = await LocalPdfService.addWatermarkAdvanced(
        file: sample3PagePdf,
        config: config,
        outputTitle: 'Watermarked_Text_Test',
      );

      final resultFile = File(result.document.storagePath!);
      expect(await resultFile.exists(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await resultFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });

    test('4. Add Watermark: stamps image watermark preserving content', () async {
      final config = WatermarkConfig(
        isImage: true,
        imageFile: sampleImage,
        opacity: 0.5,
        rotationDegrees: 0,
        pages: [1],
      );

      final result = await LocalPdfService.addWatermarkAdvanced(
        file: sample3PagePdf,
        config: config,
        outputTitle: 'Watermarked_Image_Test',
      );

      final resultFile = File(result.document.storagePath!);
      expect(await resultFile.exists(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await resultFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });

    test('5. Crop PDF: re-projects page template with custom margin boundaries', () async {
      final originalDoc = sf.PdfDocument(inputBytes: await sample3PagePdf.readAsBytes());
      final origSize = originalDoc.pages[0].size;
      originalDoc.dispose();

      const config = CropBoxConfig(
        left: 20,
        top: 30,
        right: 20,
        bottom: 30,
      );

      final result = await LocalPdfService.cropPdf(
        file: sample3PagePdf,
        cropConfig: config,
        pages: [1, 2],
        outputTitle: 'Cropped_Test',
      );

      final resultFile = File(result.document.storagePath!);
      expect(await resultFile.exists(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await resultFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(3));
      final croppedSize = verifyDoc.pages[0].size;
      expect(croppedSize.width, closeTo(origSize.width - 40, 1.0));
      expect(croppedSize.height, closeTo(origSize.height - 60, 1.0));
      verifyDoc.dispose();
    });

    test('6. Crop PDF: throws on invalid dimensions exceeding page size', () async {
      const invalidConfig = CropBoxConfig(
        left: 500,
        top: 600,
        right: 500,
        bottom: 600,
      );

      expect(
        () => LocalPdfService.cropPdf(
          file: sample3PagePdf,
          cropConfig: invalidConfig,
          outputTitle: 'Invalid_Crop',
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('7. Edit PDF: overlays vector text, shapes, highlights, drawing, and image stamps', () async {
      final elements = [
        const PdfEditElement(
          type: PdfEditElementType.text,
          pageNumber: 1,
          x: 100,
          y: 150,
          text: 'Approved Overlay',
          fontSize: 16,
          color: Color(0xFF16A36A),
        ),
        const PdfEditElement(
          type: PdfEditElementType.rectangle,
          pageNumber: 1,
          x: 50,
          y: 200,
          width: 200,
          height: 80,
          strokeWidth: 2,
          color: Color(0xFF5425E8),
        ),
        const PdfEditElement(
          type: PdfEditElementType.highlight,
          pageNumber: 1,
          x: 50,
          y: 300,
          width: 300,
          height: 20,
          color: Color(0xFFFFEB3B),
        ),
        const PdfEditElement(
          type: PdfEditElementType.drawing,
          pageNumber: 1,
          strokeWidth: 3,
          color: Color(0xFFE5484D),
          points: [
            Offset(50, 400),
            Offset(80, 410),
            Offset(120, 400),
          ],
        ),
        PdfEditElement(
          type: PdfEditElementType.image,
          pageNumber: 1,
          x: 50,
          y: 500,
          width: 60,
          height: 60,
          imageFile: sampleImage,
        ),
      ];

      final result = await LocalPdfService.editPdf(
        file: sample3PagePdf,
        elements: elements,
        outputTitle: 'Edited_Overlay_Test',
      );

      final resultFile = File(result.document.storagePath!);
      expect(await resultFile.exists(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await resultFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });

    test('8. AcroForms: inspects fields and extracts field names and types', () async {
      final inspectResult = await LocalPdfService.inspectFormFields(sampleAcroFormPdf);

      expect(inspectResult.totalFields, equals(2));
      expect(inspectResult.fields.length, equals(2));

      final textField = inspectResult.fields.firstWhere((f) => f.name == 'full_name');
      expect(textField.type, equals(PdfFormFieldType.text));
      expect(textField.value, equals('Initial Name'));

      final checkField = inspectResult.fields.firstWhere((f) => f.name == 'agree_terms');
      expect(checkField.type, equals(PdfFormFieldType.checkbox));
      expect(checkField.value, equals(false));
    });

    test('9. AcroForms: fills interactive fields and flattens form structure', () async {
      final values = {
        'full_name': 'Vertex User',
        'agree_terms': true,
      };

      final result = await LocalPdfService.fillPdfForm(
        file: sampleAcroFormPdf,
        fieldValues: values,
        flatten: true,
        outputTitle: 'Filled_Flattened_Form',
      );

      final resultFile = File(result.document.storagePath!);
      expect(await resultFile.exists(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await resultFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(1));
      expect(verifyDoc.form.fields.count, equals(0)); // Flattened
      verifyDoc.dispose();
    });

    test('10. LocalPdfService: gracefully rejects non-PDF corrupt files', () async {
      final corruptFile = File('${tempDir.path}/corrupted.pdf');
      await corruptFile.writeAsString('NOT_A_VALID_PDF_HEADER');

      expect(
        () => LocalPdfService.rotatePdfAdvanced(
          file: corruptFile,
          perPageRotation: {1: 90},
          outputTitle: 'Corrupt_Rotate',
        ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('Phase 4: Widget and Screen Navigation Tests', () {
    testWidgets('11. RotatePdfScreen renders headers and controls', (tester) async {
      await tester.pumpWidget(createTestApp(RotatePdfScreen(
        initialFile: sample3PagePdf,
        initialFileName: 'sample_3p.pdf',
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Rotate PDF'), findsOneWidget);
      expect(find.text('Quick Batch Rotation'), findsOneWidget);
      expect(find.text('Rotate and Save PDF'), findsOneWidget);
    });

    testWidgets('12. PageNumbersScreen renders format and quadrant controls', (tester) async {
      await tester.pumpWidget(createTestApp(PageNumbersScreen(
        initialFile: sample3PagePdf,
        initialFileName: 'sample_3p.pdf',
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Add Page Numbers'), findsOneWidget);
      expect(find.text('Position on Page'), findsOneWidget);
      expect(find.text('Numbering Format & Font'), findsOneWidget);
    });

    testWidgets('13. WatermarkPdfScreen renders text and image tabs', (tester) async {
      await tester.pumpWidget(createTestApp(WatermarkPdfScreen(
        initialFile: sample3PagePdf,
        initialFileName: 'sample_3p.pdf',
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Add Watermark'), findsOneWidget);
      expect(find.text('Text Watermark'), findsOneWidget);
      expect(find.text('Image Watermark'), findsOneWidget);
    });

    testWidgets('14. CropPdfScreen renders preset chips and boundary inputs', (tester) async {
      await tester.pumpWidget(createTestApp(CropPdfScreen(
        initialFile: sample3PagePdf,
        initialFileName: 'sample_3p.pdf',
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Crop PDF'), findsOneWidget);
      expect(find.text('Crop Area'), findsOneWidget);
      expect(find.text('Medium (36pt)'), findsOneWidget);
    });

    testWidgets('15. EditPdfScreen renders tool chips and vector overlay disclaimer', (tester) async {
      await tester.pumpWidget(createTestApp(EditPdfScreen(
        initialFile: sample3PagePdf,
        initialFileName: 'sample_3p.pdf',
      )));
      for (int i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(find.text('sample_3p'), findsOneWidget);
      expect(find.text('Add Text'), findsOneWidget);
      expect(find.text('Shape'), findsOneWidget);
      await tester.tap(find.text('Shape'));
      await tester.pumpAndSettle();
      expect(find.text('Rectangle'), findsOneWidget);
    });

    testWidgets('16. PdfFormsScreen renders AcroForms hub and picker', (tester) async {
      await tester.pumpWidget(createTestApp(const PdfFormsScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('PDF Forms'), findsOneWidget);
      expect(find.text('Select PDF Form to Fill'), findsOneWidget);
    });
  });
}
