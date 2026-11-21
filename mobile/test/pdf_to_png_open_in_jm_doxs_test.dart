import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_to_png_screen.dart';
import 'package:vertexdoxs/features/preview/screens/png_gallery_viewer_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_pdf_to_png_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create 3-page test PDF
    final doc = sf.PdfDocument();
    doc.pageSettings.size = const Size(240, 320);
    for (int i = 1; i <= 3; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        'JM Doxs Financial Audit 2026 - Section $i\n'
        'Rendered vector text page with sharp typography.\n'
        'Testing PDF-to-PNG rasterization and in-app gallery preview.',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 10),
        bounds: const Rect.fromLTWH(10, 10, 220, 280),
      );
    }
    samplePdf = File('${tempDir.path}/financial_audit_3pages.pdf')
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

  Widget createTestWidget({required File file, DocumentProvider? docProvider, Key? key}) {
    final effectiveDocProvider = docProvider ?? DocumentProvider();
    return MultiProvider(
      key: key,
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider<DocumentProvider>.value(value: effectiveDocProvider),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        debugShowCheckedModeBanner: false,
        home: PdfToPngScreen(
          key: key != null ? ValueKey('screen-${key.toString()}') : UniqueKey(),
          initialFile: file,
          initialFileName: 'financial_audit_3pages.pdf',
        ),
      ),
    );
  }

  Future<void> pumpAndConvert(WidgetTester tester, Widget widget) async {
    await tester.pumpWidget(widget);
    await tester.pumpAndSettle();

    // Tap "Convert to PNG (150 DPI)"
    final convertBtn = find.text('Convert to PNG (150 DPI)');
    expect(convertBtn, findsOneWidget);
    await tester.tap(convertBtn);

    // Allow conversion pipeline to execute
    for (int i = 0; i < 100; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('Open in JM Doxs').evaluate().isNotEmpty) {
        break;
      }
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('PDF to PNG - Open in JM Doxs & In-App Gallery Verification', () {
    testWidgets('1. Converts multi-page PDF and displays prominent Open in JM Doxs button', (tester) async {
      tester.view.physicalSize = const Size(393.0, 850.0);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final docProvider = DocumentProvider();
      await pumpAndConvert(tester, createTestWidget(file: samplePdf, docProvider: docProvider));

      // Confirm summary card
      expect(find.text('3 Pages Converted'), findsOneWidget);
      expect(find.text('PNG format • 150 DPI resolution'), findsOneWidget);

      // Confirm "Open in JM Doxs" button is present and prominent
      final openInJmDoxsBtn = find.widgetWithText(FilledButton, 'Open in JM Doxs');
      expect(openInJmDoxsBtn, findsOneWidget);

      // Confirm "Share All PNG Images" button is present immediately below it
      final shareAllBtn = find.widgetWithText(OutlinedButton, 'Share All PNG Images');
      expect(shareAllBtn, findsOneWidget);

      // Confirm position hierarchy: Open in JM Doxs is above Share All PNG Images
      final openTop = tester.getTopLeft(openInJmDoxsBtn).dy;
      final shareTop = tester.getTopLeft(shareAllBtn).dy;
      expect(openTop < shareTop, isTrue, reason: 'Open in JM Doxs must be above Share All PNG Images');

      // Confirm individual page cards in grid
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(find.text('Page 3'), findsOneWidget);

      // Confirm documents are registered in DocumentProvider
      expect(docProvider.documents.length, greaterThanOrEqualTo(3));
      final registeredPngs = docProvider.documents.where((d) => d.mimeType == 'image/png').toList();
      expect(registeredPngs.length, equals(3));
      for (final doc in registeredPngs) {
        expect(doc.storagePath, isNotNull);
        expect(File(doc.storagePath!).existsSync(), isTrue);
      }
    });

    testWidgets('2. Tapping Open in JM Doxs opens in-app PngGalleryViewerScreen with full controls', (tester) async {
      tester.view.physicalSize = const Size(393.0, 850.0);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await pumpAndConvert(tester, createTestWidget(file: samplePdf));

      // Tap "Open in JM Doxs"
      await tester.tap(find.text('Open in JM Doxs'));
      await tester.pumpAndSettle();

      // Verify PngGalleryViewerScreen is opened
      expect(find.byType(PngGalleryViewerScreen), findsOneWidget);
      expect(find.text('Page 1 of 3 • 150 DPI'), findsOneWidget);

      // Verify zoom controls are present
      expect(find.byTooltip('Zoom In'), findsOneWidget);
      expect(find.byTooltip('Zoom Out'), findsOneWidget);
      expect(find.byTooltip('Reset Zoom (1:1)'), findsOneWidget);
      expect(find.byTooltip('Share Page'), findsOneWidget);

      // Verify next page navigation
      final nextBtn = find.byIcon(Icons.chevron_right_rounded);
      expect(nextBtn, findsOneWidget);
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();

      expect(find.text('Page 2 of 3 • 150 DPI'), findsOneWidget);

      // Test double tap zoom on page 2
      await tester.tap(find.byType(InteractiveViewer));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byType(InteractiveViewer));
      await tester.pumpAndSettle();

      // Return to result screen via Back button
      final backBtn = find.byTooltip('Back to Result Screen');
      expect(backBtn, findsOneWidget);
      await tester.tap(backBtn);
      await tester.pumpAndSettle();

      // Confirm returned to conversion result screen
      expect(find.byType(PngGalleryViewerScreen), findsNothing);
      expect(find.text('3 Pages Converted'), findsOneWidget);
      expect(find.text('Open in JM Doxs'), findsOneWidget);
    });

    testWidgets('3. Tapping an individual page in GridView opens gallery viewer at that page', (tester) async {
      tester.view.physicalSize = const Size(393.0, 850.0);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await pumpAndConvert(tester, createTestWidget(file: samplePdf));

      // Tap on Page 3 card in the grid
      final page3Card = find.text('Page 3');
      expect(page3Card, findsOneWidget);
      await tester.tap(page3Card);
      await tester.pumpAndSettle();

      // Confirms viewer opens directly on Page 3
      expect(find.byType(PngGalleryViewerScreen), findsOneWidget);
      expect(find.text('Page 3 of 3 • 150 DPI'), findsOneWidget);

      // Back action returns to result screen
      await tester.tap(find.byTooltip('Back to Result Screen'));
      await tester.pumpAndSettle();
      expect(find.byType(PngGalleryViewerScreen), findsNothing);
    });

    testWidgets('4. Does not duplicate document registrations when tapping Open in JM Doxs multiple times', (tester) async {
      tester.view.physicalSize = const Size(393.0, 850.0);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final docProvider = DocumentProvider();
      await pumpAndConvert(tester, createTestWidget(file: samplePdf, docProvider: docProvider));

      final initialDocCount = docProvider.documents.length;
      expect(initialDocCount, greaterThanOrEqualTo(3));

      // Tap Open in JM Doxs first time
      await tester.tap(find.text('Open in JM Doxs'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back to Result Screen'));
      await tester.pumpAndSettle();

      // Tap Open in JM Doxs second time
      await tester.tap(find.text('Open in JM Doxs'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back to Result Screen'));
      await tester.pumpAndSettle();

      // Confirm doc count has not duplicated
      expect(docProvider.documents.length, equals(initialDocCount));
    });

    testWidgets('5. Responsive layout check at 360px, 393px, and 412px widths with zero overflow', (tester) async {
      final widths = [360.0, 393.0, 412.0];

      for (final width in widths) {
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

        await pumpAndConvert(tester, createTestWidget(file: samplePdf, key: ValueKey('width-$width')));

        final overflowErrors = errors.where((e) => e.exceptionAsString().contains('overflowed by')).toList();
        expect(overflowErrors, isEmpty, reason: 'RenderFlex overflow on width $width: $overflowErrors');

        expect(find.text('Open in JM Doxs'), findsOneWidget);
        expect(find.text('Share All PNG Images'), findsOneWidget);
      }
    });
  });
}
