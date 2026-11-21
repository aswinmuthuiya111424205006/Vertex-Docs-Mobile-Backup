import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/editor/screens/word_editor_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/pdf_page_thumbnails_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final artifactDir = Directory('C:/Users/aswin/.gemini/antigravity/brain/0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> saveScreenshot(WidgetTester tester, String filename) async {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final boundary = tester.renderObject(find.byType(RepaintBoundary).first) as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        final file = File('${artifactDir.path}/$filename');
        await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
      }
    });
  }

  testWidgets('Capture WordEditorScreen Document Editor UI', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          debugShowCheckedModeBanner: false,
          home: const RepaintBoundary(
            child: WordEditorScreen(
              initialTemplateTitle: 'JM Doxs Executive Project Charter',
              initialTemplateContent: '1. Executive Overview\nJM Doxs delivers an enterprise-grade mobile document workspace with genuine on-device PDF processing, coordinate-aware layout extraction, and a high-fidelity Microsoft Word-style document editor.\n\n2. Authentic A4 Paper Proportions\nThis canvas features authentic A4 proportions (210 × 297 mm), subtle double-layer drop shadows, standard 20mm margins, and dark slate typography hierarchy with standard subtle selection.',
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await saveScreenshot(tester, 'jm_doxs_premium_document_editor.png');
  });

  testWidgets('Capture EditPdfScreen PDF Editor UI', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          debugShowCheckedModeBanner: false,
          home: const RepaintBoundary(
            child: EditPdfScreen(),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await saveScreenshot(tester, 'jm_doxs_premium_pdf_editor.png');
  });

  testWidgets('Capture PdfPageThumbnailsSheet Visual Page Manager', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              child: SizedBox(
                height: 600,
                width: 400,
                child: PdfPageThumbnailsSheet(
                  totalPages: 6,
                  currentPage: 1,
                  rasterCache: const {},
                  pageRotations: const {2: 90},
                  onPageSelected: (_) {},
                  onRotatePage: (_) {},
                  onDeletePage: (_) {},
                  onDuplicatePage: (_) {},
                  onAddPage: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 300));
    await saveScreenshot(tester, 'jm_doxs_pdf_page_thumbnails_sheet.png');
  });
}
