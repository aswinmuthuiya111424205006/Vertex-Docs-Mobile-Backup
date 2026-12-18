import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/services/external_pdf_intent_service.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';

Future<File> _createPdf(Directory dir, String name, {int pages = 3}) async {
  final doc = sf.PdfDocument();
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
  for (int i = 1; i <= pages; i++) {
    doc.pages.add().graphics.drawString(
      '$name Page $i',
      font,
      bounds: const Rect.fromLTWH(20, 20, 300, 30),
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
    tempDir = await Directory.systemTemp.createTemp('vertex_phase3_tabs_');
    ExternalPdfIntentService.instance.resetForTesting();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
  });

  tearDown(() async {
    ExternalPdfIntentService.instance.resetForTesting();
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  Future<BuildContext> pumpHost(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DocumentProvider(),
        child: MaterialApp(
          navigatorKey: ExternalPdfIntentService.navigatorKey,
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                captured = ctx;
                return const Center(child: Text('Host Home'));
              },
            ),
          ),
        ),
      ),
    );
    ExternalPdfIntentService.instance.markNavigationReady();
    return captured;
  }

  Future<void> pumpUntilPdfLoaded(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    for (int i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
      if (find.textContaining('Page ').evaluate().isNotEmpty &&
          find.byIcon(Icons.chevron_right_rounded).evaluate().isNotEmpty) {
        break;
      }
    }
  }

  Future<void> unmountSafely(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
  }

  testWidgets(
    '1, 2, 3, 4, 5, 6: Open, switch, close one, close selected, and close all tabs',
    (tester) async {
      final ctx = await pumpHost(tester);
      late File f1, f2, f3;
      await tester.runAsync(() async {
        f1 = await _createPdf(tempDir, 'tab_one.pdf');
        f2 = await _createPdf(tempDir, 'tab_two.pdf');
        f3 = await _createPdf(tempDir, 'tab_three.pdf');
      });

      // 1. Open one document
      final s1 = await ExternalPdfIntentService.instance.openFileInTab(
        ctx,
        file: f1,
        title: 'tab_one.pdf',
      );
      await pumpUntilPdfLoaded(tester);
      expect(s1, TabOpenStatus.opened);
      expect(ExternalPdfIntentService.instance.openTabs.length, 1);
      expect(find.text('1/10'), findsOneWidget);

      // 2. Open multiple different documents
      await ExternalPdfIntentService.instance.openFileInTab(
        ctx,
        file: f2,
        title: 'tab_two.pdf',
      );
      await pumpUntilPdfLoaded(tester);
      await ExternalPdfIntentService.instance.openFileInTab(
        ctx,
        file: f3,
        title: 'tab_three.pdf',
      );
      await pumpUntilPdfLoaded(tester);
      expect(ExternalPdfIntentService.instance.openTabs.length, 3);
      expect(ExternalPdfIntentService.instance.activeTabIndex, 2);
      expect(find.text('3/10'), findsOneWidget);

      // 3. Switch between tabs
      ExternalPdfIntentService.instance.selectTab(0);
      await tester.pump();
      expect(ExternalPdfIntentService.instance.activeTabIndex, 0);

      // 4. Close a non-selected tab (index 2)
      ExternalPdfIntentService.instance.closeTab(2);
      await tester.pump();
      expect(ExternalPdfIntentService.instance.openTabs.length, 2);
      expect(ExternalPdfIntentService.instance.activeTabIndex, 0);

      // 5. Close the selected tab (index 0) -> switches cleanly to remaining tab
      ExternalPdfIntentService.instance.closeTab(0);
      await tester.pump();
      expect(ExternalPdfIntentService.instance.openTabs.length, 1);
      expect(ExternalPdfIntentService.instance.activeTabIndex, 0);

      // Add one back so Close All icon is visible, then test 6. Close All with confirmation
      await ExternalPdfIntentService.instance.openFileInTab(
        ctx,
        file: f3,
        title: 'tab_three.pdf',
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byIcon(Icons.clear_all_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.clear_all_rounded));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Close All Tabs?'), findsOneWidget);
      await tester.tap(find.text('Close All'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(ExternalPdfIntentService.instance.openTabs, isEmpty);
      expect(find.text('Host Home'), findsOneWidget);
      await unmountSafely(tester);
    },
  );

  testWidgets(
    '7 & 8: Enforces 10-document limit and focuses duplicate document',
    (tester) async {
      final ctx = await pumpHost(tester);
      final files = <File>[];
      await tester.runAsync(() async {
        for (int i = 1; i <= 11; i++) {
          files.add(await _createPdf(tempDir, 'limit_$i.pdf', pages: 1));
        }
      });

      for (int i = 0; i < 10; i++) {
        final status = await ExternalPdfIntentService.instance.openFileInTab(
          ctx,
          file: files[i],
          title: 'limit_${i + 1}.pdf',
        );
        expect(status, TabOpenStatus.opened);
      }
      await pumpUntilPdfLoaded(tester);
      expect(ExternalPdfIntentService.instance.openTabs.length, 10);
      expect(ExternalPdfIntentService.instance.isTabLimitReached, isTrue);

      // 8. Opening the same document focuses existing tab instead of duplicating or hitting limit
      final dupStatus = await ExternalPdfIntentService.instance.openFileInTab(
        ctx,
        file: files[2],
        title: 'limit_3.pdf',
      );
      await tester.pump();
      expect(dupStatus, TabOpenStatus.focusedExisting);
      expect(ExternalPdfIntentService.instance.openTabs.length, 10);
      expect(ExternalPdfIntentService.instance.activeTabIndex, 2);

      // 7. Opening an 11th distinct document is blocked with user-friendly message
      final overStatus = await ExternalPdfIntentService.instance.openFileInTab(
        ctx,
        file: files[10],
        title: 'limit_11.pdf',
      );
      await tester.pump();
      expect(overStatus, TabOpenStatus.limitReached);
      expect(ExternalPdfIntentService.instance.openTabs.length, 10);
      expect(
        find.textContaining('Maximum of 10 open documents reached'),
        findsWidgets,
      );
      await unmountSafely(tester);
    },
  );

  testWidgets(
    '9. Preserves independent page and zoom state across tab switches',
    (tester) async {
      final ctx = await pumpHost(tester);
      late File pdfA, pdfB;
      await tester.runAsync(() async {
        pdfA = await _createPdf(tempDir, 'state_a.pdf', pages: 3);
        pdfB = await _createPdf(tempDir, 'state_b.pdf', pages: 3);
      });

      await ExternalPdfIntentService.instance.openFileInTab(
        ctx,
        file: pdfA,
        title: 'state_a.pdf',
      );
      await pumpUntilPdfLoaded(tester);

      // Tab 0: navigate to page 2 and zoom to 125%
      await tester.tap(find.byIcon(Icons.chevron_right_rounded).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(Icons.zoom_in_rounded).first);
      await tester.pump();
      expect(find.text('Page 2 / 3'), findsOneWidget);
      expect(find.text('125%'), findsOneWidget);

      // Open Tab 1: starts at Page 1 / 3 and 100%
      await ExternalPdfIntentService.instance.openFileInTab(
        ctx,
        file: pdfB,
        title: 'state_b.pdf',
      );
      await pumpUntilPdfLoaded(tester);
      expect(ExternalPdfIntentService.instance.activeTabIndex, 1);

      // Switch back to Tab 0: state is preserved!
      ExternalPdfIntentService.instance.selectTab(0);
      await tester.pump();
      expect(find.text('Page 2 / 3'), findsWidgets);
      expect(find.text('125%'), findsWidgets);

      await unmountSafely(tester);
    },
  );

  testWidgets(
    '10 & 11: External intent opens tab and missing/invalid file shows error',
    (tester) async {
      final ctx = await pumpHost(tester);
      late File extPdf;
      await tester.runAsync(() async {
        extPdf = await _createPdf(tempDir, 'ext_phase3.pdf', pages: 2);
      });

      // 10. External intent
      await tester.runAsync(() async {
        await ExternalPdfIntentService.instance.handleIncomingPayload({
          'filePath': extPdf.path,
          'fileName': 'ext_phase3.pdf',
          'sourceAction': 'android.intent.action.VIEW',
          'sourceUri': 'content://whatsapp/ext_phase3',
          'eventId': 'evt-p3-ext',
        });
      });
      await pumpUntilPdfLoaded(tester);
      expect(ExternalPdfIntentService.instance.openTabs.length, 1);

      // 11. Missing file
      final missing = File(
        '${tempDir.path}${Platform.pathSeparator}does_not_exist.pdf',
      );
      final missingStatus = await ExternalPdfIntentService.instance
          .openFileInTab(ctx, file: missing, title: 'does_not_exist.pdf');
      await tester.pump();
      expect(missingStatus, TabOpenStatus.invalidFile);
      expect(find.text('Document file not found.'), findsWidgets);

      await unmountSafely(tester);
    },
  );
}
