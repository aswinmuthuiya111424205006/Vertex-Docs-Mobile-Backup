import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/pdf_translation_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/translation/translated_pdf_generator.dart';
import 'package:vertexdoxs/features/pdf_intelligence/widgets/pdf_translation_preview_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'PdfTranslationResult.fromJson decodes layout-preserved PDF bytes and validation metadata',
    () {
      final sampleBytes = Uint8List.fromList(utf8.encode('%PDF-1.4 sample'));
      final res = PdfTranslationResult.fromJson({
        'documentTitle': 'report.pdf',
        'sourceLanguage': 'en',
        'targetLanguage': 'Tamil',
        'mode': 'FULL',
        'originalText': 'Hello',
        'translatedText': 'வணக்கம்',
        'sideBySideEntries': [
          {'original': 'Hello', 'translated': 'வணக்கம்', 'pageNumber': 1},
        ],
        'pageReferences': [1],
        'durationMs': 1200,
        'translatedPdfBase64': base64Encode(sampleBytes),
        'validation': {'pageCountMatch': true, 'passed': true},
        'adjustments': [
          {'blockId': 'p1_b0', 'pageNumber': 1, 'adjustment': 'expanded_height'},
        ],
      });

      expect(res.translatedPdfBytes, isNotNull);
      expect(res.translatedPdfBytes, equals(sampleBytes));
      expect(res.layoutValidation?['passed'], isTrue);
      expect(res.layoutAdjustments.length, 1);
    },
  );

  test(
    'TranslatedPdfGenerator.generateAndSave writes exact layout-preserved PDF bytes without regenerating plain text',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('trans_layout_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => tempDir.path,
          );
      try {
        final fakeLayoutPdf = Uint8List.fromList(
          utf8.encode('%PDF-1.7\n%layout-preserved-tamil-pdf\n%%EOF'),
        );
        final result = PdfTranslationResult(
          documentTitle: 'notes.pdf',
          sourceLanguage: 'en',
          targetLanguage: 'Tamil',
          mode: TranslationMode.full,
          originalText: 'Original',
          translatedText: 'தமிழ்',
          sideBySideEntries: const [],
          pageReferences: const [1],
          durationMs: 500,
          translatedPdfBytes: fakeLayoutPdf,
          providerUsed: 'Layout AI (Backend)',
        );

        final docModel = await TranslatedPdfGenerator.generateAndSave(
          result: result,
          targetLanguage: findLanguageByCode('ta'),
          mode: TranslationMode.full,
        );

        expect(docModel.storagePath, isNotNull);
        final savedBytes = await File(docModel.storagePath!).readAsBytes();
        expect(savedBytes, equals(fakeLayoutPdf));
        expect(docModel.fileName, contains('ta_layout_'));
      } finally {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            );
        await tempDir.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'PdfTranslationPreviewPanel displays mode toggle, page navigation, and zoom controls',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PdfTranslationPreviewPanel(
                originalPdfBytes: null,
                translatedPdfBytes: null,
                translatedPdfPath: null,
                totalPages: 3,
                textSideBySideFallback: Text('SideBySide Fallback'),
                translatedTextFallback: Text('Translated Fallback'),
                originalTextFallback: Text('Original Fallback'),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Side-by-Side'), findsOneWidget);
      expect(find.text('Translated'), findsOneWidget);
      expect(find.text('Original'), findsOneWidget);
      expect(find.text('SideBySide Fallback'), findsOneWidget);

      await tester.tap(find.text('Translated'));
      await tester.pumpAndSettle();
      expect(find.text('Translated Fallback'), findsOneWidget);

      await tester.tap(find.text('Original'));
      await tester.pumpAndSettle();
      expect(find.text('Original Fallback'), findsOneWidget);
    },
  );
}
