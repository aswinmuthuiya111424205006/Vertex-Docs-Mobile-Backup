import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/office/screens/office_editor_screen.dart';
import 'package:vertexdoxs/features/office/services/office_editor_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    OfficeEditorService.resetTestingOverrides();
    tempDir = await Directory.systemTemp.createTemp('vertex_phase5b_word_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
  });

  tearDown(() async {
    OfficeEditorService.resetTestingOverrides();
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  group('Phase 5B Word Vertical Slice (OfficeEditorService)', () {
    test('1. Rejects non-Word formats, missing files, and unauthenticated requests', () async {
      final xlsx = File('${tempDir.path}${Platform.pathSeparator}sheet.xlsx');
      await xlsx.writeAsBytes([0x50, 0x4B, 0x03, 0x04]);

      await expectLater(
        () => OfficeEditorService.startWordSession(xlsx),
        throwsA(isA<Exception>()),
      );

      final missing = File(
        '${tempDir.path}${Platform.pathSeparator}missing.docx',
      );
      await expectLater(
        () => OfficeEditorService.startWordSession(missing),
        throwsA(isA<Exception>()),
      );

      final docx = File('${tempDir.path}${Platform.pathSeparator}valid.docx');
      await docx.writeAsBytes([0x50, 0x4B, 0x03, 0x04, 1, 2]);
      OfficeEditorService.setTestingOverrides(
        tokenProvider: () async => null,
        baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
      );
      await expectLater(
        () => OfficeEditorService.startWordSession(docx),
        throwsA(isA<Exception>()),
      );
    });

    test('2. Starts authenticated Word session and saves edited bytes back atomically', () async {
      final originalBytes = [0x50, 0x4B, 0x03, 0x04, 0x14, 0x00];
      final editedBytes = [0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x99, 0x88];
      final docx = File(
        '${tempDir.path}${Platform.pathSeparator}contract.docx',
      );
      await docx.writeAsBytes(originalBytes, flush: true);

      String? capturedAuth;
      final mockClient = MockClient((request) async {
        capturedAuth = request.headers['Authorization'];
        if (request.method == 'POST' &&
            request.url.path.endsWith('/office/sessions')) {
          return http.Response(
            jsonEncode({
              'sessionId': 'sess-word-1',
              'fileName': 'contract.docx',
              'sizeBytes': originalBytes.length,
              'version': 1,
              'wopiSrc': 'http://127.0.0.1:5000/wopi/files/sess-word-1',
              'accessToken': 'wopi-tok-1',
              'accessTokenTtl': 9999999999,
              'editorUrl':
                  'http://127.0.0.1:9980/browser/dist/cool.html?WOPISrc=test',
            }),
            201,
          );
        }
        if (request.method == 'GET' &&
            request.url.path.endsWith(
              '/office/sessions/sess-word-1/download',
            )) {
          return http.Response.bytes(editedBytes, 200);
        }
        return http.Response('Not found', 404);
      });

      OfficeEditorService.setTestingOverrides(
        client: mockClient,
        tokenProvider: () async => 'jwt-user-token',
        baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
      );

      final session = await OfficeEditorService.startWordSession(docx);
      expect(session.sessionId, 'sess-word-1');
      expect(capturedAuth, 'Bearer jwt-user-token');

      final docProvider = DocumentProvider();
      final now = DateTime.now();
      final doc = DocumentModel(
        id: 'doc-w1',
        title: 'Contract',
        fileName: 'contract.docx',
        fileExtension: 'docx',
        mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        fileSizeBytes: originalBytes.length,
        storagePath: docx.path,
        createdAt: now,
        updatedAt: now,
      );

      final updated = await OfficeEditorService.saveSessionBackToVault(
        session: session,
        document: doc,
        targetFile: docx,
        docProvider: docProvider,
      );

      expect(updated.fileSizeBytes, editedBytes.length);
      expect(updated.checksumSha256, isNotEmpty);
      expect(docx.readAsBytesSync(), editedBytes);
      expect(docProvider.documents.length, 1);
    });

    test('3. Preserves original file if save-back download fails', () async {
      final originalBytes = [0x50, 0x4B, 0x03, 0x04, 0xAA];
      final docx = File(
        '${tempDir.path}${Platform.pathSeparator}preserve.docx',
      );
      await docx.writeAsBytes(originalBytes, flush: true);

      OfficeEditorService.setTestingOverrides(
        client: MockClient((_) async => http.Response('Server error', 500)),
        tokenProvider: () async => 'jwt-user-token',
        baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
      );

      const session = OfficeEditSession(
        sessionId: 'sess-fail',
        fileName: 'preserve.docx',
        sizeBytes: 5,
        version: 1,
        wopiSrc: 'http://127.0.0.1:5000/wopi/files/sess-fail',
        accessToken: 'tok',
        accessTokenTtl: 9999999999,
        editorUrl: 'http://127.0.0.1:9980/browser/dist/cool.html',
      );
      final now = DateTime.now();
      final doc = DocumentModel(
        id: 'doc-fail',
        title: 'Preserve',
        fileName: 'preserve.docx',
        mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        fileSizeBytes: originalBytes.length,
        storagePath: docx.path,
        createdAt: now,
        updatedAt: now,
      );

      await expectLater(
        () => OfficeEditorService.saveSessionBackToVault(
          session: session,
          document: doc,
          targetFile: docx,
          docProvider: DocumentProvider(),
        ),
        throwsA(isA<Exception>()),
      );
      expect(docx.readAsBytesSync(), originalBytes);
    });
  });

  group('Phase 5B Word Vertical Slice (OfficeEditorScreen)', () {
    testWidgets(
      '4. Displays session ready state and triggers Save back cleanly',
      (tester) async {
        late File docx;
        await tester.runAsync(() async {
          docx = File('${tempDir.path}${Platform.pathSeparator}ui_test.docx');
          await docx.writeAsBytes([0x50, 0x4B, 0x03, 0x04, 1], flush: true);
        });

        final editedBytes = [0x50, 0x4B, 0x03, 0x04, 1, 2, 3];
        OfficeEditorService.setTestingOverrides(
          client: MockClient((req) async {
            if (req.method == 'GET' && req.url.path.endsWith('/download')) {
              return http.Response.bytes(editedBytes, 200);
            }
            return http.Response('{}', 200);
          }),
          tokenProvider: () async => 'jwt-user-token',
          baseUrlProvider: () async => 'http://127.0.0.1:5000/api',
        );

        final docProvider = DocumentProvider();
        final now = DateTime.now();
        final doc = DocumentModel(
          id: 'doc-ui',
          title: 'UI Test Doc',
          fileName: 'ui_test.docx',
          mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          fileSizeBytes: 5,
          storagePath: docx.path,
          createdAt: now,
          updatedAt: now,
        );

        const session = OfficeEditSession(
          sessionId: 'sess-ui',
          fileName: 'ui_test.docx',
          sizeBytes: 5,
          version: 1,
          wopiSrc: 'http://127.0.0.1:5000/wopi/files/sess-ui',
          accessToken: 'tok',
          accessTokenTtl: 9999999999,
          editorUrl: 'http://127.0.0.1:9980/browser/dist/cool.html',
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<DocumentProvider>.value(
            value: docProvider,
            child: MaterialApp(
              home: OfficeEditorScreen(
                document: doc,
                file: docx,
                initialSessionForTesting: session,
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('UI Test Doc'), findsOneWidget);
        expect(find.text('Collabora CODE (Local Dev)'), findsOneWidget);
        expect(find.text('Save'), findsOneWidget);

        await tester.tap(find.text('Save'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        expect(docx.readAsBytesSync(), editedBytes);
      },
    );
  });
}
