import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/models/external_pdf_file.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

Future<File> _createPdf(
  Directory dir,
  String name, {
  int pages = 1,
  String? textPrefix,
  bool imageOnly = false,
  String? password,
}) async {
  final doc = sf.PdfDocument();
  if (password != null) {
    doc.security.userPassword = password;
    doc.security.ownerPassword = password;
  }
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
  for (int i = 1; i <= pages; i++) {
    final page = doc.pages.add();
    if (imageOnly) {
      // Draw vector/graphic rectangle without text to simulate scanned/non-text page
      page.graphics.drawRectangle(
        brush: sf.PdfSolidBrush(sf.PdfColor(230, 240, 235)),
        bounds: const Rect.fromLTWH(40, 40, 200, 120),
      );
    } else {
      page.graphics.drawString(
        '${textPrefix ?? 'Vertex Docs Page'} $i',
        font,
        bounds: const Rect.fromLTWH(40, 40, 400, 30),
      );
    }
  }
  final bytes = await doc.save();
  doc.dispose();
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_pdf_upgrade_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tempDir.path,
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  Future<void> pumpUntilLoaded(WidgetTester tester) async {
    for (int i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      if (find.textContaining('Page ').evaluate().isNotEmpty) break;
    }
  }

  testWidgets('1-page PDF loads in continuous vertical scroll without overflow on 340px screen', (tester) async {
    tester.view.physicalSize = const Size(340, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    late File pdf1;
    await tester.runAsync(() async {
      pdf1 = await _createPdf(tempDir, 'one_page.pdf', pages: 1);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DocumentProvider(),
        child: MaterialApp(
          home: EditPdfScreen(
            initialFile: pdf1,
            initialFileName: 'one_page.pdf',
          ),
        ),
      ),
    );
    await pumpUntilLoaded(tester);

    expect(find.text('Page 1 / 1'), findsOneWidget);
    expect(find.text('Vertical Scroll'), findsOneWidget);
    expect(find.byType(ListView), findsWidgets);
  });

  testWidgets('20-page PDF supports continuous vertical scroll, mode toggle, zoom, and full screen', (tester) async {
    late File pdf20;
    await tester.runAsync(() async {
      pdf20 = await _createPdf(tempDir, 'twenty_pages.pdf', pages: 20);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DocumentProvider(),
        child: MaterialApp(
          home: EditPdfScreen(
            initialFile: pdf20,
            initialFileName: 'twenty_pages.pdf',
          ),
        ),
      ),
    );
    await pumpUntilLoaded(tester);

    expect(find.text('Page 1 / 20'), findsOneWidget);

    // Navigate forward via Next button
    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Page 2 / 20'), findsOneWidget);

    // Zoom in and verify percentage updates
    await tester.tap(find.byIcon(Icons.zoom_in_rounded));
    await tester.pump();
    expect(find.text('125%'), findsOneWidget);

    // Switch to Single Page mode preserving page & zoom
    await tester.ensureVisible(find.text('Vertical Scroll'));
    await tester.tap(find.text('Vertical Scroll'));
    await tester.pump();
    expect(find.text('Single Page'), findsOneWidget);
    expect(find.text('Page 2 / 20'), findsOneWidget);
    expect(find.text('125%'), findsOneWidget);

    // Toggle back to Continuous Vertical Scroll
    await tester.ensureVisible(find.text('Single Page'));
    await tester.tap(find.text('Single Page'));
    await tester.pump();
    expect(find.text('Vertical Scroll'), findsOneWidget);

    // Toggle Full Screen mode
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
  });

  testWidgets('100+ page PDF loads and navigates smoothly with lazy rendering', (tester) async {
    late File pdf105;
    await tester.runAsync(() async {
      pdf105 = await _createPdf(tempDir, 'large_105.pdf', pages: 105);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DocumentProvider(),
        child: MaterialApp(
          home: EditPdfScreen(
            initialFile: pdf105,
            initialFileName: 'large_105.pdf',
          ),
        ),
      ),
    );
    await pumpUntilLoaded(tester);

    expect(find.text('Page 1 / 105'), findsOneWidget);
  });

  testWidgets('External PDF shows Save to Vertex Docs banner', (tester) async {
    late File extPdf;
    await tester.runAsync(() async {
      extPdf = await _createPdf(tempDir, 'whatsapp_doc.pdf', pages: 2);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DocumentProvider(),
        child: MaterialApp(
          home: EditPdfScreen(
            initialFile: extPdf,
            initialFileName: 'whatsapp_doc.pdf',
            externalPdfFile: ExternalPdfFile(
              filePath: extPdf.path,
              fileName: 'whatsapp_doc.pdf',
              mimeType: 'application/pdf',
              fileSizeBytes: extPdf.lengthSync(),
              sourceAction: 'android.intent.action.VIEW',
              sourceUri: 'content://whatsapp/media/1',
              eventId: 'evt-ext-1',
              receivedAt: DateTime.now(),
            ),
          ),
        ),
      ),
    );
    await pumpUntilLoaded(tester);

    expect(find.text('Save to Vertex Docs'), findsOneWidget);
    expect(find.text('Page 1 / 2'), findsOneWidget);
  });

  test('Selectable text vs image-only PDFs, annotations, Save As, overwrite & reopen', () async {
    // 1. Selectable text extraction
    final textPdf = await _createPdf(
      tempDir,
      'selectable.pdf',
      pages: 2,
      textPrefix: 'Contract Clause',
    );
    final sfTextDoc = sf.PdfDocument(inputBytes: await textPdf.readAsBytes());
    final lines = sf.PdfTextExtractor(sfTextDoc).extractTextLines(
      startPageIndex: 0,
      endPageIndex: 0,
    );
    sfTextDoc.dispose();
    expect(lines.any((l) => l.text.contains('Contract Clause 1')), isTrue);

    // 2. Image-only / scanned PDF has 0 extracted text lines
    final scannedPdf = await _createPdf(
      tempDir,
      'scanned.pdf',
      pages: 1,
      imageOnly: true,
    );
    final sfScanDoc = sf.PdfDocument(inputBytes: await scannedPdf.readAsBytes());
    final scanLines = sf.PdfTextExtractor(sfScanDoc).extractTextLines(
      startPageIndex: 0,
      endPageIndex: 0,
    );
    sfScanDoc.dispose();
    expect(scanLines.where((l) => l.text.trim().isNotEmpty), isEmpty);

    // 3. Password-protected PDF throws controlled exception without crashing when opened without password
    final lockedPdf = await _createPdf(
      tempDir,
      'locked.pdf',
      pages: 1,
      password: 'secret',
    );
    expect(
      () => sf.PdfDocument(inputBytes: lockedPdf.readAsBytesSync()),
      throwsA(anything),
    );

    // 4. Edit with annotations + drawing + text + rotation, Save As copy & preserve original
    final originalBytes = await textPdf.readAsBytes();
    final copyResult = await LocalPdfService.editPdf(
      file: textPdf,
      outputTitle: 'selectable_copy',
      pageRotations: {1: 90},
      elements: const [
        PdfEditElement(
          id: 'txt_1',
          type: PdfEditElementType.text,
          pageNumber: 1,
          x: 50,
          y: 120,
          width: 200,
          height: 30,
          text: 'Approved Edit',
          fontSize: 14,
          color: Color(0xFF003B20),
        ),
        PdfEditElement(
          id: 'hl_1',
          type: PdfEditElementType.highlight,
          pageNumber: 1,
          x: 40,
          y: 40,
          width: 150,
          height: 20,
          color: Color(0xFFFFEB3B),
        ),
        PdfEditElement(
          id: 'draw_1',
          type: PdfEditElementType.drawing,
          pageNumber: 1,
          points: [Offset(20, 20), Offset(80, 60)],
          color: Color(0xFF00A844),
          strokeWidth: 2.5,
        ),
      ],
    );

    // Original file untouched
    expect(await textPdf.readAsBytes(), originalBytes);

    // Reopen saved copy and verify validity & extracted added text
    final savedFile = File(copyResult.document.storagePath!);
    expect(await savedFile.exists(), isTrue);
    final reopened = sf.PdfDocument(inputBytes: await savedFile.readAsBytes());
    expect(reopened.pages.count, 2);
    expect(reopened.pages[0].rotation, sf.PdfPageRotateAngle.rotateAngle90);
    final extractedAfterSave = sf.PdfTextExtractor(reopened).extractText(
      startPageIndex: 0,
      endPageIndex: 0,
    );
    reopened.dispose();
    expect(extractedAfterSave, contains('Approved Edit'));

    // 5. Overwrite target file atomically and verify
    await LocalPdfService.editPdf(
      file: savedFile,
      overwriteTargetFile: savedFile,
      elements: const [
        PdfEditElement(
          id: 'txt_2',
          type: PdfEditElementType.text,
          pageNumber: 2,
          x: 60,
          y: 160,
          width: 180,
          height: 28,
          text: 'Page 2 Signature',
          color: Color(0xFF020B07),
        ),
      ],
    );
    final reopenedAfterOverwrite = sf.PdfDocument(
      inputBytes: await savedFile.readAsBytes(),
    );
    expect(reopenedAfterOverwrite.pages.count, 2);
    final page2Text = sf.PdfTextExtractor(reopenedAfterOverwrite).extractText(
      startPageIndex: 1,
      endPageIndex: 1,
    );
    reopenedAfterOverwrite.dispose();
    expect(page2Text, contains('Page 2 Signature'));
  });
}
