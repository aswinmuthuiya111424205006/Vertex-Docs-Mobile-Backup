import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/models/external_pdf_file.dart';
import 'package:vertexdoxs/core/services/external_pdf_intent_service.dart';
import 'package:vertexdoxs/features/auth/models/user_model.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/edit_pdf_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  Future<File> createValidPdf(String name) async {
    final doc = sf.PdfDocument();
    doc.pages.add().graphics.drawString(
      'Vertex Docs Test PDF: $name',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
    );
    final bytes = await doc.save();
    doc.dispose();
    final file = File('${tempDir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<File> createInvalidPdf(String name) async {
    final file = File('${tempDir.path}/$name');
    await file.writeAsBytes(
      Uint8List.fromList([0x48, 0x65, 0x6C, 0x6C, 0x6F]),
      flush: true,
    );
    return file;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('net.nfet.printing'),
          (MethodCall methodCall) async => null,
        );
    tempDir = await Directory.systemTemp.createTemp(
      'vertex_external_pdf_test_',
    );
    ExternalPdfIntentService.instance.resetForTesting();
  });

  tearDown(() async {
    ExternalPdfIntentService.instance.resetForTesting();
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore transient Windows file-handle locks during test teardown
    }
  });

  group('ExternalPdfFile Model & Security Sanitization', () {
    test('Sanitizes path traversal characters and ensures .pdf extension', () {
      expect(
        ExternalPdfFile.sanitizeFileName('../../etc/passwd'),
        equals('____etc_passwd.pdf'),
      );
      expect(
        ExternalPdfFile.sanitizeFileName('WhatsApp\\Docs/Invoice_01'),
        equals('WhatsApp_Docs_Invoice_01.pdf'),
      );
      expect(
        ExternalPdfFile.sanitizeFileName('Contract.PDF'),
        equals('Contract.PDF'),
      );
    });
  });

  group('ExternalPdfIntentService Scenarios (WhatsApp, Telegram, Downloads, File Manager)', () {
    test(
      '1 & 2. Open and Share PDF from WhatsApp (ACTION_VIEW & ACTION_SEND)',
      () async {
        final file = await createValidPdf('whatsapp_invoice.pdf');

        final viewResult = await ExternalPdfIntentService.instance
            .handleIncomingPayload({
              'filePath': file.path,
              'fileName': 'whatsapp_invoice.pdf',
              'mimeType': 'application/pdf',
              'fileSizeBytes': await file.length(),
              'sourceAction': 'android.intent.action.VIEW',
              'sourceUri': 'content://com.whatsapp.provider.media/item/101',
              'eventId': 'wa-view-1',
            });
        expect(viewResult, isNotNull);
        expect(viewResult!.fileName, equals('whatsapp_invoice.pdf'));
        expect(viewResult.sourceAction, equals('android.intent.action.VIEW'));

        final shareResult = await ExternalPdfIntentService.instance
            .handleIncomingPayload({
              'filePath': file.path,
              'fileName': 'whatsapp_shared.pdf',
              'mimeType': 'application/pdf',
              'fileSizeBytes': await file.length(),
              'sourceAction': 'android.intent.action.SEND',
              'sourceUri': 'content://com.whatsapp.provider.media/item/102',
              'eventId': 'wa-share-2',
            });
        expect(shareResult, isNotNull);
        expect(shareResult!.sourceAction, equals('android.intent.action.SEND'));
      },
    );

    test('3, 4 & 5. Open PDF from Telegram, Downloads, and File Manager', () async {
      final tgFile = await createValidPdf('telegram_notes.pdf');
      final dlFile = await createValidPdf('downloads_receipt.pdf');
      final fmFile = await createValidPdf('filemanager_report.pdf');

      final tg = await ExternalPdfIntentService.instance.handleIncomingPayload({
        'filePath': tgFile.path,
        'fileName': 'telegram_notes.pdf',
        'sourceAction': 'android.intent.action.VIEW',
        'sourceUri': 'content://org.telegram.messenger.provider/media/1',
        'eventId': 'tg-1',
      });
      final dl = await ExternalPdfIntentService.instance.handleIncomingPayload({
        'filePath': dlFile.path,
        'fileName': 'downloads_receipt.pdf',
        'sourceAction': 'android.intent.action.VIEW',
        'sourceUri':
            'content://com.android.providers.downloads.documents/document/42',
        'eventId': 'dl-1',
      });
      final fm = await ExternalPdfIntentService.instance.handleIncomingPayload({
        'filePath': fmFile.path,
        'fileName': 'filemanager_report.pdf',
        'sourceAction': 'android.intent.action.VIEW',
        'sourceUri':
            'content://com.google.android.apps.nbu.files.provider/1/report.pdf',
        'eventId': 'fm-1',
      });

      expect(tg?.fileName, equals('telegram_notes.pdf'));
      expect(dl?.fileName, equals('downloads_receipt.pdf'));
      expect(fm?.fileName, equals('filemanager_report.pdf'));
    });

    test('6 & 7 & 8. Cold start pending queue, warm start, and sequential PDFs', () async {
      final file1 = await createValidPdf('cold_start.pdf');
      final file2 = await createValidPdf('warm_start.pdf');

      // Cold start: navigation not ready yet -> queued in pendingViewerPdf
      await ExternalPdfIntentService.instance.handleIncomingPayload({
        'filePath': file1.path,
        'fileName': 'cold_start.pdf',
        'sourceAction': 'android.intent.action.VIEW',
        'sourceUri': 'content://downloads/1',
        'eventId': 'cold-1',
      });
      expect(
        ExternalPdfIntentService.instance.pendingViewerPdf?.fileName,
        equals('cold_start.pdf'),
      );

      // Sequential PDF before navigation ready updates pendingViewerPdf cleanly
      await ExternalPdfIntentService.instance.handleIncomingPayload({
        'filePath': file2.path,
        'fileName': 'warm_start.pdf',
        'sourceAction': 'android.intent.action.VIEW',
        'sourceUri': 'content://downloads/2',
        'eventId': 'warm-2',
      });
      expect(
        ExternalPdfIntentService.instance.pendingViewerPdf?.fileName,
        equals('warm_start.pdf'),
      );
    });

    test(
      '9 & 10. Rejects invalid PDF content and empty/inaccessible URIs safely',
      () async {
        final invalidFile = await createInvalidPdf('fake_pdf.pdf');
        final errors = <String>[];
        final sub = ExternalPdfIntentService.instance.onError.listen(
          errors.add,
        );

        final resInvalid = await ExternalPdfIntentService.instance
            .handleIncomingPayload({
              'filePath': invalidFile.path,
              'fileName': 'fake_pdf.pdf',
              'sourceAction': 'android.intent.action.VIEW',
              'eventId': 'invalid-1',
            });
        expect(resInvalid, isNull);

        final resEmptyUri = await ExternalPdfIntentService.instance
            .handleIncomingPayload({
              'error': 'INACCESSIBLE_URI',
              'message': 'Unable to open the shared PDF document.',
              'eventId': 'err-uri-1',
            });
        expect(resEmptyUri, isNull);

        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(errors.length, equals(2));
        await sub.cancel();
      },
    );

    test('13. Preserves pending PDF during login flow', () async {
      final file = await createValidPdf('pending_login.pdf');
      final pdf = ExternalPdfFile(
        filePath: file.path,
        fileName: 'pending_login.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: await file.length(),
        eventId: 'login-1',
        receivedAt: DateTime.now(),
      );

      ExternalPdfIntentService.instance.setPendingSaveAfterLogin(pdf);
      expect(
        ExternalPdfIntentService.instance.pendingSaveAfterLogin?.fileName,
        equals('pending_login.pdf'),
      );

      final consumed = ExternalPdfIntentService.instance
          .consumePendingSaveAfterLogin();
      expect(consumed?.fileName, equals('pending_login.pdf'));
      expect(ExternalPdfIntentService.instance.pendingSaveAfterLogin, isNull);
    });

    test('16. Deduplicates repeated intent delivery by eventId and rapid URI signature', () async {
      final file = await createValidPdf('duplicate_test.pdf');

      final first = await ExternalPdfIntentService.instance
          .handleIncomingPayload({
            'filePath': file.path,
            'fileName': 'duplicate_test.pdf',
            'sourceAction': 'android.intent.action.VIEW',
            'sourceUri': 'content://whatsapp/999',
            'eventId': 'dup-event-1',
          });
      expect(first, isNotNull);

      // Same eventId rejected
      final sameEvent = await ExternalPdfIntentService.instance
          .handleIncomingPayload({
            'filePath': file.path,
            'fileName': 'duplicate_test.pdf',
            'sourceAction': 'android.intent.action.VIEW',
            'sourceUri': 'content://whatsapp/999',
            'eventId': 'dup-event-1',
          });
      expect(sameEvent, isNull);

      // Different eventId but identical URI within 1.5s dedupe window rejected
      final rapidRepeat = await ExternalPdfIntentService.instance
          .handleIncomingPayload({
            'filePath': file.path,
            'fileName': 'duplicate_test.pdf',
            'sourceAction': 'android.intent.action.VIEW',
            'sourceUri': 'content://whatsapp/999',
            'eventId': 'dup-event-2',
          });
      expect(rapidRepeat, isNull);
    });
  });

  group('Existing PDF Viewer (EditPdfScreen) External Import Integration', () {
    testWidgets(
      '11, 12, 14 & 15. Renders external PDF offline and shows Save to Vertex Docs with ownership',
      (tester) async {
        late File file;
        late int fileLength;
        await tester.runAsync(() async {
          file = await createValidPdf('offline_whatsapp_doc.pdf');
          fileLength = await file.length();
        });

        final extPdf = ExternalPdfFile(
          filePath: file.path,
          fileName: 'offline_whatsapp_doc.pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: fileLength,
          sourceAction: 'android.intent.action.VIEW',
          eventId: 'widget-1',
          receivedAt: DateTime.now(),
        );

        final authProvider = AuthProvider();
        authProvider.setCurrentUserForTesting(
          UserModel(
            id: 'user_123',
            email: 'user@jmvertex.com',
            fullName: 'Test User',
            hasCloudAccess: false,
            storagePlan: 'FREE',
          ),
        );
        final docProvider = DocumentProvider();
        docProvider.setUserId('user_123');

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<DocumentProvider>.value(
                value: docProvider,
              ),
            ],
            child: MaterialApp(
              home: EditPdfScreen(
                initialFile: extPdf.file,
                initialFileName: extPdf.fileName,
                externalPdfFile: extPdf,
              ),
            ),
          ),
        );
        for (int i = 0; i < 40; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find.text('Save to Vertex Docs').evaluate().isNotEmpty) {
            break;
          }
        }

        expect(find.text('offline_whatsapp_doc.pdf'), findsOneWidget);
        expect(find.text('Save to Vertex Docs'), findsOneWidget);

        // Verify ownership association when saved to DocumentProvider library
        await tester.runAsync(() async {
          await docProvider.addDocument(
            DocumentModel(
              id: 'ext_saved_1',
              title: extPdf.displayTitle,
              fileName: extPdf.fileName,
              mimeType: 'application/pdf',
              fileSizeBytes: extPdf.fileSizeBytes,
              storagePath: extPdf.filePath,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            ),
          );
        });

        expect(docProvider.documents.length, equals(1));
        expect(docProvider.documents.first.userId, equals('user_123'));
        expect(
          docProvider.documents.first.fileName,
          equals('offline_whatsapp_doc.pdf'),
        );
      },
    );

    testWidgets(
      '17. Multi-tab support keeps first document open when second PDF or ACTION_SEND_MULTIPLE arrives, including Unicode filenames',
      (tester) async {
        late File pdf1;
        late File pdf2;
        await tester.runAsync(() async {
          pdf1 = await createValidPdf('Invoice 2026 — தமிழ்.pdf');
          pdf2 = await createValidPdf('WhatsApp Statement 2.pdf');
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: MaterialApp(
              navigatorKey: ExternalPdfIntentService.navigatorKey,
              home: const Scaffold(body: Text('Home')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        ExternalPdfIntentService.instance.markNavigationReady();

        await tester.runAsync(() async {
          await ExternalPdfIntentService.instance.handleIncomingPayload({
            'filePath': pdf1.path,
            'fileName': 'Invoice 2026 — தமிழ்.pdf',
            'sourceAction': 'android.intent.action.VIEW',
            'sourceUri': 'content://com.whatsapp.provider.media/item/unicode1',
            'eventId': 'evt_multi_1',
          });
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(ExternalPdfIntentService.instance.openTabs.length, equals(1));
        expect(ExternalPdfIntentService.instance.activeTabIndex, equals(0));
        expect(ExternalPdfIntentService.instance.isViewerOpen, isTrue);

        // Open second PDF (e.g. from ACTION_SEND_MULTIPLE)
        await tester.runAsync(() async {
          await ExternalPdfIntentService.instance.handleIncomingPayload({
            'filePath': pdf2.path,
            'fileName': 'WhatsApp Statement 2.pdf',
            'sourceAction': 'android.intent.action.SEND_MULTIPLE',
            'sourceUri': 'content://com.whatsapp.provider.media/item/unicode2',
            'eventId': 'evt_multi_2',
          });
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(ExternalPdfIntentService.instance.openTabs.length, equals(2));
        expect(ExternalPdfIntentService.instance.activeTabIndex, equals(1));
        expect(find.text('Invoice 2026 — தமிழ்.pdf'), findsWidgets);
        expect(find.text('WhatsApp Statement 2.pdf'), findsWidgets);

        // Switch back to first tab and verify second tab stays open
        ExternalPdfIntentService.instance.selectTab(0);
        await tester.pump();
        expect(ExternalPdfIntentService.instance.activeTabIndex, equals(0));
        expect(ExternalPdfIntentService.instance.openTabs.length, equals(2));

        // Re-opening same URI switches to existing tab without duplicating
        await tester.runAsync(() async {
          await ExternalPdfIntentService.instance.handleIncomingPayload({
            'filePath': pdf2.path,
            'fileName': 'WhatsApp Statement 2.pdf',
            'sourceAction': 'android.intent.action.VIEW',
            'sourceUri': 'content://com.whatsapp.provider.media/item/unicode2',
            'eventId': 'evt_multi_2_reopen',
          });
        });
        await tester.pump();
        expect(ExternalPdfIntentService.instance.openTabs.length, equals(2));
        expect(ExternalPdfIntentService.instance.activeTabIndex, equals(1));

        // Unmount viewer so Windows releases temp PDF file handles before tearDown
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      },
    );
  });
}
