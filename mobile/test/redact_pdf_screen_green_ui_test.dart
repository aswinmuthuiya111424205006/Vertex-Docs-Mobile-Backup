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
import 'package:vertexdoxs/features/pdf_tools/screens/redact_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_redact_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create a realistic sample PDF with confidential text
    final doc = sf.PdfDocument();
    final page = doc.pages.add();
    page.graphics.drawString(
      'Confidential Statement 2026\nAccount Number: 9876-5432-1098\nClient: Jane Doe',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
      bounds: const Rect.fromLTWH(20, 20, 400, 200),
    );
    samplePdf = File('${tempDir.path}/confidential_report.pdf')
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
        home: RedactPdfScreen(
          key: key,
          initialFile: initialFile,
          initialFileName: initialFileName,
        ),
      ),
    );
  }

  group('RedactPdfScreen Green UI Consistency Tests', () {
    testWidgets('1. Verifies strict JM Doxs Green branding on initial render', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // Tool AppBar
      expect(find.text('Redact PDF'), findsOneWidget);
      expect(find.text('Permanently blackout confidential text and areas'), findsOneWidget);

      // White File selection card with green icon (not error red)
      expect(find.text('Select PDF to Redact'), findsOneWidget);
      expect(find.text('Choose from Phone Storage or Local Vault'), findsOneWidget);
      final pickIconFinder = find.byIcon(Icons.format_strikethrough_rounded);
      expect(pickIconFinder, findsAtLeastNWidgets(1));
      final Icon pickIcon = tester.widget(pickIconFinder.first);
      expect(pickIcon.color, equals(AppColors.primary));

      // Warning Notice Card with green shield
      expect(find.text('Irreversible Confidential Redaction'), findsOneWidget);
      expect(find.byIcon(Icons.shield_outlined), findsOneWidget);

      // Responsive Mode Tabs
      expect(find.text('Search & Redact'), findsOneWidget);
      expect(find.text('Coordinate Box'), findsOneWidget);

      // Metadata Sanitization Card with green badge
      expect(find.text('Sanitize Document Metadata'), findsOneWidget);
      expect(find.byIcon(Icons.verified_user_outlined), findsOneWidget);

      // Bottom Sticky Button in AppColors.primary
      final redactBtnFinder = find.widgetWithText(ElevatedButton, 'Apply Permanent Redaction');
      expect(redactBtnFinder, findsOneWidget);
      final ElevatedButton redactBtn = tester.widget(redactBtnFinder);
      expect(redactBtn.style?.backgroundColor?.resolve({}), equals(AppColors.primary));
    });

    testWidgets('2. Verifies 0 horizontal overflow on narrow mobile screens (320px & 360px)', (tester) async {
      // Test extreme 320px width
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'confidential_report.pdf',
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      // Switch to Coordinate Box on 320px width
      await tester.tap(find.text('Coordinate Box'));
      await tester.pumpAndSettle();

      expect(find.text('Coordinate Redaction Bounds'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Test standard 360px width
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('3. Verifies Coordinate Box Mode sliders with green accents', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'confidential_report.pdf',
      ));
      await tester.pumpAndSettle();

      // Switch to Coordinate Box
      await tester.tap(find.text('Coordinate Box'));
      await tester.pumpAndSettle();

      expect(find.text('Coordinate Redaction Bounds'), findsOneWidget);
      expect(find.text('Target Page'), findsOneWidget);

      // 4 Coordinate Sliders: X, Y, Width, Height
      final sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(4));

      // Check slider theme green accents
      final sliderThemes = find.byType(SliderTheme);
      expect(sliderThemes, findsNWidgets(4));
      final SliderTheme firstTheme = tester.widget(sliderThemes.first);
      expect(firstTheme.data.activeTrackColor, equals(AppColors.primary));
      expect(firstTheme.data.thumbColor, equals(AppColors.forestGreen));

      // Switch back to Search & Redact
      await tester.tap(find.text('Search & Redact'));
      await tester.pumpAndSettle();
      expect(find.text('Target Text Search Query'), findsOneWidget);
    });

    testWidgets('4. Verifies Metadata Sanitization Toggle is green and functional', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      final switchFinder = find.byType(SwitchListTile);
      expect(switchFinder, findsOneWidget);

      final SwitchListTile switchWidget = tester.widget(switchFinder);
      expect(switchWidget.value, isTrue);
      expect(switchWidget.activeTrackColor, equals(AppColors.primary));
      expect(switchWidget.activeThumbColor, equals(AppColors.forestGreen));

      // Toggle switch off
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      final SwitchListTile updatedSwitch = tester.widget(switchFinder);
      expect(updatedSwitch.value, isFalse);
    });

    testWidgets('5. Verifies validation messages and Green Confirmation Dialog', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Attempt redaction without file
      await tester.pumpWidget(createTestWidget(key: const ValueKey('empty_file')));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Apply Permanent Redaction'));
      await tester.pumpAndSettle();
      expect(find.text('Please select a PDF document first.'), findsOneWidget);

      // Load file, attempt with empty query
      await tester.pumpWidget(createTestWidget(
        key: const ValueKey('loaded_file'),
        initialFile: samplePdf,
        initialFileName: 'confidential_report.pdf',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Apply Permanent Redaction'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter search text to redact.'), findsOneWidget);

      // Enter search query
      await tester.enterText(find.byType(TextField), 'Confidential');
      await tester.pumpAndSettle();

      // Tap Apply Permanent Redaction -> Opens Confirmation Dialog
      await tester.tap(find.widgetWithText(ElevatedButton, 'Apply Permanent Redaction'));
      await tester.pumpAndSettle();

      expect(find.text('Confirm Redaction'), findsOneWidget);
      expect(find.text('Redaction is irreversible and permanent. Both visible raster pixels and underlying content stream characters are purged.'), findsOneWidget);

      // Proceed button in dialog has AppColors.forestGreen styling (NOT red!)
      final proceedBtnFinder = find.widgetWithText(ElevatedButton, 'Proceed with Redaction');
      expect(proceedBtnFinder, findsOneWidget);
      final ElevatedButton proceedBtn = tester.widget(proceedBtnFinder);
      expect(proceedBtn.style?.backgroundColor?.resolve({}), equals(AppColors.forestGreen));

      // Dismiss dialog
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm Redaction'), findsNothing);
    });

    test('6. Direct LocalPdfService.redactPdf unit test', () async {
      final res = await LocalPdfService.redactPdf(
        file: samplePdf,
        searchQuery: 'Confidential',
      );
      expect(res.pageCount, equals(1));
      expect(res.metadataSanitized, isTrue);
    });

    testWidgets('7. Verifies end-to-end redaction execution and Universal Success Screen presentation', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createTestWidget(
        initialFile: samplePdf,
        initialFileName: 'confidential_report.pdf',
      ));
      await tester.pumpAndSettle();

      // Enter search query
      await tester.enterText(find.byType(TextField), 'Confidential');
      await tester.pumpAndSettle();

      // Tap apply and proceed
      await tester.tap(find.widgetWithText(ElevatedButton, 'Apply Permanent Redaction'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Proceed with Redaction'));
      await tester.pump(); // Start async process

      // Allow real async file I/O to execute
      for (int i = 0; i < 15; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(UniversalOperationSuccessScreen).evaluate().isNotEmpty) {
          break;
        }
      }
      await tester.pump(const Duration(milliseconds: 300));

      // Universal Success Screen appears
      expect(find.byType(UniversalOperationSuccessScreen), findsOneWidget);
      expect(find.text('Redaction Completed Successfully!'), findsOneWidget);
      expect(find.text('OPEN IN JM DOXS'), findsOneWidget);
      expect(find.text('Redacted Items'), findsOneWidget);
    });
  });
}
