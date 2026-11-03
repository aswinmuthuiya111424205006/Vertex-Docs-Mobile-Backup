import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vertexdoxs/features/auth/models/user_model.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/dashboard/widgets/storage_summary_card.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/documents/services/document_api_service.dart';
import 'package:vertexdoxs/features/documents/widgets/document_card.dart';

void main() {
  group('Dual-Storage Document Model & SyncStatus Tests', () {
    test('SyncStatus properties and metadata match specifications', () {
      expect(SyncStatus.localOnly.label, equals('Local only'));
      expect(SyncStatus.synced.label, equals('Synced'));
      expect(SyncStatus.cloudOnly.label, equals('Cloud only'));
      expect(SyncStatus.uploading.label, equals('Uploading...'));
      expect(SyncStatus.downloading.label, equals('Downloading...'));
      expect(SyncStatus.failed.label, equals('Sync failed'));

      expect(SyncStatus.synced.icon, equals(Icons.cloud_done_rounded));
      expect(SyncStatus.cloudOnly.icon, equals(Icons.cloud_queue_rounded));
      expect(SyncStatus.localOnly.icon, equals(Icons.phone_android_rounded));
    });

    test('UserModel accurately distinguishes FREE vs SUBSCRIPTION accounts', () {
      final freeUser = UserModel(
        id: 'user-free-1',
        email: 'free@example.com',
        storagePlan: 'FREE',
        subscriptionStatus: 'FREE',
        hasCloudAccess: false,
      );
      expect(freeUser.isFreePlan, isTrue);
      expect(freeUser.isSubscriptionActive, isFalse);
      expect(freeUser.hasCloudAccess, isFalse);

      final subUser = UserModel(
        id: 'user-sub-1',
        email: 'pro@example.com',
        storagePlan: 'SUBSCRIPTION',
        subscriptionStatus: 'ACTIVE',
        hasCloudAccess: true,
      );
      expect(subUser.isFreePlan, isFalse);
      expect(subUser.isSubscriptionActive, isTrue);
      expect(subUser.hasCloudAccess, isTrue);

      final expiredUser = UserModel(
        id: 'user-exp-1',
        email: 'expired@example.com',
        storagePlan: 'SUBSCRIPTION',
        subscriptionStatus: 'EXPIRED',
        subscriptionExpiresAt: DateTime.now().subtract(const Duration(days: 1)),
      );
      expect(expiredUser.isSubscriptionExpired, isTrue);
      expect(expiredUser.isSubscriptionActive, isFalse);
      expect(expiredUser.hasCloudAccess, isFalse);
    });

    test('DocumentModel correctly reports availability across dual-storage tiers', () {
      final localOnlyDoc = DocumentModel(
        id: 'doc-local-1',
        title: 'Local Note',
        fileName: 'note.txt',
        mimeType: 'text/plain',
        fileSizeBytes: 2048,
        storagePath: '/local/app/storage/note.txt',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      expect(localOnlyDoc.isLocallyAvailable, isTrue);
      expect(localOnlyDoc.isCloudAvailable, isFalse);
      expect(localOnlyDoc.formattedSize, equals('2.0 KB'));

      final cloudOnlyDoc = DocumentModel(
        id: 'doc-cloud-1',
        title: 'Cloud PDF',
        fileName: 'contract.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 1048576, // 1 MiB
        storagePath: null,
        storageKey: '550e8400-e29b-41d4-a716-446655440000',
        checksumSha256: 'abcdef1234567890',
        fileExtension: 'pdf',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.cloudOnly,
      );

      expect(cloudOnlyDoc.isLocallyAvailable, isFalse);
      expect(cloudOnlyDoc.isCloudAvailable, isTrue);
      expect(cloudOnlyDoc.isPdf, isTrue);
      expect(cloudOnlyDoc.formattedSize, equals('1.0 MB'));

      final syncedDoc = DocumentModel(
        id: 'doc-synced-1',
        title: 'Synced Spec',
        fileName: 'spec.docx',
        mimeType:
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        fileSizeBytes: 5242880, // 5 MiB
        storagePath: '/local/app/storage/spec.docx',
        storageKey: '123e4567-e89b-12d3-a456-426614174000',
        checksumSha256: 'fedcba0987654321',
        fileExtension: 'docx',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.synced,
      );

      expect(syncedDoc.isLocallyAvailable, isTrue);
      expect(syncedDoc.isCloudAvailable, isTrue);
      expect(syncedDoc.isWord, isTrue);
      expect(syncedDoc.formattedSize, equals('5.0 MB'));
    });

    test('DocumentModel JSON serialization preserves dual-storage metadata', () {
      final original = DocumentModel(
        id: 'doc-test-1',
        title: 'Test Architecture',
        fileName: 'architecture.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 10485760, // 10 MiB
        storagePath: '/data/user/0/com.vertexdocs/architecture.pdf',
        storageKey: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
        checksumSha256: 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        fileExtension: 'pdf',
        description: 'Dual storage design document',
        createdAt: DateTime(2026, 11, 2, 10, 0),
        updatedAt: DateTime(2026, 11, 2, 11, 0),
        syncStatus: SyncStatus.synced,
      );

      final json = original.toJson();
      expect(json['storageKey'], equals('7c9e6679-7425-40de-944b-e07fc1f90ae7'));
      expect(json['checksumSha256'], equals('e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'));
      expect(json['syncStatus'], equals('synced'));

      final restored = DocumentModel.fromJson(json);
      expect(restored.id, equals(original.id));
      expect(restored.storageKey, equals(original.storageKey));
      expect(restored.checksumSha256, equals(original.checksumSha256));
      expect(restored.syncStatus, equals(SyncStatus.synced));
      expect(restored.isCloudAvailable, isTrue);
      expect(restored.isLocallyAvailable, isTrue);
    });

    test('CloudStorageUsage model calculates quota metrics correctly', () {
      final usage = CloudStorageUsage.fromJson({
        'plan': 'SUBSCRIPTION',
        'hasCloudAccess': true,
        'quotaBytes': 524288000, // 500 MiB dynamic quota
        'usedBytes': 26214400, // 25 MiB
        'remainingBytes': 498073600,
        'usagePercentage': 5.0,
        'documentCount': 4,
      });

      expect(usage.plan, equals('SUBSCRIPTION'));
      expect(usage.hasCloudAccess, isTrue);
      expect(usage.quotaBytes, equals(524288000));
      expect(usage.usedBytes, equals(26214400));
      expect(usage.formattedUsed, equals('25.0 MB'));
      expect(usage.formattedQuota, equals('500.0 MB'));
    });
  });

  group('Subscription-Based Storage Access Widget Tests', () {
    testWidgets('FREE member: Renders ONLY Local Vault Storage card (Cloud card hidden)', (
      WidgetTester tester,
    ) async {
      final docProvider = DocumentProvider();
      docProvider.updateSubscriptionStatus(false, 'FREE');

      await tester.pumpWidget(
        MaterialApp(
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider<DocumentProvider>.value(value: docProvider),
              ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
            ],
            child: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: StorageSummaryCard(),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Local Vault card is displayed
      expect(find.text('Local Vault Storage'), findsOneWidget);
      expect(find.text('App-Private Device Memory'), findsOneWidget);
      expect(find.text('Used by Vertex Docs'), findsOneWidget);
      expect(find.text('Zero Cloud Quota Impact'), findsOneWidget);

      // Phone Storage sub-card elements must be completely absent
      expect(find.text('Phone Storage'), findsNothing);
      expect(find.text('Available on Device:'), findsNothing);
      expect(find.text('Total Device Storage:'), findsNothing);

      // Cloud Vault card must be completely HIDDEN for FREE users
      expect(find.text('Cloud Vault Storage'), findsNothing);
      expect(find.byIcon(Icons.cloud_done_rounded), findsNothing);
    });

    testWidgets('SUBSCRIPTION member: Renders BOTH Local Vault and Cloud Vault cards', (
      WidgetTester tester,
    ) async {
      final docProvider = DocumentProvider();
      docProvider.updateSubscriptionStatus(true, 'SUBSCRIPTION');

      await tester.pumpWidget(
        MaterialApp(
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider<DocumentProvider>.value(value: docProvider),
              ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
            ],
            child: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: StorageSummaryCard(),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Local Vault card is displayed
      expect(find.text('Local Vault Storage'), findsOneWidget);

      // Cloud Vault card is displayed for SUBSCRIPTION users
      expect(find.text('Cloud Vault Storage'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_done_rounded), findsOneWidget);
    });

    testWidgets('DocumentCard displays sync status badge for local and cloud docs', (
      WidgetTester tester,
    ) async {
      final syncedDoc = DocumentModel(
        id: 'doc-test-1',
        title: 'Project Roadmap',
        fileName: 'Roadmap.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 2097152, // 2 MiB
        storagePath: '/local/Roadmap.pdf',
        storageKey: 'roadmap-key',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.synced,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DocumentCard(document: syncedDoc, isGrid: false),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Project Roadmap'), findsOneWidget);
      expect(find.text('Synced'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_done_rounded), findsOneWidget);
    });
  });
}
