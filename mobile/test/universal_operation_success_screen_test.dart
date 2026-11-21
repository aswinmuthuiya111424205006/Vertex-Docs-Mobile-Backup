import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/core/widgets/universal_operation_success_screen.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;
  late File sampleText;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('jm_doxs_universal_success_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    samplePdf = File('${tempDir.path}/contract_protected.pdf')
      ..writeAsBytesSync(List.filled(2048, 65));

    sampleText = File('${tempDir.path}/extracted_document.txt')
      ..writeAsStringSync('Sample extracted text content from JM Doxs.');
  });

  tearDown(() async {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Widget buildTestHost({
    required Widget child,
    DocumentProvider? docProvider,
    Size viewport = const Size(393, 852),
  }) {
    final dp = docProvider ?? DocumentProvider();
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
        ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
        ChangeNotifierProvider<DocumentProvider>.value(value: dp),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(size: viewport),
          child: Scaffold(body: child),
        ),
      ),
    );
  }

  group('JM Doxs Universal Operation Success Screen Tests', () {
    testWidgets('1. Protect PDF Reference - single file, encryption badge, vault note & Open in JM Doxs', (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(() => tester.view.resetPhysicalSize());
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetDevicePixelRatio());

      final doc = DocumentModel(
        id: 'doc-protect-001',
        title: 'Confidential_Agreement_protected.pdf',
        fileName: 'Confidential_Agreement_protected.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: samplePdf.lengthSync(),
        storagePath: samplePdf.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      bool returnedToTools = false;

      await tester.pumpWidget(
        buildTestHost(
          child: UniversalOperationSuccessScreen(
            document: doc,
            operationName: 'Protect PDF',
            pageCount: 5,
            originalFileName: 'Confidential_Agreement.pdf',
            securityNote: '256-bit AES encryption applied • Password protected',
            onReturnToTools: () => returnedToTools = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Header & Success Icon
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(find.text('Protect PDF Complete!'), findsOneWidget);
      expect(find.text('Document generated & verified in your private JM Doxs Vault.'), findsOneWidget);

      // Verify File Info Card
      expect(find.text('Confidential_Agreement_protected.pdf'), findsWidgets);
      expect(find.text('Protect PDF'), findsOneWidget);
      expect(find.text('Confidential_Agreement.pdf'), findsOneWidget);
      expect(find.text('5 pages'), findsOneWidget);
      expect(find.text('application/pdf'), findsOneWidget);
      expect(find.text('Success • Verified Integrity'), findsOneWidget);

      // Verify Security Note
      expect(find.text('256-bit AES encryption applied • Password protected'), findsOneWidget);

      // Verify Local Vault confirmation
      expect(find.text('Saved to JM Doxs Local Vault (App-Private Isolation)'), findsOneWidget);

      // Verify OPEN IN JM DOXS prominent button
      expect(find.text('OPEN IN JM DOXS'), findsOneWidget);

      // Verify Secondary Actions
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Another App'), findsOneWidget);
      expect(find.text('Save Copy'), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Move / Back Up to Cloud Vault'), findsOneWidget);
      expect(find.text('Return to Tools'), findsOneWidget);

      // Test Return to Tools action
      await tester.ensureVisible(find.text('Return to Tools'));
      await tester.tap(find.text('Return to Tools'));
      await tester.pumpAndSettle();
      expect(returnedToTools, isTrue);
    });

    testWidgets('2. Compression Telemetry - savings percentage, bytes saved and comparison row', (tester) async {
      final doc = DocumentModel(
        id: 'doc-compress-001',
        title: 'Financial_Report_compressed.pdf',
        fileName: 'Financial_Report_compressed.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 200 * 1024, // 200 KB
        storagePath: samplePdf.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      await tester.pumpWidget(
        buildTestHost(
          child: UniversalOperationSuccessScreen(
            document: doc,
            operationName: 'Compress PDF',
            pageCount: 12,
            originalFileName: 'Financial_Report.pdf',
            originalFileSizeBytes: 1000 * 1024, // 1000 KB (80% reduction)
            customMetrics: const {
              'Optimized Ratio': '80.0%',
              'Images Compressed': '6',
              'Processing Time': '240 ms',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Compression Savings Badge (80% saved)
      expect(find.byIcon(Icons.speed_rounded), findsOneWidget);
      expect(find.textContaining('Optimized by 80%'), findsOneWidget);
      expect(find.textContaining('800.0 KB saved'), findsOneWidget);
      expect(find.textContaining('From 1000.0 KB down to 200.0 KB'), findsOneWidget);

      // Verify Custom Metrics
      expect(find.text('Optimized Ratio'), findsOneWidget);
      expect(find.text('80.0%'), findsOneWidget);
      expect(find.text('Images Compressed'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
    });

    testWidgets('3. Multi-Document Batch - Split PDF with multiple outputs & batch listing', (tester) async {
      final doc1 = DocumentModel(
        id: 'doc-split-1',
        title: 'Report_Part_1.pdf',
        fileName: 'Report_Part_1.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 1500,
        storagePath: samplePdf.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      final doc2 = DocumentModel(
        id: 'doc-split-2',
        title: 'Report_Part_2.pdf',
        fileName: 'Report_Part_2.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 1800,
        storagePath: samplePdf.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      final doc3 = DocumentModel(
        id: 'doc-split-3',
        title: 'Report_Part_3.pdf',
        fileName: 'Report_Part_3.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 2100,
        storagePath: samplePdf.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      await tester.pumpWidget(
        buildTestHost(
          child: UniversalOperationSuccessScreen(
            document: doc1,
            additionalDocuments: [doc2, doc3],
            operationName: 'Split PDF',
            successTitle: 'Split PDF Complete!',
            pageCount: 3,
            originalFileName: 'Report.pdf',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify All Generated Files list is rendered
      expect(find.text('All Generated Files (3)'), findsOneWidget);
      expect(find.text('Report_Part_1.pdf'), findsWidgets);
      expect(find.text('Report_Part_2.pdf'), findsOneWidget);
      expect(find.text('Report_Part_3.pdf'), findsOneWidget);

      // Verify Share All button label when multiple files
      expect(find.text('Share All'), findsOneWidget);
    });

    testWidgets('4. Non-PDF Format Conversion - Text extraction output with text/plain badge', (tester) async {
      final doc = DocumentModel(
        id: 'doc-txt-001',
        title: 'meeting_notes_extracted',
        fileName: 'meeting_notes_extracted.txt',
        mimeType: 'text/plain',
        fileSizeBytes: sampleText.lengthSync(),
        storagePath: sampleText.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      await tester.pumpWidget(
        buildTestHost(
          child: UniversalOperationSuccessScreen(
            document: doc,
            operationName: 'PDF to Text',
            successTitle: 'Text Extraction Complete!',
            successDescription: 'Extracted 145 words into text document.',
            originalFileName: 'meeting_notes.pdf',
            customMetrics: const {
              'Total Words': '145',
              'Total Characters': '890',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify operation title and metadata
      expect(find.text('Text Extraction Complete!'), findsOneWidget);
      expect(find.text('Extracted 145 words into text document.'), findsOneWidget);
      expect(find.text('text/plain'), findsOneWidget);
      expect(find.text('Total Words'), findsOneWidget);
      expect(find.text('145'), findsOneWidget);

      // Primary button for non-PDF / text
      expect(find.text('OPEN IN JM DOXS'), findsOneWidget);
    });

    testWidgets('5. Responsive layout verification across 360px, 393px, 412px viewports without overflow', (tester) async {
      final doc = DocumentModel(
        id: 'doc-responsive-001',
        title: 'Long_Enterprise_Quarterly_Financial_Statement_And_Regulatory_Filing_2026.pdf',
        fileName: 'Long_Enterprise_Quarterly_Financial_Statement_And_Regulatory_Filing_2026.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 450 * 1024,
        storagePath: samplePdf.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: SyncStatus.localOnly,
      );

      final viewports = [
        const Size(360, 780), // Compact Android (e.g. Pixel 4a, Galaxy A series)
        const Size(393, 852), // Modern standard (e.g. Pixel 7, iPhone 14 Pro)
        const Size(412, 915), // Large flagship (e.g. OnePlus 11, Galaxy S23 Ultra)
      ];

      for (final vp in viewports) {
        await tester.pumpWidget(
          buildTestHost(
            viewport: vp,
            child: UniversalOperationSuccessScreen(
              document: doc,
              operationName: 'Protect PDF',
              pageCount: 42,
              originalFileName: 'Original_Unprotected_Enterprise_Statement.pdf',
              originalFileSizeBytes: 800 * 1024,
              securityNote: '256-bit AES encryption applied • Password protected',
              customMetrics: const {
                'Encryption Type': 'AES-256 (FIPS 197 compliant)',
                'Permission Flags': 'Printing Allowed • Copying Disabled',
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Check for Flutter overflow errors (FlutterError.onError catches them)
        expect(tester.takeException(), isNull, reason: 'Must not trigger layout overflow on viewport $vp');
        expect(find.text('Protect PDF Complete!'), findsOneWidget);
        expect(find.text('OPEN IN JM DOXS'), findsOneWidget);
      }
    });
  });
}
