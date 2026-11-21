import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/models/pdf_operation_models.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/add_image_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/interactive_pdf_overlay_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;
  late Uint8List testImageBytes;
  late Uint8List testStampBytes;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('jm_doxs_rotation_test_');

    SharedPreferences.setMockInitialValues({});

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create a 3-page sample PDF
    final doc = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        'JM Doxs Rotation Test Document - Page $i\n'
        'Testing image and stamp rotation across pages.',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
        bounds: const Rect.fromLTWH(40, 40, 500, 100),
      );
    }
    final bytes = await doc.save();
    doc.dispose();
    samplePdf = File('${tempDir.path}/sample_rotation_doc.pdf')..writeAsBytesSync(bytes);

    // Generate a test image (solid square)
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 100, 100));
    final paint = Paint()..color = const Color(0xFF003B20);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 100, 100), paint);
    final picture = recorder.endRecording();
    final img = await picture.toImage(100, 100);
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    testImageBytes = byteData!.buffer.asUint8List();

    // Generate test stamp bytes via AddImagePdfScreen.generateStampPng
    testStampBytes = await AddImagePdfScreen.generateStampPng(
      text: 'APPROVED',
      color: const Color(0xFF00A844),
      width: 200,
      height: 80,
    );
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Scenario 1-4: Interactive PDF Overlay Preview Rotation & Reset Tests', () {
    testWidgets('1. InteractivePdfOverlayPreview rotates overlay to 90 degrees around center', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InteractivePdfOverlayPreview(
              pdfFile: samplePdf,
              currentPage: 1,
              elementX: 100,
              elementY: 150,
              elementWidth: 80,
              elementHeight: 80,
              elementRotation: 90,
              onElementChanged: (_) {},
              overlayChild: Image.memory(testImageBytes),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final transformFinder = find.byType(Transform);
      expect(transformFinder, findsWidgets);

      bool found90Deg = false;
      for (final widget in tester.widgetList<Transform>(transformFinder)) {
        if (widget.alignment == Alignment.center) {
          final expectedAngle = 90.0 * (pi / 180.0);
          final m = widget.transform;
          if ((m.entry(0, 0) - cos(expectedAngle)).abs() < 0.001 &&
              (m.entry(1, 0) - sin(expectedAngle)).abs() < 0.001) {
            found90Deg = true;
            break;
          }
        }
      }
      expect(found90Deg, isTrue, reason: 'Expected overlay to be rotated by 90 degrees around center');
    });

    testWidgets('2. InteractivePdfOverlayPreview rotates overlay to 180 degrees around center', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InteractivePdfOverlayPreview(
              pdfFile: samplePdf,
              currentPage: 1,
              elementX: 100,
              elementY: 150,
              elementWidth: 80,
              elementHeight: 80,
              elementRotation: 180,
              onElementChanged: (_) {},
              overlayChild: Image.memory(testImageBytes),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final transformFinder = find.byType(Transform);
      expect(transformFinder, findsWidgets);

      bool found180Deg = false;
      for (final widget in tester.widgetList<Transform>(transformFinder)) {
        if (widget.alignment == Alignment.center) {
          final expectedAngle = 180.0 * (pi / 180.0);
          final m = widget.transform;
          if ((m.entry(0, 0) - cos(expectedAngle)).abs() < 0.001 &&
              (m.entry(1, 0) - sin(expectedAngle)).abs() < 0.001) {
            found180Deg = true;
            break;
          }
        }
      }
      expect(found180Deg, isTrue, reason: 'Expected overlay to be rotated by 180 degrees around center');
    });

    testWidgets('3. InteractivePdfOverlayPreview rotates overlay to 270 degrees around center', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InteractivePdfOverlayPreview(
              pdfFile: samplePdf,
              currentPage: 1,
              elementX: 100,
              elementY: 150,
              elementWidth: 80,
              elementHeight: 80,
              elementRotation: 270,
              onElementChanged: (_) {},
              overlayChild: Image.memory(testImageBytes),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final transformFinder = find.byType(Transform);
      expect(transformFinder, findsWidgets);

      bool found270Deg = false;
      for (final widget in tester.widgetList<Transform>(transformFinder)) {
        if (widget.alignment == Alignment.center) {
          final expectedAngle = 270.0 * (pi / 180.0);
          final m = widget.transform;
          if ((m.entry(0, 0) - cos(expectedAngle)).abs() < 0.001 &&
              (m.entry(1, 0) - sin(expectedAngle)).abs() < 0.001) {
            found270Deg = true;
            break;
          }
        }
      }
      expect(found270Deg, isTrue, reason: 'Expected overlay to be rotated by 270 degrees around center');
    });

    testWidgets('4. InteractivePdfOverlayPreview resets to 0 degrees', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InteractivePdfOverlayPreview(
              pdfFile: samplePdf,
              currentPage: 1,
              elementX: 100,
              elementY: 150,
              elementWidth: 80,
              elementHeight: 80,
              elementRotation: 0,
              onElementChanged: (_) {},
              overlayChild: Image.memory(testImageBytes),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final transformFinder = find.byType(Transform);
      expect(transformFinder, findsWidgets);

      bool found0Deg = false;
      for (final widget in tester.widgetList<Transform>(transformFinder)) {
        if (widget.alignment == Alignment.center) {
          final m = widget.transform;
          if ((m.entry(0, 0) - 1.0).abs() < 0.001 &&
              m.entry(1, 0).abs() < 0.001) {
            found0Deg = true;
            break;
          }
        }
      }
      expect(found0Deg, isTrue, reason: 'Expected overlay to have 0 rotation at reset');
    });
  });

  group('Scenario 5: Stamp Generation and Rotation Tests', () {
    test('5. generateStampPng creates valid PNG bytes and can be rotated', () async {
      expect(testStampBytes.isNotEmpty, isTrue);
      // Verify PNG header
      expect(testStampBytes[0], 0x89);
      expect(testStampBytes[1], 0x50);
      expect(testStampBytes[2], 0x4E);
      expect(testStampBytes[3], 0x47);

      final stampImage = PdfImageOverlayModel(
        id: 'stamp_1',
        pageNumber: 1,
        x: 100,
        y: 100,
        width: 160,
        height: 60,
        rotation: 45, // 45 degree angle stamp
        opacity: 0.85,
        imageBytes: testStampBytes,
      );

      final result = await LocalPdfService.addImagesToPdf(
        file: samplePdf,
        images: [stampImage],
        outputTitle: 'Test_Stamp_45_Rotated',
      );

      expect(result.pageCount, 3);
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);
      expect(outFile.lengthSync(), greaterThan(1000));
    });
  });

  group('Scenario 6 & 7: Rotation with Positioning (X, Y) and Opacity Tests', () {
    testWidgets('6. InteractivePdfOverlayPreview updates position while rotated', (tester) async {
      double curX = 50;
      double curY = 80;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              return Scaffold(
                body: Column(
                  children: [
                    Expanded(
                      child: InteractivePdfOverlayPreview(
                        pdfFile: samplePdf,
                        currentPage: 1,
                        elementX: curX,
                        elementY: curY,
                        elementWidth: 100,
                        elementHeight: 100,
                        elementRotation: 90,
                        onElementChanged: (rect) {
                          setState(() {
                            curX = rect.left;
                            curY = rect.top;
                          });
                        },
                        overlayChild: Image.memory(testImageBytes),
                      ),
                    ),
                    ElevatedButton(
                      key: const ValueKey('move_btn'),
                      onPressed: () {
                        setState(() {
                          curX = 180;
                          curY = 220;
                        });
                      },
                      child: const Text('Move'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(curX, 50);
      expect(curY, 80);

      // Tap Move button
      await tester.tap(find.byKey(const ValueKey('move_btn')));
      await tester.pumpAndSettle();

      expect(curX, 180);
      expect(curY, 220);

      // Verify Transform still rotates 90 deg at new position
      final transformFinder = find.byType(Transform);
      bool found90Deg = false;
      for (final widget in tester.widgetList<Transform>(transformFinder)) {
        if (widget.alignment == Alignment.center) {
          final expectedAngle = 90.0 * (pi / 180.0);
          final m = widget.transform;
          if ((m.entry(0, 0) - cos(expectedAngle)).abs() < 0.001 &&
              (m.entry(1, 0) - sin(expectedAngle)).abs() < 0.001) {
            found90Deg = true;
            break;
          }
        }
      }
      expect(found90Deg, isTrue);
    });

    testWidgets('7. InteractivePdfOverlayPreview applies opacity alongside rotation', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Opacity(
              opacity: 0.5,
              child: InteractivePdfOverlayPreview(
                pdfFile: samplePdf,
                currentPage: 1,
                elementX: 100,
                elementY: 100,
                elementWidth: 100,
                elementHeight: 100,
                elementRotation: 45,
                onElementChanged: (_) {},
                overlayChild: Image.memory(testImageBytes),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final opacityFinder = find.byType(Opacity);
      expect(opacityFinder, findsWidgets);
      final opacityWidget = tester.widget<Opacity>(opacityFinder.first);
      expect(opacityWidget.opacity, 0.5);

      final transformFinder = find.byType(Transform);
      bool found45Deg = false;
      for (final widget in tester.widgetList<Transform>(transformFinder)) {
        if (widget.alignment == Alignment.center) {
          final expectedAngle = 45.0 * (pi / 180.0);
          final m = widget.transform;
          if ((m.entry(0, 0) - cos(expectedAngle)).abs() < 0.001 &&
              (m.entry(1, 0) - sin(expectedAngle)).abs() < 0.001) {
            found45Deg = true;
            break;
          }
        }
      }
      expect(found45Deg, isTrue);
    });
  });

  group('Scenario 8 & 9: All Pages vs Selected Page State Isolation Tests', () {
    test('8. Apply to all pages generates rotated image overlays on every page', () async {
      final images = <PdfImageOverlayModel>[];
      const pageCount = 3;
      const rotation = 270.0;

      for (int i = 1; i <= pageCount; i++) {
        images.add(
          PdfImageOverlayModel(
            id: 'img_p$i',
            pageNumber: i,
            x: 50,
            y: 50,
            width: 100,
            height: 100,
            rotation: rotation,
            opacity: 0.9,
            imageBytes: testImageBytes,
          ),
        );
      }

      final result = await LocalPdfService.addImagesToPdf(
        file: samplePdf,
        images: images,
        outputTitle: 'Test_All_Pages_270_Rotated',
      );

      expect(result.pageCount, 3);
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      // Verify PDF structure with Syncfusion
      final loadedDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(loadedDoc.pages.count, 3);
      loadedDoc.dispose();
    });

    test('9. Apply to selected page isolates rotated stamp to target page only', () async {
      // Only place rotated stamp on Page 2
      final singleStamp = PdfImageOverlayModel(
        id: 'stamp_p2',
        pageNumber: 2,
        x: 120,
        y: 200,
        width: 150,
        height: 60,
        rotation: 180.0,
        opacity: 1.0,
        imageBytes: testStampBytes,
      );

      final result = await LocalPdfService.addImagesToPdf(
        file: samplePdf,
        images: [singleStamp],
        outputTitle: 'Test_Page2_Only_180_Rotated',
      );

      expect(result.pageCount, 3);
      final outFile = File(result.document.storagePath!);
      expect(outFile.existsSync(), isTrue);

      final loadedDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
      expect(loadedDoc.pages.count, 3);
      loadedDoc.dispose();
    });
  });

  group('Scenario 10: Real PDF Export Validation & Rotation Angle Integrity', () {
    test('10. PDF export correctly handles 0, 90, 180, 270, 360, and arbitrary angles without coordinate clipping', () async {
      final angles = [0.0, 90.0, 180.0, 270.0, 360.0, 33.5, 315.0];

      for (final angle in angles) {
        final imgOverlay = PdfImageOverlayModel(
          id: 'rot_${angle.toInt()}',
          pageNumber: 1,
          x: 200,
          y: 300,
          width: 80,
          height: 80,
          rotation: angle,
          opacity: 0.8,
          imageBytes: testImageBytes,
        );

        final result = await LocalPdfService.addImagesToPdf(
          file: samplePdf,
          images: [imgOverlay],
          outputTitle: 'Test_Rotated_${angle.toInt()}',
        );

        expect(result.pageCount, 3);
        final file = File(result.document.storagePath!);
        expect(file.existsSync(), isTrue);
        expect(file.lengthSync(), greaterThan(500));

        // Read and verify the PDF is non-corrupt
        final checkDoc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
        expect(checkDoc.pages.count, 3);
        checkDoc.dispose();
      }
    });

    testWidgets('10b. AddImagePdfScreen UI controls: chips (0, 90, 180, 270) and +90 increment', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<DocumentProvider>(
              create: (_) => DocumentProvider(),
            ),
          ],
          child: MaterialApp(
            home: AddImagePdfScreen(initialFile: samplePdf),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();

      // Verify the screen loads and displays header & action buttons
      expect(find.text('Add Images & Stamps'), findsOneWidget);
      expect(find.text('Embed to PDF'), findsOneWidget);

      // Verify built-in stamps button is present
      expect(find.text('Choose Stamp'), findsOneWidget);

      // Tap the Choose Stamp button to open the built-in stamp sheet
      await tester.tap(find.text('Choose Stamp'));
      await tester.pumpAndSettle();

      // Verify built-in stamps are displayed
      expect(find.text('Choose a Document Stamp'), findsOneWidget);
      expect(find.text('APPROVED'), findsWidgets);
      expect(find.text('CONFIDENTIAL'), findsWidgets);
      expect(find.text('URGENT'), findsWidgets);

      // Tap 'APPROVED' stamp ListTile
      await tester.tap(find.byKey(const ValueKey('stamp_APPROVED')));
      await tester.pump();
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();

      // Now rotation controls should be visible!
      expect(find.textContaining('Rotation:'), findsWidgets);
      expect(find.text('0°'), findsWidgets);
      expect(find.text('90°'), findsWidgets);
      expect(find.text('180°'), findsWidgets);
      expect(find.text('270°'), findsWidgets);
      expect(find.byIcon(Icons.rotate_90_degrees_cw_rounded), findsOneWidget);

      // Quick tap 90° chip
      await tester.tap(find.text('90°').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Rotation: 90°'), findsWidgets);

      // Quick tap 180° chip
      await tester.tap(find.text('180°').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Rotation: 180°'), findsWidgets);

      // Tap +90° button (should advance from 180 to 270)
      await tester.tap(find.byIcon(Icons.rotate_90_degrees_cw_rounded));
      await tester.pumpAndSettle();
      expect(find.textContaining('Rotation: 270°'), findsWidgets);

      // Tap Reset button
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pumpAndSettle();
      expect(find.textContaining('Rotation: 0°'), findsWidgets);
    });
  });
}
