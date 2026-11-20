import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/models/compress_pdf_config.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/compress_pdf_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_compress_screen_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    final doc = sf.PdfDocument();
    doc.pages.add().graphics.drawString(
      'Sample Invoice Document for Compression Test',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    samplePdf = File('${tempDir.path}/invoice_doc.pdf')..writeAsBytesSync(await doc.save());
    doc.dispose();
  });

  tearDown(() async {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Widget createTestWidget({File? initialFile, String? initialFileName}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
      ],
      child: MaterialApp(
        home: CompressPdfScreen(
          initialFile: initialFile,
          initialFileName: initialFileName,
        ),
      ),
    );
  }

  Future<void> pumpScreen(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(widget);
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('Smart File Compressor Widget Tests', () {
    testWidgets('Renders empty state with Hero Picker Card when no file selected', (tester) async {
      await pumpScreen(tester, createTestWidget());

      expect(find.text('Smart File Compressor'), findsNWidgets(2)); // AppBar + Hero
      expect(find.text('Select Document or Image'), findsOneWidget);
    });

    testWidgets('Renders Selected File Information Card when initial file provided', (tester) async {
      await pumpScreen(tester, createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'invoice_doc.pdf',
      ));

      // Verify file info
      expect(find.text('invoice_doc.pdf'), findsOneWidget);
      expect(find.text('PDF Document'), findsOneWidget);
      expect(find.text('Replace'), findsOneWidget);

      // Verify prominent Compress Now button
      expect(find.text('Compress Now'), findsOneWidget);
    });

    testWidgets('Displays three compression level presets with correct labels', (tester) async {
      await pumpScreen(tester, createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'invoice_doc.pdf',
      ));

      expect(find.text('Compression Level Presets'), findsOneWidget);
      expect(find.text(CompressionPreset.low.title), findsOneWidget);
      expect(find.text(CompressionPreset.medium.title), findsOneWidget);
      expect(find.text(CompressionPreset.high.title), findsOneWidget);

      // Tap High preset
      await tester.tap(find.text(CompressionPreset.high.title));
      await tester.pump(const Duration(milliseconds: 100));

      // High preset warning should appear
      expect(find.textContaining('Photo sharpness may decrease'), findsOneWidget);
    });

    testWidgets('Target Output Size card supports input, KB/MB conversion, and quick buttons', (tester) async {
      await pumpScreen(tester, createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'invoice_doc.pdf',
      ));

      expect(find.text('Target Output Size'), findsOneWidget);

      // Verify quick buttons exist
      expect(find.text('200 KB'), findsOneWidget);
      expect(find.text('500 KB'), findsOneWidget);
      expect(find.text('1 MB'), findsOneWidget);
      expect(find.text('2 MB'), findsOneWidget);
      expect(find.text('3 MB'), findsOneWidget);
      expect(find.text('5 MB'), findsOneWidget);

      // Tap 500 KB quick chip
      await tester.tap(find.text('500 KB'));
      await tester.pump(const Duration(milliseconds: 100));

      final textFieldFinder = find.byType(TextField);
      expect(textFieldFinder, findsOneWidget);
      TextField tf = tester.widget<TextField>(textFieldFinder);
      expect(tf.controller?.text, equals('500'));

      // Switch unit from KB to MB -> automatically converts 500 KB to ~0.49 MB
      await tester.tap(find.text('MB'));
      await tester.pump(const Duration(milliseconds: 100));

      tf = tester.widget<TextField>(textFieldFinder);
      expect(double.parse(tf.controller!.text), closeTo(0.488, 0.02));

      // Tap 2 MB quick chip
      await tester.tap(find.text('2 MB'));
      await tester.pump(const Duration(milliseconds: 100));

      tf = tester.widget<TextField>(textFieldFinder);
      expect(tf.controller?.text, equals('2'));

      // Switch back to KB -> automatically converts 2 MB to 2048 KB
      await tester.tap(find.text('KB'));
      await tester.pump(const Duration(milliseconds: 100));

      tf = tester.widget<TextField>(textFieldFinder);
      expect(tf.controller?.text, equals('2048'));
    });

    testWidgets('Expandable Advanced Optimization Controls can be expanded and toggled', (tester) async {
      await pumpScreen(tester, createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'invoice_doc.pdf',
      ));

      final expansionTileFinder = find.text('Advanced Optimization Controls');
      expect(expansionTileFinder, findsOneWidget);

      // Expand tile
      await tester.tap(expansionTileFinder);
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Controls must be visible
      expect(find.text('Lossless Optimization Only'), findsOneWidget);
      expect(find.text('Image Downsampling'), findsOneWidget);
      expect(find.text('Target DPI Resolution:'), findsOneWidget);
      expect(find.text('JPEG Quality Factor:'), findsOneWidget);
      expect(find.text('Grayscale Conversion'), findsOneWidget);
      expect(find.text('Strip Non-Essential Metadata'), findsOneWidget);
      expect(find.text('Preserve Selectable Text Layer'), findsOneWidget);
    });
  });
}
