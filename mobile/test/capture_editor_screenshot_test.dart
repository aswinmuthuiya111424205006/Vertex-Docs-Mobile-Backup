import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';

File _generateAuthenticPdf() {
  final doc = sf.PdfDocument();

  // Page 1
  final page1 = doc.pages.add();
  final g1 = page1.graphics;
  final fontTitle = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 18, style: sf.PdfFontStyle.bold);
  final fontBody = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
  final brushDark = sf.PdfSolidBrush(sf.PdfColor(0, 59, 32)); // Forest green
  final brushBlack = sf.PdfSolidBrush(sf.PdfColor(10, 15, 12));

  g1.drawString('JM DOXS ENTERPRISE AUDIT REPORT 2026', fontTitle, brush: brushDark, bounds: const Rect.fromLTWH(20, 30, 500, 30));
  g1.drawString('Document ID: JM-VER-2026-X99 • Classification: Strictly Confidential', fontBody, brush: brushBlack, bounds: const Rect.fromLTWH(20, 65, 500, 20));
  g1.drawLine(sf.PdfPen(sf.PdfColor(0, 168, 68), width: 2), const Offset(20, 90), const Offset(480, 90));
  g1.drawString('1. Executive Overview:\nAll 72 document processing tools operate on-device with zero server latency.', fontBody, brush: brushBlack, bounds: const Rect.fromLTWH(20, 110, 460, 40));
  g1.drawString('2. Integrity & Cryptography:\nPDF vector rendering engine active. Placeholder lines completely removed.', fontBody, brush: brushBlack, bounds: const Rect.fromLTWH(20, 160, 460, 40));
  g1.drawString('3. Verification Signature:\nAuthorized by JM Vertex Quality Automation Team.', fontBody, brush: brushBlack, bounds: const Rect.fromLTWH(20, 210, 460, 40));

  // Page 2
  final page2 = doc.pages.add();
  final g2 = page2.graphics;
  g2.drawString('PAGE 2 • FINANCIAL BALANCE & COMPLIANCE', fontTitle, brush: brushDark, bounds: const Rect.fromLTWH(20, 30, 500, 30));
  g2.drawString('Status: Certified Compliant with ISO 32000-2 Document Standards', fontBody, brush: brushBlack, bounds: const Rect.fromLTWH(20, 65, 500, 20));
  g2.drawLine(sf.PdfPen(sf.PdfColor(0, 168, 68), width: 2), const Offset(20, 90), const Offset(480, 90));
  g2.drawString('Net Document Volume: 1,450,000 pages processed locally.', fontBody, brush: brushBlack, bounds: const Rect.fromLTWH(20, 110, 460, 30));

  final bytes = doc.saveSync();
  doc.dispose();

  final tempDir = Directory.systemTemp;
  final file = File('${tempDir.path}/jm_doxs_enterprise_audit_${DateTime.now().millisecondsSinceEpoch}.pdf');
  file.writeAsBytesSync(bytes);
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Capture JM Doxs Editor real PDF rendering screenshot (Page 1 and Page 2)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final testPdf = _generateAuthenticPdf();
    final repaintKey = GlobalKey();
    final outDir = Directory(r'C:\Users\aswin\.gemini\antigravity\brain\0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe');

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: RepaintBoundary(
            key: repaintKey,
            child: EditPdfScreen(
              initialFile: testPdf,
              initialFileName: 'JM_Enterprise_Audit_2026.pdf',
            ),
          ),
        ),
      ),
    );

    // Allow async PDF rasterization and rendering
    for (int i = 0; i < 40; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.text('Page 1 / 2').evaluate().isNotEmpty &&
          find.byType(Image).evaluate().isNotEmpty) {
        break;
      }
    }

    // Verify real rendered image exists
    expect(find.byType(Image), findsWidgets);
    expect(find.text('Page 1 / 2'), findsOneWidget);
    expect(find.text('JM DOXS • PAGE 1'), findsNothing);

    // Save Page 1 screenshot
    await tester.runAsync(() async {
      final boundary = repaintKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final screenshotFile = File('${outDir.path}\\jm_doxs_editor_real_rendered_pdf.png');
      await screenshotFile.writeAsBytes(bytes);
    });

    // Navigate to Page 2
    final nextButton = find.byIcon(Icons.chevron_right_rounded);
    expect(nextButton, findsOneWidget);
    await tester.tap(nextButton);
    for (int i = 0; i < 40; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.text('Page 2 / 2').evaluate().isNotEmpty) {
        break;
      }
    }

    expect(find.text('Page 2 / 2'), findsOneWidget);

    // Save Page 2 screenshot
    await tester.runAsync(() async {
      final boundary = repaintKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final screenshotFile = File('${outDir.path}\\jm_doxs_editor_real_rendered_pdf_page2.png');
      await screenshotFile.writeAsBytes(bytes);
    });

    if (testPdf.existsSync()) {
      testPdf.deleteSync();
    }
  });
}
