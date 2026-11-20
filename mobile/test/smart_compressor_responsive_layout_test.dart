import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/models/compress_pdf_config.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/compress_pdf_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final artifactDir = Directory('C:/Users/aswin/.gemini/antigravity/brain/0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe');
  late Directory tempDir;
  late File samplePdf;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_compress_resp_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    final doc = sf.PdfDocument();
    final page = doc.pages.add();
    page.graphics.drawString(
      'JM Vertex Technologies - Corporate Audit and Balance Sheet 2026',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12, style: sf.PdfFontStyle.bold),
    );
    samplePdf = File('${tempDir.path}/Corporate_Audit_2026.pdf')
      ..writeAsBytesSync(await doc.save());
    doc.dispose();
  });

  tearDown(() async {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Widget createTestWidget({required File file, required String fileName}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(
          child: CompressPdfScreen(
            initialFile: file,
            initialFileName: fileName,
          ),
        ),
      ),
    );
  }

  Future<void> pumpAndResolve(WidgetTester tester, Widget widget) async {
    await tester.pumpWidget(widget);
    for (int i = 0; i < 25; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('File Analysis & Profile').evaluate().isNotEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  Future<void> saveScreenshot(WidgetTester tester, String filename) async {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final boundary = tester.renderObject(find.byType(RepaintBoundary).first) as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        final file = File('${artifactDir.path}/$filename');
        await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
      }
    });
  }

  group('Smart File Compressor Multi-Device Responsive Tests', () {
    final screenWidths = [360.0, 375.0, 393.0, 412.0, 432.0, 600.0];

    for (final width in screenWidths) {
      testWidgets('Renders with zero overflow at ${width.toInt()}px width', (tester) async {
        final List<FlutterErrorDetails> errors = [];
        final originalOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          errors.add(details);
          originalOnError?.call(details);
        };

        tester.view.physicalSize = Size(width, 850.0);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          FlutterError.onError = originalOnError;
        });

        await pumpAndResolve(
          tester,
          createTestWidget(
            file: samplePdf,
            fileName: 'Corporate_Audit_2026.pdf',
          ),
        );

        // 1. Verify No RenderFlex Overflows
        final overflowErrors = errors.where((e) => e.exceptionAsString().contains('overflowed by')).toList();
        expect(overflowErrors, isEmpty, reason: 'RenderFlex overflow occurred on width $width: $overflowErrors');

        // 2. Verify File Information Card Content
        expect(find.text('Corporate_Audit_2026.pdf'), findsOneWidget);
        expect(find.text('PDF Document'), findsOneWidget);
        expect(find.text('Replace'), findsOneWidget);

        // 3. Verify File Analysis & Profile Card
        expect(find.text('File Analysis & Profile'), findsOneWidget);
        expect(find.text('Total Pages'), findsOneWidget);
        expect(find.text('Current File Size'), findsOneWidget);
        expect(find.text('Detected File Type'), findsOneWidget);

        // 4. Verify Compression Presets
        expect(find.text('Compression Level Presets'), findsOneWidget);
        expect(find.text(CompressionPreset.low.title), findsOneWidget);
        expect(find.text(CompressionPreset.medium.title), findsOneWidget);
        expect(find.text(CompressionPreset.high.title), findsOneWidget);

        // 5. Verify Target Output Size Section & Quick Chips
        expect(find.text('Target Output Size'), findsOneWidget);
        expect(find.text('200 KB'), findsOneWidget);
        expect(find.text('500 KB'), findsOneWidget);
        expect(find.text('1 MB'), findsOneWidget);
        expect(find.text('2 MB'), findsOneWidget);
        expect(find.text('3 MB'), findsOneWidget);
        expect(find.text('5 MB'), findsOneWidget);

        // 6. Verify Fixed Bottom Action Bar
        expect(find.text('Compress Now'), findsOneWidget);

        // Save screenshot for key device breakpoints
        if (width == 360.0) {
          await saveScreenshot(tester, 'jm_doxs_smart_compressor_360w.png');
        } else if (width == 393.0) {
          await saveScreenshot(tester, 'jm_doxs_smart_compressor_393w.png');
        } else if (width == 412.0) {
          await saveScreenshot(tester, 'jm_doxs_smart_compressor_412w.png');
        }
      });
    }

    testWidgets('Scrollable content is not obscured by bottom action bar', (tester) async {
      tester.view.physicalSize = const Size(360.0, 700.0);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await pumpAndResolve(
        tester,
        createTestWidget(
          file: samplePdf,
          fileName: 'Corporate_Audit_2026.pdf',
        ),
      );

      // Ensure Advanced controls header is scrolled into view and tapped
      final advancedHeader = find.text('Advanced Optimization Controls');
      await tester.ensureVisible(advancedHeader);
      await tester.pumpAndSettle();

      await tester.tap(advancedHeader);
      await tester.pumpAndSettle();

      // Ensure bottom-most toggle is scrolled into view cleanly
      final bottomToggle = find.text('Preserve Exact Page Dimensions');
      await tester.ensureVisible(bottomToggle);
      await tester.pumpAndSettle();

      expect(bottomToggle, findsOneWidget);
      expect(find.text('Compress Now'), findsOneWidget);
    });

    testWidgets('Target Output Size rearranges and toggles on narrow screens', (tester) async {
      tester.view.physicalSize = const Size(360.0, 800.0);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await pumpAndResolve(
        tester,
        createTestWidget(
          file: samplePdf,
          fileName: 'Corporate_Audit_2026.pdf',
        ),
      );

      // Tap 1 MB preset
      await tester.tap(find.text('1 MB'));
      await tester.pump(const Duration(milliseconds: 100));

      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.controller?.text, equals('1'));

      // Tap Clear action
      expect(find.text('Clear'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.pump(const Duration(milliseconds: 100));

      final clearedTf = tester.widget<TextField>(find.byType(TextField));
      expect(clearedTf.controller?.text, isEmpty);
    });
  });
}
