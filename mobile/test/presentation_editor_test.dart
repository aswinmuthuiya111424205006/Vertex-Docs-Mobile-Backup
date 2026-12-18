import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vertexdoxs/features/documents/models/document_permission_model.dart';
import 'package:vertexdoxs/features/presentation/models/presentation_models.dart';
import 'package:vertexdoxs/features/presentation/screens/presentation_editor_screen.dart';
import 'package:vertexdoxs/features/presentation/screens/presentation_slideshow_screen.dart';
import 'package:vertexdoxs/features/presentation/services/presentation_export_service.dart';
import 'package:vertexdoxs/features/presentation/services/presentation_import_service.dart';
import 'package:vertexdoxs/features/presentation/services/presentation_service.dart';

/// Minimal valid 1x1 PNG for image round-trip tests.
final Uint8List _samplePngBytes = Uint8List.fromList(<int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

void main() {
  group('Presentation PPTX Import / Export / Save / Reopen', () {
    test(
      'round-trips slides, text, shapes, tables, images, and transitions',
      () async {
        final deck = PresentationImportService.createBlankDeck(
          fileName: 'Q4_Review.pptx',
        );
        final svc = PresentationService(deck: deck);
        svc.updateObject(
          svc.activeSlide.objects.first.id,
          (o) => o.copyWith(
            text: 'Vertex Q4 Strategy',
            bold: true,
            italic: true,
            underline: true,
            fontSize: 32,
            textColor: const Color(0xFF1B4332),
          ),
        );
        svc.addImage(bytes: _samplePngBytes, ext: 'png');
        svc.addShape(SlideShapeKind.roundedRect);
        svc.addTable(rows: 2, cols: 2);
        svc.updateTableCell(svc.activeSlide.objects.last.id, 1, 1, '98.5%');
        svc.setSlideTransition(SlideTransitionType.fade);
        svc.setSlideBackground(const Color(0xFFF0FDF4));

        svc.addSlide(layout: SlideLayoutType.twoContent);
        svc.updateObject(
          svc.activeSlide.objects.first.id,
          (o) => o.copyWith(text: 'Slide Two Comparison'),
        );

        final exportedBytes = PresentationExportService.exportToPptxBytes(
          svc.deck,
        );
        expect(exportedBytes.length, greaterThan(500));

        final tmpDir = await Directory.systemTemp.createTemp(
          'vertex_pptx_test_',
        );
        try {
          final outFile = File('${tmpDir.path}/Q4_Review.pptx');
          await PresentationExportService.saveToFile(svc.deck, outFile);
          expect(await outFile.exists(), isTrue);

          final reopenedBytes = await outFile.readAsBytes();
          final reopened = PresentationImportService.importBytes(
            reopenedBytes,
            fileName: 'Q4_Review.pptx',
          );

          expect(reopened.slides.length, 2);
          expect(reopened.slides[0].transition, SlideTransitionType.fade);
          expect(
            reopened.slides[0].objects.any(
              (o) =>
                  o.type == SlideObjectType.textBox &&
                  o.text.contains('Vertex Q4 Strategy'),
            ),
            isTrue,
          );
          expect(
            reopened.slides[0].objects.any(
              (o) =>
                  o.type == SlideObjectType.image &&
                  (o.imageBytes?.isNotEmpty ?? false),
            ),
            isTrue,
          );
          expect(
            reopened.slides[0].objects.any(
              (o) => o.type == SlideObjectType.shape,
            ),
            isTrue,
          );
          expect(
            reopened.slides[0].objects.any(
              (o) =>
                  o.type == SlideObjectType.table &&
                  o.tableRows.length == 2 &&
                  o.tableRows[1][1] == '98.5%',
            ),
            isTrue,
          );
          expect(
            reopened.slides[1].objects.any(
              (o) => o.text.contains('Slide Two Comparison'),
            ),
            isTrue,
          );
        } finally {
          await tmpDir.delete(recursive: true);
        }
      },
    );

    test('detects legacy .ppt OLE2 binary header and throws LegacyPptUnsupportedException', () {
      final oleHeader = Uint8List.fromList([
        0xD0,
        0xCF,
        0x11,
        0xE0,
        0xA1,
        0xB1,
        0x1A,
        0xE1,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
      ]);
      expect(
        () => PresentationImportService.importBytes(
          oleHeader,
          fileName: 'legacy.ppt',
        ),
        throwsA(isA<LegacyPptUnsupportedException>()),
      );
    });

    test('exports presentation to valid PDF bytes', () async {
      final deck = PresentationImportService.createBlankDeck(
        fileName: 'Deck.pptx',
      );
      final svc = PresentationService(deck: deck);
      svc.addShape(SlideShapeKind.ellipse);
      svc.addTable(rows: 2, cols: 2);
      final pdfBytes = await PresentationExportService.exportToPdfBytes(
        svc.deck,
      );
      expect(pdfBytes.length, greaterThan(200));
      expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
    });
  });

  group('PresentationService State, Undo/Redo, Slide & Object Ops', () {
    test(
      'supports slide add, duplicate, reorder, hide, delete, and undo/redo',
      () {
        final svc = PresentationService(
          deck: PresentationImportService.createBlankDeck(fileName: 'Ops.pptx'),
        );
        expect(svc.slideCount, 1);

        svc.addSlide(layout: SlideLayoutType.blank);
        expect(svc.slideCount, 2);
        expect(svc.activeSlideIndex, 1);

        svc.duplicateSlide(1);
        expect(svc.slideCount, 3);

        final secondId = svc.deck.slides[1].id;
        svc.reorderSlide(1, 0);
        expect(svc.deck.slides[0].id, secondId);

        svc.toggleHideSlide(0);
        expect(svc.deck.slides[0].isHidden, isTrue);

        expect(svc.deleteSlide(0), isTrue);
        expect(svc.slideCount, 2);

        svc.undo();
        expect(svc.slideCount, 3);
        svc.redo();
        expect(svc.slideCount, 2);
      },
    );

    test('supports object z-order, rotate, table rows/cols, and search', () {
      final svc = PresentationService(
        deck: PresentationImportService.createBlankDeck(
          fileName: 'Objects.pptx',
        ),
      );
      final t1 = svc.addTextBox(text: 'Alpha metric');
      final t2 = svc.addTextBox(text: 'Beta target');

      expect(svc.activeSlide.objects.last.id, t2.id);
      svc.sendBackward(t2.id);
      expect(svc.activeSlide.objects.last.id, isNot(t2.id));
      svc.bringForward(t2.id);
      expect(svc.activeSlide.objects.last.id, t2.id);

      svc.rotateObject(t1.id, 45);
      final rotated = svc.activeSlide.objects.firstWhere((o) => o.id == t1.id);
      expect(rotated.rotationDeg, 45);

      final tbl = svc.addTable(rows: 2, cols: 2);
      svc.addTableRow(tbl.id);
      svc.addTableColumn(tbl.id);
      final updatedTbl = svc.activeSlide.objects.firstWhere(
        (o) => o.id == tbl.id,
      );
      expect(updatedTbl.tableRows.length, 3);
      expect(updatedTbl.tableRows.first.length, 3);

      final matches = svc.search('Alpha');
      expect(matches.length, 1);
      expect(matches.first.slideIndex, 0);
    });
  });

  group('PresentationEditorScreen & Slideshow UI', () {
    testWidgets(
      'opens in View Mode by default and enforces Viewer edit restriction',
      (tester) async {
        final tmpDir = Directory.systemTemp.createTempSync('vertex_ppt_ui_');
        try {
          final deck = PresentationImportService.createBlankDeck(
            fileName: 'SharedDeck.pptx',
          );
          final file = File('${tmpDir.path}/SharedDeck.pptx');
          file.writeAsBytesSync(
            PresentationExportService.exportToPptxBytes(deck),
            flush: true,
          );

          final viewerPerms = DocumentPermissionsInfo(
            documentId: 'doc_1',
            fileName: 'SharedDeck.pptx',
            currentUserRole: DocumentRole.viewer,
            ownerId: 'owner_1',
            ownerName: 'Alice',
            ownerEmail: 'alice@example.com',
            collaborators: const [],
          );

          await tester.pumpWidget(
            MaterialApp(
              home: PresentationEditorScreen(
                file: file,
                title: 'SharedDeck.pptx',
                initialPermissions: viewerPerms,
              ),
            ),
          );
          await tester.pumpAndSettle();

          // View Mode active by default; Edit toolbar must not be visible
          expect(find.text('View Mode • Viewer'), findsOneWidget);
          expect(find.byKey(const ValueKey('ppt_tool_add_text')), findsNothing);

          // Tap Edit as Viewer -> remains in View Mode and shows snackbar
          await tester.tap(find.byKey(const ValueKey('ppt_edit_btn')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('ppt_tool_add_text')), findsNothing);
          expect(find.textContaining('View-only access'), findsOneWidget);
        } finally {
          tmpDir.deleteSync(recursive: true);
        }
      },
    );

    testWidgets('Owner can enter Edit Mode, add text box, and undo/redo', (
      tester,
    ) async {
      final tmpDir = Directory.systemTemp.createTempSync('vertex_ppt_edit_');
      try {
        final deck = PresentationImportService.createBlankDeck(
          fileName: 'OwnerDeck.pptx',
        );
        final file = File('${tmpDir.path}/OwnerDeck.pptx');
        file.writeAsBytesSync(
          PresentationExportService.exportToPptxBytes(deck),
          flush: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: PresentationEditorScreen(file: file, title: 'OwnerDeck.pptx'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('ppt_edit_btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('ppt_tool_add_text')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('ppt_tool_add_text')));
        await tester.pumpAndSettle();

        expect(find.text('New text box'), findsWidgets);

        await tester.tap(find.byKey(const ValueKey('ppt_undo_btn')));
        await tester.pumpAndSettle();
        expect(find.text('New text box'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('ppt_redo_btn')));
        await tester.pumpAndSettle();
        expect(find.text('New text box'), findsWidgets);
      } finally {
        tmpDir.deleteSync(recursive: true);
      }
    });

    testWidgets('legacy .ppt shows Collabora Online fallback', (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('vertex_ppt_legacy_');
      try {
        final file = File('${tmpDir.path}/old.ppt');
        file.writeAsBytesSync([
          0xD0,
          0xCF,
          0x11,
          0xE0,
          0xA1,
          0xB1,
          0x1A,
          0xE1,
          0x00,
          0x00,
          0x00,
          0x00,
        ]);

        await tester.pumpWidget(
          MaterialApp(
            home: PresentationEditorScreen(file: file, title: 'old.ppt'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Legacy .ppt Format'), findsOneWidget);
        expect(find.text('Open in Collabora Online'), findsOneWidget);
      } finally {
        tmpDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'PresentationSlideshowScreen skips hidden slides and navigates with transitions',
      (tester) async {
        final deck = PresentationDeck(
          fileName: 'Show.pptx',
          sourceFormat: 'pptx',
          slides: [
            PresentationSlide(
              id: 's1',
              transition: SlideTransitionType.fade,
              objects: const [
                SlideObject(
                  id: 'o1',
                  type: SlideObjectType.textBox,
                  x: 40,
                  y: 40,
                  width: 400,
                  height: 80,
                  text: 'First Visible Slide',
                ),
              ],
            ),
            PresentationSlide(
              id: 's2',
              isHidden: true,
              objects: const [
                SlideObject(
                  id: 'o2',
                  type: SlideObjectType.textBox,
                  x: 40,
                  y: 40,
                  width: 400,
                  height: 80,
                  text: 'Hidden Slide',
                ),
              ],
            ),
            PresentationSlide(
              id: 's3',
              transition: SlideTransitionType.push,
              objects: const [
                SlideObject(
                  id: 'o3',
                  type: SlideObjectType.textBox,
                  x: 40,
                  y: 40,
                  width: 400,
                  height: 80,
                  text: 'Third Visible Slide',
                ),
              ],
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(home: PresentationSlideshowScreen(deck: deck)),
        );
        await tester.pumpAndSettle();

        expect(find.text('First Visible Slide'), findsOneWidget);

        // Tap center to toggle overlay controls
        await tester.tapAt(const Offset(400, 300));
        await tester.pumpAndSettle();
        expect(find.text('Slide 1 / 2'), findsOneWidget);

        // Tap next button -> skips hidden slide and lands on Slide 2 / 2
        await tester.tap(find.byKey(const ValueKey('slideshow_next_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Third Visible Slide'), findsOneWidget);
        expect(find.text('Slide 2 / 2'), findsOneWidget);
      },
    );
  });
}
