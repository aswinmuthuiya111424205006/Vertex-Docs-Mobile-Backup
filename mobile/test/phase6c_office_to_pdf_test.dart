import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/constants/app_constants.dart';
import 'package:vertexdoxs/core/network/api_client.dart';
import 'package:vertexdoxs/core/network/api_exceptions.dart';
import 'package:vertexdoxs/core/storage/local_storage_service.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/excel_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/powerpoint_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/word_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_conversion_api_service.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/local_vault_pdf_picker_modal.dart';

Future<Uint8List> _createValidPdfBytes({int pages = 2}) async {
  final doc = sf.PdfDocument();
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
  for (int i = 1; i <= pages; i++) {
    final p = doc.pages.add();
    p.graphics.drawString(
      'LibreOffice Rendered Page $i',
      font,
      bounds: const Rect.fromLTWH(24, 24, 300, 30),
    );
  }
  final out = Uint8List.fromList(await doc.save());
  doc.dispose();
  return out;
}

File _createZipOfficeFile(
  Directory dir,
  String name, {
  required String rootXmlPath,
  required String xmlContent,
}) {
  final archive = Archive();
  final ctBytes = utf8.encode('<Types/>');
  final bodyBytes = utf8.encode(xmlContent);
  archive.addFile(ArchiveFile('[Content_Types].xml', ctBytes.length, ctBytes));
  archive.addFile(ArchiveFile(rootXmlPath, bodyBytes.length, bodyBytes));
  final encoded = ZipEncoder().encode(archive);
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsBytesSync(encoded, flush: true);
  return file;
}

File _createOle2File(Directory dir, String name) {
  final bytes = Uint8List(512);
  bytes.setRange(0, 8, [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]);
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsBytesSync(bytes, flush: true);
  return file;
}

Set<String> _listStageDirs(Directory stagingRoot) {
  try {
    if (!stagingRoot.existsSync()) return <String>{};
    return stagingRoot
        .listSync(followLinks: false)
        .whereType<Directory>()
        .where((d) {
          final seg = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
          return seg.startsWith('vertex_vault_stage_');
        })
        .map((d) => d.path)
        .toSet();
  } catch (_) {
    return <String>{};
  }
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate() && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory rootTempDir;
  late Directory sourceDir;
  late Directory stagingRoot;
  final Map<String, String> secureStore = {};
  int userSeq = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PreferenceStorage.resetForTesting();
    secureStore.clear();
    LocalStorageService.resetQuotaToDefault();
    PdfConversionApiService.multipartPostOverride = null;
    PdfConversionApiService.downloadBytesOverride = null;
    PdfConversionApiService.officeStreamOverride = null;
    ApiClient.resetHttpClientForTesting();

    userSeq++;
    LocalStorageService.setActiveUserId('phase6c-user-$userSeq');

    rootTempDir = Directory.systemTemp.createTempSync('phase6c_office_test_');
    sourceDir = Directory('${rootTempDir.path}${Platform.pathSeparator}src')
      ..createSync(recursive: true);
    stagingRoot = Directory(
      '${rootTempDir.path}${Platform.pathSeparator}staging',
    )..createSync(recursive: true);
    LocalStorageService.stagingParentDirectoryOverride = stagingRoot;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall call) async => call.method == 'getTemporaryDirectory'
              ? stagingRoot.path
              : rootTempDir.path,
        );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (MethodCall call) async {
            final args =
                (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
            final key = args['key']?.toString();
            switch (call.method) {
              case 'read':
                return key != null ? secureStore[key] : null;
              case 'write':
                if (key != null && args['value'] != null) {
                  secureStore[key] = args['value'].toString();
                }
                return null;
              case 'delete':
                if (key != null) secureStore.remove(key);
                return null;
              case 'deleteAll':
                secureStore.clear();
                return null;
              default:
                return null;
            }
          },
        );
  });

  tearDown(() async {
    PdfConversionApiService.officeStreamOverride = null;
    ApiClient.resetHttpClientForTesting();
    PreferenceStorage.resetForTesting();
    LocalStorageService.stagingParentDirectoryOverride = null;
    LocalStorageService.resetQuotaToDefault();
    LocalStorageService.setActiveUserId(null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          null,
        );
    if (rootTempDir.existsSync()) {
      rootTempDir.deleteSync(recursive: true);
    }
  });

  group('Phase 6C — Office-to-PDF Service & Security Tests', () {
    test('1. Enforces explicit consent before uploading and converts all 6 Office formats via server stream', () async {
      final fixtures = <File>[
        _createOle2File(sourceDir, 'memo.doc'),
        _createZipOfficeFile(
          sourceDir,
          'memo.docx',
          rootXmlPath: 'word/document.xml',
          xmlContent: '<w:document><w:body><w:p><w:r><w:t>Test</w:t></w:r></w:p></w:body></w:document>',
        ),
        _createOle2File(sourceDir, 'budget.xls'),
        _createZipOfficeFile(
          sourceDir,
          'budget.xlsx',
          rootXmlPath: 'xl/worksheets/sheet1.xml',
          xmlContent: '<worksheet><sheetData><row><c t="inlineStr"><is><t>100</t></is></c></row></sheetData></worksheet>',
        ),
        _createOle2File(sourceDir, 'slides.ppt'),
        _createZipOfficeFile(
          sourceDir,
          'slides.pptx',
          rootXmlPath: 'ppt/slides/slide1.xml',
          xmlContent: '<p:sld><a:p><a:t>Deck</a:t></a:p></p:sld>',
        ),
      ];

      int networkCalls = 0;
      final validPdf = await _createValidPdfBytes(pages: 4);

      PdfConversionApiService.officeStreamOverride =
          (path, {required file, fields, extraHeaders}) async {
            networkCalls++;
            expect(path, equals('/pdf/office-to-pdf'));
            expect(fields?['cloudUploadConsent'], equals('true'));
            expect(extraHeaders?['X-Cloud-Upload-Consent'], equals('true'));
            return (
              bytes: validPdf,
              headers: {
                'x-vertex-page-count': '4',
                'x-vertex-engine': 'libreoffice-headless',
              },
            );
          };

      // Missing consent with allowCloudUpload=true must fail with ZERO network calls
      await expectLater(
        () => PdfConversionApiService.convertWordToPdf(
          file: fixtures[1],
          allowCloudUpload: true,
          cloudUploadConsent: false,
        ),
        throwsA(isA<ConsentRequiredException>()),
      );
      expect(networkCalls, equals(0));

      // Consented conversion across all 6 formats produces local vault PDF with SHA-256 & preserves source
      for (int i = 0; i < fixtures.length; i++) {
        final src = fixtures[i];
        final beforeSrcHash = sha256.convert(src.readAsBytesSync()).toString();
        final res = i < 2
            ? await PdfConversionApiService.convertWordToPdf(
                file: src,
                allowCloudUpload: true,
                cloudUploadConsent: true,
                fallbackToLocalOnError: false,
              )
            : i < 4
            ? await PdfConversionApiService.convertExcelToPdf(
                file: src,
                orientation: 'portrait',
                fitToPage: false,
                allowCloudUpload: true,
                cloudUploadConsent: true,
                fallbackToLocalOnError: false,
              )
            : await PdfConversionApiService.convertPowerpointToPdf(
                file: src,
                allowCloudUpload: true,
                cloudUploadConsent: true,
                fallbackToLocalOnError: false,
              );

        final outFile = File(res.document.storagePath!);
        expect(outFile.existsSync(), isTrue);
        expect(res.pageCount, equals(4));
        expect(res.document.syncStatus, equals(SyncStatus.localOnly));
        expect(
          res.document.checksumSha256,
          equals(sha256.convert(outFile.readAsBytesSync()).toString()),
        );
        expect(
          sha256.convert(src.readAsBytesSync()).toString(),
          equals(beforeSrcHash),
        );
      }

      expect(networkCalls, equals(6));
      expect(_listStageDirs(stagingRoot), isEmpty);
    });

    test('2. Collision-safe naming, quota enforcement, invalid server output & cleanup', () async {
      final docx = _createZipOfficeFile(
        sourceDir,
        'Quarterly_Report.docx',
        rootXmlPath: 'word/document.xml',
        xmlContent: '<w:document><w:body><w:p><w:r><w:t>Q4</w:t></w:r></w:p></w:body></w:document>',
      );
      final pdfBytes = await _createValidPdfBytes(pages: 2);

      PdfConversionApiService.officeStreamOverride = (
        path, {
        required file,
        fields,
        extraHeaders,
      }) async => (bytes: pdfBytes, headers: {'x-vertex-page-count': '2'});

      final first = await PdfConversionApiService.convertWordToPdf(
        file: docx,
        outputTitle: 'Quarterly_Report',
        allowCloudUpload: true,
        cloudUploadConsent: true,
        fallbackToLocalOnError: false,
      );
      final second = await PdfConversionApiService.convertWordToPdf(
        file: docx,
        outputTitle: 'Quarterly_Report',
        allowCloudUpload: true,
        cloudUploadConsent: true,
        fallbackToLocalOnError: false,
      );

      expect(first.document.fileName, equals('Quarterly_Report.pdf'));
      expect(second.document.fileName, equals('Quarterly_Report (1).pdf'));
      expect(File(first.document.storagePath!).existsSync(), isTrue);
      expect(File(second.document.storagePath!).existsSync(), isTrue);

      // Quota exceeded rejects write cleanly without corrupting vault
      LocalStorageService.localVaultQuotaBytes = 100;
      await expectLater(
        () => PdfConversionApiService.convertWordToPdf(
          file: docx,
          outputTitle: 'Blocked_By_Quota',
          allowCloudUpload: true,
          cloudUploadConsent: true,
          fallbackToLocalOnError: false,
          currentUsedBytes: 50,
        ),
        throwsA(isA<StorageQuotaExceededException>()),
      );
      LocalStorageService.resetQuotaToDefault();

      // Corrupt non-PDF stream rejected cleanly
      PdfConversionApiService.officeStreamOverride =
          (path, {required file, fields, extraHeaders}) async => (
            bytes: Uint8List.fromList(utf8.encode('NOT_A_PDF')),
            headers: <String, String>{},
          );
      await expectLater(
        () => PdfConversionApiService.convertWordToPdf(
          file: docx,
          outputTitle: 'Bad_Output',
          allowCloudUpload: true,
          cloudUploadConsent: true,
          fallbackToLocalOnError: false,
        ),
        throwsException,
      );
      expect(_listStageDirs(stagingRoot), isEmpty);
    });

    test('3. ApiClient.multipartPostRawBytes refreshes expired 401 token cleanly and retries once', () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.keyCustomBaseUrl: 'http://127.0.0.1:5000/api',
        AppConstants.keyConnectionMode: 'custom',
      });
      PreferenceStorage.resetForTesting();
      secureStore[AppConstants.keyAccessToken] = 'expired-jwt';
      secureStore[AppConstants.keyRefreshToken] = 'valid-refresh';

      final docx = _createZipOfficeFile(
        sourceDir,
        'retry.docx',
        rootXmlPath: 'word/document.xml',
        xmlContent: '<w:document/>',
      );
      final validPdf = await _createValidPdfBytes(pages: 1);
      int uploadAttempts = 0;

      ApiClient.setHttpClientForTesting(
        MockClient((request) async {
          if (request.url.path.endsWith('/auth/refresh')) {
            return http.Response(
              jsonEncode({
                'accessToken': 'fresh-jwt',
                'refreshToken': 'fresh-refresh',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/pdf/office-to-pdf')) {
            uploadAttempts++;
            final auth = request.headers['Authorization'];
            if (auth == 'Bearer expired-jwt') {
              return http.Response(
                jsonEncode({'error': 'Unauthorized', 'message': 'Expired'}),
                401,
                headers: {'content-type': 'application/json'},
              );
            }
            expect(auth, equals('Bearer fresh-jwt'));
            return http.Response.bytes(
              validPdf,
              200,
              headers: {
                'content-type': 'application/pdf',
                'x-vertex-page-count': '3',
              },
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      final res = await ApiClient.multipartPostRawBytes(
        '/pdf/office-to-pdf',
        filesBuilder: () async => [
          await http.MultipartFile.fromPath('file', docx.path),
        ],
        fields: const {'cloudUploadConsent': 'true'},
        extraHeaders: const {'X-Cloud-Upload-Consent': 'true'},
      );

      expect(uploadAttempts, equals(2));
      expect(res.bytes.sublist(0, 5), equals([0x25, 0x50, 0x44, 0x46, 0x2d]));
      expect(res.headers['x-vertex-page-count'], equals('3'));
    });
  });

  group('Phase 6C — Flutter Screens & Vault Picker Widget Tests', () {
    testWidgets(
      '4. Hero empty states avoid false "100% On-Device" claim and offer Browse Local Vault',
      (tester) async {
        final docProvider = DocumentProvider();

        for (final screen in const <Widget>[
          WordToPdfScreen(),
          ExcelToPdfScreen(),
          PowerpointToPdfScreen(),
        ]) {
          await tester.pumpWidget(
            ChangeNotifierProvider<DocumentProvider>.value(
              value: docProvider,
              child: MaterialApp(home: screen),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('100% On-Device'), findsNothing);
          expect(find.text('Server Fidelity or Offline'), findsOneWidget);
          expect(find.text('Browse Local Vault'), findsOneWidget);
        }
      },
    );

    testWidgets(
      '5. WordToPdfScreen requires explicit upload consent dialog, respects Cancel, and converts on Agree',
      (tester) async {
        final docx = _createZipOfficeFile(
          sourceDir,
          'Agreement.docx',
          rootXmlPath: 'word/document.xml',
          xmlContent: '<w:document><w:body><w:p><w:r><w:t>Hello</w:t></w:r></w:p></w:body></w:document>',
        );
        final validPdf = await _createValidPdfBytes(pages: 3);
        int serverCalls = 0;

        PdfConversionApiService.officeStreamOverride =
            (path, {required file, fields, extraHeaders}) async {
              serverCalls++;
              return (bytes: validPdf, headers: {'x-vertex-page-count': '3'});
            };

        final docProvider = DocumentProvider();
        await tester.pumpWidget(
          ChangeNotifierProvider<DocumentProvider>.value(
            value: docProvider,
            child: MaterialApp(
              home: WordToPdfScreen(
                initialFile: docx,
                initialFileName: 'Agreement.docx',
              ),
            ),
          ),
        );
        await _pumpUntil(
          tester,
          () => find.text('Convert to PDF').evaluate().isNotEmpty,
        );

        // Tap Convert to PDF -> must open consent modal instead of immediately uploading
        await tester.tap(find.text('Convert to PDF'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Upload for Word to PDF Conversion?'), findsOneWidget);
        expect(serverCalls, equals(0));

        // Cancelling consent performs ZERO uploads
        await tester.tap(find.text('Cancel'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(serverCalls, equals(0));
        expect(docProvider.documents, isEmpty);

        // Accepting consent uploads and saves PDF locally
        await tester.tap(find.text('Convert to PDF'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('I Agree, Upload & Convert'));
        await _pumpUntil(tester, () => docProvider.documents.isNotEmpty);
        await tester.pump(const Duration(milliseconds: 200));

        expect(serverCalls, equals(1));
        expect(docProvider.documents.length, equals(1));
        expect(docProvider.documents.first.fileName, equals('Agreement.pdf'));
        expect(docProvider.documents.first.checksumSha256, isNotEmpty);
        expect(docx.existsSync(), isTrue);
      },
    );

    testWidgets(
      '6. ExcelToPdfScreen forwards orientation & fitToPage setting after consent, and PowerpointToPdfScreen shows worker error',
      (tester) async {
        final xlsx = _createZipOfficeFile(
          sourceDir,
          'Q4_Metrics.xlsx',
          rootXmlPath: 'xl/worksheets/sheet1.xml',
          xmlContent: '<worksheet><sheetData><row><c t="inlineStr"><is><t>Sales</t></is></c></row></sheetData></worksheet>',
        );
        final pptx = _createZipOfficeFile(
          sourceDir,
          'Roadmap.pptx',
          rootXmlPath: 'ppt/slides/slide1.xml',
          xmlContent: '<p:sld><a:p><a:t>Roadmap</a:t></a:p></p:sld>',
        );
        final validPdf = await _createValidPdfBytes(pages: 2);
        Map<String, String>? capturedFields;

        PdfConversionApiService.officeStreamOverride =
            (path, {required file, fields, extraHeaders}) async {
              capturedFields = fields;
              return (bytes: validPdf, headers: {'x-vertex-page-count': '2'});
            };

        final docProvider = DocumentProvider();
        await tester.pumpWidget(
          ChangeNotifierProvider<DocumentProvider>.value(
            value: docProvider,
            child: MaterialApp(
              home: ExcelToPdfScreen(
                initialFile: xlsx,
                initialFileName: 'Q4_Metrics.xlsx',
              ),
            ),
          ),
        );
        await _pumpUntil(
          tester,
          () => find.text('Convert to PDF').evaluate().isNotEmpty,
        );

        // Toggle Portrait & Fit Table to Page Width OFF
        await tester.ensureVisible(find.text('Portrait'));
        await tester.tap(find.text('Portrait'));
        await tester.ensureVisible(find.text('Fit Table to Page Width'));
        await tester.tap(find.text('Fit Table to Page Width'));
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('Convert to PDF'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('I Agree, Upload & Convert'));
        await _pumpUntil(tester, () => docProvider.documents.isNotEmpty);
        await tester.pump(const Duration(milliseconds: 200));

        expect(capturedFields?['orientation'], equals('portrait'));
        expect(capturedFields?['fitToPage'], equals('false'));
        expect(docProvider.documents.first.fileName, equals('Q4_Metrics.pdf'));

        // Verify PowerPoint screen surfaces worker unavailable error clearly
        PdfConversionApiService.officeStreamOverride =
            (path, {required file, fields, extraHeaders}) async {
              throw ApiException(
                statusCode: 503,
                errorType: 'WorkerUnavailable',
                message: 'Conversion worker is unreachable.',
              );
            };

        await tester.pumpWidget(
          ChangeNotifierProvider<DocumentProvider>.value(
            value: docProvider,
            child: MaterialApp(
              home: PowerpointToPdfScreen(
                initialFile: pptx,
                initialFileName: 'Roadmap.pptx',
              ),
            ),
          ),
        );
        await _pumpUntil(
          tester,
          () => find.text('Convert to PDF').evaluate().isNotEmpty,
        );

        await tester.tap(find.text('Convert to PDF'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('I Agree, Upload & Convert'));
        await _pumpUntil(
          tester,
          () => find
              .text('Conversion worker is unreachable.')
              .evaluate()
              .isNotEmpty,
        );
        expect(find.text('Conversion worker is unreachable.'), findsOneWidget);
      },
    );

    testWidgets(
      '7. LocalVaultPdfPickerModal filters Word files cleanly without breaking PDF filtering',
      (tester) async {
        final docx = _createZipOfficeFile(
          sourceDir,
          'VaultMemo.docx',
          rootXmlPath: 'word/document.xml',
          xmlContent: '<w:document/>',
        );
        final pdfFile = File(
          '${sourceDir.path}${Platform.pathSeparator}Other.pdf',
        )..writeAsBytesSync(await _createValidPdfBytes(pages: 1));

        final docProvider = DocumentProvider();
        await tester.runAsync(() async {
          await docProvider.addDocument(
            DocumentModel(
              id: 'docx-1',
              title: 'VaultMemo',
              fileName: 'VaultMemo.docx',
              mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
              fileSizeBytes: docx.lengthSync(),
              fileExtension: 'docx',
              storagePath: docx.path,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              syncStatus: SyncStatus.localOnly,
            ),
          );
          await docProvider.addDocument(
            DocumentModel(
              id: 'pdf-1',
              title: 'OtherPdf',
              fileName: 'Other.pdf',
              mimeType: 'application/pdf',
              fileSizeBytes: pdfFile.lengthSync(),
              fileExtension: 'pdf',
              storagePath: pdfFile.path,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              syncStatus: SyncStatus.localOnly,
            ),
          );
        });

        await tester.pumpWidget(
          ChangeNotifierProvider<DocumentProvider>.value(
            value: docProvider,
            child: const MaterialApp(
              home: Scaffold(
                body: LocalVaultPdfPickerModal(
                  allowedExtensions: ['docx', 'doc'],
                  itemTypeLabel: 'Word Document',
                  allowMultiSelect: false,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('VaultMemo'), findsOneWidget);
        expect(find.text('OtherPdf'), findsNothing);
      },
    );
  });
}
