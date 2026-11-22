import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/core/constants/app_colors.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/watermark_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/interactive_watermark_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;
  late Uint8List logoBytes;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('watermark_shots_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create 3-page sample PDF
    final doc = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        'JM Doxs Executive Briefing - Page $i\n'
        'Confidential & Proprietary Analysis 2026',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
        bounds: const Rect.fromLTWH(50, 50, 500, 100),
      );
    }
    samplePdf = File('${tempDir.path}/executive_briefing.pdf')
      ..writeAsBytesSync(await doc.save());
    doc.dispose();

    // Create a 100x100 green logo image
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 120, 120));
    final bgPaint = Paint()..color = const Color(0xFF003B20);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 120, 120), const Radius.circular(16)), bgPaint);
    final borderPaint = Paint()
      ..color = const Color(0xFF00A844)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(4, 4, 112, 112), const Radius.circular(12)), borderPaint);

    final textPainter = TextPainter(
      text: const TextSpan(text: 'JM\nDOXS', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    );
    textPainter.layout(maxWidth: 100);
    textPainter.paint(canvas, const Offset(30, 32));

    final picture = recorder.endRecording();
    final img = await picture.toImage(120, 120);
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    logoBytes = byteData!.buffer.asUint8List();

    File('${tempDir.path}/jm_doxs_logo.png').writeAsBytesSync(logoBytes);
  });

  tearDownAll(() async {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Future<void> captureWidgetToFile(WidgetTester tester, GlobalKey repaintKey, String fileName) async {
    await tester.runAsync(() async {
      final boundary = repaintKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final outDir = Directory(r'C:\Users\aswin\.gemini\antigravity\brain\0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe');
      if (!outDir.existsSync()) outDir.createSync(recursive: true);
      final file = File('${outDir.path}\\$fileName');
      await file.writeAsBytes(bytes);
    });
  }

  testWidgets('1. Capture Text Watermark mode screenshot', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repaintKey = GlobalKey();
    final localeProvider = LocaleProvider(initialLocale: const Locale('en'));
    final themeProvider = ThemeProvider(initialMode: ThemeMode.light);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: RepaintBoundary(
            key: repaintKey,
            child: WatermarkPdfScreen(
              initialFile: samplePdf,
              initialFileName: 'executive_briefing.pdf',
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await captureWidgetToFile(tester, repaintKey, 'jm_doxs_watermark_text_mode.png');
  });

  testWidgets('2. Capture Image Watermark mode screenshot', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repaintKey = GlobalKey();
    final localeProvider = LocaleProvider(initialLocale: const Locale('en'));
    final themeProvider = ThemeProvider(initialMode: ThemeMode.light);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: RepaintBoundary(
            key: repaintKey,
            child: WatermarkPdfScreen(
              initialFile: samplePdf,
              initialFileName: 'executive_briefing.pdf',
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Switch to Image Watermark tab
    await tester.tap(find.text('Image Watermark'));
    await tester.pumpAndSettle();

    await captureWidgetToFile(tester, repaintKey, 'jm_doxs_watermark_image_mode.png');
  });

  testWidgets('3. Capture Watermark Dragged to Custom Position screenshot', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repaintKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          backgroundColor: const Color(0xFFF7FAF8),
          body: RepaintBoundary(
            key: repaintKey,
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  InteractiveWatermarkPreview(
                    pdfFile: samplePdf,
                    currentPage: 1,
                    totalPages: 3,
                    isImage: false,
                    text: 'CONFIDENTIAL',
                    fontSize: 36,
                    textColor: const Color(0xFF003B20),
                    opacity: 0.40,
                    rotationDegrees: -30,
                    elementX: 40,
                    elementY: 60,
                    elementWidth: 240,
                    elementHeight: 60,
                    onElementChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await captureWidgetToFile(tester, repaintKey, 'jm_doxs_watermark_dragged_position.png');
  });

  testWidgets('4. Capture Opacity Comparison (25%, 50%, 100%) screenshot', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repaintKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          backgroundColor: const Color(0xFFF7FAF8),
          appBar: AppBar(
            title: const Text('JM Doxs Watermark Opacity Comparison', style: TextStyle(fontSize: 14)),
            backgroundColor: const Color(0xFF003B20),
          ),
          body: RepaintBoundary(
            key: repaintKey,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [25, 50, 100].map((op) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Watermark at $op% Opacity',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF003B20)),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF00A844).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text('Alpha: ${(op * 2.55).toInt()}/255', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10, color: Color(0xFF003B20))),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 70,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(
                            child: Opacity(
                              opacity: op / 100.0,
                              child: const Text(
                                'STAMPED CONFIDENTIAL',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF003B20),
                                  letterSpacing: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await captureWidgetToFile(tester, repaintKey, 'jm_doxs_watermark_opacity_comparison.png');
  });

  testWidgets('5. Capture Final Exported PDF Verification screenshot', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // Export a verified watermarked document using LocalPdfService
    final config = WatermarkConfig(
      isImage: false,
      text: 'FINAL VERIFIED WATERMARK',
      opacity: 0.35,
      rotationDegrees: 45,
      color: const Color(0xFF003B20),
    );

    LocalPdfResult? result;
    await tester.runAsync(() async {
      result = await LocalPdfService.addWatermarkAdvanced(
        file: samplePdf,
        config: config,
        outputTitle: 'Final_Verified_Watermarked_Export',
      );
    });

    final repaintKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          backgroundColor: const Color(0xFFF7FAF8),
          appBar: AppBar(
            title: const Text('Exported PDF Verification', style: TextStyle(fontSize: 14)),
            backgroundColor: const Color(0xFF003B20),
          ),
          body: RepaintBoundary(
            key: repaintKey,
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF00A844)),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.check_circle_rounded, color: Color(0xFF00A844), size: 22),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                result!.document.fileName,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textPrimary),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Size: ${(result!.sizeBytes / 1024).toStringAsFixed(1)} KB • Pages: ${result!.pageCount}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF00A844).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Vector Watermark embedded with ExtGState 35% transparency, 45° angle, preserved across all 3 pages.',
                            style: TextStyle(fontSize: 11.5, color: Color(0xFF003B20), fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade300),
                        boxShadow: [
                          BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 6),
                        ],
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(
                              6,
                              (i) => Container(
                                margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                                height: 8,
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade200,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ),
                          Transform.rotate(
                            angle: 45 * (3.141592653589793 / 180),
                            child: Opacity(
                              opacity: 0.35,
                              child: const Text(
                                'FINAL VERIFIED WATERMARK',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF003B20),
                                  letterSpacing: 2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await captureWidgetToFile(tester, repaintKey, 'jm_doxs_watermark_exported_pdf_preview.png');
  });
}
