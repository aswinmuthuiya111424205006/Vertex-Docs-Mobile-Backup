import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vertexdoxs/core/storage/device_storage_service.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/dashboard/widgets/storage_summary_card.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceStorageInfo Model Tests', () {
    test('DeviceStorageInfo calculations and formatting', () {
      const total = 128 * 1024 * 1024 * 1024; // 128 GB
      const avail = 45 * 1024 * 1024 * 1024;  // 45 GB
      const used = total - avail;               // 83 GB

      final info = DeviceStorageInfo(
        totalBytes: total,
        availableBytes: avail,
        usedBytes: used,
        usedPercentage: (used / total) * 100,
      );

      expect(info.totalBytes, total);
      expect(info.availableBytes, avail);
      expect(info.usedBytes, used);
      expect(info.formattedTotal, '128.0 GB');
      expect(info.formattedAvailable, '45.0 GB');
      expect(info.formattedUsed, '83.0 GB');
      expect(info.usedPercentage, closeTo(64.84, 0.1));
    });

    test('DeviceStorageInfo fallback returns valid non-zero values', () {
      final fallback = DeviceStorageInfo.fallback();
      expect(fallback.totalBytes, greaterThan(0));
      expect(fallback.availableBytes, greaterThan(0));
      expect(fallback.usedBytes, greaterThan(0));
      expect(fallback.usedPercentage, inInclusiveRange(0.0, 100.0));
      expect(fallback.formattedTotal.contains('GB'), isTrue);
    });

    test('DeviceStorageInfo.fromMap parses native map data', () {
      final map = {
        'totalBytes': 107374182400, // 100 GB
        'availableBytes': 21474836480, // 20 GB
        'usedBytes': 85899345920, // 80 GB
      };

      final info = DeviceStorageInfo.fromMap(map);
      expect(info.totalBytes, 107374182400);
      expect(info.availableBytes, 21474836480);
      expect(info.usedBytes, 85899345920);
      expect(info.usedPercentage, closeTo(80.0, 0.1));
    });
  });

  group('Local Vault Usage Calculation Tests', () {
    test('calculateLocalVaultUsageBytes falls back to document metadata when offline', () async {
      final docs = [
        DocumentModel(
          id: 'doc-1',
          title: 'Invoice',
          fileName: 'invoice.pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: 1048576, // 1 MB
          storagePath: '/local/vault/invoice.pdf',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.localOnly,
        ),
        DocumentModel(
          id: 'doc-2',
          title: 'Notes',
          fileName: 'notes.docx',
          mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          fileSizeBytes: 524288, // 512 KB
          storagePath: '/local/vault/notes.docx',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          syncStatus: SyncStatus.localOnly,
        ),
      ];

      final bytes = await DeviceStorageService.calculateLocalVaultUsageBytes(
        documents: docs,
      );

      expect(bytes, equals(1048576 + 524288));
    });
    test('Local Vault 100 MiB quota calculations and remaining metrics', () {
      final docProvider = DocumentProvider();
      expect(docProvider.localVaultQuotaBytes, equals(104857600)); // 100 MiB
      expect(docProvider.localVaultRemainingBytes, lessThanOrEqualTo(104857600));
      expect(docProvider.localVaultUsagePercent, greaterThanOrEqualTo(0.0));
      expect(docProvider.isLocalVaultQuotaExceeded, isFalse);
      expect(docProvider.hasLocalVaultSpaceFor(1000), isTrue);
    });
  });

  group('Local Vault Storage Card UI Tests', () {
    testWidgets('Renders Local Vault Storage metrics and verifies Phone Storage is removed',
        (WidgetTester tester) async {
      final docProvider = DocumentProvider();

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

      // Check Local Vault header & subtitle
      expect(find.text('Local Vault Storage'), findsOneWidget);
      expect(find.text('App-Private Device Memory'), findsOneWidget);

      // Check Used by Vertex Docs
      expect(find.text('Used by Vertex Docs'), findsOneWidget);

      // Check Quota and Remaining information
      expect(find.textContaining('Local Vault quota'), findsOneWidget);
      expect(find.textContaining('remaining'), findsOneWidget);
      expect(find.textContaining('% used'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // Check Zero Cloud Quota Impact badge
      expect(find.text('Zero Cloud Quota Impact'), findsOneWidget);

      // Verify Phone Storage section and phone storage metrics are completely removed
      expect(find.text('Phone Storage'), findsNothing);
      expect(find.text('Used by Vertex Docs:'), findsNothing);
      expect(find.text('Available on Device:'), findsNothing);
      expect(find.text('Total Device Storage:'), findsNothing);

      // Check refresh button exists and is clickable
      final refreshBtn = find.byTooltip('Refresh Storage Information');
      expect(refreshBtn, findsOneWidget);
      await tester.tap(refreshBtn);
      await tester.pumpAndSettle();
    });
  });
}
