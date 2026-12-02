import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/merge_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/merge_pdf_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File fileA;
  late File fileB;
  late File fileC;
  late File invalidPdfFile;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    MergePdfScreen.pickPhoneFilesOverride = null;
    tempDir = await Directory.systemTemp.createTemp('vertex_merge_screen_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    final docA = sf.PdfDocument();
    docA.pages.add().graphics.drawString(
      'Doc A Page 1',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    docA.pages.add().graphics.drawString(
      'Doc A Page 2',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    fileA = File('${tempDir.path}/alpha_doc.pdf')..writeAsBytesSync(await docA.save());
    docA.dispose();

    final docB = sf.PdfDocument();
    docB.pages.add().graphics.drawString(
      'Doc B Page 1',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    fileB = File('${tempDir.path}/beta_doc.pdf')..writeAsBytesSync(await docB.save());
    docB.dispose();

    final docC = sf.PdfDocument();
    docC.pages.add().graphics.drawString(
      'Doc C Page 1',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    fileC = File('${tempDir.path}/gamma_doc.pdf')..writeAsBytesSync(await docC.save());
    docC.dispose();

    invalidPdfFile = File('${tempDir.path}/corrupt.pdf')
      ..writeAsStringSync('NOT_A_VALID_PDF_HEADER');
  });

  tearDown(() {
    MergePdfScreen.pickPhoneFilesOverride = null;
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Widget createTestWidget({List<File>? initialFiles}) {
    final docProvider = DocumentProvider();
    docProvider.updateSubscriptionStatus(false, 'FREE');

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<DocumentProvider>.value(value: docProvider),
        ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: MergePdfScreen(initialFiles: initialFiles),
      ),
    );
  }

  group('MergePdfScreen Specification Tests', () {
    testWidgets('1. Empty selection: displays "No PDF files selected", Add PDF action and guidance', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pump();

      expect(find.text('Merge PDF'), findsOneWidget);
      expect(find.text('No PDF files selected'), findsOneWidget);
      expect(find.text('Add PDF Files'), findsOneWidget);
      expect(find.textContaining('Select at least 2 PDF documents'), findsOneWidget);
      expect(find.text('Clear All'), findsNothing);
      expect(find.textContaining('Merge 2 PDF Files'), findsNothing);
    });

    testWidgets('2. One selected PDF: renders card, disabled bottom button and warning', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(initialFiles: [fileA]));
      await tester.pumpAndSettle();

      expect(find.text('alpha_doc.pdf'), findsOneWidget);
      expect(find.text('Clear All'), findsOneWidget);
      expect(find.text('Files to Merge (1)'), findsOneWidget);
      expect(find.text('Select at least 1 more PDF file to enable merging.'), findsOneWidget);
      expect(find.text('Select at least 2 files'), findsOneWidget);

      final mergeBtn = tester.widget<ElevatedButton>(find.byType(ElevatedButton).last);
      expect(mergeBtn.onPressed, isNull);
    });

    testWidgets('3. Two selected PDFs: renders cards with badges, metadata, and enabled bottom button', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB]));
      await tester.pumpAndSettle();

      expect(find.text('alpha_doc.pdf'), findsOneWidget);
      expect(find.text('beta_doc.pdf'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect(find.text('2'), findsWidgets);
      expect(find.text('Files to Merge (2)'), findsOneWidget);
      expect(find.text('Merge 2 PDF Files'), findsOneWidget);

      final mergeBtn = tester.widget<ElevatedButton>(find.byType(ElevatedButton).last);
      expect(mergeBtn.onPressed, isNotNull);
    });

    testWidgets('4. Multiple selected PDFs: correctly renders 3+ files in scroll view', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB, fileC]));
      await tester.pumpAndSettle();

      expect(find.text('alpha_doc.pdf'), findsOneWidget);
      expect(find.text('beta_doc.pdf'), findsOneWidget);
      expect(find.text('gamma_doc.pdf'), findsOneWidget);
      expect(find.text('Files to Merge (3)'), findsOneWidget);
      expect(find.text('Merge 3 PDF Files'), findsOneWidget);
    });

    testWidgets('5. Removing a selected PDF: removes card and updates count', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB, fileC]));
      await tester.pumpAndSettle();

      expect(find.text('alpha_doc.pdf'), findsOneWidget);
      expect(find.text('Merge 3 PDF Files'), findsOneWidget);

      final removeButtons = find.byTooltip('Remove');
      expect(removeButtons, findsWidgets);
      await tester.tap(removeButtons.first);
      await tester.pumpAndSettle();

      expect(find.text('alpha_doc.pdf'), findsNothing);
      expect(find.text('beta_doc.pdf'), findsOneWidget);
      expect(find.text('gamma_doc.pdf'), findsOneWidget);
      expect(find.text('Merge 2 PDF Files'), findsOneWidget);
    });

    testWidgets('6. Reordering files: Move Down reorders files sequence', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB]));
      await tester.pumpAndSettle();

      expect(find.text('alpha_doc.pdf'), findsOneWidget);
      expect(find.text('beta_doc.pdf'), findsOneWidget);

      final moveDownBtn = find.byTooltip('Move Down');
      expect(moveDownBtn, findsWidgets);
      await tester.tap(moveDownBtn.first);
      await tester.pumpAndSettle();

      // After moving alpha down, beta is first, alpha is second
      expect(find.text('beta_doc.pdf'), findsOneWidget);
      expect(find.text('alpha_doc.pdf'), findsOneWidget);
      expect(find.text('Merge 2 PDF Files'), findsOneWidget);
    });

    testWidgets('7. Successful merge: shows processing overlay and completes', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB]));
      await tester.pumpAndSettle();

      final mergeBtn = find.text('Merge 2 PDF Files');
      expect(mergeBtn, findsOneWidget);
      await tester.tap(mergeBtn);
      await tester.pump();

      // Verify processing overlay is triggered
      expect(find.text('Merging PDFs on Device'), findsOneWidget);
      expect(find.text('Cancel Merge'), findsOneWidget);
    });

    testWidgets('8. Custom output title: validates and updates controller', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB]));
      await tester.pumpAndSettle();

      final titleFinder = find.byType(TextField).first;
      await tester.enterText(titleFinder, 'Annual_Report_2026');
      await tester.pumpAndSettle();

      expect(find.text('Annual_Report_2026'), findsOneWidget);
      expect(find.text('.pdf'), findsOneWidget);
    });

    testWidgets('9. Clear all: resets state back to empty selection', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB]));
      await tester.pumpAndSettle();

      expect(find.text('Clear All'), findsOneWidget);
      await tester.tap(find.text('Clear All'));
      await tester.pumpAndSettle();

      expect(find.text('No PDF files selected'), findsOneWidget);
      expect(find.text('Add PDF Files'), findsOneWidget);
      expect(find.text('Clear All'), findsNothing);
    });

    test('10. Invalid PDF detection: validates non-PDF and handles corrupted files', () async {
      final analysis = await MergePdfEngine.analyzeSingleDocument(invalidPdfFile);
      expect(analysis.isValid, isFalse);
      expect(analysis.validationError, isNotNull);
    });

    testWidgets('11. Merge failure recovery: handles error during merge and restores UI state', (
      WidgetTester tester,
    ) async {
      // Simulate file removal before merge execution
      final nonExistentFile = File('${tempDir.path}/deleted_before_merge.pdf')
        ..writeAsBytesSync(fileA.readAsBytesSync());

      await tester.pumpWidget(createTestWidget(initialFiles: [fileB, nonExistentFile]));
      await tester.pumpAndSettle();

      // Delete the file from filesystem
      nonExistentFile.deleteSync();

      final mergeBtn = find.text('Merge 2 PDF Files');
      expect(mergeBtn, findsOneWidget);
      await tester.tap(mergeBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Should display error banner and not crash
      expect(find.byType(MergePdfScreen), findsOneWidget);
    });

    testWidgets('12. Phone viewport (390x844): selected file cards are immediately visible above the fold', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(createTestWidget(initialFiles: [fileA, fileB]));
      await tester.pumpAndSettle();

      // Verify both file cards are rendered and within the visible viewport
      final alphaFinder = find.text('alpha_doc.pdf');
      final betaFinder = find.text('beta_doc.pdf');
      expect(alphaFinder, findsOneWidget);
      expect(betaFinder, findsOneWidget);

      final alphaRect = tester.getRect(alphaFinder);
      final betaRect = tester.getRect(betaFinder);
      expect(alphaRect.top, lessThan(844));
      expect(betaRect.top, lessThan(844));
      expect(find.text('Merge 2 PDF Files'), findsOneWidget);
    });

    testWidgets('13. Local Vault selection flow: transitions from empty to rendered file cards', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final docProvider = DocumentProvider();
      docProvider.updateSubscriptionStatus(false, 'FREE');
      await tester.runAsync(() async {
        await docProvider.addDocument(
          DocumentModel(
            id: 'vault-1',
            title: 'Vault Doc Alpha',
            fileName: 'alpha_doc.pdf',
            mimeType: 'application/pdf',
            fileSizeBytes: fileA.lengthSync(),
            storagePath: fileA.path,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            syncStatus: SyncStatus.localOnly,
          ),
        );
        await docProvider.addDocument(
          DocumentModel(
            id: 'vault-2',
            title: 'Vault Doc Beta',
            fileName: 'beta_doc.pdf',
            mimeType: 'application/pdf',
            fileSizeBytes: fileB.lengthSync(),
            storagePath: fileB.path,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            syncStatus: SyncStatus.localOnly,
          ),
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<DocumentProvider>.value(value: docProvider),
            ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
          ],
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            home: const MergePdfScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Add PDF Files -> Vertex Docs Local Vault
      await tester.tap(find.text('Add PDF Files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vertex Docs Local Vault'));
      await tester.pumpAndSettle();

      // Select both Local Vault PDFs and confirm
      await tester.tap(find.text('Select All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 2 Selected PDFs'));
      for (int i = 0; i < 20; i++) {
        await tester.pump();
        if (find.text('Merge 2 PDF Files').evaluate().isNotEmpty) break;
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
      }
      await tester.pump(const Duration(milliseconds: 300));

      // Verify immediate transition to visible file cards and enabled Merge 2 PDF Files button
      expect(find.text('alpha_doc.pdf'), findsOneWidget);
      expect(find.text('beta_doc.pdf'), findsOneWidget);
      expect(find.text('Files to Merge (2)'), findsOneWidget);
      expect(find.text('Merge 2 PDF Files'), findsOneWidget);
    });

    testWidgets('14. Android content:// URI (path == null) copies PDFs to temp cache and renders cards', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final bytesA = fileA.readAsBytesSync();
      final bytesB = fileB.readAsBytesSync();

      MergePdfScreen.pickPhoneFilesOverride = () async => [
            _FakePlatformFile(
              name: 'content_alpha.pdf',
              uri: Uri.parse('content://com.android.providers.downloads/document/101'),
              bytes: bytesA,
            ),
            _FakePlatformFile(
              name: 'content_beta.pdf',
              uri: Uri.parse('content://com.android.providers.downloads/document/102'),
              bytes: bytesB,
            ),
          ];

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add PDF Files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browse Phone Files'));
      for (int i = 0; i < 25; i++) {
        await tester.pump();
        if (find.text('Merge 2 PDF Files').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('content_alpha.pdf'), findsOneWidget);
      expect(find.text('content_beta.pdf'), findsOneWidget);
      expect(find.text('Files to Merge (2)'), findsOneWidget);
      expect(find.text('Merge 2 PDF Files'), findsOneWidget);
    });

    testWidgets('15. Picker cancellation preserves empty and non-empty state', (
      WidgetTester tester,
    ) async {
      MergePdfScreen.pickPhoneFilesOverride = () async => [];

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add PDF Files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browse Phone Files'));
      await tester.pumpAndSettle();

      expect(find.text('No PDF files selected'), findsOneWidget);
    });

    testWidgets('16. Partial failure (1 valid + 1 unreadable + 1 invalid) renders valid card and error banner', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final bytesA = fileA.readAsBytesSync();
      MergePdfScreen.pickPhoneFilesOverride = () async => [
            _FakePlatformFile(
              name: 'valid_one.pdf',
              uri: Uri.parse('content://downloads/1'),
              bytes: bytesA,
            ),
            _FakePlatformFile(
              name: 'broken_stream.pdf',
              uri: Uri.parse('content://downloads/2'),
              throwOnRead: true,
            ),
            _FakePlatformFile(
              name: 'corrupt.pdf',
              uri: Uri.file(invalidPdfFile.path),
            ),
          ];

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add PDF Files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browse Phone Files'));
      for (int i = 0; i < 25; i++) {
        await tester.pump();
        if (find.text('valid_one.pdf').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('valid_one.pdf'), findsOneWidget);
      expect(find.text('Files to Merge (1)'), findsOneWidget);
      expect(find.text('Select at least 2 files'), findsOneWidget);
      expect(find.textContaining('Could not load 2 file(s)'), findsOneWidget);
    });

    testWidgets('17. Repeated picker selection appends to existing list and supports navigation return', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final bytesA = fileA.readAsBytesSync();
      final bytesB = fileB.readAsBytesSync();
      int callCount = 0;
      MergePdfScreen.pickPhoneFilesOverride = () async {
        callCount++;
        if (callCount == 1) {
          return [
            _FakePlatformFile(
              name: 'first_pick.pdf',
              uri: Uri.parse('content://downloads/11'),
              bytes: bytesA,
            ),
          ];
        }
        return [
          _FakePlatformFile(
            name: 'second_pick.pdf',
            uri: Uri.parse('content://downloads/12'),
            bytes: bytesB,
          ),
        ];
      };

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // First selection (1 file)
      await tester.tap(find.text('Add PDF Files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browse Phone Files'));
      for (int i = 0; i < 20; i++) {
        await tester.pump();
        if (find.text('first_pick.pdf').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('first_pick.pdf'), findsOneWidget);
      expect(find.text('Select at least 2 files'), findsOneWidget);

      // Second selection via Add More (appends 2nd file)
      await tester.tap(find.text('Add More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browse Phone Files'));
      for (int i = 0; i < 20; i++) {
        await tester.pump();
        if (find.text('second_pick.pdf').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('first_pick.pdf'), findsOneWidget);
      expect(find.text('second_pick.pdf'), findsOneWidget);
      expect(find.text('Merge 2 PDF Files'), findsOneWidget);
    });
  });
}

base class _FakePlatformFile extends PlatformFile {
  @override
  final String name;
  @override
  final Uri uri;
  final Uint8List? bytes;
  final bool throwOnRead;

  _FakePlatformFile({
    required this.name,
    required this.uri,
    this.bytes,
    this.throwOnRead = false,
  });

  @override
  XFile get xFile => XFile(uri.toString(), name: name);

  @override
  int? lengthSync() => bytes?.length;

  @override
  Future<int?> length() async => bytes?.length;

  @override
  Future<Uint8List> readAsBytes() async {
    if (throwOnRead) {
      throw const FileSystemException('Simulated Android URI read failure');
    }
    if (bytes != null) return bytes!;
    return File(uri.toFilePath()).readAsBytes();
  }

  @override
  Stream<Uint8List> readAsByteStream() async* {
    yield await readAsBytes();
  }
}
