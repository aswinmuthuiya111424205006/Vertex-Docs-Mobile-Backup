import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/models/pdf_annotation_model.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_annotator_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_annotator_engine.dart';

Future<File> _createSamplePdf(Directory dir, String name) async {
  final doc = sf.PdfDocument();
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
  for (int i = 1; i <= 2; i++) {
    final page = doc.pages.add();
    page.graphics.drawString(
      'Vertex Docs Regression Page $i - Deep Learning Notes',
      font,
      bounds: const Rect.fromLTWH(40, 40, 480, 30),
    );
  }
  final bytes = await doc.save();
  doc.dispose();
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PdfCoordinateTransform maps canvas <-> PDF coordinates accurately', () {
    const pageSize = Size(595, 842);
    const canvasSize = Size(297.5, 421);
    final pdfPt = PdfCoordinateTransform.canvasToPdf(
      const Offset(100, 150),
      canvasSize,
      pageSize,
    );
    expect(pdfPt.dx, closeTo(200, 0.5));
    expect(pdfPt.dy, closeTo(300, 0.5));
    expect(PdfCoordinateTransform.safePageSize(Size.zero), const Size(595, 842));
  });

  test(
    'PdfAnnotatorEngine embeds all annotation types and preserves original PDF content on reopen',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('annot_val_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => tempDir.path,
          );
      try {
        final srcFile = await _createSamplePdf(tempDir, 'sample_notes.pdf');
        final now = DateTime.now();

        final annotations = <PdfAnnotationItem>[
          PdfAnnotationItem(
            id: 'a1',
            type: PdfAnnotationType.highlight,
            pageNumber: 1,
            rect: const Rect.fromLTWH(40, 40, 180, 20),
            color: const Color(0xFFFFD54F),
            createdAt: now,
          ),
          PdfAnnotationItem(
            id: 'a2',
            type: PdfAnnotationType.underline,
            pageNumber: 1,
            rect: const Rect.fromLTWH(40, 70, 160, 18),
            color: const Color(0xFF00A844),
            createdAt: now,
          ),
          PdfAnnotationItem(
            id: 'a3',
            type: PdfAnnotationType.strikeOut,
            pageNumber: 1,
            rect: const Rect.fromLTWH(40, 100, 160, 18),
            color: const Color(0xFFE53935),
            createdAt: now,
          ),
          PdfAnnotationItem(
            id: 'a4',
            type: PdfAnnotationType.pen,
            pageNumber: 1,
            rect: Rect.zero,
            points: const [Offset(50, 150), Offset(120, 180), Offset(180, 160)],
            color: const Color(0xFF1E88E5),
            strokeWidth: 3.0,
            createdAt: now,
          ),
          PdfAnnotationItem(
            id: 'a5',
            type: PdfAnnotationType.stickyNote,
            pageNumber: 1,
            rect: const Rect.fromLTWH(250, 200, 24, 24),
            text: 'Review theorem proof',
            color: const Color(0xFFFFB300),
            createdAt: now,
          ),
          PdfAnnotationItem(
            id: 'a6',
            type: PdfAnnotationType.rectangle,
            pageNumber: 2,
            rect: const Rect.fromLTWH(60, 120, 140, 60),
            color: const Color(0xFF003B20),
            strokeWidth: 2.0,
            createdAt: now,
          ),
          PdfAnnotationItem(
            id: 'a7',
            type: PdfAnnotationType.circle,
            pageNumber: 2,
            rect: const Rect.fromLTWH(220, 120, 80, 80),
            color: const Color(0xFF8E24AA),
            strokeWidth: 2.5,
            createdAt: now,
          ),
          PdfAnnotationItem(
            id: 'a8',
            type: PdfAnnotationType.arrow,
            pageNumber: 2,
            rect: const Rect.fromLTWH(80, 220, 120, 40),
            points: const [Offset(80, 220), Offset(200, 260)],
            color: const Color(0xFFD81B60),
            strokeWidth: 2.0,
            createdAt: now,
          ),
        ];

        final result = await PdfAnnotatorEngine.applyAnnotations(
          file: srcFile,
          annotations: annotations,
        );

        expect(result.pageCount, 2);
        expect(result.totalAnnotationsApplied, 8);
        expect(result.document.storagePath, isNotNull);

        final savedFile = File(result.document.storagePath!);
        expect(await savedFile.exists(), isTrue);

        // Reopen saved PDF and verify original text + page count are intact
        final savedBytes = await savedFile.readAsBytes();
        final reopened = sf.PdfDocument(inputBytes: savedBytes);
        expect(reopened.pages.count, 2);
        final text = sf.PdfTextExtractor(reopened).extractText();
        reopened.dispose();

        expect(text, contains('Vertex Docs Regression Page 1'));
        expect(text, contains('Vertex Docs Regression Page 2'));
      } finally {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            );
        await tempDir.delete(recursive: true);
      }
    },
  );

  testWidgets('PdfAnnotatorScreen renders tool UI cleanly', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PdfAnnotatorScreen()));
    expect(find.text('PDF Annotator'), findsOneWidget);
  });
}
