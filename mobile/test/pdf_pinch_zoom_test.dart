import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';

Future<File> _createTestPdf(Directory dir, String name, {int pages = 5}) async {
  final doc = sf.PdfDocument();
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
  for (int i = 1; i <= pages; i++) {
    final page = doc.pages.add();
    page.graphics.drawString(
      'Vertex Docs Pinch Zoom Page $i',
      font,
      bounds: const Rect.fromLTWH(40, 40, 400, 30),
    );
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
    tempDir = await Directory.systemTemp.createTemp('vertex_pinch_zoom_');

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

  Future<void> pumpEditor(WidgetTester tester, File pdfFile) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DocumentProvider(),
        child: MaterialApp(
          home: EditPdfScreen(
            initialFile: pdfFile,
            initialFileName: pdfFile.uri.pathSegments.last,
          ),
        ),
      ),
    );
    await pumpUntilLoaded(tester);
  }

  testWidgets(
    '1. One-finger scroll at 1.0x scrolls pages without accidental zoom',
    (tester) async {
      late File pdf;
      await tester.runAsync(() async {
        pdf = await _createTestPdf(tempDir, 'scroll_5.pdf', pages: 5);
      });
      await pumpEditor(tester, pdf);

      final ivFinder = find.byType(InteractiveViewer);
      expect(ivFinder, findsOneWidget);
      final iv = tester.widget<InteractiveViewer>(ivFinder);
      expect(iv.panEnabled, isFalse);

      final center = tester.getCenter(ivFinder);
      await tester.dragFrom(center, const Offset(0, -520));
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsOneWidget);
      expect(find.text('Page 1 / 5'), findsNothing);
    },
  );

  testWidgets(
    '2 & 3. Two-finger pinch zooms around midpoint and keeps focal point stable',
    (tester) async {
      late File pdf;
      await tester.runAsync(() async {
        pdf = await _createTestPdf(tempDir, 'pinch_3.pdf', pages: 3);
      });
      await pumpEditor(tester, pdf);

      final ivFinder = find.byType(InteractiveViewer);
      final rect = tester.getRect(ivFinder);
      final focal = Offset(
        rect.left + rect.width * 0.72,
        rect.top + rect.height * 0.65,
      );

      final p1Start = focal + const Offset(-20, 0);
      final p2Start = focal + const Offset(20, 0);
      final g1 = await tester.startGesture(p1Start, pointer: 1);
      final g2 = await tester.startGesture(p2Start, pointer: 2);
      await tester.pump();

      // Spread fingers outward around focal midpoint
      await g1.moveBy(const Offset(-55, -25));
      await g2.moveBy(const Offset(55, 25));
      await tester.pump();
      await g1.moveBy(const Offset(-45, -20));
      await g2.moveBy(const Offset(45, 20));
      await tester.pump();

      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();

      final iv = tester.widget<InteractiveViewer>(ivFinder);
      final matrix = iv.transformationController!.value;
      final scale = matrix.getMaxScaleOnAxis();
      expect(scale, greaterThan(1.15));

      // Focal point is in lower-right quadrant, so translation must shift negatively
      // (must NOT stay at 0,0 top-left origin).
      final translation = matrix.getTranslation();
      expect(translation.x, lessThan(-5.0));
      expect(translation.y, lessThan(-5.0));
    },
  );

  testWidgets(
    '4. Double-tap zooms smoothly around tap position and toggles back to 100%',
    (tester) async {
      late File pdf;
      await tester.runAsync(() async {
        pdf = await _createTestPdf(tempDir, 'double_tap.pdf', pages: 2);
      });
      await pumpEditor(tester, pdf);

      final ivFinder = find.byType(InteractiveViewer);
      final rect = tester.getRect(ivFinder);
      final tapPoint = Offset(
        rect.left + rect.width * 0.58,
        rect.top + rect.height * 0.65,
      );

      // Double tap at bottom-right area
      await tester.tapAt(tapPoint);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(tapPoint);
      await tester.pumpAndSettle();

      expect(find.text('200%'), findsOneWidget);
      final zoomedMatrix = tester
          .widget<InteractiveViewer>(ivFinder)
          .transformationController!
          .value;
      expect(zoomedMatrix.getTranslation().x, lessThan(-10.0));
      expect(zoomedMatrix.getTranslation().y, lessThan(-10.0));

      // Double tap again to reset to 100%
      await tester.tapAt(tapPoint);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(tapPoint);
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsOneWidget);
    },
  );

  testWidgets('5. Toolbar zoom in, zoom out, and reset stay synchronized', (
    tester,
  ) async {
    late File pdf;
    await tester.runAsync(() async {
      pdf = await _createTestPdf(tempDir, 'toolbar_zoom.pdf', pages: 2);
    });
    await pumpEditor(tester, pdf);

    expect(find.text('100%'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.zoom_in_rounded));
    await tester.pump();
    expect(find.text('125%'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.zoom_out_rounded));
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.zoom_in_rounded));
    await tester.pump();
    expect(find.text('125%'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.fit_screen_rounded));
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);
  });

  testWidgets('6 & 7. Page navigation and Draw annotation mode work cleanly', (
    tester,
  ) async {
    late File pdf;
    await tester.runAsync(() async {
      pdf = await _createTestPdf(tempDir, 'nav_draw.pdf', pages: 4);
    });
    await pumpEditor(tester, pdf);

    expect(find.text('Page 1 / 4'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Page 2 / 4'), findsOneWidget);

    // Open Shape & Drawing sheet and tap Freehand Pen to enable drawing mode
    await tester.tap(find.byKey(const ValueKey('pdf_quick_shape_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Freehand Pen'));
    await tester.pumpAndSettle();

    expect(find.text('Drawing On'), findsOneWidget);
    final iv = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    expect(iv.scaleEnabled, isFalse);
    expect(iv.panEnabled, isFalse);
  });
}
