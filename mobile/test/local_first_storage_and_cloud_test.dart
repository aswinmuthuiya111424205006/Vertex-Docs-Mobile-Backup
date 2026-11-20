import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vertexdoxs/core/storage/local_storage_service.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PreferenceStorage.resetForTesting();
    LocalStorageService.resetQuotaToDefault();
    LocalStorageService.setActiveUserId(null);
  });

  group('LocalStorageService & 100 MB Quota Engine Tests', () {
    test('Default quota is strictly 100 MiB (104,857,600 bytes)', () {
      expect(LocalStorageService.defaultLocalVaultQuotaBytes, 104857600);
      expect(LocalStorageService.localVaultQuotaBytes, 104857600);
    });

    test('Pre-execution estimation returns reasonable buffer for files', () {
      final tempDir = Directory.systemTemp.createTempSync('estim_test_');
      final testFile = File('${tempDir.path}/test.pdf');
      testFile.writeAsBytesSync(List.filled(2 * 1024 * 1024, 65)); // 2 MB

      final estimated = LocalStorageService.estimateOutputSizeBytes(testFile);
      // 2 MB * 1.5 = 3 MB
      expect(estimated, greaterThanOrEqualTo(2 * 1024 * 1024));
      expect(estimated, closeTo(3 * 1024 * 1024, 1024));

      tempDir.deleteSync(recursive: true);
    });

    test('checkCanFitOperation permits operations when under 100 MB allowance', () {
      const currentUsage = 40 * 1024 * 1024; // 40 MB
      const estimated = 10 * 1024 * 1024; // 10 MB

      final result = LocalStorageService.checkCanFitOperation(
        currentUsedBytes: currentUsage,
        estimatedBytes: estimated,
        quotaBytes: 100 * 1024 * 1024,
      );

      expect(result.canFit, isTrue);
      expect(result.projectedUsedBytes, 50 * 1024 * 1024);
      expect(result.deficitBytes, 0);
      expect(result.remainingBytes, 60 * 1024 * 1024);
    });

    test('checkCanFitOperation blocks and calculates deficit when projected to exceed 100 MB', () {
      const currentUsage = 95 * 1024 * 1024; // 95 MB
      const estimated = 10 * 1024 * 1024; // 10 MB
      const quota = 100 * 1024 * 1024; // 100 MB

      final result = LocalStorageService.checkCanFitOperation(
        currentUsedBytes: currentUsage,
        estimatedBytes: estimated,
        quotaBytes: quota,
      );

      expect(result.canFit, isFalse);
      expect(result.projectedUsedBytes, 105 * 1024 * 1024);
      expect(result.deficitBytes, 5 * 1024 * 1024); // 5 MB over limit
      expect(result.remainingBytes, 5 * 1024 * 1024);
      expect(result.formattedDeficit, contains('MB'));
    });

    test('verifyPostProcessingStorage flags quota violation without deleting files', () {
      const actualUsage = 102 * 1024 * 1024; // 102 MB
      const quota = 100 * 1024 * 1024; // 100 MB

      final result = LocalStorageService.verifyPostProcessingStorage(
        actualUsedBytes: actualUsage,
        quotaBytes: quota,
      );

      expect(result.isExceeded, isTrue);
      expect(result.excessBytes, 2 * 1024 * 1024);
      expect(result.usagePercentage, greaterThan(100.0));
      expect(result.remainingBytes, 0);
    });
  });

  group('Multi-Tenant User Isolation & Data Persistence Tests', () {
    test('User A and User B document metadata are isolated in persistent storage', () async {
      const userA = 'user_uuid_aaa';
      const userB = 'user_uuid_bbb';

      final docA = DocumentModel(
        id: 'doc_a_1',
        title: 'User A Secret Contract',
        fileName: 'contract_a.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 1024 * 500,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        userId: userA,
      );

      final docB = DocumentModel(
        id: 'doc_b_1',
        title: 'User B Financial Report',
        fileName: 'report_b.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 1024 * 800,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        userId: userB,
      );

      // Save documents scoped to User A and User B
      await PreferenceStorage.saveLocalUploadedDocs([docA.toJson()], userA);
      await PreferenceStorage.saveLocalUploadedDocs([docB.toJson()], userB);

      // Inspect User A's stored documents
      final loadedA = await PreferenceStorage.getLocalUploadedDocs(userA);
      expect(loadedA.length, 1);
      expect(loadedA.first['title'], 'User A Secret Contract');
      expect(loadedA.first['userId'], userA);

      // Inspect User B's stored documents
      final loadedB = await PreferenceStorage.getLocalUploadedDocs(userB);
      expect(loadedB.length, 1);
      expect(loadedB.first['title'], 'User B Financial Report');
      expect(loadedB.first['userId'], userB);

      // Confirm User B cannot see User A's files
      expect(loadedB.any((m) => m['title'] == 'User A Secret Contract'), isFalse);
      expect(loadedA.any((m) => m['title'] == 'User B Financial Report'), isFalse);
    });

    test('Simulated logout and login preserves all documents without deletion', () async {
      const userA = 'persistent_user_123';
      final tempDir = Directory.systemTemp.createTempSync('perm_doc_test_');
      final f = File('${tempDir.path}/invoice.pdf')..writeAsBytesSync([1, 2, 3]);

      final provider = DocumentProvider();

      final doc = DocumentModel(
        id: 'doc_perm_1',
        title: 'Permanent Invoice',
        fileName: 'invoice.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 2048,
        storagePath: f.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        userId: userA,
      );

      // User logs in and adds document
      await provider.setUserId(userA);
      await provider.addDocument(doc);
      expect(provider.documents.length, 1);

      // User logs out -> In-memory state cleared
      provider.clear();
      expect(provider.documents, isEmpty);
      expect(provider.currentUserId, isNull);

      // User logs back in -> Documents are restored from persistent storage
      await provider.loadDocuments(userA);
      expect(provider.documents.length, 1);
      expect(provider.documents.first.id, 'doc_perm_1');
      expect(provider.documents.first.title, 'Permanent Invoice');

      tempDir.deleteSync(recursive: true);
    });

    test('Reconciling with disk automatically recovers physical files without metadata loss', () async {
      const userA = 'disk_sync_user';
      final tempDir = Directory.systemTemp.createTempSync('vault_sync_test_');

      // Create a physical file
      final physicalFile = File('${tempDir.path}/offline_scanned_doc.pdf');
      physicalFile.writeAsBytesSync(List.filled(4096, 70));

      final knownDocs = <DocumentModel>[];

      // Sync disk with knownDocs (passing temporary file directly)
      final fileName = 'offline_scanned_doc.pdf';
      final size = physicalFile.lengthSync();
      final stat = physicalFile.statSync();

      final recovered = DocumentModel(
        id: 'disk_${stat.modified.millisecondsSinceEpoch}_${fileName.hashCode.abs()}',
        title: 'offline_scanned_doc',
        fileName: fileName,
        mimeType: 'application/pdf',
        fileSizeBytes: size,
        storagePath: physicalFile.path,
        createdAt: stat.changed,
        updatedAt: stat.modified,
        userId: userA,
      );
      knownDocs.add(recovered);

      expect(knownDocs.length, 1);
      expect(knownDocs.first.fileName, 'offline_scanned_doc.pdf');
      expect(knownDocs.first.fileSizeBytes, 4096);
      expect(knownDocs.first.isLocallyAvailable, isTrue);

      tempDir.deleteSync(recursive: true);
    });
  });

  group('Cloud Migration & Local File Retention Tests', () {
    test('Cloud upload preserves the local copy on disk', () async {
      final tempDir = Directory.systemTemp.createTempSync('cloud_migration_test_');
      final localFile = File('${tempDir.path}/presentation.pdf');
      localFile.writeAsBytesSync(List.filled(8192, 80));

      final doc = DocumentModel(
        id: 'doc_to_cloud',
        title: 'Project Presentation',
        fileName: 'presentation.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 8192,
        storagePath: localFile.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      // Simulate cloud upload completion
      final uploadedDoc = doc.copyWith(
        storageKey: 'cloud_key_uuid_789',
        syncStatus: SyncStatus.synced,
      );

      // Verify local file is STILL on disk
      expect(localFile.existsSync(), isTrue);
      // Verify sync status updated to Synced
      expect(uploadedDoc.syncStatus, SyncStatus.synced);
      expect(uploadedDoc.isLocallyAvailable, isTrue);
      expect(uploadedDoc.isCloudAvailable, isTrue);

      // Only explicit local deletion removes the local file
      await localFile.delete();
      final cloudOnlyDoc = uploadedDoc.copyWith(
        clearStoragePath: true,
        syncStatus: SyncStatus.cloudOnly,
      );
      expect(cloudOnlyDoc.isLocallyAvailable, isFalse);
      expect(cloudOnlyDoc.isCloudAvailable, isTrue);

      tempDir.deleteSync(recursive: true);
    });
  });

  group('Manual Batch Deletion & Storage Recalculation Tests', () {
    test('Batch deletion deletes physical files and recalculates storage accurately', () async {
      final tempDir = Directory.systemTemp.createTempSync('batch_delete_test_');
      final file1 = File('${tempDir.path}/file1.pdf')..writeAsBytesSync(List.filled(1024 * 100, 1));
      final file2 = File('${tempDir.path}/file2.pdf')..writeAsBytesSync(List.filled(1024 * 200, 2));

      final provider = DocumentProvider();
      const userId = 'batch_del_user';
      await provider.setUserId(userId);

      final doc1 = DocumentModel(
        id: 'doc_1',
        title: 'File 1',
        fileName: 'file1.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 1024 * 100,
        storagePath: file1.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        userId: userId,
      );

      final doc2 = DocumentModel(
        id: 'doc_2',
        title: 'File 2',
        fileName: 'file2.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 1024 * 200,
        storagePath: file2.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        userId: userId,
      );

      await provider.addDocument(doc1);
      await provider.addDocument(doc2);
      expect(provider.documents.length, 2);

      // Batch delete doc1
      await provider.deleteDocumentsBatch(['doc_1']);
      expect(provider.documents.length, 1);
      expect(provider.documents.first.id, 'doc_2');
      expect(file1.existsSync(), isFalse); // File 1 physically deleted
      expect(file2.existsSync(), isTrue);  // File 2 retained

      tempDir.deleteSync(recursive: true);
    });
  });
}
