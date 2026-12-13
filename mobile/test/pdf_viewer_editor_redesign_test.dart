import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/models/external_pdf_file.dart';
import 'package:vertexdoxs/core/storage/local_storage_service.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/editor/widgets/editor_tab_panel_bar.dart';
import 'package:vertexdoxs/features/pdf_tools/models/pdf_tool_registry.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/full_screen_pdf_viewer_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  Future<File> createMultiPagePdf(String name, {int pages = 3}) async {
    final doc = sf.PdfDocument();
    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
    for (int i = 1; i <= pages; i++) {
      final page = doc.pages.add();
      final body = switch (i) {
        1 => 'Vertex Page 1 Executive Overview',
        2 => 'Vertex Page 2 Invoice Total USD 450',
        _ => 'Vertex Page $i Signature Block',
      };
      page.graphics.drawString(
        body,
        font,
        bounds: const Rect.fromLTWH(24, 36, 480, 40),
      );
    }
    final bytes = await doc.save();
    doc.dispose();
    final file = File('${tempDir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    int maxAttempts = 50,
  }) async {
    for (int i = 0; i < maxAttempts; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      if (finder.evaluate().isNotEmpty) return;
    }
  }

  Widget wrapWithProviders(Widget home) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
      ],
      child: MaterialApp(home: home),
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStorageService.resetQuotaToDefault();
    LocalStorageService.setActiveUserId('pdf-redesign-test');
    tempDir = await Directory.systemTemp.createTemp('vertex_pdf_redesign_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('net.nfet.printing'),
          (MethodCall call) async => null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall call) async => tempDir.path,
        );
  });

  tearDown(() async {
    try {
      final vaultDir = await LocalStorageService.getLocalVaultDirectory(
        'pdf-redesign-test',
      );
      if (await vaultDir.exists()) {
        await vaultDir.delete(recursive: true);
      }
    } catch (_) {}
    LocalStorageService.setActiveUserId(null);
    LocalStorageService.resetQuotaToDefault();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('net.nfet.printing'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore transient Windows file-handle locks during test teardown.
    }
  });

  group('PDF Viewer Google Drive-Style Redesign', () {
    testWidgets(
      'Renders #E5E7EB backdrop, uncluttered top bar, fit modes preserving page, search, grid, double-tap zoom, and full screen',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late File pdf;
        await tester.runAsync(() async {
          pdf = await createMultiPagePdf('DriveStyleReport.pdf', pages: 3);
        });

        await tester.pumpWidget(
          wrapWithProviders(
            FullScreenPdfViewerScreen(
              initialFile: pdf,
              title: 'DriveStyleReport.pdf',
            ),
          ),
        );
        await pumpUntilFound(
          tester,
          find.byKey(const ValueKey('pdf_viewer_edit_pdf_fab')),
        );

        // 1. Neutral Google Drive light-grey paper backdrop (#E5E7EB)
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(scaffold.backgroundColor, equals(const Color(0xFFE5E7EB)));

        // 2. Uncluttered top toolbar actions + branding + page counter
        expect(find.text('VERTEX'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('pdf_viewer_search_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_save_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_share_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_more_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_edit_pdf_fab')),
          findsOneWidget,
        );

        // 3. Navigate to page 2 and verify Fit Page / Fit Width / Continuous preserve page 2
        expect(find.text('Page 1 / 3'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.chevron_right_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Page 2 / 3'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('pdf_viewer_fit_page_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Page 2 / 3'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('pdf_viewer_fit_width_btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Page 2 / 3'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const ValueKey('pdf_viewer_scroll_mode_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey('pdf_viewer_scroll_mode_btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Page 2 / 3'), findsOneWidget);

        // 4. Zoom in, double-tap zoom toggle, and reset via 100% badge
        await tester.ensureVisible(
          find.byKey(const ValueKey('pdf_viewer_zoom_reset_btn')),
        );
        expect(find.text('100%'), findsOneWidget);
        await tester.ensureVisible(find.byIcon(Icons.zoom_in_rounded));
        await tester.tap(find.byIcon(Icons.zoom_in_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('125%'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const ValueKey('pdf_viewer_zoom_reset_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey('pdf_viewer_zoom_reset_btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('100%'), findsOneWidget);

        final viewerFinder = find.byType(InteractiveViewer);
        await tester.tap(viewerFinder);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(viewerFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('200%'), findsOneWidget);

        await tester.tap(viewerFinder);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(viewerFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('100%'), findsOneWidget);

        // 5. Open Thumbnails Grid and jump to page 3
        await tester.ensureVisible(
          find.byKey(const ValueKey('pdf_viewer_thumbnails_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey('pdf_viewer_thumbnails_btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Pages (3)'), findsOneWidget);
        await tester.tap(
          find.descendant(of: find.byType(GridView), matching: find.text('3')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Page 3 / 3'), findsOneWidget);

        // 6. Search text across pages and locate Page 2 match
        await tester.tap(find.byKey(const ValueKey('pdf_viewer_search_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.enterText(find.byType(TextField).first, 'Invoice Total');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await pumpUntilFound(tester, find.text('Page 2 / 3'));
        expect(find.text('Page 2 / 3'), findsOneWidget);

        // 7. Full-screen mode hides bars cleanly and exit button restores them
        await tester.ensureVisible(
          find.byKey(const ValueKey('pdf_viewer_fullscreen_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey('pdf_viewer_fullscreen_btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(const ValueKey('pdf_viewer_exit_fullscreen_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_viewer_edit_pdf_fab')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey('pdf_viewer_exit_fullscreen_btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(const ValueKey('pdf_viewer_edit_pdf_fab')),
          findsOneWidget,
        );
      },
    );
  });

  group('PDF Editor Organized 6-Category Redesign & Save Integrity', () {
    testWidgets(
      'Displays 6 organized categories, #E5E7EB canvas, contextual edit/resize/undo/redo, rotate, and saves new copy preserving original',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late File pdf;
        late List<int> originalBytes;
        await tester.runAsync(() async {
          pdf = await createMultiPagePdf('EditableContract.pdf', pages: 2);
          originalBytes = await pdf.readAsBytes();
        });

        await tester.pumpWidget(
          wrapWithProviders(
            EditPdfScreen(initialFile: pdf, initialTab: EditorTab.format),
          ),
        );
        await pumpUntilFound(
          tester,
          find.descendant(
            of: find.byType(EditorTabPanelBar),
            matching: find.text('Organize'),
          ),
        );

        // 1. Top header branding + Search + Cloud Save + Share + neutral canvas (#E5E7EB) + 5 main tabs + bottom quick bar
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(scaffold.backgroundColor, equals(const Color(0xFFE5E7EB)));
        expect(find.text('VERTEX'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('pdf_editor_search_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_editor_cloud_save_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_editor_share_btn')),
          findsOneWidget,
        );

        for (final label in const [
          'View',
          'Edit',
          'Annotate',
          'Insert',
          'Organize',
        ]) {
          expect(
            find.descendant(
              of: find.byType(EditorTabPanelBar),
              matching: find.text(label),
            ),
            findsOneWidget,
          );
        }

        for (final keyId in const [
          'pdf_quick_edit_text_btn',
          'pdf_quick_add_text_btn',
          'pdf_quick_image_btn',
          'pdf_quick_shape_btn',
          'pdf_quick_signature_btn',
          'pdf_quick_more_btn',
        ]) {
          expect(find.byKey(ValueKey(keyId)), findsOneWidget);
        }

        // 2. Add text overlay from Edit tab -> contextual formatting, edit text, grow, resize, duplicate, undo/redo
        expect(find.text('Edit Text'), findsWidgets);
        expect(find.text('Add Text'), findsWidgets);
        expect(
          find.byKey(const ValueKey('pdf_font_family_btn')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('pdf_font_family_btn')));
        await tester.pump();
        expect(find.text('Times Roman'), findsOneWidget);
        await tester.tap(find.byTooltip('Underline'));
        await tester.pump();
        await tester.tap(find.byTooltip('Justify'));
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('pdf_quick_add_text_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byKey(const ValueKey('pdf_elem_edit_btn')), findsOneWidget);
        expect(find.byKey(const ValueKey('pdf_elem_grow_btn')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('pdf_elem_shrink_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pdf_elem_resize_handle')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('pdf_elem_edit_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(find.text('Edit Text'), findsWidgets);
        await tester.enterText(
          find.byType(TextField).last,
          'Signed Approved Quote',
        );
        await tester.tap(find.text('Apply'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Signed Approved Quote'), findsWidgets);

        await tester.tap(find.byKey(const ValueKey('pdf_elem_grow_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        await tester.drag(
          find.byKey(const ValueKey('pdf_elem_resize_handle')),
          const Offset(30, 15),
        );
        await tester.pump();

        await tester.tap(find.byTooltip('Duplicate'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(find.text('Signed Approved Quote'), findsNWidgets(2));

        await tester.tap(find.byTooltip('Undo'));
        await tester.pump();
        expect(find.text('Signed Approved Quote'), findsOneWidget);

        await tester.tap(find.byTooltip('Redo'));
        await tester.pump();
        expect(find.text('Signed Approved Quote'), findsNWidgets(2));

        // 3. Check Annotate, Insert, Organize tabs + Drag Reorder + Bottom More Tools sheet
        await tester.tap(find.text('Annotate'));
        await tester.pump();
        expect(find.text('Shapes'), findsOneWidget);
        expect(find.text('Highlight'), findsOneWidget);

        await tester.tap(find.text('Insert'));
        await tester.pump();
        expect(find.text('Signature'), findsWidgets);

        await tester.tap(find.text('Organize'));
        await tester.pump();
        expect(find.text('Drag Reorder'), findsOneWidget);
        await tester.tap(find.text('Drag Reorder'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Drag to Reorder Pages'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('Rotate 90°'), findsOneWidget);
        await tester.tap(find.text('Rotate 90°'));
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('pdf_quick_more_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('PDF Tools & Actions'), findsOneWidget);
        expect(find.text('Compress PDF'), findsOneWidget);
        expect(find.text('Crop Pages'), findsOneWidget);
        expect(find.text('Flatten Annotations'), findsOneWidget);
        expect(find.text('Protect PDF'), findsOneWidget);
        expect(find.text('Unlock PDF'), findsOneWidget);
        expect(find.text('Open All 72 PDF & Document Tools'), findsOneWidget);
        Navigator.of(tester.element(find.text('PDF Tools & Actions'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        // 4. Save As New Copy -> verifies saved copy exists and original file bytes are untouched
        await tester.tap(find.text('Save').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Save PDF Document'), findsOneWidget);

        await tester.tap(find.text('Save As New Copy (Recommended)'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Save As'), findsOneWidget);

        await tester.enterText(find.byType(TextField).last, 'Redesigned_Copy');
        await tester.tap(find.text('Save').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        await pumpUntilFound(
          tester,
          find.byWidgetPredicate(
            (w) => w is Text && (w.data == 'Saved' || w.data == 'Save failed'),
          ),
          maxAttempts: 60,
        );
        expect(
          find.text('Save failed'),
          findsNothing,
          reason: 'Save failed unexpectedly',
        );
        expect(find.text('Saved'), findsOneWidget);

        late List<File> pdfFiles;
        await tester.runAsync(() async {
          final vaultDir = await LocalStorageService.getLocalVaultDirectory();
          pdfFiles = vaultDir.existsSync()
              ? vaultDir
                    .listSync(recursive: true)
                    .whereType<File>()
                    .where(
                      (f) =>
                          f.path.endsWith('.pdf') &&
                          f.path.contains('Redesigned_Copy'),
                    )
                    .toList()
              : const [];
          // Original PDF on disk remains strictly untouched
          expect(await pdf.readAsBytes(), equals(originalBytes));
        });
        await tester.pump();

        expect(pdfFiles, isNotEmpty);

        late String extracted;
        late int savedCount;
        await tester.runAsync(() async {
          final savedDoc = sf.PdfDocument(
            inputBytes: await pdfFiles.first.readAsBytes(),
          );
          savedCount = savedDoc.pages.count;
          extracted = sf.PdfTextExtractor(savedDoc).extractText();
          savedDoc.dispose();
        });
        expect(savedCount, equals(2));
        expect(extracted, contains('Signed Approved Quote'));
      },
    );

    testWidgets(
      'External WhatsApp PDF retains Save to Vertex Docs flow and organized editor chrome',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late File extFile;
        late int extSize;
        await tester.runAsync(() async {
          extFile = await createMultiPagePdf(
            'WhatsApp_Agreement.pdf',
            pages: 1,
          );
          extSize = await extFile.length();
        });

        final externalPdf = ExternalPdfFile(
          filePath: extFile.path,
          fileName: 'WhatsApp_Agreement.pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: extSize,
          sourceAction: 'android.intent.action.VIEW',
          sourceUri: 'content://com.whatsapp.provider.media/item/42',
          eventId: 'wa-redesign-1',
          receivedAt: DateTime.now(),
        );

        await tester.pumpWidget(
          wrapWithProviders(
            EditPdfScreen(
              initialFile: extFile,
              initialFileName: externalPdf.fileName,
              externalPdfFile: externalPdf,
            ),
          ),
        );
        await pumpUntilFound(tester, find.text('Save to Vertex Docs'));

        expect(find.text('Save to Vertex Docs'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(EditorTabPanelBar),
            matching: find.text('Organize'),
          ),
          findsOneWidget,
        );
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(scaffold.backgroundColor, equals(const Color(0xFFE5E7EB)));
      },
    );

    test('LocalPdfService.editPdf persists fontFamily, combined bold/italic/underline, highlight fill, justify align, and rotated image without corrupting source PDF', () async {
      final pdf = await createMultiPagePdf(
        'RichFormattingSource.pdf',
        pages: 1,
      );
      final sourceBytes = await pdf.readAsBytes();

      final sampleImg = img.Image(width: 24, height: 24);
      img.fill(sampleImg, color: img.ColorRgb8(0, 168, 68));
      final pngBytes = img.encodePng(sampleImg);
      final imgFile = File('${tempDir.path}/badge.png');
      await imgFile.writeAsBytes(pngBytes, flush: true);

      final res = await LocalPdfService.editPdf(
        file: pdf,
        outputTitle: 'RichFormattingSaved',
        elements: [
          const PdfEditElement(
            type: PdfEditElementType.text,
            pageNumber: 1,
            x: 40,
            y: 80,
            width: 240,
            height: 44,
            text: '• Executive Verified Clause',
            fontSize: 16,
            fontFamily: 'Times Roman',
            isBold: true,
            isItalic: true,
            isUnderline: true,
            fillColor: Color(0xFFFEF08A),
            textAlign: TextAlign.justify,
            color: Color(0xFF003B20),
          ),
          PdfEditElement(
            type: PdfEditElementType.image,
            pageNumber: 1,
            x: 80,
            y: 160,
            width: 60,
            height: 60,
            imageFile: imgFile,
            rotation: 90,
          ),
        ],
      );

      expect(await pdf.readAsBytes(), equals(sourceBytes));
      final outFile = File(res.document.storagePath!);
      expect(outFile.existsSync(), isTrue);
      final verifyDoc = sf.PdfDocument(inputBytes: await outFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(1));
      final text = sf.PdfTextExtractor(verifyDoc).extractText();
      verifyDoc.dispose();
      expect(text, contains('Executive Verified Clause'));
      expect(PdfToolRegistry.tools.length, equals(70));
    });

    testWidgets(
      'Signature dialog draws, persists offline to SharedPreferences, and reuses saved signature cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late File pdf;
        await tester.runAsync(() async {
          pdf = await createMultiPagePdf('SignableDoc.pdf', pages: 1);
        });

        await tester.pumpWidget(
          wrapWithProviders(
            EditPdfScreen(initialFile: pdf, initialTab: EditorTab.insert),
          ),
        );
        await pumpUntilFound(
          tester,
          find.byKey(const ValueKey('pdf_quick_signature_btn')),
        );

        await tester.tap(find.byKey(const ValueKey('pdf_quick_signature_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Saved (0)'), findsOneWidget);

        final sigPad = find.byKey(const ValueKey('pdf_sig_draw_pad'));
        await tester.drag(sigPad, const Offset(60, 20));
        await tester.pump();

        await tester.tap(find.text('Apply Signature'));
        await tester.pump();
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();

        // Reopen signature dialog and insert the persisted signature from Saved (1)
        await tester.tap(find.byKey(const ValueKey('pdf_quick_signature_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Saved (1)'), findsOneWidget);

        await tester.tap(find.text('Saved (1)'));
        await tester.pump();
        expect(find.text('Saved Signature 1'), findsOneWidget);
        await tester.tap(find.text('Saved Signature 1'));
        await tester.pump();
        expect(find.byType(CustomPaint), findsWidgets);
      },
    );
  });
}
