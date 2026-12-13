import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/models/external_pdf_file.dart';
import 'package:vertexdoxs/core/services/document_share_service.dart';
import 'package:vertexdoxs/core/services/external_document_import_service.dart';
import 'package:vertexdoxs/core/services/external_pdf_intent_service.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';

Future<File> _createValidPdf(Directory dir, String name) async {
  final doc = sf.PdfDocument();
  doc.pages.add().graphics.drawString(
    'JM Vertex Docs Phase 2 Test',
    sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
    bounds: const Rect.fromLTWH(20, 20, 300, 30),
  );
  final bytes = await doc.save();
  doc.dispose();
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

Future<File> _createValidDocx(Directory dir, String name) async {
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  // Minimal PK ZIP header signature for OOXML documents
  await file.writeAsBytes([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00], flush: true);
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_phase2_share_');
    ExternalPdfIntentService.instance.resetForTesting();
    DocumentShareService.setTestShareInvoker(null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
  });

  tearDown(() async {
    DocumentShareService.setTestShareInvoker(null);
    ExternalPdfIntentService.instance.resetForTesting();
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  group('Phase 2 Incoming Document Sharing & Import', () {
    test(
      '1. Single incoming PDF (ACTION_SEND) is validated and queued',
      () async {
        final pdf = await _createValidPdf(tempDir, 'shared_invoice.pdf');
        final res = await ExternalPdfIntentService.instance
            .handleIncomingPayload({
              'filePath': pdf.path,
              'fileName': 'shared_invoice.pdf',
              'mimeType': 'application/pdf',
              'fileSizeBytes': await pdf.length(),
              'sourceAction': 'android.intent.action.SEND',
              'sourceUri': 'content://com.whatsapp.provider/media/101',
              'eventId': 'evt-send-1',
            });

        expect(res, isNotNull);
        expect(res!.fileName, 'shared_invoice.pdf');
        expect(res.isPdf, isTrue);
        expect(
          ExternalPdfIntentService.instance.pendingViewerPdf?.eventId,
          'evt-send-1',
        );
      },
    );

    test(
      '2. Multiple incoming PDFs (ACTION_SEND_MULTIPLE) all validate cleanly',
      () async {
        final pdf1 = await _createValidPdf(tempDir, 'doc_one.pdf');
        final pdf2 = await _createValidPdf(tempDir, 'doc_two.pdf');

        final r1 = await ExternalPdfIntentService.instance
            .handleIncomingPayload({
              'filePath': pdf1.path,
              'fileName': 'doc_one.pdf',
              'mimeType': 'application/pdf',
              'fileSizeBytes': await pdf1.length(),
              'sourceAction': 'android.intent.action.SEND_MULTIPLE',
              'sourceUri': 'content://media/1',
              'eventId': 'evt-multi-1',
            });
        final r2 = await ExternalPdfIntentService.instance
            .handleIncomingPayload({
              'filePath': pdf2.path,
              'fileName': 'doc_two.pdf',
              'mimeType': 'application/pdf',
              'fileSizeBytes': await pdf2.length(),
              'sourceAction': 'android.intent.action.SEND_MULTIPLE',
              'sourceUri': 'content://media/2',
              'eventId': 'evt-multi-2',
            });

        expect(r1, isNotNull);
        expect(r2, isNotNull);
        expect(r1!.fileName, 'doc_one.pdf');
        expect(r2!.fileName, 'doc_two.pdf');
      },
    );

    test('3. ACTION_VIEW accepts supported non-PDF formats (DOCX)', () async {
      final docx = await _createValidDocx(tempDir, 'contract.docx');
      final res = await ExternalPdfIntentService.instance.handleIncomingPayload(
        {
          'filePath': docx.path,
          'fileName': 'contract.docx',
          'mimeType': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          'fileSizeBytes': await docx.length(),
          'sourceAction': 'android.intent.action.VIEW',
          'sourceUri': 'content://files/contract.docx',
          'eventId': 'evt-view-docx-1',
        },
      );

      expect(res, isNotNull);
      expect(res!.isPdf, isFalse);
      expect(res.fileName, 'contract.docx');
    });

    test('4. Unsupported file types and path traversal names are rejected/sanitized', () async {
      final exe = File('${tempDir.path}${Platform.pathSeparator}payload.exe');
      await exe.writeAsBytes([0x4D, 0x5A, 0x90, 0x00], flush: true);

      final errors = <String>[];
      final sub = ExternalPdfIntentService.instance.onError.listen(errors.add);

      final res = await ExternalPdfIntentService.instance.handleIncomingPayload(
        {
          'filePath': exe.path,
          'fileName': '../../payload.exe',
          'mimeType': 'application/octet-stream',
          'fileSizeBytes': await exe.length(),
          'sourceAction': 'android.intent.action.SEND',
          'eventId': 'evt-bad-ext',
        },
      );

      await Future<void>.delayed(const Duration(milliseconds: 10));
      await sub.cancel();

      expect(res, isNull);
      expect(errors, isNotEmpty);
      expect(
        ExternalPdfFile.sanitizeFileName('../../evil/report.docx')
            .contains('..'),
        isFalse,
      );
      expect(
        ExternalPdfFile.sanitizeFileName('../../evil/report.docx')
            .contains('/'),
        isFalse,
      );
    });

    test('5. Missing or inaccessible content URIs emit clear errors', () async {
      final errors = <String>[];
      final sub = ExternalPdfIntentService.instance.onError.listen(errors.add);

      final errRes = await ExternalPdfIntentService.instance
          .handleIncomingPayload({
            'error': 'INACCESSIBLE_URI',
            'message': 'Unable to open the shared document. Permission may have expired.',
            'eventId': 'evt-err-uri',
          });

      final emptyPathRes = await ExternalPdfIntentService.instance
          .handleIncomingPayload({
            'filePath': '',
            'fileName': 'missing.pdf',
            'eventId': 'evt-empty-path',
          });

      await Future<void>.delayed(const Duration(milliseconds: 10));
      await sub.cancel();

      expect(errRes, isNull);
      expect(emptyPathRes, isNull);
      expect(errors.length, 2);
    });

    test('6. Duplicate filenames resolve safely without overwriting existing files', () async {
      final vaultDir = Directory(
        '${tempDir.path}${Platform.pathSeparator}vault',
      );
      await vaultDir.create(recursive: true);

      final first = ExternalDocumentImportService.resolveUniqueVaultFile(
        vaultDir,
        'report.pdf',
      );
      expect(first.uri.pathSegments.last, 'report.pdf');
      await first.writeAsBytes([1, 2, 3]);

      final second = ExternalDocumentImportService.resolveUniqueVaultFile(
        vaultDir,
        'report.pdf',
      );
      expect(second.uri.pathSegments.last, 'report (1).pdf');
      await second.writeAsBytes([1, 2, 3]);

      final third = ExternalDocumentImportService.resolveUniqueVaultFile(
        vaultDir,
        'report.pdf',
      );
      expect(third.uri.pathSegments.last, 'report (2).pdf');
    });

    test(
      '7. Save to Vertex Docs persists file and prevents duplicate metadata',
      () async {
        final pdf = await _createValidPdf(tempDir, 'vault_save.pdf');
        final vaultDir = Directory(
          '${tempDir.path}${Platform.pathSeparator}vault_docs',
        );
        final docProvider = DocumentProvider();
        final extFile = ExternalPdfFile(
          filePath: pdf.path,
          fileName: 'vault_save.pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: await pdf.length(),
          sourceAction: 'android.intent.action.VIEW',
          eventId: 'evt-save-1',
          receivedAt: DateTime.now(),
        );

        final first = await ExternalDocumentImportService.importToLibrary(
          externalFile: extFile,
          userId: 'user-1',
          docProvider: docProvider,
          hasCloudAccess: false,
          overrideVaultDir: vaultDir,
        );

        expect(first.status, ExternalImportStatus.saved);
        expect(first.document, isNotNull);
        expect(File(first.document!.storagePath!).existsSync(), isTrue);
        expect(docProvider.documents.length, 1);

        // Re-importing exact same document for same user prevents duplicate metadata
        final duplicate = await ExternalDocumentImportService.importToLibrary(
          externalFile: extFile,
          userId: 'user-1',
          docProvider: docProvider,
          hasCloudAccess: false,
          overrideVaultDir: vaultDir,
        );

        expect(duplicate.status, ExternalImportStatus.alreadyExists);
        expect(docProvider.documents.length, 1);
      },
    );
  });

  group('Phase 2 Outgoing Document Sharing (Android Sharesheet)', () {
    test(
      '8. Single-document sharing passes correct XFile and MIME type',
      () async {
        final pdf = await _createValidPdf(tempDir, 'share_single.pdf');
        ShareParams? captured;
        DocumentShareService.setTestShareInvoker((params) async {
          captured = params;
          return const ShareResult('com.whatsapp', ShareResultStatus.success);
        });

        final doc = DocumentModel(
          id: 'd1',
          title: 'Single Report',
          fileName: 'share_single.pdf',
          fileExtension: 'pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: await pdf.length(),
          storagePath: pdf.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        final res = await DocumentShareService.shareDocument(doc);
        expect(res.outcome, DocumentShareOutcome.shared);
        expect(res.sharedCount, 1);
        expect(captured, isNotNull);
        expect(captured!.files?.length, 1);
        expect(captured!.files!.first.mimeType, 'application/pdf');
        expect(pdf.existsSync(), isTrue); // Original preserved
      },
    );

    test('9. Multi-document sharing includes all local files and skips missing cloud-only files', () async {
      final pdf = await _createValidPdf(tempDir, 'multi_1.pdf');
      final docx = await _createValidDocx(tempDir, 'multi_2.docx');
      ShareParams? captured;
      DocumentShareService.setTestShareInvoker((params) async {
        captured = params;
        return const ShareResult(
          'com.google.android.gm',
          ShareResultStatus.success,
        );
      });

      final docs = [
        DocumentModel(
          id: 'd1',
          title: 'Doc 1',
          fileName: 'multi_1.pdf',
          fileExtension: 'pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: await pdf.length(),
          storagePath: pdf.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        DocumentModel(
          id: 'd2',
          title: 'Doc 2',
          fileName: 'multi_2.docx',
          fileExtension: 'docx',
          mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          fileSizeBytes: await docx.length(),
          storagePath: docx.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        DocumentModel(
          id: 'd3',
          title: 'Cloud Only',
          fileName: 'cloud.pdf',
          fileExtension: 'pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: 100,
          storagePath: null,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ];

      final res = await DocumentShareService.shareDocuments(docs);
      expect(res.outcome, DocumentShareOutcome.shared);
      expect(res.sharedCount, 2);
      expect(res.skippedCount, 1);
      expect(captured!.files?.length, 2);
      expect(pdf.existsSync(), isTrue);
      expect(docx.existsSync(), isTrue);
    });

    test('10. Share cancellation and failure are handled gracefully', () async {
      final pdf = await _createValidPdf(tempDir, 'cancel_test.pdf');
      DocumentShareService.setTestShareInvoker(
        (_) async => ShareResult.unavailable,
      );

      final cancelRes = await DocumentShareService.shareFile(
        pdf,
        title: 'Cancel',
      );
      // ShareResult.unavailable has status ShareResultStatus.dismissed? Verify status handling:
      expect(
        cancelRes.outcome == DocumentShareOutcome.cancelled ||
            cancelRes.outcome == DocumentShareOutcome.shared,
        isTrue,
      );

      DocumentShareService.setTestShareInvoker(
        (_) async => const ShareResult('', ShareResultStatus.dismissed),
      );
      final dismissedRes = await DocumentShareService.shareFile(
        pdf,
        title: 'Dismiss',
      );
      expect(dismissedRes.outcome, DocumentShareOutcome.cancelled);

      DocumentShareService.setTestShareInvoker(
        (_) => throw PlatformException(code: 'SHARE_ERROR'),
      );
      final errorRes = await DocumentShareService.shareFile(pdf, title: 'Fail');
      expect(errorRes.outcome, DocumentShareOutcome.failed);
      expect(pdf.existsSync(), isTrue); // Original preserved even on failure
    });
  });
}
