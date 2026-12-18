import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/storage/local_storage_service.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/editor/widgets/editor_tab_panel_bar.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  Future<File> createPdfInDir(
    Directory dir,
    String fileName, {
    int pages = 1,
    String bodyPrefix = 'Original Source Text',
  }) async {
    final doc = sf.PdfDocument();
    final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
    for (int i = 1; i <= pages; i++) {
      final page = doc.pages.add();
      page.graphics.drawString(
        '$bodyPrefix Page $i',
        font,
        bounds: const Rect.fromLTWH(24, 36, 480, 40),
      );
    }
    final bytes = await doc.save();
    doc.dispose();
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    int maxAttempts = 60,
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
    LocalStorageService.setActiveUserId('pdf-phase1-test');
    tempDir = await Directory.systemTemp.createTemp('vertex_pdf_phase1_');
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
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  group('Phase 1 — Data Safety', () {
    test('LocalPdfService.editPdf prevents original PDF overwrite and creates collision-safe copies', () async {
      final vaultDir = await LocalStorageService.getLocalVaultDirectory();
      final vaultSource = await createPdfInDir(
        vaultDir,
        'Proposal.pdf',
        pages: 2,
        bodyPrefix: 'Untouched Source',
      );
      final Uint8List originalBytes = await vaultSource.readAsBytes();

      // Save with exact same title as source inside the same vault directory.
      final save1 = await LocalPdfService.editPdf(
        file: vaultSource,
        outputTitle: 'Proposal',
        elements: const [
          PdfEditElement(
            type: PdfEditElementType.text,
            pageNumber: 1,
            x: 40,
            y: 110,
            width: 240,
            height: 36,
            text: 'Amendment Alpha',
          ),
        ],
      );

      expect(save1.document.storagePath, isNotNull);
      expect(save1.document.storagePath, isNot(equals(vaultSource.path)));
      expect(save1.document.fileName, equals('Proposal (1).pdf'));
      expect(await vaultSource.readAsBytes(), equals(originalBytes));

      // Repeated save with identical outputTitle creates next collision-safe suffix.
      final save2 = await LocalPdfService.editPdf(
        file: vaultSource,
        outputTitle: 'Proposal',
        elements: const [
          PdfEditElement(
            type: PdfEditElementType.text,
            pageNumber: 1,
            x: 40,
            y: 160,
            width: 240,
            height: 36,
            text: 'Amendment Beta',
          ),
        ],
      );

      expect(save2.document.storagePath, isNotNull);
      expect(save2.document.storagePath, isNot(equals(vaultSource.path)));
      expect(
        save2.document.storagePath,
        isNot(equals(save1.document.storagePath)),
      );
      expect(save2.document.fileName, equals('Proposal (2).pdf'));
      expect(await vaultSource.readAsBytes(), equals(originalBytes));

      // Verify saved copy reopens cleanly with updated content and preserves original pages.
      final copy1File = File(save1.document.storagePath!);
      final copy1Doc = sf.PdfDocument(
        inputBytes: await copy1File.readAsBytes(),
      );
      expect(copy1Doc.pages.count, equals(2));
      final copy1Text = sf.PdfTextExtractor(copy1Doc).extractText();
      copy1Doc.dispose();
      expect(copy1Text, contains('Untouched Source Page 1'));
      expect(copy1Text, contains('Amendment Alpha'));
    });

    testWidgets(
      'EditPdfScreen reloads saved state after Save As Copy and avoids double-baking on consecutive saves',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late File originalPdf;
        late Uint8List originalBytes;
        await tester.runAsync(() async {
          originalPdf = await createPdfInDir(
            tempDir,
            'OriginalContract.pdf',
            pages: 1,
            bodyPrefix: 'Master Contract',
          );
          originalBytes = await originalPdf.readAsBytes();
        });

        await tester.pumpWidget(
          wrapWithProviders(
            EditPdfScreen(
              initialFile: originalPdf,
              initialFileName: 'OriginalContract.pdf',
              initialTab: EditorTab.format,
            ),
          ),
        );
        await pumpUntilFound(tester, find.text('Page 1 / 1'));

        // Place one styled text overlay and trigger Save As New Copy.
        await tester.tap(find.byKey(const ValueKey('pdf_quick_add_text_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byKey(const ValueKey('pdf_elem_edit_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.enterText(find.byType(TextField).last, 'Unique Clause 42');
        await tester.tap(find.text('Apply'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Unique Clause 42'), findsOneWidget);

        await tester.tap(find.text('Save').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('Save As New Copy (Recommended)'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.enterText(find.byType(TextField).last, 'Contract_Copy');
        await tester.tap(find.text('Save').last);
        await tester.pump();

        await pumpUntilFound(
          tester,
          find.text('Document Saved as Copy'),
          maxAttempts: 60,
        );

        // Dismiss the success sheet and verify reloaded editor state.
        Navigator.of(tester.element(find.text('Document Saved as Copy'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('Contract_Copy'), findsWidgets);
        expect(find.text('Saved'), findsOneWidget);
        // Baked overlay list must be cleared after reload so consecutive saves don't double-bake.
        expect(find.text('Unique Clause 42'), findsNothing);

        // Second save immediately with the exact same name must create a collision-safe copy.
        await tester.tap(find.text('Save').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('Save As New Copy (Recommended)'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.enterText(find.byType(TextField).last, 'Contract_Copy');
        await tester.tap(find.text('Save').last);
        await tester.pump();

        await pumpUntilFound(
          tester,
          find.text('Document Saved as Copy'),
          maxAttempts: 60,
        );
        Navigator.of(tester.element(find.text('Document Saved as Copy'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        late File copy1;
        late File copy2;
        late String text2;
        late Uint8List afterOriginalBytes;
        await tester.runAsync(() async {
          final vaultDir = await LocalStorageService.getLocalVaultDirectory();
          copy1 = File(
            '${vaultDir.path}${Platform.pathSeparator}Contract_Copy.pdf',
          );
          copy2 = File(
            '${vaultDir.path}${Platform.pathSeparator}Contract_Copy (1).pdf',
          );
          afterOriginalBytes = await originalPdf.readAsBytes();
          final doc2 = sf.PdfDocument(inputBytes: await copy2.readAsBytes());
          text2 = sf.PdfTextExtractor(doc2).extractText();
          doc2.dispose();
        });

        expect(afterOriginalBytes, equals(originalBytes));
        expect(copy1.existsSync(), isTrue);
        expect(copy2.existsSync(), isTrue);
        expect(RegExp('Unique Clause 42').allMatches(text2).length, equals(1));
      },
    );
  });
}
