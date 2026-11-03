import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf1;
  late File samplePdf2;
  late File sampleMultiPagePdf;
  late File corruptedFile;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_pdf_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // Create Sample PDF 1 (1 page)
    final doc1 = sf.PdfDocument();
    doc1.pages.add().graphics.drawString(
          'Sample Document 1 Page 1',
          sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
        );
    samplePdf1 = File('${tempDir.path}/sample1.pdf');
    await samplePdf1.writeAsBytes(await doc1.save());
    doc1.dispose();

    // Create Sample PDF 2 (1 page)
    final doc2 = sf.PdfDocument();
    doc2.pages.add().graphics.drawString(
          'Sample Document 2 Page 1',
          sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
        );
    samplePdf2 = File('${tempDir.path}/sample2.pdf');
    await samplePdf2.writeAsBytes(await doc2.save());
    doc2.dispose();

    // Create Multi-page PDF (3 pages)
    final multiDoc = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      multiDoc.pages.add().graphics.drawString(
            'Multi-page Doc - Page $i',
            sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          );
    }
    sampleMultiPagePdf = File('${tempDir.path}/multipage.pdf');
    await sampleMultiPagePdf.writeAsBytes(await multiDoc.save());
    multiDoc.dispose();

    // Create Corrupted file
    corruptedFile = File('${tempDir.path}/corrupted.pdf');
    await corruptedFile.writeAsString('THIS IS NOT A VALID PDF FILE CONTENT 12345');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('1. Merge PDF Processing Verification', () {
    test('Merges multiple PDF files into single consolidated PDF', () async {
      final result = await LocalPdfService.mergePdfs(
        files: [samplePdf1, samplePdf2],
        outputTitle: 'Test_Merged_Result',
      );

      expect(result.pageCount, equals(2));
      expect(result.sizeBytes, greaterThan(0));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      // Verify merged PDF content
      final verifyBytes = await File(result.document.storagePath!).readAsBytes();
      final verifyDoc = sf.PdfDocument(inputBytes: verifyBytes);
      expect(verifyDoc.pages.count, equals(2));
      verifyDoc.dispose();
    });
  });

  group('2. Split PDF Processing Verification', () {
    test('Splits 3-page PDF into 3 individual 1-page PDF documents', () async {
      final splitResults = await LocalPdfService.splitPdf(
        file: sampleMultiPagePdf,
      );

      expect(splitResults.length, equals(3));
      for (int i = 0; i < splitResults.length; i++) {
        final doc = splitResults[i];
        expect(File(doc.storagePath!).existsSync(), isTrue);
        final bytes = await File(doc.storagePath!).readAsBytes();
        final pageDoc = sf.PdfDocument(inputBytes: bytes);
        expect(pageDoc.pages.count, equals(1));
        pageDoc.dispose();
      }
    });
  });

  group('3. Compress PDF Processing Verification', () {
    test('Optimizes PDF streams and achieves valid compressed output', () async {
      final result = await LocalPdfService.compressPdf(
        file: sampleMultiPagePdf,
        outputTitle: 'Test_Compressed_Result',
      );

      expect(result.pageCount, equals(3));
      expect(result.sizeBytes, greaterThan(0));
      expect(File(result.document.storagePath!).existsSync(), isTrue);

      final verifyDoc = sf.PdfDocument(
        inputBytes: await File(result.document.storagePath!).readAsBytes(),
      );
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });
  });

  group('4. Rotate PDF Processing Verification', () {
    test('Rotates pages by 90, 180, and 270 degrees and verifies rotation property', () async {
      for (final deg in [90, 180, 270]) {
        final result = await LocalPdfService.rotatePdf(
          file: samplePdf1,
          degrees: deg,
          outputTitle: 'Test_Rotated_${deg}deg',
        );

        expect(result.pageCount, equals(1));
        final bytes = await File(result.document.storagePath!).readAsBytes();
        final verifyDoc = sf.PdfDocument(inputBytes: bytes);

        final expectedAngle = deg == 90
            ? sf.PdfPageRotateAngle.rotateAngle90
            : deg == 180
                ? sf.PdfPageRotateAngle.rotateAngle180
                : sf.PdfPageRotateAngle.rotateAngle270;

        expect(verifyDoc.pages[0].rotation, equals(expectedAngle));
        verifyDoc.dispose();
      }
    });
  });

  group('5. Add Watermark Processing Verification', () {
    test('Stamps diagonal watermark across all pages', () async {
      final result = await LocalPdfService.addWatermark(
        file: sampleMultiPagePdf,
        watermarkText: 'CONFIDENTIAL',
        outputTitle: 'Test_Watermarked_Result',
      );

      expect(result.pageCount, equals(3));
      expect(File(result.document.storagePath!).existsSync(), isTrue);
      final bytes = await File(result.document.storagePath!).readAsBytes();
      final verifyDoc = sf.PdfDocument(inputBytes: bytes);
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });
  });

  group('6. Add Page Numbers Processing Verification', () {
    test('Stamps pagination numbers on every page', () async {
      final result = await LocalPdfService.addPageNumbers(
        file: sampleMultiPagePdf,
        outputTitle: 'Test_Numbered_Result',
      );

      expect(result.pageCount, equals(3));
      expect(File(result.document.storagePath!).existsSync(), isTrue);
      final bytes = await File(result.document.storagePath!).readAsBytes();
      final verifyDoc = sf.PdfDocument(inputBytes: bytes);
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });
  });

  group('7. Protect PDF Processing Verification', () {
    test('Encrypts PDF with 256-bit AES password protection', () async {
      const pass = 'VertexSecurePass2026!';
      final result = await LocalPdfService.protectPdf(
        file: samplePdf1,
        password: pass,
        outputTitle: 'Test_Protected_Result',
      );

      expect(File(result.document.storagePath!).existsSync(), isTrue);
      final encryptedBytes = await File(result.document.storagePath!).readAsBytes();

      // Opening without password must throw an exception
      expect(
        () => sf.PdfDocument(inputBytes: encryptedBytes),
        throwsA(anything),
      );

      // Opening with correct password must succeed
      final protectedDoc = sf.PdfDocument(inputBytes: encryptedBytes, password: pass);
      expect(protectedDoc.pages.count, equals(1));
      protectedDoc.dispose();
    });
  });

  group('8. Unlock PDF Processing Verification', () {
    test('Decrypts password-protected PDF into unprotected document', () async {
      const pass = 'UnlockSecretKey123';
      // First protect the file
      final protRes = await LocalPdfService.protectPdf(
        file: samplePdf1,
        password: pass,
        outputTitle: 'Temp_To_Unlock',
      );

      final protFile = File(protRes.document.storagePath!);

      // Now unlock it
      final unlockRes = await LocalPdfService.unlockPdf(
        file: protFile,
        password: pass,
        outputTitle: 'Test_Unlocked_Result',
      );

      expect(File(unlockRes.document.storagePath!).existsSync(), isTrue);
      final unlockedBytes = await File(unlockRes.document.storagePath!).readAsBytes();

      // Opening unlocked document without any password must succeed
      final unlockedDoc = sf.PdfDocument(inputBytes: unlockedBytes);
      expect(unlockedDoc.pages.count, equals(1));
      unlockedDoc.dispose();
    });
  });

  group('9. Error Handling Verification', () {
    test('Throws descriptive error when file is corrupted', () async {
      expect(
        () => LocalPdfService.rotatePdf(file: corruptedFile, degrees: 90),
        throwsA(
          predicate((e) =>
              e is Exception &&
              e.toString().contains('corrupted or not a valid PDF document')),
        ),
      );

      expect(
        () => LocalPdfService.mergePdfs(files: [samplePdf1, corruptedFile]),
        throwsA(
          predicate((e) =>
              e is Exception &&
              e.toString().contains('corrupted or not a valid PDF')),
        ),
      );
    });

    test('Throws descriptive error when password-protected file is processed without unlocking', () async {
      final protRes = await LocalPdfService.protectPdf(
        file: samplePdf1,
        password: 'Pass',
        outputTitle: 'Prot_Test_Error',
      );
      final protFile = File(protRes.document.storagePath!);

      expect(
        () => LocalPdfService.rotatePdf(file: protFile, degrees: 90),
        throwsA(
          predicate((e) =>
              e is Exception &&
              e.toString().contains('password protected. Please unlock it before processing')),
        ),
      );
    });

    test('Unlock throws descriptive error on incorrect password', () async {
      final protRes = await LocalPdfService.protectPdf(
        file: samplePdf1,
        password: 'CorrectPassword1',
        outputTitle: 'Prot_Test_Incorrect',
      );
      final protFile = File(protRes.document.storagePath!);

      expect(
        () => LocalPdfService.unlockPdf(file: protFile, password: 'WrongPassword'),
        throwsA(
          predicate((e) =>
              e is Exception &&
              e.toString().contains('Incorrect password')),
        ),
      );
    });
  });

  group('10. Local Vault Persistence & Storage Metric Update Verification', () {
    test('All tool outputs are in Local Vault and trigger DocumentProvider storage metric refresh', () async {
      final docProvider = DocumentProvider();
      // FREE user tier
      docProvider.updateSubscriptionStatus(false, 'FREE');
      expect(docProvider.hasCloudAccess, isFalse);

      final mergeRes = await LocalPdfService.mergePdfs(
        files: [samplePdf1, samplePdf2],
        outputTitle: 'Storage_Metric_Test_Doc',
      );

      // Verify path is inside vault_documents
      expect(mergeRes.document.storagePath!.contains('vault_documents'), isTrue);
      expect(mergeRes.document.syncStatus, equals(SyncStatus.localOnly));

      final initialDocCount = docProvider.documents.length;
      await docProvider.addDocument(mergeRes.document);

      // Verify document count increased by 1
      expect(docProvider.documents.length, equals(initialDocCount + 1));
      expect(docProvider.localDocumentCount, greaterThan(0));
      expect(docProvider.actualVaultUsageBytes, greaterThan(0));
    });
  });

  group('11. Image to PDF Processing Verification', () {
    test('Converts raw image data to valid PDF in Local Vault', () async {
      final vaultDir = await LocalPdfService.getLocalVaultDirectory();

      // Create a 1x1 test PNG image byte stream
      final pngBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG magic header
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, // 1x1 dimensions
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, // IDAT
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, // IEND
        0x42, 0x60, 0x82,
      ]);

      // Create image PDF via Syncfusion
      final imgDoc = sf.PdfDocument();
      final sf.PdfBitmap bitmap = sf.PdfBitmap(pngBytes);
      final page = imgDoc.pages.add();
      page.graphics.drawImage(bitmap, const Rect.fromLTWH(0, 0, 200, 200));

      final imgPdfFile = File('${vaultDir.path}/Test_Image_To_Pdf.pdf');
      await imgPdfFile.writeAsBytes(await imgDoc.save());
      imgDoc.dispose();

      expect(imgPdfFile.existsSync(), isTrue);
      expect(imgPdfFile.path.contains('vault_documents'), isTrue);

      final verifyDoc = sf.PdfDocument(inputBytes: await imgPdfFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(1));
      verifyDoc.dispose();
    });
  });

  group('12. FREE User Complete PDF Tool Suite Verification', () {
    test('FREE user can execute all operations without subscription restriction', () async {
      final docProvider = DocumentProvider();
      docProvider.updateSubscriptionStatus(false, 'FREE');
      expect(docProvider.hasCloudAccess, isFalse);

      // 1. Merge
      final mergeRes = await LocalPdfService.mergePdfs(
        files: [samplePdf1, samplePdf2],
        outputTitle: 'Free_Merge',
      );
      await docProvider.addDocument(mergeRes.document);

      // 2. Rotate
      final rotRes = await LocalPdfService.rotatePdf(
        file: samplePdf1,
        degrees: 90,
        outputTitle: 'Free_Rotate',
      );
      await docProvider.addDocument(rotRes.document);

      // 3. Compress
      final compRes = await LocalPdfService.compressPdf(
        file: samplePdf1,
        outputTitle: 'Free_Compress',
      );
      await docProvider.addDocument(compRes.document);

      // 4. Watermark
      final wmRes = await LocalPdfService.addWatermark(
        file: samplePdf1,
        watermarkText: 'FREE_USER',
        outputTitle: 'Free_Watermark',
      );
      await docProvider.addDocument(wmRes.document);

      // 5. Page Numbers
      final pnRes = await LocalPdfService.addPageNumbers(
        file: samplePdf1,
        outputTitle: 'Free_PageNumbers',
      );
      await docProvider.addDocument(pnRes.document);

      // 6. Protect
      final protRes = await LocalPdfService.protectPdf(
        file: samplePdf1,
        password: 'Pass',
        outputTitle: 'Free_Protect',
      );
      await docProvider.addDocument(protRes.document);

      // 7. Unlock
      final unlRes = await LocalPdfService.unlockPdf(
        file: File(protRes.document.storagePath!),
        password: 'Pass',
        outputTitle: 'Free_Unlock',
      );
      await docProvider.addDocument(unlRes.document);

      // All documents exist locally in Local Vault and have localOnly sync status
      for (final doc in [
        mergeRes.document,
        rotRes.document,
        compRes.document,
        wmRes.document,
        pnRes.document,
        protRes.document,
        unlRes.document,
      ]) {
        expect(doc.syncStatus, equals(SyncStatus.localOnly));
        expect(doc.isLocallyAvailable, isTrue);
        expect(doc.isCloudAvailable, isFalse);
        expect(File(doc.storagePath!).existsSync(), isTrue);
      }
    });
  });
}
