import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/core/constants/app_colors.dart';
import 'package:vertexdoxs/core/widgets/universal_operation_success_screen.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_to_jpg_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_pdf_to_jpg_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create a realistic sample PDF with 3 pages
    final doc = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        'Page $i of JM Doxs Sample Document\nHigh Resolution Extraction',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
        bounds: const Rect.fromLTWH(20, 20, 400, 200),
      );
    }
    samplePdf = File('${tempDir.path}/sample_multipage.pdf')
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

  Widget createTestWidget({Key? key, File? initialFile, String? initialFileName}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
      ],
      child: MaterialApp(
        theme: ThemeData(
          fontFamily: 'Inter',
          colorScheme: ColorScheme.fromSeed(
            seedColor: AppColors.primary,
            primary: AppColors.primary,
          ),
        ),
        home: PdfToJpgScreen(
          key: key,
          initialFile: initialFile,
          initialFileName: initialFileName,
        ),
      ),
    );
  }

  group('PdfToJpgScreen Responsive & Green UI Tests', () {
    testWidgets('1. Initial render with green branding (no file selected)', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // Tool AppBar with JM Doxs branding
      expect(find.text('PDF to JPG'), findsAtLeastNWidgets(1));
      expect(find.text('Extract pages to crisp, high-resolution images'), findsOneWidget);

      // White File selection card with green PDF icon
      expect(find.text('Select PDF Document'), findsOneWidget);
      expect(find.text('Choose PDF File'), findsOneWidget);

      final pdfIconFinder = find.byIcon(Icons.picture_as_pdf_rounded);
      expect(pdfIconFinder, findsOneWidget);
      final Icon pdfIcon = tester.widget(pdfIconFinder);
      expect(pdfIcon.color, equals(AppColors.primary));

      // Bottom bar not present when no file selected
      expect(find.textContaining('Convert'), findsNothing);
    });

    testWidgets('2. File loaded: inspect profile, options, and sticky bottom bar', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'sample_multipage.pdf',
      ));
      await tester.pumpAndSettle();

      // Extraction Profile card
      expect(find.text('Image Extraction Profile'), findsOneWidget);
      expect(find.text('Total Pages'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Source Size'), findsOneWidget);
      expect(find.text('Format'), findsOneWidget);
      expect(find.text('JPG'), findsOneWidget);

      // Export Format & Quality Card
      expect(find.text('Export Format & Quality'), findsOneWidget);
      expect(find.text('Image Format'), findsOneWidget);
      expect(find.text('Image Quality'), findsOneWidget);
      expect(find.text('Package All Images into ZIP'), findsOneWidget);

      // Sticky Bottom Action Bar with summary
      expect(find.textContaining('3 pages  •  JPG (85%)  •  ZIP Archive'), findsOneWidget);
      expect(find.text('Convert 3 Pages to JPG'), findsOneWidget);
    });

    testWidgets('3. Responsive layout: vertically stacked dropdowns on mobile (320px & 360px)', (tester) async {
      // Test narrow 320px width
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'sample_multipage.pdf',
      ));
      await tester.pumpAndSettle();

      // Zero RenderFlex overflow on 320px width
      expect(tester.takeException(), isNull);

      // Dropdowns are present and vertically stacked
      expect(find.text('Image Format'), findsOneWidget);
      expect(find.text('Image Quality'), findsOneWidget);

      // Verify vertical positioning: format dropdown Y < quality dropdown Y
      final formatPos = tester.getTopLeft(find.text('Image Format'));
      final qualityPos = tester.getTopLeft(find.text('Image Quality'));
      expect(formatPos.dy, lessThan(qualityPos.dy));

      // Test standard mobile 360px width
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('4. Responsive layout: side-by-side dropdowns on tablet (600px+ width)', (tester) async {
      tester.view.physicalSize = const Size(600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'sample_multipage.pdf',
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      // Dropdowns are side by side: format dropdown X < quality dropdown X, same Y level
      final formatPos = tester.getTopLeft(find.text('Image Format'));
      final qualityPos = tester.getTopLeft(find.text('Image Quality'));
      expect(formatPos.dx, lessThan(qualityPos.dx));
      expect((formatPos.dy - qualityPos.dy).abs(), lessThan(2.0));
    });

    testWidgets('5. ZIP Archive toggle updates summary text without overlapping', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'sample_multipage.pdf',
      ));
      await tester.pumpAndSettle();

      // Initially ZIP is enabled
      expect(find.textContaining('ZIP Archive'), findsOneWidget);

      // Scroll into view and tap toggle
      final switchFinder = find.byType(Switch);
      expect(switchFinder, findsOneWidget);
      await tester.ensureVisible(switchFinder);
      await tester.pumpAndSettle();
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      // Summary updates to Direct Images
      expect(find.textContaining('Direct Images'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('6. End-to-end conversion execution and Universal Success Screen presentation', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'sample_multipage.pdf',
      ));
      await tester.pumpAndSettle();

      // Tap Convert button
      await tester.tap(find.widgetWithText(ElevatedButton, 'Convert 3 Pages to JPG'));
      await tester.pump(); // Starts conversion

      // Allow real async file I/O to execute
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(UniversalOperationSuccessScreen).evaluate().isNotEmpty) {
          break;
        }
      }
      if (find.byType(UniversalOperationSuccessScreen).evaluate().isEmpty) {
        final texts = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).toList();
        // ignore: avoid_print
        print('Screen texts after conversion attempt: $texts');
      } else {
        await tester.pump(const Duration(milliseconds: 300));
      }

      // Universal Success Screen appears
      expect(find.byType(UniversalOperationSuccessScreen), findsOneWidget);
      expect(find.text('Images Converted Successfully!'), findsOneWidget);
      expect(find.text('OPEN IN JM DOXS'), findsOneWidget);
      expect(find.text('Extracted Images'), findsOneWidget);
    });
  });
}
