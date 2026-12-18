import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:vertexdoxs/core/navigation/universal_document_opener.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/documents/widgets/document_filter_chips.dart';
import 'package:vertexdoxs/features/preview/screens/image_editor_screen.dart';

Uint8List _makeTestPngBytes({int width = 20, int height = 10}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(27, 67, 50));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  group('ImageEditorScreen View & Edit Mode', () {
    testWidgets(
      'opens in View Mode, rotates, undoes, redoes, and saves to disk',
      (tester) async {
        final tmpDir = Directory.systemTemp.createTempSync('vertex_img_ui_');
        try {
          final file = File('${tmpDir.path}/sample.png');
          file.writeAsBytesSync(_makeTestPngBytes(width: 20, height: 10));

          await tester.pumpWidget(
            MaterialApp(
              home: InAppImageViewerScreen(
                imageFile: file,
                title: 'sample.png',
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(ImageEditorScreen), findsOneWidget);
          expect(find.text('20x10 • PNG'), findsOneWidget);
          expect(find.byKey(const ValueKey('img_tool_rotate')), findsNothing);

          // Enter Edit Mode
          await tester.tap(find.byKey(const ValueKey('img_edit_btn')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('img_tool_rotate')), findsOneWidget);

          // Rotate 90° -> 10x20
          await tester.tap(find.byKey(const ValueKey('img_tool_rotate')));
          await tester.pumpAndSettle();
          expect(find.textContaining('10x20 • PNG • Unsaved'), findsOneWidget);

          // Undo -> 20x10
          await tester.tap(find.byKey(const ValueKey('img_undo_btn')));
          await tester.pumpAndSettle();
          expect(find.text('20x10 • PNG'), findsOneWidget);

          // Redo -> 10x20
          await tester.tap(find.byKey(const ValueKey('img_redo_btn')));
          await tester.pumpAndSettle();
          expect(find.textContaining('10x20 • PNG • Unsaved'), findsOneWidget);

          // Save -> persisted on disk with rotated dimensions
          await tester.tap(find.byKey(const ValueKey('img_save_btn')));
          await tester.pumpAndSettle();

          final reopened = img.decodeImage(file.readAsBytesSync());
          expect(reopened, isNotNull);
          expect(reopened!.width, 10);
          expect(reopened.height, 20);
        } finally {
          try {
            tmpDir.deleteSync(recursive: true);
          } catch (_) {}
        }
      },
    );
  });

  group('Favorites Filter Chip UX', () {
    testWidgets(
      'DocumentFilterChips renders Favorites chip and fires callback',
      (tester) async {
        DocumentFilter? selected;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DocumentFilterChips(
                activeFilter: DocumentFilter.all,
                totalCount: 5,
                favoriteCount: 2,
                pdfCount: 2,
                wordCount: 1,
                onFilterChanged: (f) => selected = f,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Favorites'), findsOneWidget);
        await tester.tap(find.text('Favorites'));
        await tester.pumpAndSettle();
        expect(selected, DocumentFilter.favorites);
      },
    );
  });
}
