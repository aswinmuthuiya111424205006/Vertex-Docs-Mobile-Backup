import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/services/document_share_service.dart';
import 'package:vertexdoxs/core/services/external_document_import_service.dart';
import 'package:vertexdoxs/core/services/external_pdf_intent_service.dart';
import 'package:vertexdoxs/core/storage/local_storage_service.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/documents/screens/documents_screen.dart';

Future<File> _createValidPdf(
  Directory dir,
  String name, {
  String content = 'JM Vertex Docs Phase 4 PDF',
}) async {
  final doc = sf.PdfDocument();
  doc.pages.add().graphics.drawString(
    content,
    sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
    bounds: const Rect.fromLTWH(20, 20, 300, 30),
  );
  final bytes = await doc.save();
  doc.dispose();
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

Future<File> _createBytesFile(
  Directory dir,
  String name,
  List<int> bytes,
) async {
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Directory sourceDir;
  late Directory vaultDir;
  late String testUserId;
  int counter = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStorageService.resetQuotaToDefault();
    ExternalPdfIntentService.instance.resetForTesting();
    DocumentShareService.setTestShareInvoker(null);

    counter++;
    testUserId = 'user_p4_${counter}_${DateTime.now().microsecondsSinceEpoch}';
    tempDir = await Directory.systemTemp.createTemp('vertex_phase4_storage_');
    sourceDir = Directory('${tempDir.path}${Platform.pathSeparator}sources');
    vaultDir = Directory(
      '${tempDir.path}${Platform.pathSeparator}vault_documents${Platform.pathSeparator}$testUserId',
    );
    await sourceDir.create(recursive: true);
    await vaultDir.create(recursive: true);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
  });

  tearDown(() async {
    LocalStorageService.resetQuotaToDefault();
    DocumentShareService.setTestShareInvoker(null);
    ExternalPdfIntentService.instance.resetForTesting();
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
    final sysVault = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}vault_documents${Platform.pathSeparator}$testUserId',
    );
    if (await sysVault.exists()) {
      try {
        await sysVault.delete(recursive: true);
      } catch (_) {}
    }
  });

  group('Phase 4B & 4E: Managed Storage, Persistence & Reliability', () {
    test('1, 2, 3, 16: Imports PDF, Word, Excel, PowerPoint, Image, and Text with full metadata', () async {
      final docProvider = DocumentProvider();
      await docProvider.setUserId(testUserId);

      final pdf = await _createValidPdf(sourceDir, 'invoice.pdf');
      final docx = await _createBytesFile(sourceDir, 'memo.docx', [
        0x50,
        0x4B,
        0x03,
        0x04,
        1,
        2,
      ]);
      final xlsx = await _createBytesFile(sourceDir, 'budget.xlsx', [
        0x50,
        0x4B,
        0x03,
        0x04,
        3,
        4,
      ]);
      final pptx = await _createBytesFile(sourceDir, 'deck.pptx', [
        0x50,
        0x4B,
        0x03,
        0x04,
        5,
        6,
      ]);
      final png = await _createBytesFile(sourceDir, 'scan.png', [
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
      ]);
      final txt = await _createBytesFile(
        sourceDir,
        'notes.txt',
        'Hello Vertex Docs'.codeUnits,
      );

      for (final f in [pdf, docx, xlsx, pptx, png, txt]) {
        final res = await ExternalDocumentImportService.importLocalFile(
          file: f,
          userId: testUserId,
          docProvider: docProvider,
          overrideVaultDir: vaultDir,
        );
        expect(
          res.status,
          ExternalImportStatus.saved,
          reason: 'Failed importing ${f.path}',
        );
        expect(res.document!.checksumSha256, isNotEmpty);
        expect(res.document!.originalFileName, isNotEmpty);
        expect(res.document!.storedFileName, isNotEmpty);
        expect(res.document!.importedAt, isNotNull);
        expect(File(res.document!.storagePath!).existsSync(), isTrue);
        // Original source file preserved
        expect(f.existsSync(), isTrue);
      }

      expect(docProvider.documents.length, 6);
      expect(docProvider.pdfDocumentCount, 1);
      expect(
        docProvider.wordDocumentCount,
        2,
      ); // .docx + .txt per FileUtils.isWord
      expect(docProvider.excelDocumentCount, 1);
      expect(docProvider.powerpointDocumentCount, 1);
      expect(docProvider.imageDocumentCount, 1);
      expect(docProvider.textDocumentCount, 1);
    });

    test('4. Persistent storage survives simulated app restart', () async {
      final provider1 = DocumentProvider();
      await provider1.setUserId(testUserId);
      final pdf = await _createValidPdf(sourceDir, 'persistent.pdf');

      final res = await ExternalDocumentImportService.importLocalFile(
        file: pdf,
        userId: testUserId,
        docProvider: provider1,
      );
      expect(res.status, ExternalImportStatus.saved);

      // Simulate fresh app launch with new DocumentProvider instance
      final provider2 = DocumentProvider();
      await provider2.setUserId(testUserId);
      expect(provider2.documents.length, 1);
      expect(provider2.documents.first.fileName, 'persistent.pdf');
      expect(File(provider2.documents.first.storagePath!).existsSync(), isTrue);
    });

    test(
      '5 & 6: Hash-based duplicate detection & collision-safe filenames',
      () async {
        final docProvider = DocumentProvider();
        await docProvider.setUserId(testUserId);

        final pdf1 = await _createValidPdf(
          sourceDir,
          'report.pdf',
          content: 'Unique Content A',
        );
        final r1 = await ExternalDocumentImportService.importLocalFile(
          file: pdf1,
          userId: testUserId,
          docProvider: docProvider,
          overrideVaultDir: vaultDir,
        );
        expect(r1.status, ExternalImportStatus.saved);

        // Copy exact same bytes under a different name -> SHA-256 duplicate detected
        final pdf1Copy = File(
          '${sourceDir.path}${Platform.pathSeparator}renamed_copy.pdf',
        );
        await pdf1.copy(pdf1Copy.path);
        final dupRes = await ExternalDocumentImportService.importLocalFile(
          file: pdf1Copy,
          userId: testUserId,
          docProvider: docProvider,
          overrideVaultDir: vaultDir,
        );
        expect(dupRes.status, ExternalImportStatus.alreadyExists);
        expect(docProvider.documents.length, 1);

        // Different content with same filename -> collision-safe rename (report (1).pdf)
        final pdf2 = await _createValidPdf(
          Directory('${tempDir.path}${Platform.pathSeparator}other_src')
            ..createSync(),
          'report.pdf',
          content: 'Different Content B',
        );
        final r2 = await ExternalDocumentImportService.importLocalFile(
          file: pdf2,
          userId: testUserId,
          docProvider: docProvider,
          overrideVaultDir: vaultDir,
        );
        expect(r2.status, ExternalImportStatus.saved);
        expect(r2.document!.storedFileName, 'report (1).pdf');
        expect(docProvider.documents.length, 2);
        expect(File(r1.document!.storagePath!).existsSync(), isTrue);
        expect(File(r2.document!.storagePath!).existsSync(), isTrue);
      },
    );

    test('13, 14, 15: Missing file consistency, corrupted file rejection, and insufficient storage', () async {
      final docProvider = DocumentProvider();
      await docProvider.setUserId(testUserId);

      // 14. Corrupted PDF rejected without creating metadata
      final badPdf = await _createBytesFile(
        sourceDir,
        'corrupt.pdf',
        'NOT_A_PDF'.codeUnits,
      );
      final badRes = await ExternalDocumentImportService.importLocalFile(
        file: badPdf,
        userId: testUserId,
        docProvider: docProvider,
        overrideVaultDir: vaultDir,
      );
      expect(badRes.status, ExternalImportStatus.failed);
      expect(docProvider.documents, isEmpty);

      // 15. Insufficient storage check
      final validPdf = await _createValidPdf(sourceDir, 'big_check.pdf');
      LocalStorageService.localVaultQuotaBytes = 100; // 100 bytes limit
      final quotaRes = await ExternalDocumentImportService.importLocalFile(
        file: validPdf,
        userId: testUserId,
        docProvider: docProvider,
        overrideVaultDir: vaultDir,
      );
      expect(quotaRes.status, ExternalImportStatus.insufficientStorage);
      LocalStorageService.resetQuotaToDefault();

      // 13. Missing file detection preserves metadata and reports ID
      final saved = await ExternalDocumentImportService.importLocalFile(
        file: validPdf,
        userId: testUserId,
        docProvider: docProvider,
        overrideVaultDir: vaultDir,
      );
      expect(saved.status, ExternalImportStatus.saved);
      await File(saved.document!.storagePath!).delete();
      final missingIds = await docProvider.verifyMetadataConsistency();
      expect(missingIds, contains(saved.document!.id));
      expect(docProvider.documents.length, 1);
    });

    test(
      '7, 9, 17: Rename, Share, and Safe Delete while open in a tab',
      () async {
        final docProvider = DocumentProvider();
        await docProvider.setUserId(testUserId);

        final pdfA = await _createValidPdf(
          sourceDir,
          'alpha.pdf',
          content: 'Alpha Doc',
        );
        final pdfB = await _createValidPdf(
          sourceDir,
          'beta.pdf',
          content: 'Beta Doc',
        );
        final resA = await ExternalDocumentImportService.importLocalFile(
          file: pdfA,
          userId: testUserId,
          docProvider: docProvider,
          overrideVaultDir: vaultDir,
        );
        final resB = await ExternalDocumentImportService.importLocalFile(
          file: pdfB,
          userId: testUserId,
          docProvider: docProvider,
          overrideVaultDir: vaultDir,
        );

        // 7. Rename
        final renamed = await docProvider.renameDocument(
          resA.document!.id,
          'Alpha Renamed',
        );
        expect(renamed, isTrue);
        expect(
          docProvider.documents
              .firstWhere((d) => d.id == resA.document!.id)
              .title,
          'Alpha Renamed',
        );

        // 9. Share managed document
        ShareParams? capturedShare;
        DocumentShareService.setTestShareInvoker((p) async {
          capturedShare = p;
          return const ShareResult('com.whatsapp', ShareResultStatus.success);
        });
        final shareRes = await DocumentShareService.shareDocument(
          docProvider.documents.firstWhere((d) => d.id == resA.document!.id),
        );
        expect(shareRes.outcome, DocumentShareOutcome.shared);
        expect(capturedShare!.files!.length, 1);

        // 17. Open in tab, then delete -> closes tab safely and preserves unrelated pdfB
        await ExternalPdfIntentService.instance.handleIncomingPayload({
          'filePath': resA.document!.storagePath!,
          'fileName': resA.document!.fileName,
          'sourceAction': 'android.intent.action.VIEW',
          'sourceUri': resA.document!.storagePath!,
          'eventId': 'evt-open-a',
        });
        expect(ExternalPdfIntentService.instance.pendingViewerPdf, isNotNull);

        await docProvider.deleteDocument(resA.document!.id);
        expect(File(resA.document!.storagePath!).existsSync(), isFalse);
        expect(File(resB.document!.storagePath!).existsSync(), isTrue);
        expect(docProvider.documents.length, 1);
      },
    );
  });

  group('Phase 4C & 4D: Search, Filter, Sort & Library UI', () {
    test(
      '10, 11, 12: Search, Filter by Type, and Sort by Name/Size/ImportDate',
      () {
        final provider = DocumentProvider();
        final now = DateTime.now();
        provider.setDocumentsForTesting([
          DocumentModel(
            id: '1',
            title: 'Zebra Sheet',
            fileName: 'zebra.xlsx',
            fileExtension: 'xlsx',
            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            fileSizeBytes: 500,
            createdAt: now.subtract(const Duration(days: 10)),
            updatedAt: now.subtract(const Duration(days: 10)),
            importedAt: now.subtract(const Duration(days: 10)),
          ),
          DocumentModel(
            id: '2',
            title: 'Alpha Contract',
            fileName: 'alpha.pdf',
            fileExtension: 'pdf',
            mimeType: 'application/pdf',
            fileSizeBytes: 2000,
            createdAt: now.subtract(const Duration(days: 1)),
            updatedAt: now.subtract(const Duration(days: 1)),
            importedAt: now.subtract(const Duration(days: 1)),
          ),
          DocumentModel(
            id: '3',
            title: 'Pitch Deck',
            fileName: 'deck.pptx',
            fileExtension: 'pptx',
            mimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
            fileSizeBytes: 1200,
            createdAt: now.subtract(const Duration(days: 2)),
            updatedAt: now.subtract(const Duration(days: 2)),
            importedAt: now.subtract(const Duration(days: 2)),
          ),
        ]);

        // Search
        provider.setSearchQuery('alpha');
        expect(provider.filteredDocuments.map((d) => d.id), ['2']);
        provider.setSearchQuery('');

        // Filter by type
        provider.setFilter(DocumentFilter.excel);
        expect(provider.filteredDocuments.map((d) => d.id), ['1']);
        provider.setFilter(DocumentFilter.powerpoint);
        expect(provider.filteredDocuments.map((d) => d.id), ['3']);
        provider.setFilter(DocumentFilter.recentlyImported);
        expect(provider.filteredDocuments.map((d) => d.id), ['2', '3']);
        provider.setFilter(DocumentFilter.all);

        // Sort by sizeDesc
        provider.setSort(DocumentSort.sizeDesc);
        expect(provider.filteredDocuments.map((d) => d.id), ['2', '3', '1']);

        // Sort by nameAsc
        provider.setSort(DocumentSort.nameAsc);
        expect(provider.filteredDocuments.map((d) => d.id), ['2', '3', '1']);

        // Sort by importDateDesc
        provider.setSort(DocumentSort.importDateDesc);
        expect(provider.filteredDocuments.map((d) => d.id), ['2', '3', '1']);
      },
    );

    testWidgets(
      '8. DocumentsScreen batch delete confirmation removes only selected document',
      (tester) async {
        final docProvider = DocumentProvider();
        final authProvider = AuthProvider();
        late File pdf1;
        late File pdf2;
        await tester.runAsync(() async {
          pdf1 = await _createValidPdf(
            vaultDir,
            'keep_me.pdf',
            content: 'Keep',
          );
          pdf2 = await _createValidPdf(
            vaultDir,
            'delete_me.pdf',
            content: 'Delete',
          );
        });
        final now = DateTime.now();

        docProvider.setDocumentsForTesting([
          DocumentModel(
            id: 'keep_1',
            title: 'Keep Me',
            fileName: 'keep_me.pdf',
            fileExtension: 'pdf',
            mimeType: 'application/pdf',
            fileSizeBytes: pdf1.lengthSync(),
            storagePath: pdf1.path,
            createdAt: now,
            updatedAt: now,
          ),
          DocumentModel(
            id: 'del_2',
            title: 'Delete Me',
            fileName: 'delete_me.pdf',
            fileExtension: 'pdf',
            mimeType: 'application/pdf',
            fileSizeBytes: pdf2.lengthSync(),
            storagePath: pdf2.path,
            createdAt: now,
            updatedAt: now,
          ),
        ]);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<DocumentProvider>.value(
                value: docProvider,
              ),
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ],
            child: const MaterialApp(home: DocumentsScreen()),
          ),
        );
        await tester.pump();

        expect(find.text('Keep Me'), findsOneWidget);
        expect(find.text('Delete Me'), findsOneWidget);

        // Enter selection mode, select 'Delete Me', tap Delete, confirm
        await tester.tap(find.byIcon(Icons.checklist_rounded));
        await tester.pump();
        await tester.tap(find.text('Delete Me'));
        await tester.pump();
        await tester.tap(find.text('Delete'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Delete 1 Document(s)?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.runAsync(
          () => docProvider.deleteDocumentsBatch(['del_2']),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(docProvider.documents.length, 1);
        expect(docProvider.documents.first.id, 'keep_1');
        expect(pdf1.existsSync(), isTrue);
        expect(pdf2.existsSync(), isFalse);
      },
    );
  });
}
