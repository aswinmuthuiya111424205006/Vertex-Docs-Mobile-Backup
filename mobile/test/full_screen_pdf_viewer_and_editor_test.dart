import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/navigation/universal_document_opener.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/models/pdf_annotation_model.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/full_screen_pdf_viewer_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_annotator_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_page_render_cache.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_reader_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_sync_recovery_service.dart';

final Uint8List _kSamplePng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

Future<File> _createPdfFile(
  Directory dir,
  String name, {
  int pages = 1,
  bool includeText = true,
  bool includeImage = false,
  bool includeOutline = false,
  String? userPassword,
}) async {
  final doc = sf.PdfDocument();
  if (userPassword != null && userPassword.isNotEmpty) {
    doc.security.userPassword = userPassword;
    doc.security.ownerPassword = '${userPassword}_owner';
  }
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
  final brush = sf.PdfSolidBrush(sf.PdfColor(17, 24, 39));

  for (int i = 0; i < pages; i++) {
    final page = doc.pages.add();
    if (includeText) {
      page.graphics.drawString(
        'Vertex Docs Page ${i + 1} - Quarter Revenue Table Q${i + 1}: \$1000',
        font,
        brush: brush,
        bounds: const Rect.fromLTWH(36, 48, 480, 40),
      );
      if (i == 0 && includeText) {
        page.graphics.drawString(
          'UniqueKeywordForSearch',
          font,
          brush: brush,
          bounds: const Rect.fromLTWH(36, 100, 300, 24),
        );
      }
    }
    if (includeImage) {
      page.graphics.drawImage(
        sf.PdfBitmap(_kSamplePng),
        const Rect.fromLTWH(36, 150, 120, 90),
      );
    }
    if (includeOutline) {
      final bm = doc.bookmarks.add('Section ${i + 1}');
      bm.destination = sf.PdfDestination(page, const Offset(0, 0));
    }
  }

  final bytes = await doc.save();
  doc.dispose();
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

Future<void> _pumpViewerUntilReady(WidgetTester tester) async {
  for (int i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (find.textContaining('Page ').evaluate().isNotEmpty &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      return;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_pdf_viewer_test_');
    const pathProviderChannel = MethodChannel(
      'plugins.flutter.io/path_provider',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
          return tempDir.path;
        });
  });

  tearDown(() async {
    const pathProviderChannel = MethodChannel(
      'plugins.flutter.io/path_provider',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('PDF Engine, LRU Cache, Security, Annotations & Recovery', () {
    test('LRU cache bounds memory usage on large 100+ page PDF', () async {
      final pdf = await _createPdfFile(tempDir, 'large_110.pdf', pages: 110);
      final bytes = await pdf.readAsBytes();
      final cache = PdfPageRenderCache(maxCachedFullPages: 5);

      for (int p = 1; p <= 12; p++) {
        await cache.renderPage(pdfBytes: bytes, pageNumber: p, totalPages: 110);
      }
      expect(cache.snapshotFullPages.length, lessThanOrEqualTo(5));
      cache.evictOutsideWindow(11, keepRadius: 2);
      expect(cache.isPageCached(1), isFalse);
      expect(cache.isPageCached(11), isTrue);
    });

    test('Password-protected PDF requires password & unlocks cleanly', () async {
      final lockedPdf = await _createPdfFile(
        tempDir,
        'locked.pdf',
        pages: 2,
        userPassword: 'secret-pass',
      );
      await expectLater(
        () => PdfReaderService.loadDocument(lockedPdf),
        throwsA(isA<PasswordProtectedException>()),
      );
      final unlocked = await PdfReaderService.loadDocument(
        lockedPdf,
        password: 'secret-pass',
      );
      expect(unlocked.pages.count, 2);
      unlocked.dispose();
    });

    test('Bookmarks, Annotations, Save As & Recovery Draft persistence', () async {
      final src = await _createPdfFile(
        tempDir,
        'annotated_src.pdf',
        pages: 2,
        includeImage: true,
        includeOutline: true,
      );

      final outline = await PdfReaderService.extractBookmarks(src);
      expect(outline.length, 2);
      expect(outline.first.title, 'Section 1');

      final annotatedRes = await PdfAnnotatorEngine.applyAnnotations(
        file: src,
        annotations: [
          PdfAnnotationItem(
            id: 'a1',
            pageNumber: 1,
            type: PdfAnnotationType.highlight,
            rect: const Rect.fromLTWH(36, 48, 180, 20),
            color: const Color(0xFFFEF08A),
            createdAt: DateTime(2026, 12, 10),
          ),
          PdfAnnotationItem(
            id: 'a2',
            pageNumber: 1,
            type: PdfAnnotationType.stickyNote,
            rect: const Rect.fromLTWH(200, 120, 24, 24),
            color: const Color(0xFFD97706),
            text: 'Reviewed OK',
            createdAt: DateTime(2026, 12, 10),
          ),
        ],
      );
      final savedFile = File(annotatedRes.document.storagePath!);
      expect(await savedFile.exists(), isTrue);
      final reopenedCount = await PdfAnnotatorEngine.countEmbeddedAnnotations(
        savedFile,
      );
      expect(reopenedCount, greaterThanOrEqualTo(2));

      // Edit & save overlay test
      final editedRes = await LocalPdfService.editPdf(
        file: savedFile,
        elements: const [
          PdfEditElement(
            id: 't1',
            type: PdfEditElementType.text,
            pageNumber: 1,
            x: 50,
            y: 300,
            width: 220,
            height: 30,
            text: 'Approved Final Copy',
            color: Color(0xFF1B5E20),
          ),
        ],
      );
      final editedBytes = await File(editedRes.document.storagePath!).readAsBytes();
      expect(utf8.decode(editedBytes.take(5).toList()), '%PDF-');
      final verifyDoc = sf.PdfDocument(inputBytes: editedBytes);
      expect(verifyDoc.pages.count, 2);
      verifyDoc.dispose();

      // Recovery draft & pending sync queue
      await PdfSyncRecoveryService.saveRecoveryDraft(
        filePath: src.path,
        elements: const [
          PdfEditElement(
            id: 'rec_1',
            type: PdfEditElementType.text,
            pageNumber: 1,
            x: 20,
            y: 40,
            text: 'Draft Recovery Check',
            color: Colors.black,
          ),
        ],
        pageRotations: const {1: 90},
        insertedBlankPages: const [],
        deletedPages: const [],
      );
      final loadedDraft = await PdfSyncRecoveryService.loadRecoveryDraft(
        filePath: src.path,
      );
      expect(loadedDraft, isNotNull);
      expect(loadedDraft!.elements.first.text, 'Draft Recovery Check');
      expect(loadedDraft.pageRotations[1], 90);
      await PdfSyncRecoveryService.clearRecoveryDraft(src.path);

      await PdfSyncRecoveryService.markPendingSync(src.path);
      expect(await PdfSyncRecoveryService.isPendingSync(src.path), isTrue);
      await PdfSyncRecoveryService.clearPendingSync(src.path);
      expect(await PdfSyncRecoveryService.isPendingSync(src.path), isFalse);

      // Save As / Duplicate
      final dup = await PdfSyncRecoveryService.saveAsCopy(
        sourceFile: src,
        newTitle: 'Duplicated Report',
      );
      expect(dup.storagePath, isNotNull);
      expect(File(dup.storagePath!).existsSync(), isTrue);
      expect(dup.fileName, 'Duplicated Report.pdf');
    });
  });

  group('FullScreenPdfViewerScreen Google Drive-Style Reader & Edit Flow', () {
    testWidgets(
      'Small & multi-page PDF opens in FullScreen reader, searches, zooms & opens Edit PDF menu',
      (tester) async {
        late File pdfFile;
        await tester.runAsync(() async {
          pdfFile = await _createPdfFile(
            tempDir,
            'annual_report.pdf',
            pages: 3,
            includeText: true,
            includeImage: true,
            includeOutline: true,
          );
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: MaterialApp(
              home: FullScreenPdfViewerScreen(
                initialFile: pdfFile,
                title: 'Annual Report',
              ),
            ),
          ),
        );
        await _pumpViewerUntilReady(tester);

        expect(find.text('VERTEX'), findsOneWidget);
        expect(find.text('Annual Report'), findsOneWidget);
        expect(find.textContaining('Page 1 / 3'), findsWidgets);
        expect(find.byKey(const ValueKey('pdf_viewer_edit_pdf_fab')), findsOneWidget);

        // Next page & Zoom in
        await tester.tap(find.byIcon(Icons.chevron_right_rounded));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.textContaining('Page 2 / 3'), findsWidgets);

        await tester.tap(find.byIcon(Icons.zoom_in_rounded));
        await tester.pump();
        expect(find.text('125%'), findsOneWidget);

        // Tap Search & find text across pages
        await tester.tap(find.byKey(const ValueKey('pdf_viewer_search_btn')));
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'UniqueKeywordForSearch');
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.textContaining('Page 1 / 3'), findsWidgets);

        // Open Edit PDF action menu and verify all required tools exist
        await tester.tap(find.byKey(const ValueKey('pdf_viewer_edit_pdf_fab')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('edit_opt_text_images')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit_opt_add_text')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit_opt_add_image')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit_opt_signature')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit_opt_highlight')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit_opt_underline')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit_opt_strikethrough')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit_opt_draw')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit_opt_comments')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit_opt_fill_sign')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit_opt_more_tools')), findsOneWidget);

        // Launch into EditPdfScreen via Add Text
        await tester.tap(find.byKey(const ValueKey('edit_opt_add_text')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byType(EditPdfScreen), findsOneWidget);
      },
    );

    testWidgets('Scanned PDF shows OCR banner with Run OCR action', (tester) async {
      late File scannedPdf;
      await tester.runAsync(() async {
        scannedPdf = await _createPdfFile(
          tempDir,
          'scanned_invoice.pdf',
          pages: 1,
          includeText: false,
          includeImage: true,
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            home: FullScreenPdfViewerScreen(
              initialFile: scannedPdf,
              title: 'Scanned Invoice',
            ),
          ),
        ),
      );
      await _pumpViewerUntilReady(tester);

      expect(find.byKey(const ValueKey('pdf_scanned_ocr_banner')), findsOneWidget);
      expect(find.text('Run OCR'), findsOneWidget);
    });

    testWidgets('Password-protected PDF prompts unlock dialog and opens smoothly', (
      tester,
    ) async {
      late File encryptedPdf;
      await tester.runAsync(() async {
        encryptedPdf = await _createPdfFile(
          tempDir,
          'secret_contract.pdf',
          pages: 2,
          userPassword: 'opensesame',
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            home: FullScreenPdfViewerScreen(
              initialFile: encryptedPdf,
              title: 'Secret Contract',
            ),
          ),
        ),
      );

      for (int i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byKey(const ValueKey('pdf_password_input')).evaluate().isNotEmpty) {
          break;
        }
      }

      expect(find.byKey(const ValueKey('pdf_password_input')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('pdf_password_input')),
        'opensesame',
      );
      await tester.tap(find.text('Unlock'));
      await _pumpViewerUntilReady(tester);

      expect(find.text('Secret Contract'), findsOneWidget);
      expect(find.textContaining('Page 1 / 2'), findsWidgets);
    });

    testWidgets('UniversalDocumentOpener routes PDF directly to FullScreenPdfViewerScreen', (
      tester,
    ) async {
      late File pdfFile;
      await tester.runAsync(() async {
        pdfFile = await _createPdfFile(tempDir, 'direct_open.pdf', pages: 1);
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => UniversalDocumentOpener.openInJmDoxs(
                    ctx,
                    file: pdfFile,
                    title: 'Direct Open PDF',
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _pumpViewerUntilReady(tester);

      expect(find.byType(FullScreenPdfViewerScreen), findsOneWidget);
      expect(find.text('Direct Open PDF'), findsOneWidget);
    });
  });
}
