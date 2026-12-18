import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';

File _createTestPdf({required String filename, required List<String> pageTexts}) {
  final tempDir = Directory.systemTemp.createTempSync('jm_editor_test_');
  final file = File('${tempDir.path}/$filename');

  final document = sf.PdfDocument();
  for (final text in pageTexts) {
    final page = document.pages.add();
    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 16);
    page.graphics.drawString(
      text,
      font,
      bounds: const Rect.fromLTWH(40, 50, 500, 40),
    );
  }

  final bytes = document.saveSync();
  document.dispose();
  file.writeAsBytesSync(bytes);
  return file;
}

Widget _wrapWithProviders(Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => DocumentProvider()),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: child,
    ),
  );
}

Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  for (int i = 0; i < 50; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    if (find.text('Page 1 / 2').evaluate().isNotEmpty ||
        find.text('Failed to Load Document').evaluate().isNotEmpty) {
      break;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late File twoPagePdf;
  late File emptyPdf;
  late File corruptPdf;

  setUp(() {
    twoPagePdf = _createTestPdf(
      filename: 'financial_report.pdf',
      pageTexts: [
        'JM DOXS CONFIDENTIAL REPORT 2026',
        'EXECUTIVE SUMMARY AND FINANCIALS',
      ],
    );

    final tempDir = Directory.systemTemp.createTempSync('jm_bad_files_');
    emptyPdf = File('${tempDir.path}/empty.pdf')..writeAsBytesSync([]);
    corruptPdf = File('${tempDir.path}/corrupt.pdf')
      ..writeAsBytesSync(Uint8List.fromList([1, 2, 3, 4, 5]));
  });

  tearDown(() {
    try {
      if (twoPagePdf.existsSync()) twoPagePdf.parent.deleteSync(recursive: true);
      if (emptyPdf.existsSync()) emptyPdf.parent.deleteSync(recursive: true);
      if (corruptPdf.existsSync()) corruptPdf.parent.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('JM Doxs In-App PDF Editor Real Document Rendering Tests', () {
    testWidgets('Renders real PDF page content without simulated placeholder lines', (tester) async {
      await tester.pumpWidget(
        _wrapWithProviders(
          EditPdfScreen(
            initialFile: twoPagePdf,
            initialFileName: 'financial_report.pdf',
          ),
        ),
      );

      await _pumpUntilLoaded(tester);


      expect(find.text('financial_report'), findsOneWidget);
      expect(find.text('Page 1 / 2'), findsOneWidget);

      // Verify simulated placeholder lines are completely ABSENT
      expect(find.text('JM DOXS • PAGE 1'), findsNothing);
      expect(find.text('JM DOXS • PAGE 2'), findsNothing);

      // Verify that real page raster image is rendered
      expect(find.byType(Image), findsWidgets);
    });

    testWidgets('Supports page navigation and loads page 2 raster', (tester) async {
      await tester.pumpWidget(
        _wrapWithProviders(
          EditPdfScreen(
            initialFile: twoPagePdf,
            initialFileName: 'financial_report.pdf',
          ),
        ),
      );

      await _pumpUntilLoaded(tester);
      expect(find.text('Page 1 / 2'), findsOneWidget);

      // Tap next page button (chevron right)
      final nextButton = find.byIcon(Icons.chevron_right_rounded);
      expect(nextButton, findsOneWidget);
      await tester.tap(nextButton);
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Verify page updated to 2 / 2
      expect(find.text('Page 2 / 2'), findsOneWidget);

      // Tap previous page button (chevron left)
      final prevButton = find.byIcon(Icons.chevron_left_rounded);
      expect(prevButton, findsOneWidget);
      await tester.tap(prevButton);
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Verify page returned to 1 / 2
      expect(find.text('Page 1 / 2'), findsOneWidget);
    });

    testWidgets('Displays clear error state with Retry and Return buttons on empty 0-byte file', (tester) async {
      await tester.pumpWidget(
        _wrapWithProviders(
          EditPdfScreen(
            initialFile: emptyPdf,
            initialFileName: 'empty.pdf',
          ),
        ),
      );

      await _pumpUntilLoaded(tester);

      // Verify error state
      expect(find.text('Failed to Load Document'), findsOneWidget);
      expect(find.textContaining('empty (0 bytes)'), findsOneWidget);
      expect(find.text('Return'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('Displays error state on corrupt file with invalid PDF signature', (tester) async {
      await tester.pumpWidget(
        _wrapWithProviders(
          EditPdfScreen(
            initialFile: corruptPdf,
            initialFileName: 'corrupt.pdf',
          ),
        ),
      );

      await _pumpUntilLoaded(tester);

      // Verify error state
      expect(find.text('Failed to Load Document'), findsOneWidget);
      expect(find.textContaining('%PDF header signature'), findsOneWidget);
      expect(find.text('Return'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('Supports zoom controls without breaking canvas', (tester) async {
      await tester.pumpWidget(
        _wrapWithProviders(
          EditPdfScreen(
            initialFile: twoPagePdf,
            initialFileName: 'financial_report.pdf',
          ),
        ),
      );

      await _pumpUntilLoaded(tester);

      expect(find.text('100%'), findsOneWidget);

      // Tap zoom in
      final zoomIn = find.byIcon(Icons.zoom_in_rounded);
      await tester.tap(zoomIn);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('125%'), findsOneWidget);

      // Tap zoom out
      final zoomOut = find.byIcon(Icons.zoom_out_rounded);
      await tester.tap(zoomOut);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('100%'), findsOneWidget);
    });
  });
}
