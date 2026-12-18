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
import 'package:vertexdoxs/core/config/api_config.dart';
import 'package:vertexdoxs/core/constants/file_type_registry.dart';
import 'package:vertexdoxs/core/network/api_exceptions.dart';
import 'package:vertexdoxs/core/services/external_pdf_intent_service.dart';
import 'package:vertexdoxs/core/storage/local_storage_service.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/documents/widgets/document_detail_sheet.dart';
import 'package:vertexdoxs/features/office/screens/office_editor_screen.dart';
import 'package:vertexdoxs/features/office/services/office_editor_service.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/multi_pdf_viewer_screen.dart';
import 'package:vertexdoxs/features/presentation/screens/presentation_editor_screen.dart';
import 'package:vertexdoxs/features/preview/screens/office_document_viewer_screen.dart';
import 'package:vertexdoxs/features/spreadsheet/screens/spreadsheet_editor_screen.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class _FakeWebViewPlatform extends WebViewPlatform {
  final List<String> loadedUrls = [];
  final List<_FakeWebViewController> controllers = [];

  void reset() {
    loadedUrls.clear();
    controllers.clear();
  }

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    final c = _FakeWebViewController(params, this);
    controllers.add(c);
    return c;
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _FakeNavigationDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _FakeWebViewWidget(params);
}

class _FakeWebViewController extends PlatformWebViewController {
  final _FakeWebViewPlatform owner;
  _FakeNavigationDelegate? navDelegate;

  _FakeWebViewController(super.params, this.owner) : super.implementation();

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> enableZoom(bool enabled) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {
    navDelegate = handler as _FakeNavigationDelegate;
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    owner.loadedUrls.add(params.uri.toString());
    navDelegate?._onPageStarted?.call(params.uri.toString());
    navDelegate?._onProgress?.call(50);
  }
}

class _FakeNavigationDelegate extends PlatformNavigationDelegate {
  void Function(String url)? _onPageStarted;
  void Function(String url)? _onPageFinished;
  void Function(int progress)? _onProgress;
  void Function(WebResourceError error)? _onWebResourceError;
  void Function(HttpResponseError error)? _onHttpError;

  _FakeNavigationDelegate(super.params) : super.implementation();

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async {}

  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async {}

  @override
  Future<void> setOnPageStarted(void Function(String url) onPageStarted) async {
    _onPageStarted = onPageStarted;
  }

  @override
  Future<void> setOnPageFinished(
    void Function(String url) onPageFinished,
  ) async {
    _onPageFinished = onPageFinished;
  }

  @override
  Future<void> setOnProgress(void Function(int progress) onProgress) async {
    _onProgress = onProgress;
  }

  @override
  Future<void> setOnWebResourceError(
    void Function(WebResourceError error) onWebResourceError,
  ) async {
    _onWebResourceError = onWebResourceError;
  }

  @override
  Future<void> setOnHttpError(
    void Function(HttpResponseError error) onHttpError,
  ) async {
    _onHttpError = onHttpError;
  }

  @override
  Future<void> setOnHttpAuthRequest(
    void Function(HttpAuthRequest request) onHttpAuthRequest,
  ) async {}

  @override
  Future<void> setOnSSlAuthError(
    void Function(PlatformSslAuthError request) onSslAuthError,
  ) async {}

  void triggerFinished(String url) => _onPageFinished?.call(url);

  void triggerResourceError(String desc) {
    _onWebResourceError?.call(
      WebResourceError(errorCode: -2, description: desc, isForMainFrame: true),
    );
  }

  void triggerHttpError(int status) {
    _onHttpError?.call(
      HttpResponseError(
        response: WebResourceResponse(uri: null, statusCode: status),
      ),
    );
  }
}

class _FakeWebViewWidget extends PlatformWebViewWidget {
  _FakeWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) =>
      const SizedBox(key: ValueKey('fake_webview_widget'), height: 200);
}

File _createZipOfficeFile(
  Directory dir,
  String name,
  String entryPath,
  String xml,
) {
  final archive = Archive()
    ..addFile(ArchiveFile('[Content_Types].xml', 9, utf8.encode('<Types/>')))
    ..addFile(
      ArchiveFile(entryPath, utf8.encode(xml).length, utf8.encode(xml)),
    );
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsBytesSync(ZipEncoder().encode(archive), flush: true);
  return file;
}

File _createOle2OfficeFile(Directory dir, String name) {
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsBytesSync([
    0xD0,
    0xCF,
    0x11,
    0xE0,
    0xA1,
    0xB1,
    0x1A,
    0xE1,
    0x01,
    0x02,
  ], flush: true);
  return file;
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate() && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Directory stagingDir;
  final _FakeWebViewPlatform fakeWebView = _FakeWebViewPlatform();
  int userCounter = 0;

  setUpAll(() {
    WebViewPlatform.instance = fakeWebView;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PreferenceStorage.resetForTesting();
    OfficeEditorService.resetTestingOverrides();
    ExternalPdfIntentService.instance.resetForTesting();
    LocalStorageService.resetQuotaToDefault();
    fakeWebView.reset();

    userCounter++;
    LocalStorageService.setActiveUserId('p5c2-user-$userCounter');

    tempDir = await Directory.systemTemp.createTemp('vertex_p5c2_office_');
    stagingDir = Directory('${tempDir.path}${Platform.pathSeparator}stage')
      ..createSync(recursive: true);
    LocalStorageService.stagingParentDirectoryOverride = stagingDir;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
  });

  tearDown(() async {
    OfficeEditorService.resetTestingOverrides();
    ExternalPdfIntentService.instance.resetForTesting();
    LocalStorageService.stagingParentDirectoryOverride = null;
    LocalStorageService.resetQuotaToDefault();
    LocalStorageService.setActiveUserId(null);
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  group('Phase 5C.2 — FileTypeRegistry, Security, Consent & Session Lifecycle', () {
    test('1. FileTypeRegistry marks DOC, DOCX, XLS, XLSX, PPT, PPTX as editable and viewable', () {
      for (final name in [
        'memo.doc',
        'memo.docx',
        'ledger.xls',
        'ledger.xlsx',
        'deck.ppt',
        'deck.pptx',
      ]) {
        final info = FileTypeRegistry.lookup(name);
        expect(info, isNotNull, reason: 'Missing registry for $name');
        expect(info!.isEditableInApp, isTrue, reason: '$name must be editable');
        expect(info.isViewableInApp, isTrue, reason: '$name must be viewable');
        expect(FileTypeRegistry.isCollaboraOfficeFormat(name), isTrue);
      }
      expect(
        FileTypeRegistry.getMimeType('ledger.xls'),
        'application/vnd.ms-excel',
      );
      expect(
        FileTypeRegistry.getMimeType('ledger.xlsx'),
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      expect(
        FileTypeRegistry.getMimeType('deck.ppt'),
        'application/vnd.ms-powerpoint',
      );
      expect(
        FileTypeRegistry.getMimeType('deck.pptx'),
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      );
    });

    test('2. Rejects upload when explicit consent is missing with zero network calls', () async {
      final xlsx = _createZipOfficeFile(
        tempDir,
        'budget.xlsx',
        'xl/worksheets/sheet1.xml',
        '<worksheet/>',
      );
      int networkCalls = 0;
      OfficeEditorService.setTestingOverrides(
        client: MockClient((_) async {
          networkCalls++;
          return http.Response('{}', 201);
        }),
        tokenProvider: () async => 'jwt-user',
        baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
      );

      await expectLater(
        () => OfficeEditorService.startSession(xlsx, uploadConsent: false),
        throwsA(isA<OfficeConsentRequiredException>()),
      );
      expect(networkCalls, 0);
    });

    test('3. Launches authenticated sessions for DOC, DOCX, XLS, XLSX, PPT, PPTX and rejects unsupported/spoofed files', () async {
      final files = [
        _createOle2OfficeFile(tempDir, 'a.doc'),
        _createZipOfficeFile(
          tempDir,
          'b.docx',
          'word/document.xml',
          '<w:document/>',
        ),
        _createOle2OfficeFile(tempDir, 'c.xls'),
        _createZipOfficeFile(
          tempDir,
          'd.xlsx',
          'xl/worksheets/sheet1.xml',
          '<worksheet/>',
        ),
        _createOle2OfficeFile(tempDir, 'e.ppt'),
        _createZipOfficeFile(
          tempDir,
          'f.pptx',
          'ppt/slides/slide1.xml',
          '<p:sld/>',
        ),
      ];

      int seq = 0;
      OfficeEditorService.setTestingOverrides(
        client: MockClient((req) async {
          seq++;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          return http.Response(
            jsonEncode({
              'sessionId': 'sess-$seq',
              'fileName': 'doc-$seq.xlsx',
              'extension': '.xlsx',
              'documentType': 'spreadsheet',
              'sizeBytes': 128,
              'version': 1,
              'expiresAt': nowMs + 900000,
              'maxExpiresAt': nowMs + 14400000,
              'wopiSrc': 'http://127.0.0.1:5000/wopi/files/sess-$seq',
              'accessToken': 'SECRET_WOPI_TOKEN_$seq',
              'accessTokenTtl': nowMs + 14400000,
              'editorUrl':
                  'http://127.0.0.1:9980/browser/dist/cool.html?WOPISrc=x&access_token=SECRET_WOPI_TOKEN_$seq',
            }),
            201,
          );
        }),
        tokenProvider: () async => 'jwt-user',
        baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
      );

      for (final f in files) {
        final session = await OfficeEditorService.startSession(
          f,
          uploadConsent: true,
        );
        expect(session.sessionId, startsWith('sess-'));
        // Never leak WOPI token in toString or redacted logs or SharedPreferences
        expect(session.toString().contains('SECRET_WOPI_TOKEN'), isFalse);
        expect(
          OfficeEditorService.redactUrlForLog(session.editorUrl)
              .contains('SECRET_WOPI_TOKEN'),
          isFalse,
        );
      }

      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        expect(
          prefs.get(key).toString().contains('SECRET_WOPI_TOKEN'),
          isFalse,
        );
      }

      // Unsupported extension rejected before network
      final pdf = File('${tempDir.path}${Platform.pathSeparator}manual.pdf')
        ..writeAsBytesSync('%PDF-1.4\n'.codeUnits);
      await expectLater(
        () => OfficeEditorService.startSession(pdf, uploadConsent: true),
        throwsA(isA<Exception>()),
      );

      // Spoofed EXE disguised as .xlsx rejected before network
      final spoofed = File('${tempDir.path}${Platform.pathSeparator}evil.xlsx')
        ..writeAsBytesSync([0x4D, 0x5A, 0x90, 0x00, 0x01, 0x02]);
      await expectLater(
        () => OfficeEditorService.startSession(spoofed, uploadConsent: true),
        throwsA(isA<Exception>()),
      );
    });

    test('4. Session renewal respects maxExpiresAt ceiling and rejects expired/revoked sessions', () async {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final hardMax = nowMs + 60000;

      OfficeEditorService.setTestingOverrides(
        client: MockClient((req) async {
          if (req.url.path.endsWith('/sess-active/renew')) {
            return http.Response(
              jsonEncode({
                'sessionId': 'sess-active',
                'fileName': 'sheet.xlsx',
                'extension': '.xlsx',
                'documentType': 'spreadsheet',
                'sizeBytes': 100,
                'version': 2,
                // Attempt to return beyond original maxExpiresAt -> client clamps
                'expiresAt': hardMax + 500000,
                'maxExpiresAt': hardMax + 500000,
                'wopiSrc': 'http://127.0.0.1:5000/wopi/files/sess-active',
                'accessToken': 'new-wopi-token',
                'accessTokenTtl': hardMax + 500000,
                'editorUrl': 'http://127.0.0.1:9980/cool.html',
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/sess-revoked/renew')) {
            return http.Response(
              jsonEncode({'message': 'Editing session has been revoked.'}),
              410,
            );
          }
          return http.Response(
            jsonEncode({'message': 'Editing session expired.'}),
            404,
          );
        }),
        tokenProvider: () async => 'jwt-user',
        baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
      );

      final active = OfficeEditSession(
        sessionId: 'sess-active',
        fileName: 'sheet.xlsx',
        extension: '.xlsx',
        documentType: 'spreadsheet',
        sizeBytes: 100,
        version: 1,
        expiresAt: nowMs + 10000,
        maxExpiresAt: hardMax,
        wopiSrc: 'http://127.0.0.1:5000/wopi/files/sess-active',
        accessToken: 'old-tok',
        accessTokenTtl: hardMax,
        editorUrl: 'http://127.0.0.1:9980/cool.html',
      );

      final renewed = await OfficeEditorService.renewSession(active);
      expect(renewed.version, 2);
      expect(renewed.expiresAt <= hardMax, isTrue);
      expect(renewed.maxExpiresAt <= hardMax, isTrue);

      // Session past maxExpiresAt fails locally before hitting server
      final pastMax = OfficeEditSession(
        sessionId: 'sess-maxed',
        fileName: 'sheet.xlsx',
        sizeBytes: 100,
        version: 1,
        expiresAt: nowMs - 1000,
        maxExpiresAt: nowMs - 500,
        wopiSrc: 'w',
        accessToken: 't',
        accessTokenTtl: nowMs - 500,
        editorUrl: 'e',
      );
      await expectLater(
        () => OfficeEditorService.renewSession(pastMax),
        throwsA(isA<OfficeSessionExpiredException>()),
      );

      // Revoked session throws OfficeSessionExpiredException(isRevoked: true)
      final revoked = OfficeEditSession(
        sessionId: 'sess-revoked',
        fileName: 'sheet.xlsx',
        sizeBytes: 100,
        version: 1,
        expiresAt: nowMs + 30000,
        maxExpiresAt: nowMs + 60000,
        wopiSrc: 'w',
        accessToken: 't',
        accessTokenTtl: nowMs + 60000,
        editorUrl: 'e',
      );
      await expectLater(
        () => OfficeEditorService.renewSession(revoked),
        throwsA(
          predicate<OfficeSessionExpiredException>(
            (e) => e.isRevoked && e.statusCode == 410,
          ),
        ),
      );
    });

    test('5. Save and Save as Copy enforce quota, collision safety, SHA-256 metadata, and preserve original on failure', () async {
      final originalBytes = [0x50, 0x4B, 0x03, 0x04, 1, 2, 3, 4];
      final editedBytes = [0x50, 0x4B, 0x03, 0x04, 9, 8, 7, 6, 5, 4];
      final xlsx = File('${tempDir.path}${Platform.pathSeparator}budget.xlsx')
        ..writeAsBytesSync(originalBytes, flush: true);

      final docProvider = DocumentProvider();
      await docProvider.setUserId('p5c2-user-$userCounter');

      final now = DateTime.now();
      final doc = DocumentModel(
        id: 'doc-xl-1',
        userId: 'p5c2-user-$userCounter',
        title: 'Budget',
        fileName: 'budget.xlsx',
        fileExtension: 'xlsx',
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        fileSizeBytes: originalBytes.length,
        storagePath: xlsx.path,
        createdAt: now,
        updatedAt: now,
      );
      await docProvider.addDocument(doc);

      bool failDownload = false;
      OfficeEditorService.setTestingOverrides(
        client: MockClient((req) async {
          if (failDownload) {
            return http.Response('Internal error', 500);
          }
          if (req.url.path.endsWith('/download')) {
            return http.Response.bytes(editedBytes, 200);
          }
          return http.Response('{}', 404);
        }),
        tokenProvider: () async => 'jwt-user',
        baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
      );

      final session = OfficeEditSession(
        sessionId: 'sess-save-1',
        fileName: 'budget.xlsx',
        extension: '.xlsx',
        documentType: 'spreadsheet',
        sizeBytes: originalBytes.length,
        version: 2,
        expiresAt: now.millisecondsSinceEpoch + 600000,
        maxExpiresAt: now.millisecondsSinceEpoch + 3600000,
        wopiSrc: 'http://127.0.0.1:5000/wopi/files/sess-save-1',
        accessToken: 'tok',
        accessTokenTtl: now.millisecondsSinceEpoch + 3600000,
        editorUrl: 'http://127.0.0.1:9980/cool.html',
      );

      // Failed save preserves original bytes
      failDownload = true;
      await expectLater(
        () => OfficeEditorService.saveSessionBackToVault(
          session: session,
          document: doc,
          targetFile: xlsx,
          docProvider: docProvider,
        ),
        throwsA(isA<Exception>()),
      );
      expect(xlsx.readAsBytesSync(), originalBytes);

      // Quota exceeded rejects before overwriting original
      failDownload = false;
      await expectLater(
        () => OfficeEditorService.saveSessionBackToVault(
          session: session,
          document: doc,
          targetFile: xlsx,
          docProvider: docProvider,
          quotaBytesOverride: 5,
        ),
        throwsA(isA<StorageQuotaExceededException>()),
      );
      expect(xlsx.readAsBytesSync(), originalBytes);

      // Valid Save overwrites atomically & updates SHA-256 metadata
      final updated = await OfficeEditorService.saveSessionBackToVault(
        session: session,
        document: doc,
        targetFile: xlsx,
        docProvider: docProvider,
      );
      expect(xlsx.readAsBytesSync(), editedBytes);
      expect(updated.fileSizeBytes, editedBytes.length);
      expect(updated.checksumSha256, sha256.convert(editedBytes).toString());

      // Save as Copy twice creates collision-safe copies while keeping saved original
      final copy1 = await OfficeEditorService.saveSessionAsCopy(
        session: session,
        document: updated,
        originalFile: xlsx,
        docProvider: docProvider,
      );
      final copy2 = await OfficeEditorService.saveSessionAsCopy(
        session: session,
        document: updated,
        originalFile: xlsx,
        docProvider: docProvider,
      );
      expect(copy1.storedFileName, 'budget (Copy).xlsx');
      expect(copy2.storedFileName, 'budget (Copy) (1).xlsx');
      expect(File(copy1.storagePath!).readAsBytesSync(), editedBytes);
      expect(File(copy2.storagePath!).readAsBytesSync(), editedBytes);
      expect(docProvider.documents.length, 3);

      // Save after session expiration fails cleanly without altering saved file
      final expiredSession = OfficeEditSession(
        sessionId: 'sess-expired-save',
        fileName: 'budget.xlsx',
        sizeBytes: editedBytes.length,
        version: 2,
        expiresAt: DateTime.now().millisecondsSinceEpoch - 5000,
        maxExpiresAt: DateTime.now().millisecondsSinceEpoch - 1000,
        wopiSrc: 'w',
        accessToken: 't',
        accessTokenTtl: DateTime.now().millisecondsSinceEpoch - 1000,
        editorUrl: 'e',
      );
      await expectLater(
        () => OfficeEditorService.saveSessionBackToVault(
          session: expiredSession,
          document: updated,
          targetFile: xlsx,
          docProvider: docProvider,
        ),
        throwsA(isA<OfficeSessionExpiredException>()),
      );
      expect(xlsx.readAsBytesSync(), editedBytes);

      // Simulated application restart: fresh DocumentProvider loads persisted metadata & file
      final restartedProvider = DocumentProvider();
      await restartedProvider.setUserId('p5c2-user-$userCounter');
      expect(restartedProvider.documents.length, 3);
      final reloadedOriginal = restartedProvider.documents.firstWhere(
        (d) => d.id == updated.id,
      );
      expect(reloadedOriginal.checksumSha256, updated.checksumSha256);
      expect(File(reloadedOriginal.storagePath!).existsSync(), isTrue);
    });
  });

  group(
    'Phase 5C.2 — OfficeEditorScreen, Android File Selector & Routing Widgets',
    () {
      testWidgets(
        '6. OfficeEditorScreen requires explicit consent before upload and handles WebView loading/errors',
        (tester) async {
          late File pptx;
          await tester.runAsync(() async {
            pptx = _createZipOfficeFile(
              tempDir,
              'pitch.pptx',
              'ppt/slides/slide1.xml',
              '<p:sld/>',
            );
          });

          int sessionCreates = 0;
          OfficeEditorService.setTestingOverrides(
            client: MockClient((req) async {
              if (req.method == 'POST' &&
                  req.url.path.endsWith('/office/sessions')) {
                sessionCreates++;
                final nowMs = DateTime.now().millisecondsSinceEpoch;
                return http.Response(
                  jsonEncode({
                    'sessionId': 'sess-ppt-1',
                    'fileName': 'pitch.pptx',
                    'extension': '.pptx',
                    'documentType': 'presentation',
                    'sizeBytes': pptx.lengthSync(),
                    'version': 1,
                    'expiresAt': nowMs + 600000,
                    'maxExpiresAt': nowMs + 3600000,
                    'wopiSrc': 'http://127.0.0.1:5000/wopi/files/sess-ppt-1',
                    'accessToken': 'tok-ppt',
                    'accessTokenTtl': nowMs + 3600000,
                    'editorUrl':
                        'http://127.0.0.1:9980/cool.html?access_token=tok-ppt',
                  }),
                  201,
                );
              }
              return http.Response('{}', 404);
            }),
            tokenProvider: () async => 'jwt-user',
            baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
          );

          final doc = DocumentModel(
            id: 'doc-ppt-1',
            title: 'Pitch Deck',
            fileName: 'pitch.pptx',
            fileExtension: 'pptx',
            mimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
            fileSizeBytes: pptx.lengthSync(),
            storagePath: pptx.path,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );

          await tester.pumpWidget(
            ChangeNotifierProvider(
              create: (_) => DocumentProvider(),
              child: MaterialApp(
                home: OfficeEditorScreen(document: doc, file: pptx),
              ),
            ),
          );
          await tester.pump();

          // Must NOT auto-upload without explicit user consent
          expect(sessionCreates, 0);
          expect(
            find.byKey(const ValueKey('office_consent_allow_btn')),
            findsOneWidget,
          );

          // Tapping Allow triggers session creation & loads WebView
          final allowBtn = find.byKey(
            const ValueKey('office_consent_allow_btn'),
          );
          await tester.ensureVisible(allowBtn);
          await tester.tap(allowBtn);
          await _pumpUntil(
            tester,
            () =>
                fakeWebView.loadedUrls.isNotEmpty ||
                find.text('Retry').evaluate().isNotEmpty,
          );
          await tester.pump();

          expect(sessionCreates, 1);
          expect(fakeWebView.loadedUrls.length, 1);
          expect(
            find.byKey(const ValueKey('fake_webview_widget')),
            findsOneWidget,
          );
          expect(find.byType(LinearProgressIndicator), findsOneWidget);

          // WebView finish clears loading indicator; resource error shows Retry without leaking token
          fakeWebView.controllers.first.navDelegate!.triggerFinished(
            fakeWebView.loadedUrls.first,
          );
          await tester.pump();
          expect(find.byType(LinearProgressIndicator), findsNothing);

          fakeWebView.controllers.first.navDelegate!.triggerResourceError(
            'ERR_CONNECTION_REFUSED',
          );
          await tester.pump();
          expect(find.textContaining('ERR_CONNECTION_REFUSED'), findsOneWidget);
          expect(find.textContaining('tok-ppt'), findsNothing);
          expect(find.text('Retry'), findsOneWidget);
        },
      );

      test('7. Android WebView file selector resolves image/file URIs for Excel & PowerPoint insertion', () async {
        final picked = await OfficeEditorScreen.resolveFileSelectorUris(
          acceptTypes: const ['image/png', 'image/jpeg'],
          allowMultiple: true,
          overridePicker: (acceptTypes, allowMultiple) async {
            expect(acceptTypes, contains('image/png'));
            expect(allowMultiple, isTrue);
            return [
              Uri.file('${tempDir.path}${Platform.pathSeparator}chart.png')
                  .toString(),
            ];
          },
        );
        expect(picked.length, 1);
        expect(picked.first, startsWith('file://'));
      });

      testWidgets(
        '8. UniversalDocumentOpener routes XLSX/PPTX to MultiPdfViewerScreen OfficeEditorScreen and enforces active WebView limit across 10 tabs',
        (tester) async {
          late List<File> officeFiles;
          await tester.runAsync(() async {
            officeFiles = [
              _createZipOfficeFile(
                tempDir,
                'sheet_1.xlsx',
                'xl/worksheets/sheet1.xml',
                '<worksheet/>',
              ),
              _createZipOfficeFile(
                tempDir,
                'deck_2.pptx',
                'ppt/slides/slide1.xml',
                '<p:sld/>',
              ),
              _createZipOfficeFile(
                tempDir,
                'sheet_3.xlsx',
                'xl/worksheets/sheet1.xml',
                '<worksheet/>',
              ),
            ];
          });

          int sessSeq = 0;
          OfficeEditorService.setTestingOverrides(
            client: MockClient((req) async {
              sessSeq++;
              final nowMs = DateTime.now().millisecondsSinceEpoch;
              return http.Response(
                jsonEncode({
                  'sessionId': 'tab-sess-$sessSeq',
                  'fileName': 'doc_$sessSeq.xlsx',
                  'extension': '.xlsx',
                  'documentType': 'spreadsheet',
                  'sizeBytes': 64,
                  'version': 1,
                  'expiresAt': nowMs + 600000,
                  'maxExpiresAt': nowMs + 3600000,
                  'wopiSrc':
                      'http://127.0.0.1:5000/wopi/files/tab-sess-$sessSeq',
                  'accessToken': 'tok-$sessSeq',
                  'accessTokenTtl': nowMs + 3600000,
                  'editorUrl': 'http://127.0.0.1:9980/cool.html',
                }),
                201,
              );
            }),
            tokenProvider: () async => 'jwt-user',
            baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
          );

          late BuildContext hostCtx;
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider(create: (_) => AuthProvider()),
                ChangeNotifierProvider(create: (_) => DocumentProvider()),
              ],
              child: MaterialApp(
                navigatorKey: ExternalPdfIntentService.navigatorKey,
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) {
                      hostCtx = ctx;
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
          );
          ExternalPdfIntentService.instance.markNavigationReady();

          // Open 3 spreadsheets/presentations in MultiPdfViewerScreen tabs
          for (final f in officeFiles) {
            await ExternalPdfIntentService.instance.openFileInTab(
              hostCtx,
              file: f,
              title: f.uri.pathSegments.last,
            );
            await tester.pump();
          }
          await tester.pump(const Duration(milliseconds: 350));

          expect(find.byType(MultiPdfViewerScreen), findsOneWidget);
          expect(ExternalPdfIntentService.instance.openTabs.length, 3);
          expect(find.text('3/10'), findsOneWidget);
          expect(MultiPdfViewerScreen.maxActiveWebViewEditors, 2);

          // Switch across all 3 tabs: XLSX -> SpreadsheetEditorScreen, PPTX -> PresentationEditorScreen
          ExternalPdfIntentService.instance.selectTab(2);
          await tester.pump();
          expect(find.byType(SpreadsheetEditorScreen), findsWidgets);

          ExternalPdfIntentService.instance.selectTab(1);
          await tester.pump();
          expect(find.byType(PresentationEditorScreen), findsWidgets);

          ExternalPdfIntentService.instance.selectTab(0);
          await tester.pump();
          expect(ExternalPdfIntentService.instance.openTabs.length, 3);

          // Verify OfficeEditorScreen memory suspension UI when WebView concurrency limit is reached
          final now = DateTime.now();
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider(create: (_) => AuthProvider()),
                ChangeNotifierProvider(create: (_) => DocumentProvider()),
              ],
              child: MaterialApp(
                home: OfficeEditorScreen(
                  document: DocumentModel(
                    id: 'suspended-doc',
                    title: 'sheet_1.xlsx',
                    fileName: 'sheet_1.xlsx',
                    fileExtension: 'xlsx',
                    mimeType: FileTypeRegistry.getMimeType('sheet_1.xlsx'),
                    fileSizeBytes: officeFiles.first.lengthSync(),
                    storagePath: officeFiles.first.path,
                    createdAt: now,
                    updatedAt: now,
                  ),
                  file: officeFiles.first,
                  embeddedInTab: true,
                  suspendedByMemoryLimit: true,
                  onResumeFromMemorySuspension: () {},
                ),
              ),
            ),
          );
          await tester.pump();
          expect(
            find.text('Office Editor Paused for Memory Safety'),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('office_resume_editor_btn')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        '9. OfficeDocumentViewerScreen and DocumentDetailSheet expose consented Office Editor entry points',
        (tester) async {
          late File xlsx;
          await tester.runAsync(() async {
            xlsx = _createZipOfficeFile(
              tempDir,
              'report.xlsx',
              'xl/worksheets/sheet1.xml',
              '<worksheet/>',
            );
          });

          final doc = DocumentModel(
            id: 'doc-detail-1',
            title: 'Annual Report',
            fileName: 'report.xlsx',
            fileExtension: 'xlsx',
            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            fileSizeBytes: xlsx.lengthSync(),
            storagePath: xlsx.path,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );

          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider(create: (_) => AuthProvider()),
                ChangeNotifierProvider(create: (_) => DocumentProvider()),
              ],
              child: MaterialApp(
                home: OfficeDocumentViewerScreen(file: xlsx, document: doc),
              ),
            ),
          );
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          expect(
            find.byKey(const ValueKey('office_viewer_edit_btn')),
            findsOneWidget,
          );

          // Also verify DocumentDetailSheet shows Edit in Office Editor (Collabora)
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider(create: (_) => AuthProvider()),
                ChangeNotifierProvider(create: (_) => DocumentProvider()),
              ],
              child: MaterialApp(
                home: Scaffold(body: DocumentDetailSheet(document: doc)),
              ),
            ),
          );
          await tester.pump();
          expect(
            find.byKey(const ValueKey('detail_edit_office_btn')),
            findsOneWidget,
          );
          expect(
            find.text('Edit in Office Editor (Collabora)'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        '10. Phase 5C.4: Rejects unsupported formats directly on OfficeEditorScreen and guards unsaved changes on back/Save as Copy',
        (tester) async {
          late File badPdf;
          late File xlsx;
          await tester.runAsync(() async {
            badPdf = File(
              '${tempDir.path}${Platform.pathSeparator}not_office.pdf',
            )..writeAsBytesSync('%PDF-1.4\n'.codeUnits, flush: true);
            xlsx = _createZipOfficeFile(
              tempDir,
              'ledger_guard.xlsx',
              'xl/worksheets/sheet1.xml',
              '<worksheet/>',
            );
          });

          int networkCalls = 0;
          final editedBytes = [0x50, 0x4B, 0x03, 0x04, 7, 7, 7];
          OfficeEditorService.setTestingOverrides(
            client: MockClient((req) async {
              networkCalls++;
              if (req.method == 'GET' && req.url.path.endsWith('/download')) {
                return http.Response.bytes(editedBytes, 200);
              }
              return http.Response('{}', 200);
            }),
            tokenProvider: () async => 'jwt-user',
            baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
          );

          final unsupportedDoc = DocumentModel(
            id: 'doc-bad-pdf',
            title: 'Not Office',
            fileName: 'not_office.pdf',
            fileExtension: 'pdf',
            mimeType: 'application/pdf',
            fileSizeBytes: badPdf.lengthSync(),
            storagePath: badPdf.path,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );

          await tester.pumpWidget(
            ChangeNotifierProvider(
              create: (_) => DocumentProvider(),
              child: MaterialApp(
                home: OfficeEditorScreen(
                  document: unsupportedDoc,
                  file: badPdf,
                  uploadConsentGranted: true,
                ),
              ),
            ),
          );
          await tester.pump();

          expect(networkCalls, 0);
          expect(
            find.textContaining('Unsupported Office format'),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('office_consent_allow_btn')),
            findsNothing,
          );

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();

          // Valid XLSX with unsaved changes triggers PopScope dialog and Save as Copy
          final docProvider = DocumentProvider();
          await tester.runAsync(
            () => docProvider.setUserId('p5c2-user-$userCounter'),
          );
          final validDoc = DocumentModel(
            id: 'doc-guard-xl',
            userId: 'p5c2-user-$userCounter',
            title: 'Ledger Guard',
            fileName: 'ledger_guard.xlsx',
            fileExtension: 'xlsx',
            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            fileSizeBytes: xlsx.lengthSync(),
            storagePath: xlsx.path,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
          final originalBytes = xlsx.readAsBytesSync();

          final session = OfficeEditSession(
            sessionId: 'sess-guard-1',
            fileName: 'ledger_guard.xlsx',
            extension: '.xlsx',
            documentType: 'spreadsheet',
            sizeBytes: originalBytes.length,
            version: 1,
            expiresAt: DateTime.now().millisecondsSinceEpoch + 600000,
            maxExpiresAt: DateTime.now().millisecondsSinceEpoch + 3600000,
            wopiSrc: 'http://127.0.0.1:5000/wopi/files/sess-guard-1',
            accessToken: 'tok-guard',
            accessTokenTtl: DateTime.now().millisecondsSinceEpoch + 3600000,
            editorUrl: 'http://127.0.0.1:9980/cool.html',
          );

          await tester.pumpWidget(
            ChangeNotifierProvider<DocumentProvider>.value(
              value: docProvider,
              child: MaterialApp(
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) => ElevatedButton(
                      onPressed: () {
                        Navigator.of(ctx).push(
                          MaterialPageRoute(
                            builder: (_) => OfficeEditorScreen(
                              document: validDoc,
                              file: xlsx,
                              initialSessionForTesting: session,
                            ),
                          ),
                        );
                      },
                      child: const Text('Launch Guarded Editor'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Launch Guarded Editor'));
          await _pumpUntil(tester, () => fakeWebView.controllers.isNotEmpty);
          await tester.pump(const Duration(milliseconds: 300));

          // Mark WebView finished -> marks session as having unsaved edits
          fakeWebView.controllers.first.navDelegate!.triggerFinished(
            session.editorUrl,
          );
          await tester.pump();

          // Attempt back navigation -> shows Unsaved Office Changes dialog
          Navigator.of(tester.element(find.byType(OfficeEditorScreen)))
              .maybePop();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Unsaved Office Changes'), findsOneWidget);
          expect(find.text('Save as Copy'), findsOneWidget);

          // Save as Copy from unsaved dialog creates copy without overwriting original
          await tester.tap(find.text('Save as Copy'));
          await _pumpUntil(tester, () => docProvider.documents.isNotEmpty);
          await tester.pump(const Duration(milliseconds: 300));

          expect(xlsx.readAsBytesSync(), originalBytes);
          expect(docProvider.documents.length, 1);
          expect(
            docProvider.documents.first.storedFileName,
            'ledger_guard (Copy).xlsx',
          );
        },
      );

      testWidgets(
        '11. Phase 5C.4: MultiPdfViewerScreen guards closing an unsaved Office tab cleanly',
        (tester) async {
          late File pptx;
          await tester.runAsync(() async {
            pptx = _createZipOfficeFile(
              tempDir,
              'unsaved_deck.pptx',
              'ppt/slides/slide1.xml',
              '<p:sld/>',
            );
          });

          OfficeEditorService.setTestingOverrides(
            client: MockClient((req) async {
              final nowMs = DateTime.now().millisecondsSinceEpoch;
              return http.Response(
                jsonEncode({
                  'sessionId': 'sess-tab-guard',
                  'fileName': 'unsaved_deck.pptx',
                  'extension': '.pptx',
                  'documentType': 'presentation',
                  'sizeBytes': pptx.lengthSync(),
                  'version': 1,
                  'expiresAt': nowMs + 600000,
                  'maxExpiresAt': nowMs + 3600000,
                  'wopiSrc': 'http://127.0.0.1:5000/wopi/files/sess-tab-guard',
                  'accessToken': 'tok-tab-guard',
                  'accessTokenTtl': nowMs + 3600000,
                  'editorUrl': 'http://127.0.0.1:9980/cool.html',
                }),
                201,
              );
            }),
            tokenProvider: () async => 'jwt-user',
            baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
          );

          late BuildContext hostCtx;
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider(create: (_) => AuthProvider()),
                ChangeNotifierProvider(create: (_) => DocumentProvider()),
              ],
              child: MaterialApp(
                navigatorKey: ExternalPdfIntentService.navigatorKey,
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) {
                      hostCtx = ctx;
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
          );
          ExternalPdfIntentService.instance.markNavigationReady();

          await ExternalPdfIntentService.instance.openFileInTab(
            hostCtx,
            file: pptx,
            title: 'unsaved_deck.pptx',
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));

          await _pumpUntil(
            tester,
            () => find.byKey(const ValueKey('ppt_edit_btn')).evaluate().isNotEmpty,
          );
          await tester.tap(find.byKey(const ValueKey('ppt_edit_btn')));
          await tester.pump(const Duration(milliseconds: 300));
          await _pumpUntil(
            tester,
            () => find.text('Slides').evaluate().isNotEmpty,
          );
          await tester.tap(find.text('Slides'));
          await tester.pumpAndSettle();
          final firstLayoutTile = find.byType(ListTile).first;
          await tester.ensureVisible(firstLayoutTile);
          await tester.tap(firstLayoutTile);
          await tester.pumpAndSettle();

          // Tap close tab icon -> prompts Close Unsaved Office Tab?
          await tester.tap(find.byIcon(Icons.close_rounded).first);
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Close Unsaved Office Tab?'), findsOneWidget);

          await tester.tap(find.text('Close Tab'));
          await tester.pump(const Duration(milliseconds: 300));
          expect(ExternalPdfIntentService.instance.openTabs, isEmpty);
        },
      );
    },
  );

  group('Backend Connectivity & Office Session Resilience Tests', () {
    tearDown(() {
      OfficeEditorService.resetTestingOverrides();
      PreferenceStorage.resetForTesting();
    });

    test(
      'PreferenceStorage preserves Render production URL when saved in debug',
      () async {
        SharedPreferences.setMockInitialValues({});
        PreferenceStorage.resetForTesting();

        await PreferenceStorage.setBaseUrl(ApiConfig.productionDefaultUrl);
        final resolved = await PreferenceStorage.getBaseUrl();
        expect(resolved, equals(ApiConfig.productionDefaultUrl));
      },
    );

    test('OfficeEditorService retries once on transient 503 Render cold start', () async {
      int attempts = 0;
      final docx = File(
        '${Directory.systemTemp.path}/retry_office_${DateTime.now().microsecondsSinceEpoch}.docx',
      );
      final archive = Archive()
        ..addFile(
          ArchiveFile('word/document.xml', 1, utf8.encode('<w:document/>')),
        );
      await docx.writeAsBytes(ZipEncoder().encode(archive));
      addTearDown(() async {
        if (await docx.exists()) await docx.delete();
      });

      OfficeEditorService.setTestingOverrides(
        baseUrlProvider: () async => ApiConfig.productionDefaultUrl,
        tokenProvider: () async => 'jwt-token-abc',
        client: MockClient((request) async {
          attempts++;
          expect(
            request.url.toString(),
            equals('${ApiConfig.productionDefaultUrl}/office/sessions'),
          );
          expect(
            request.headers['Authorization'],
            equals('Bearer jwt-token-abc'),
          );
          if (attempts == 1) {
            return http.Response('Service waking up', 503);
          }
          return http.Response(
            jsonEncode({
              'sessionId': 'sess_retry_1',
              'fileName': 'retry.docx',
              'extension': '.docx',
              'documentType': 'word',
              'sizeBytes': 100,
              'version': 1,
              'wopiSrc': 'https://vertex-docs-mobile-app-development.onrender.com/wopi/files/sess_retry_1',
              'accessToken': 'wopi_tok',
              'accessTokenTtl': 3600000,
              'editorUrl':
                  'https://collabora.example.com/browser/dist/cool.html',
            }),
            201,
          );
        }),
      );

      final session = await OfficeEditorService.startSession(
        docx,
        uploadConsent: true,
      );
      expect(attempts, equals(2));
      expect(session.sessionId, equals('sess_retry_1'));
    });

    test('OfficeEditorService surfaces actionable NetworkException when 127.0.0.1 is unreachable', () async {
      final docx = File(
        '${Directory.systemTemp.path}/unreach_${DateTime.now().microsecondsSinceEpoch}.docx',
      );
      final archive = Archive()
        ..addFile(
          ArchiveFile('word/document.xml', 1, utf8.encode('<w:document/>')),
        );
      await docx.writeAsBytes(ZipEncoder().encode(archive));
      addTearDown(() async {
        if (await docx.exists()) await docx.delete();
      });

      OfficeEditorService.setTestingOverrides(
        baseUrlProvider: () async => ApiConfig.usbDefaultUrl,
        tokenProvider: () async => 'jwt-token-abc',
        client: MockClient((_) async {
          throw const SocketException('Connection refused');
        }),
      );

      await expectLater(
        () => OfficeEditorService.startSession(docx, uploadConsent: true),
        throwsA(
          isA<NetworkException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('http://127.0.0.1:5000/api/office/sessions'),
              contains('adb reverse tcp:5000 tcp:5000'),
              contains('Render Cloud'),
            ),
          ),
        ),
      );
    });
  });
}
