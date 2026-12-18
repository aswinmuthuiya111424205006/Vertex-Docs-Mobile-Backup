import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_reader_screen.dart';

// 1x1 transparent PNG
final Uint8List _kSamplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=',
);

Future<File> _createTempPdf(
  Directory dir,
  String name,
  int pageCount, {
  String? password,
}) async {
  final doc = sf.PdfDocument();
  if (password != null && password.isNotEmpty) {
    doc.security.userPassword = password;
  }
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
  for (int i = 1; i <= pageCount; i++) {
    final page = doc.pages.add();
    page.graphics.drawString(
      'Vertex Docs Sample Page $i of $pageCount',
      font,
      bounds: const Rect.fromLTWH(40, 40, 400, 40),
    );
  }
  final bytes = await doc.save();
  doc.dispose();
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 6),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('pdf_reader_test_');
    PdfReaderScreen.pageRendererOverride = (bytes, pageNum, totalPages) async {
      return _kSamplePng;
    };
  });

  tearDown(() async {
    PdfReaderScreen.pageRendererOverride = null;
    try {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  testWidgets('renders actual 1-page PDF immediately without placeholder text', (
    tester,
  ) async {
    final file = (await tester.runAsync(
      () => _createTempPdf(tempDir, 'one_page.pdf', 1),
    ))!;

    await tester.pumpWidget(
      MaterialApp(
        home: PdfReaderScreen(
          initialFile: file,
          initialFileName: 'one_page.pdf',
        ),
      ),
    );
    await _pumpUntilFound(tester, find.byType(Image));

    expect(
      find.text(
        'Tap View & Copy Text on top bar for selectable full-text inspection.',
      ),
      findsNothing,
    );
    expect(find.byType(Image), findsWidgets);
    expect(find.text('Page 1 of 1'), findsWidgets);
  });

  testWidgets('4-page PDF stays synchronized across navigation and zoom', (
    tester,
  ) async {
    final file = (await tester.runAsync(
      () => _createTempPdf(tempDir, 'Interleaved_Document.pdf', 4),
    ))!;

    await tester.pumpWidget(
      MaterialApp(
        home: PdfReaderScreen(
          initialFile: file,
          initialFileName: 'Interleaved_Document.pdf',
        ),
      ),
    );
    await _pumpUntilFound(tester, find.text('Page 1 of 4'));

    // Navigate to Page 2 using Next button
    await tester.tap(find.byIcon(Icons.arrow_forward_ios_rounded));
    await _pumpUntilFound(tester, find.text('Page 2 of 4'));
    expect(find.text('Page 2 of 4'), findsWidgets);

    // Zoom in must NOT reset current page
    await tester.tap(find.byIcon(Icons.zoom_in_rounded));
    await _pumpUntilFound(tester, find.text('120%'));
    expect(find.text('120%'), findsOneWidget);
    expect(find.text('Page 2 of 4'), findsWidgets);
  });

  testWidgets('large 20-page PDF renders lazily', (tester) async {
    final renderedPages = <int>[];
    PdfReaderScreen.pageRendererOverride = (bytes, pageNum, totalPages) async {
      renderedPages.add(pageNum);
      return _kSamplePng;
    };

    final file = (await tester.runAsync(
      () => _createTempPdf(tempDir, 'large_20.pdf', 20),
    ))!;

    await tester.pumpWidget(
      MaterialApp(
        home: PdfReaderScreen(
          initialFile: file,
          initialFileName: 'large_20.pdf',
        ),
      ),
    );
    await _pumpUntilFound(tester, find.text('Page 1 of 20'));

    expect(find.text('Page 1 of 20'), findsWidgets);
    expect(renderedPages.length, lessThan(10));
  });

  testWidgets('reopening a document restores valid saved page', (tester) async {
    final file = (await tester.runAsync(
      () => _createTempPdf(tempDir, 'reopen.pdf', 4),
    ))!;

    await tester.pumpWidget(
      MaterialApp(
        home: PdfReaderScreen(initialFile: file, initialFileName: 'reopen.pdf'),
      ),
    );
    await _pumpUntilFound(tester, find.text('Page 1 of 4'));

    await tester.tap(find.byIcon(Icons.arrow_forward_ios_rounded));
    await _pumpUntilFound(tester, find.text('Page 2 of 4'));
    await tester.tap(find.byIcon(Icons.arrow_forward_ios_rounded));
    await _pumpUntilFound(tester, find.text('Page 3 of 4'));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(
        home: PdfReaderScreen(initialFile: file, initialFileName: 'reopen.pdf'),
      ),
    );
    await _pumpUntilFound(tester, find.text('Page 3 of 4'));
    expect(find.text('Page 3 of 4'), findsWidgets);
  });

  testWidgets('corrupted PDF shows explicit error state with Retry action', (
    tester,
  ) async {
    final corrupt = File('${tempDir.path}/corrupt.pdf');
    await tester.runAsync(
      () => corrupt.writeAsString('NOT_A_VALID_PDF_STREAM', flush: true),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: PdfReaderScreen(
          initialFile: corrupt,
          initialFileName: 'corrupt.pdf',
        ),
      ),
    );
    await _pumpUntilFound(tester, find.text('Unable to Open PDF'));

    expect(find.text('Unable to Open PDF'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Choose Another PDF'), findsOneWidget);
  });

  testWidgets('password-protected PDF prompts for unlock password', (
    tester,
  ) async {
    final locked = (await tester.runAsync(
      () => _createTempPdf(tempDir, 'locked.pdf', 2, password: 'secret'),
    ))!;

    await tester.pumpWidget(
      MaterialApp(
        home: PdfReaderScreen(
          initialFile: locked,
          initialFileName: 'locked.pdf',
        ),
      ),
    );
    await _pumpUntilFound(tester, find.text('Password Protected'));

    expect(find.text('Password Protected'), findsOneWidget);
    expect(find.text('Unlock'), findsOneWidget);
  });
}
