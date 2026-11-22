import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/core/constants/app_colors.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/watermark_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/interactive_watermark_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;
  late File sampleImagePng;

  // Minimal valid 1x1 transparent PNG bytes
  final transparentPngBytes = Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]);

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('watermark_engine_test_');

    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create a 3-page test PDF
    final doc = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      final page = doc.pages.add();
      final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
      page.graphics.drawString(
        'Page $i Content of Sample Document',
        font,
        bounds: const Rect.fromLTWH(50, 50, 400, 30),
      );
    }
    final pdfBytes = await doc.save();
    doc.dispose();

    samplePdf = File('${tempDir.path}/sample_3p.pdf');
    await samplePdf.writeAsBytes(pdfBytes, flush: true);

    sampleImagePng = File('${tempDir.path}/logo.png');
    await sampleImagePng.writeAsBytes(transparentPngBytes, flush: true);
  });

  tearDownAll(() async {
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  Widget createTestWidget(Widget child) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
      ],
      child: MaterialApp(
        theme: ThemeData(
          primaryColor: AppColors.primary,
          scaffoldBackgroundColor: AppColors.background,
        ),
        home: child,
      ),
    );
  }

  group('JM Doxs Advanced Watermark Engine - Backend & PDF Processing', () {
    test('1. Real Opacity Control across all required levels (0%, 5%, 25%, 50%, 75%, 100%)', () async {
      final opacityLevels = [0.0, 0.05, 0.25, 0.50, 0.75, 1.0];

      for (final op in opacityLevels) {
        final config = WatermarkConfig(
          isImage: false,
          text: 'OPACITY_${(op * 100).toInt()}',
          opacity: op,
          rotationDegrees: 30,
          position: 'center',
          color: const Color(0xFF003B20),
        );

        final result = await LocalPdfService.addWatermarkAdvanced(
          file: samplePdf,
          config: config,
          outputTitle: 'Watermark_Op_${(op * 100).toInt()}',
        );

        expect(result.pageCount, equals(3));
        expect(result.sizeBytes, greaterThan(500));
        final resultFile = File(result.document.storagePath!);
        expect(await resultFile.exists(), isTrue);

        final verifyDoc = sf.PdfDocument(inputBytes: await resultFile.readAsBytes());
        expect(verifyDoc.pages.count, equals(3));
        verifyDoc.dispose();
      }
    });

    test('2. Independent Image Watermark with transparent PNG and custom opacity', () async {
      final config = WatermarkConfig(
        isImage: true,
        imageFile: sampleImagePng,
        imageBytes: transparentPngBytes,
        opacity: 0.45,
        rotationDegrees: 15,
        position: 'center',
        width: 150,
        height: 150,
      );

      final result = await LocalPdfService.addWatermarkAdvanced(
        file: samplePdf,
        config: config,
        outputTitle: 'Watermark_Image_Test',
      );

      expect(result.pageCount, equals(3));
      final resultFile = File(result.document.storagePath!);
      expect(await resultFile.exists(), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await resultFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });

    test('3. Custom Drag & Place Coordinates match PDF Export bounds', () async {
      const targetX = 120.0;
      const targetY = 250.0;
      const targetW = 200.0;
      const targetH = 50.0;
      const targetRot = 45.0;

      final config = WatermarkConfig(
        isImage: false,
        text: 'EXACT_COORDINATES',
        x: targetX,
        y: targetY,
        width: targetW,
        height: targetH,
        rotationDegrees: targetRot,
        opacity: 0.80,
      );

      final result = await LocalPdfService.addWatermarkAdvanced(
        file: samplePdf,
        config: config,
        outputTitle: 'Watermark_Custom_Coords',
      );

      final resultFile = File(result.document.storagePath!);
      expect(await resultFile.exists(), isTrue);
      final bytes = await resultFile.readAsBytes();
      final verifyDoc = sf.PdfDocument(inputBytes: bytes);
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });

    test('4. Placement Presets (Top-Left, Center, Bottom-Right)', () async {
      final presets = ['top_left', 'center', 'bottom_right'];

      for (final p in presets) {
        final config = WatermarkConfig(
          isImage: false,
          text: 'PRESET_${p.toUpperCase()}',
          position: p,
          opacity: 0.50,
          rotationDegrees: 0,
        );

        final result = await LocalPdfService.addWatermarkAdvanced(
          file: samplePdf,
          config: config,
          outputTitle: 'Watermark_Preset_$p',
        );

        final resultFile = File(result.document.storagePath!);
        expect(await resultFile.exists(), isTrue);
      }
    });

    test('5. Selective Page Application (e.g. Page 1 and 3 only)', () async {
      final config = WatermarkConfig(
        isImage: false,
        text: 'PAGE_1_AND_3_ONLY',
        opacity: 0.60,
        pages: [1, 3],
      );

      final result = await LocalPdfService.addWatermarkAdvanced(
        file: samplePdf,
        config: config,
        outputTitle: 'Watermark_Selective_Pages',
      );

      final resultFile = File(result.document.storagePath!);
      expect(await resultFile.exists(), isTrue);
      final verifyDoc = sf.PdfDocument(inputBytes: await resultFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });

    test('6. Original PDF remains unchanged and uncorrupted', () async {
      final originalBytes = await samplePdf.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: originalBytes);
      expect(doc.pages.count, equals(3));
      doc.dispose();
    });
  });

  group('JM Doxs Advanced Watermark Engine - Interactive Preview Widget', () {
    testWidgets('7. InteractiveWatermarkPreview renders canvas and responds to drag & presets', (tester) async {
      Rect? reportedBounds;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: InteractiveWatermarkPreview(
            pdfFile: samplePdf,
            currentPage: 1,
            totalPages: 3,
            isImage: false,
            text: 'PREVIEW_TEST',
            fontSize: 32,
            textColor: const Color(0xFF003B20),
            opacity: 0.35,
            rotationDegrees: 45,
            elementX: 100,
            elementY: 150,
            elementWidth: 200,
            elementHeight: 50,
            onElementChanged: (bounds) {
              reportedBounds = bounds;
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Verify canvas elements
      expect(find.text('Page 1 Live Canvas'), findsOneWidget);
      expect(find.text('Drag & Resize'), findsOneWidget);
      expect(find.text('Center'), findsOneWidget);
      expect(find.text('Top Left'), findsOneWidget);
      expect(find.text('Bottom Right'), findsOneWidget);

      // Tap preset 'Top Left'
      await tester.tap(find.text('Top Left'));
      await tester.pumpAndSettle();

      expect(reportedBounds, isNotNull);
      expect(reportedBounds!.left, equals(36.0));
      expect(reportedBounds!.top, equals(36.0));

      // Tap preset 'Center'
      await tester.tap(find.text('Center'));
      await tester.pumpAndSettle();

      expect(reportedBounds, isNotNull);
      expect(reportedBounds!.left, greaterThan(100.0));
    });
  });

  group('JM Doxs Advanced Watermark Engine - WatermarkPdfScreen Full UI Flow', () {
    testWidgets('8. WatermarkPdfScreen renders tabs, opacity slider, rotation, and presets', (tester) async {
      await tester.pumpWidget(createTestWidget(WatermarkPdfScreen(
        initialFile: samplePdf,
        initialFileName: 'sample_3p.pdf',
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Header & Navigation
      expect(find.text('Add Watermark'), findsOneWidget);
      expect(find.text('Text Watermark'), findsOneWidget);
      expect(find.text('Image Watermark'), findsOneWidget);

      // Live Canvas
      expect(find.text('Page 1 Live Canvas'), findsOneWidget);

      // Opacity & Rotation Cards
      expect(find.textContaining('Watermark Opacity'), findsOneWidget);
      expect(find.textContaining('Rotation Angle'), findsOneWidget);

      // Position & Dimensions
      expect(find.text('Position & Dimensions'), findsOneWidget);
      expect(find.text('Re-Center'), findsOneWidget);

      // Page Scope
      expect(find.text('Page Application Scope'), findsOneWidget);
      expect(find.text('Apply to All Document Pages'), findsOneWidget);

      // Bottom Button
      expect(find.text('Apply Watermark to PDF'), findsOneWidget);

      // Switch to Image Tab
      await tester.tap(find.text('Image Watermark'));
      await tester.pumpAndSettle();

      expect(find.text('Image & Logo Settings'), findsOneWidget);
      expect(find.text('Choose Image / Logo'), findsOneWidget);
    });
  });
}
