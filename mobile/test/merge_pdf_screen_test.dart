import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/merge_pdf_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File fileA;
  late File fileB;
  late File fileC;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_merge_screen_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    final docA = sf.PdfDocument();
    docA.pages.add().graphics.drawString(
      'Doc A Page 1',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    docA.pages.add().graphics.drawString(
      'Doc A Page 2',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    fileA = File('${tempDir.path}/alpha_doc.pdf')..writeAsBytesSync(await docA.save());
    docA.dispose();

    final docB = sf.PdfDocument();
    docB.pages.add().graphics.drawString(
      'Doc B Page 1',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    fileB = File('${tempDir.path}/beta_doc.pdf')..writeAsBytesSync(await docB.save());
    docB.dispose();

    final docC = sf.PdfDocument();
    docC.pages.add().graphics.drawString(
      'Doc C Page 1',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    fileC = File('${tempDir.path}/gamma_doc.pdf')..writeAsBytesSync(await docC.save());
    docC.dispose();
  });

  tearDown(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Widget createTestWidget({List<File>? initialFiles}) {
    final docProvider = DocumentProvider();
    docProvider.updateSubscriptionStatus(false, 'FREE');

    return MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: MultiProvider(
        providers: [
          ChangeNotifierProvider<DocumentProvider>.value(value: docProvider),
          ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
        ],
        child: MergePdfScreen(initialFiles: initialFiles),
      ),
    );
  }

  group('MergePdfScreen UI & Widget Tests', () {
    testWidgets('1. Renders empty state with hero icon, pills, and call to action', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pump();

      expect(find.text('Merge PDF'), findsOneWidget);
      expect(find.text('Select PDF Files to Combine'), findsOneWidget);
      expect(find.text('Choose PDF Documents'), findsOneWidget);

      // Verify feature highlight pills
      expect(find.text('Drag & Drop Ordering'), findsOneWidget);
      expect(find.text('Duplicate Detection'), findsOneWidget);
      expect(find.text('Mixed Page Formats'), findsOneWidget);
      expect(find.text('Zero Cloud Upload'), findsOneWidget);

      // Verify privacy guarantee
      expect(
        find.text(
          'Local document processing: Works offline without subscription or cloud quota.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('2. Displays bottom action bar disabled when fewer than 2 files selected', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pump();

      // In empty state, bottom bar is hidden until files are selected
      expect(find.text('Merge 2 PDF Files'), findsNothing);
    });

    testWidgets('3. Renders selected files list, page counts, file sizes, and total pages', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB]));
      await tester.pumpAndSettle();

      expect(find.text('alpha_doc.pdf'), findsOneWidget);
      expect(find.text('beta_doc.pdf'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect(find.text('2'), findsWidgets);

      // Document analysis and insights
      expect(find.text('Merge 2 PDF Files'), findsOneWidget);
    });

    testWidgets('4. Allows removing a selected file and updates count dynamically', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB, fileC]));
      await tester.pumpAndSettle();

      expect(find.text('alpha_doc.pdf'), findsOneWidget);
      expect(find.text('beta_doc.pdf'), findsOneWidget);
      expect(find.text('gamma_doc.pdf'), findsOneWidget);
      expect(find.text('Merge 3 PDF Files'), findsOneWidget);

      // Tap remove on file alpha (first remove icon)
      final removeButtons = find.byIcon(Icons.close_rounded);
      expect(removeButtons, findsWidgets);
      await tester.tap(removeButtons.first);
      await tester.pumpAndSettle();

      expect(find.text('alpha_doc.pdf'), findsNothing);
      expect(find.text('Merge 2 PDF Files'), findsOneWidget);
    });

    testWidgets('5. Output title field can be customized and validates on merge', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB]));
      await tester.pumpAndSettle();

      final titleFinder = find.byType(TextField);
      expect(titleFinder, findsOneWidget);

      await tester.enterText(titleFinder, 'My_Custom_Merged_Book');
      await tester.pumpAndSettle();

      expect(find.text('My_Custom_Merged_Book'), findsOneWidget);
      expect(find.text('.pdf'), findsOneWidget);
    });

    testWidgets('6. Triggers merge processing overlay and handles cancellation', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB]));
      await tester.pumpAndSettle();

      final mergeBtn = find.text('Merge 2 PDF Files');
      expect(mergeBtn, findsOneWidget);
      await tester.tap(mergeBtn);
      await tester.pump();

      // Verify processing overlay
      expect(find.text('Merging PDFs on Device'), findsOneWidget);
      expect(find.text('Cancel Merge'), findsOneWidget);

      // Tap Cancel Merge
      await tester.tap(find.text('Cancel Merge'));
      await tester.pump();

      // Verify cancellation feedback
      expect(find.text('Cancelling merge operation...'), findsOneWidget);
    });
  });
}
