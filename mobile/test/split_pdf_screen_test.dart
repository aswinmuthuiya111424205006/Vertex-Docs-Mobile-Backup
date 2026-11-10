import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/split_pdf_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File testPdf;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_split_screen_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create a 4-page test PDF
    final doc = sf.PdfDocument();
    for (int i = 1; i <= 4; i++) {
      doc.pages.add().graphics.drawString(
        'Page $i Content',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
      );
    }
    testPdf = File('${tempDir.path}/quarterly_report.pdf')
      ..writeAsBytesSync(await doc.save());
    doc.dispose();
  });

  tearDown(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Widget createTestWidget({File? initialFile, String? initialFileName}) {
    final docProvider = DocumentProvider();
    docProvider.updateSubscriptionStatus(false, 'FREE');

    return MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: MultiProvider(
        providers: [
          ChangeNotifierProvider<DocumentProvider>.value(value: docProvider),
          ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
        ],
        child: SplitPdfScreen(
          initialFile: initialFile,
          initialFileName: initialFileName,
        ),
      ),
    );
  }

  void configurePhoneDimensions(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  group('SplitPdfScreen Widget Tests', () {
    testWidgets('1. Renders empty state with ToolAppBar and DocumentPickerHeroCard', (
      WidgetTester tester,
    ) async {
      configurePhoneDimensions(tester);
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.widgetWithText(AppBar, 'Split PDF'), findsOneWidget);
      expect(find.text('Split PDF Document'), findsOneWidget);
      expect(find.text('Select PDF Document'), findsOneWidget);
      expect(find.text('100% On-Device'), findsOneWidget);
      expect(find.text('Zero Cloud Quota'), findsOneWidget);
      expect(find.text('Browse Local Vault'), findsOneWidget);
    });

    testWidgets('2. Renders loaded file with analysis, strategy selector, and planned parts', (
      WidgetTester tester,
    ) async {
      configurePhoneDimensions(tester);
      await tester.pumpWidget(createTestWidget(
        initialFile: testPdf,
        initialFileName: 'quarterly_report.pdf',
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(AppBar, 'Split PDF'), findsOneWidget);
      expect(find.text('quarterly_report.pdf'), findsWidgets);
      expect(find.text('Document Analysis'), findsOneWidget);
      expect(find.text('Total Pages'), findsOneWidget);
      expect(find.text('4'), findsWidgets);
      expect(find.text('Split Strategy'), findsOneWidget);
      expect(find.text('Every Page'), findsOneWidget);
      expect(find.text('Page Ranges'), findsOneWidget);
      expect(find.text('Fixed Interval'), findsOneWidget);
      expect(find.text('Select Pages'), findsOneWidget);
      expect(find.text('Planned Parts (4)'), findsOneWidget);
      expect(find.text('Split PDF (4 parts)'), findsOneWidget);
    });

    testWidgets('3. Switching strategy to Fixed Interval updates planned parts', (
      WidgetTester tester,
    ) async {
      configurePhoneDimensions(tester);
      await tester.pumpWidget(createTestWidget(
        initialFile: testPdf,
        initialFileName: 'quarterly_report.pdf',
      ));
      await tester.pumpAndSettle();

      final fixedIntervalFinder = find.text('Fixed Interval');
      await tester.tap(fixedIntervalFinder, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.text('2 pages'), findsOneWidget);
      expect(find.text('Planned Parts (2)'), findsOneWidget);
      expect(find.text('Split PDF (2 parts)'), findsOneWidget);
    });

    testWidgets('4. Switching to Page Ranges and typing range string updates parts', (
      WidgetTester tester,
    ) async {
      configurePhoneDimensions(tester);
      await tester.pumpWidget(createTestWidget(
        initialFile: testPdf,
        initialFileName: 'quarterly_report.pdf',
      ));
      await tester.pumpAndSettle();

      final pageRangesFinder = find.text('Page Ranges');
      await tester.tap(pageRangesFinder, warnIfMissed: false);
      await tester.pumpAndSettle();

      final textFieldFinder = find.byType(TextField).last;
      await tester.enterText(textFieldFinder, '1-2, 3-4');
      await tester.pumpAndSettle();

      expect(find.text('Planned Parts (2)'), findsOneWidget);
      expect(find.text('Split PDF (2 parts)'), findsOneWidget);
    });

    testWidgets('5. Reset action button clears loaded file back to empty state', (
      WidgetTester tester,
    ) async {
      configurePhoneDimensions(tester);
      await tester.pumpWidget(createTestWidget(
        initialFile: testPdf,
        initialFileName: 'quarterly_report.pdf',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Reset'), findsOneWidget);
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();

      expect(find.text('Split PDF Document'), findsOneWidget);
      expect(find.text('Select PDF Document'), findsOneWidget);
      expect(find.text('Reset'), findsNothing);
    });

    testWidgets('6. Tapping Split PDF executes operation and shows progress overlay', (
      WidgetTester tester,
    ) async {
      configurePhoneDimensions(tester);
      await tester.pumpWidget(createTestWidget(
        initialFile: testPdf,
        initialFileName: 'quarterly_report.pdf',
      ));
      await tester.pumpAndSettle();

      final splitButtonFinder = find.text('Split PDF (4 parts)');
      await tester.tap(splitButtonFinder);
      await tester.pump();

      expect(find.text('Splitting PDF on Device'), findsOneWidget);
      expect(find.text('Cancel Operation'), findsOneWidget);

      await tester.tap(find.text('Cancel Operation'));
      await tester.pump();
    });
  });
}
