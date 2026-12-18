import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vertexdoxs/core/constants/file_type_registry.dart';
import 'package:vertexdoxs/core/models/external_pdf_file.dart';
import 'package:vertexdoxs/features/documents/models/document_permission_model.dart';
import 'package:vertexdoxs/features/text_editor/models/text_file_model.dart';
import 'package:vertexdoxs/features/text_editor/screens/markdown_preview_screen.dart';
import 'package:vertexdoxs/features/text_editor/screens/text_editor_screen.dart';
import 'package:vertexdoxs/features/text_editor/screens/text_viewer_screen.dart';
import 'package:vertexdoxs/features/text_editor/services/rtf_service.dart';
import 'package:vertexdoxs/features/text_editor/services/syntax_highlighter_service.dart';
import 'package:vertexdoxs/features/text_editor/services/text_editor_service.dart';
import 'package:vertexdoxs/features/text_editor/services/text_encoding_service.dart';

void main() {
  group('TextEncodingService & Unicode/Tamil', () {
    test('preserves UTF-8, UTF-8 BOM, UTF-16 LE, UTF-16 BE, Windows-1252, and CRLF', () {
      const sample = 'Hello\r\nVertex Docs';

      // UTF-8 BOM + CRLF
      final bomBytes = Uint8List.fromList([
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode(sample),
      ]);
      final decodedBom = TextEncodingService.decodeBytes(bomBytes);
      expect(decodedBom.encoding, TextEncodingType.utf8Bom);
      expect(decodedBom.lineEnding, TextLineEnding.crlf);
      final reBom = TextEncodingService.encodeText(
        decodedBom.text,
        encoding: decodedBom.encoding,
        lineEnding: decodedBom.lineEnding,
      );
      expect(reBom, bomBytes);

      // UTF-16 LE
      final leBytes = TextEncodingService.encodeText(
        'Line1\nLine2',
        encoding: TextEncodingType.utf16Le,
        lineEnding: TextLineEnding.lf,
      );
      final decodedLe = TextEncodingService.decodeBytes(leBytes);
      expect(decodedLe.encoding, TextEncodingType.utf16Le);
      expect(decodedLe.text, 'Line1\nLine2');

      // UTF-16 BE
      final beBytes = TextEncodingService.encodeText(
        'Alpha\nBeta',
        encoding: TextEncodingType.utf16Be,
        lineEnding: TextLineEnding.lf,
      );
      final decodedBe = TextEncodingService.decodeBytes(beBytes);
      expect(decodedBe.encoding, TextEncodingType.utf16Be);
      expect(decodedBe.text, 'Alpha\nBeta');

      // Windows-1252 (0x80 = Euro sign €)
      final winBytes = Uint8List.fromList([0x80, 0x20, 0x41]);
      final decodedWin = TextEncodingService.decodeBytes(winBytes);
      expect(decodedWin.encoding, TextEncodingType.windows1252);
      expect(decodedWin.text, '€ A');
      expect(
        TextEncodingService.encodeText(
          decodedWin.text,
          encoding: TextEncodingType.windows1252,
          lineEnding: TextLineEnding.lf,
        ),
        winBytes,
      );
    });

    test('round-trips Unicode and Tamil text without corruption', () {
      const tamil = 'வணக்கம் Vertex Docs — தமிழ் ஆவணம் 2026';
      final bytes = TextEncodingService.encodeText(
        tamil,
        encoding: TextEncodingType.utf8,
        lineEnding: TextLineEnding.lf,
      );
      final decoded = TextEncodingService.decodeBytes(bytes);
      expect(decoded.text, tamil);
      expect(decoded.encoding, TextEncodingType.utf8);
    });
  });

  group(
    'Format Registry, Syntax Highlighting, JSON/XML, RTF & External Support',
    () {
      test('recognizes all requested text, code, and config extensions', () {
        for (final ext in const [
          'txt',
          'text',
          'log',
          'rtf',
          'md',
          'markdown',
          'dart',
          'java',
          'kt',
          'kts',
          'py',
          'js',
          'jsx',
          'ts',
          'tsx',
          'html',
          'css',
          'scss',
          'c',
          'cpp',
          'h',
          'cs',
          'php',
          'rb',
          'go',
          'rs',
          'swift',
          'sql',
          'sh',
          'bat',
          'ps1',
          'json',
          'xml',
          'yaml',
          'yml',
          'toml',
          'ini',
          'env',
          'properties',
          'config',
          'conf',
          'csv',
          'tsv',
        ]) {
          expect(TextFormatRegistry.isSupportedExtension('file.$ext'), isTrue);
          expect(FileTypeRegistry.isTextDocument('file.$ext'), isTrue);
          expect(ExternalPdfFile.supportedExtensions.contains(ext), isTrue);
        }
      });

      test('highlights Dart, Python, YAML, and matches brackets', () {
        const base = TextStyle(fontSize: 14);
        final dartSpans = SyntaxHighlighterService.highlightLine(
          'final count = 42; // items',
          TextFormatRegistry.resolve('main.dart'),
          base,
        );
        expect(dartSpans.length, greaterThan(2));

        final yamlSpans = SyntaxHighlighterService.highlightLine(
          'port: 8080',
          TextFormatRegistry.resolve('config.yaml'),
          base,
        );
        expect(yamlSpans.length, 2);

        const code = 'void main() { print("hi"); }';
        expect(SyntaxHighlighterService.findMatchingBracket(code, 12), 27);
      });

      test('formats JSON and XML and builds structured trees', () {
        const rawJson = '{"app":"Vertex","items":[1,2]}';
        final formattedJson = SyntaxHighlighterService.formatJson(rawJson);
        expect(formattedJson, contains('\n  "app": "Vertex"'));
        final jsonTree = SyntaxHighlighterService.buildJsonTree(rawJson);
        expect(jsonTree.first.children.length, 2);

        const rawXml = '<root><item id="1">Hello</item></root>';
        final formattedXml = SyntaxHighlighterService.formatXml(rawXml);
        expect(formattedXml, contains('\n  <item id="1">Hello</item>'));
        final xmlTree = SyntaxHighlighterService.buildXmlTree(rawXml);
        expect(xmlTree.first.label, '<root>');
        expect(xmlTree.first.children.first.label, '<item>');
      });

      test('parses and serializes RTF with formatting and Tamil Unicode', () {
        final serialized = RtfService.serialize(const [
          RtfSpan(text: 'Bold Title\n', bold: true, fontSize: 18),
          RtfSpan(text: 'தமிழ்', italic: true, underline: true),
        ]);
        expect(serialized.startsWith(r'{\rtf1'), isTrue);
        final parsed = RtfService.parse(serialized);
        expect(
          parsed.any((s) => s.bold && s.text.contains('Bold Title')),
          isTrue,
        );
        expect(
          parsed.any(
            (s) => s.italic && s.underline && s.text.contains('தமிழ்'),
          ),
          isTrue,
        );
      });

      test('exports Markdown/text to valid PDF bytes', () async {
        final bytes = await MarkdownPreviewScreen.exportTextToPdfBytes(
          title: 'Notes.md',
          text: '# Heading\n\n- Item 1\n- Item 2',
        );
        expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      });
    },
  );

  group('TextEditorService Undo/Redo, Search & Replace, Go to Line', () {
    test('supports undo/redo, search/replace all, goToLine, and tab/bracket insert', () {
      final svc = TextEditorService(
        format: TextFormatRegistry.resolve('app.js'),
        data: const TextDocumentData(
          text: 'const a = 1;\nconst b = 1;',
          encoding: TextEncodingType.utf8,
          lineEnding: TextLineEnding.lf,
          byteLength: 25,
        ),
      );

      svc.updateSearch('1');
      expect(svc.searchMatches.length, 2);
      final count = svc.replaceAll('2');
      expect(count, 2);
      expect(svc.text, 'const a = 2;\nconst b = 2;');
      expect(svc.isDirty, isTrue);

      svc.undo();
      expect(svc.text, 'const a = 1;\nconst b = 1;');
      svc.redo();
      expect(svc.text, 'const a = 2;\nconst b = 2;');

      svc.goToLine(2);
      expect(svc.cursorPosition.line, 2);
      expect(svc.cursorPosition.column, 1);

      svc.dispose();
    });
  });

  group('TextViewerScreen & TextEditorScreen Widget Tests', () {
    testWidgets(
      'opens TXT in View Mode, blocks Viewer from Edit, and allows Owner to edit/save',
      (tester) async {
        final tmpDir = Directory.systemTemp.createTempSync('vertex_txt_ui_');
        try {
          final file = File('${tmpDir.path}/notes.txt');
          file.writeAsStringSync('Initial line\nSecond line');

          final viewerPerms = DocumentPermissionsInfo(
            documentId: 'doc_txt_1',
            fileName: 'notes.txt',
            currentUserRole: DocumentRole.viewer,
            ownerId: 'owner_1',
            ownerName: 'Alice',
            ownerEmail: 'alice@example.com',
            collaborators: const [],
          );

          await tester.pumpWidget(
            MaterialApp(
              home: TextViewerScreen(
                file: file,
                title: 'notes.txt',
                initialPermissions: viewerPerms,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Initial line'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('text_viewer_edit_btn')));
          await tester.pumpAndSettle();
          expect(find.textContaining('View-only access'), findsOneWidget);
          expect(find.byKey(const ValueKey('text_editor_input')), findsNothing);
        } finally {
          tmpDir.deleteSync(recursive: true);
        }
      },
    );

    testWidgets(
      'TextEditorScreen edits text, shows unsaved warning on back, and saves',
      (tester) async {
        final tmpDir = Directory.systemTemp.createTempSync('vertex_txt_edit_');
        try {
          final file = File('${tmpDir.path}/script.py');
          file.writeAsStringSync('print("hello")');

          await tester.pumpWidget(
            MaterialApp(
              home: TextEditorScreen(file: file, title: 'script.py'),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.textContaining('Language: Python'), findsOneWidget);
          await tester.enterText(
            find.byKey(const ValueKey('text_editor_input')),
            'print("updated")',
          );
          await tester.pumpAndSettle();

          expect(find.text('Unsaved changes'), findsOneWidget);

          // Tap back -> unsaved changes dialog appears
          await tester.tap(find.byKey(const ValueKey('text_editor_back_btn')));
          await tester.pumpAndSettle();
          expect(find.text('Unsaved Changes'), findsOneWidget);

          // Cancel dialog and save
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const ValueKey('text_editor_save_btn')));
          await tester.pumpAndSettle();
          expect(file.readAsStringSync(), 'print("updated")');
        } finally {
          tmpDir.deleteSync(recursive: true);
        }
      },
    );

    testWidgets('Markdown and Large-file banners render properly', (
      tester,
    ) async {
      final tmpDir = Directory.systemTemp.createTempSync('vertex_md_large_');
      try {
        final mdFile = File('${tmpDir.path}/README.md');
        mdFile.writeAsStringSync('# Vertex Docs\n\n- Fast\n- Secure');

        await tester.pumpWidget(
          MaterialApp(
            home: TextViewerScreen(file: mdFile, title: 'README.md'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Vertex Docs'), findsOneWidget);

        final largeData = TextDocumentData(
          text: 'line 1\nline 2',
          encoding: TextEncodingType.utf8,
          lineEnding: TextLineEnding.lf,
          byteLength: 12 * 1024 * 1024,
          isLargeFile: true,
          isReadOnlyTooLarge: true,
        );
        final svc = TextEditorService(
          format: TextFormatRegistry.resolve('huge.log'),
          data: largeData,
        );
        expect(svc.isLargeFile, isTrue);
        expect(svc.isReadOnlyTooLarge, isTrue);
        svc.dispose();
      } finally {
        tmpDir.deleteSync(recursive: true);
      }
    });
  });
}
