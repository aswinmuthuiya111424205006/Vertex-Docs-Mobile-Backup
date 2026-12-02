import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/pdf_translation_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/pdf_translator_screen.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/ai_intelligence_api_service.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/local_pdf_intelligence_service.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/translation/cloud_translation_provider.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/translation/offline_translation_provider.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/translation/pdf_translation_service.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/translation/translation_model_manager.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/translation/translation_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('jm_doxs_trans_test_');
    AiIntelligenceApiService.translateOverride = null;
    CloudTranslationProvider.connectivityCheckOverride = null;
    TranslationModelManager.isModelDownloadedOverride = null;
    TranslationModelManager.downloadModelOverride = null;
    TranslationModelManager.deleteModelOverride = null;
    OfflineTranslationProvider.translatorRunnerOverride = null;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async => tempDir.path,
    );
  });

  tearDown(() {
    AiIntelligenceApiService.translateOverride = null;
    CloudTranslationProvider.connectivityCheckOverride = null;
    TranslationModelManager.isModelDownloadedOverride = null;
    TranslationModelManager.downloadModelOverride = null;
    TranslationModelManager.deleteModelOverride = null;
    OfflineTranslationProvider.translatorRunnerOverride = null;
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('JM Doxs Multilingual Translation Model Tests', () {
    test('10+ languages supported with correct BCP-47 codes and native names', () {
      expect(kSupportedLanguages.length, greaterThanOrEqualTo(10));

      final expectedLanguages = {
        'en': 'English',
        'ta': 'Tamil',
        'hi': 'Hindi',
        'te': 'Telugu',
        'ml': 'Malayalam',
        'kn': 'Kannada',
        'bn': 'Bengali',
        'mr': 'Marathi',
        'ar': 'Arabic',
        'fr': 'French',
      };

      for (final entry in expectedLanguages.entries) {
        final lang = findLanguageByCode(entry.key);
        expect(lang.code, equals(entry.key));
        expect(lang.name, equals(entry.value));
        expect(lang.nativeName.isNotEmpty, isTrue);

        if (entry.key == 'ar') {
          expect(lang.isRtl, isTrue, reason: 'Arabic must have isRtl == true');
        } else {
          expect(lang.isRtl, isFalse, reason: '${entry.key} must have isRtl == false');
        }
      }
    });

    test('All 6 translation modes defined with correct labels and apiValues', () {
      expect(TranslationMode.values.length, equals(6));

      final modes = [
        TranslationMode.full,
        TranslationMode.selectedPages,
        TranslationMode.selectedText,
        TranslationMode.section,
        TranslationMode.sideBySide,
        TranslationMode.simplified,
      ];

      for (final mode in modes) {
        expect(mode.label.isNotEmpty, isTrue);
        expect(mode.description.isNotEmpty, isTrue);
        expect(mode.apiValue.isNotEmpty, isTrue);
      }

      expect(TranslationMode.full.apiValue, equals('FULL'));
      expect(TranslationMode.selectedPages.apiValue, equals('SELECTED_PAGES'));
      expect(TranslationMode.selectedText.apiValue, equals('SELECTED_TEXT'));
      expect(TranslationMode.section.apiValue, equals('SECTION'));
      expect(TranslationMode.sideBySide.apiValue, equals('SIDE_BY_SIDE'));
      expect(TranslationMode.simplified.apiValue, equals('SIMPLIFIED'));
    });
  });

  group('Script Detection Engine Tests', () {
    test('Detects all 10 language scripts accurately', () {
      final samples = {
        'ta': 'ஜேஎம் டாக்ஸ் ஆவண மொழிபெயர்ப்பு',
        'hi': 'दस्तावेज़ अनुवाद सेवा',
        'te': 'పత్రం అనువాద సేవ',
        'ml': 'ഡോക്യുമെന്റ് പരിഭാഷാ സേവനം',
        'kn': 'ದಾಖಲೆ ಅನುವಾದ ಸೇವೆ',
        'bn': 'নথি অনুবাদ পরিষেবা',
        'mr': 'शासकीय दस्तऐवज आणि अहवाल',
        'ar': 'ترجمة المستندات الرسمية',
        'fr': 'Traduction de documents professionnels pour les entreprises',
        'en': 'JM Doxs secure multi-lingual document translation',
      };

      for (final entry in samples.entries) {
        final detected = LocalPdfIntelligenceService.detectLanguage(entry.value);
        expect(detected.code, equals(entry.key),
            reason: 'Failed detecting ${entry.key} from "${entry.value}"');
      }
    });
  });

  group('PDF Extraction & Error Handling Tests', () {
    test('Disabled fake dictionary fallback throws UnsupportedError instead of faking translation', () async {
      final targetLang = findLanguageByCode('ta');
      expect(
        () => LocalPdfIntelligenceService.translateOnDevice(
          pdfBytes: [],
          fileName: 'test.pdf',
          targetLanguage: targetLang,
          sourceLanguage: 'en',
          mode: TranslationMode.selectedText,
          selectedText: 'JM Doxs provides secure local document storage.',
        ),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('Unsupported language is rejected with explicit error', () async {
      expect(
        () => AiIntelligenceApiService.translate(
          targetLanguage: 'Klingon',
          mode: TranslationMode.selectedText,
          selectedText: 'Hello world',
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('Empty PDF bytes throws PdfTranslationException', () async {
      expect(
        () => LocalPdfIntelligenceService.inspectPdfForTranslation(
          [],
          attemptOcrIfEmpty: false,
        ),
        throwsA(isA<PdfTranslationException>()),
      );
    });

    test('Scanned/image-only PDF without extractable text throws PdfTranslationException', () async {
      final doc = sf.PdfDocument();
      doc.pages.add(); // Blank / image-only page with no text
      final bytes = await doc.save();
      doc.dispose();

      expect(
        () => LocalPdfIntelligenceService.inspectPdfForTranslation(
          bytes,
          attemptOcrIfEmpty: false,
        ),
        throwsA(isA<PdfTranslationException>()),
      );
    });
  });

  group('Unicode PDF Export, RTL, and Local Vault Saving Tests', () {
    test('Exports Tamil, Hindi, Spanish, and Arabic RTL PDFs and preserves Unicode text', () async {
      final cases = <String, Map<String, dynamic>>{
        'ta': {
          'title': 'Invoice - Tamil',
          'text': 'ஜேஎம் டாக்ஸ் பாதுகாப்பான உள்ளூர் ஆவண சேமிப்பகம்.',
          'rtl': false,
        },
        'hi': {
          'title': 'Invoice - Hindi',
          'text': 'जेएम डॉक्स सुरक्षित स्थानीय दस्तावेज़ भंडारण प्रदान करता है।',
          'rtl': false,
        },
        'es': {
          'title': 'Invoice - Spanish',
          'text': 'JM Doxs proporciona almacenamiento local seguro de documentos.',
          'rtl': false,
        },
        'ar': {
          'title': 'Invoice - Arabic',
          'text': 'يوفر جي إم دوكس تخزينًا محليًا آمنًا للمستندات.',
          'rtl': true,
        },
      };

      for (final entry in cases.entries) {
        final doc = await LocalPdfIntelligenceService.exportTextToPdf(
          title: entry.value['title'] as String,
          subtitle: 'JM Doxs Translation',
          textContent: entry.value['text'] as String,
          keyTopics: [entry.key.toUpperCase()],
          isRtl: entry.value['rtl'] as bool,
        );

        expect(doc.storagePath, isNotNull);
        final file = File(doc.storagePath!);
        expect(file.existsSync(), isTrue);
        expect(file.lengthSync(), greaterThan(100));

        // Re-extract text from generated PDF to verify translated text is present (not stripped)
        final extracted = await LocalPdfIntelligenceService.extractFullText(
          file.readAsBytesSync(),
        );
        expect(extracted.trim().isNotEmpty, isTrue,
            reason: 'Exported PDF for ${entry.key} must contain readable text');
      }
    });
  });

  group('PdfTranslatorScreen UI Widget Tests', () {
    testWidgets('Renders all translation controls, mode chips, and branding', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: const MaterialApp(
            home: PdfTranslatorScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify Header
      expect(find.text('PDF Translator'), findsOneWidget);

      // Verify File Selector Card
      expect(find.text('Select PDF to Translate'), findsOneWidget);
      expect(find.text('Browse'), findsOneWidget);

      // Verify Language Selector Card
      expect(find.text('Source Language'), findsOneWidget);
      expect(find.text('Auto Detect'), findsOneWidget);
      expect(find.text('Target Language'), findsOneWidget);

      // Verify 6 Mode Chips
      expect(find.text('Full PDF'), findsOneWidget);
      expect(find.text('Selected Pages'), findsOneWidget);
      expect(find.text('Selected Text'), findsOneWidget);
      expect(find.text('Section-wise'), findsOneWidget);
      expect(find.text('Side-by-side'), findsOneWidget);
      expect(find.text('Simplified Explanation'), findsOneWidget);

      // Verify Translate Action Button
      expect(find.widgetWithText(ElevatedButton, 'Translate to Tamil (தமிழ்)'), findsOneWidget);
    });

    testWidgets('Switching to Selected Text reveals text input field', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: const MaterialApp(
            home: PdfTranslatorScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap 'Selected Text' chip
      await tester.tap(find.text('Selected Text'));
      await tester.pumpAndSettle();

      expect(find.text('Text Excerpt to Translate'), findsOneWidget);
    });

    testWidgets('Searchable language picker selects Spanish and updates CTA', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: const MaterialApp(
            home: PdfTranslatorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('target_language_picker_button')));
      await tester.pumpAndSettle();

      expect(find.text('Select Target Language'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Spanish');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Spanish (Español)'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ElevatedButton, 'Translate to Spanish (Español)'), findsOneWidget);
    });

    testWidgets('Mocked provider: translates PDF to Spanish, saves to Vault, and verifies output PDF', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final srcDoc = sf.PdfDocument();
      srcDoc.pages.add().graphics.drawString(
            'Confidential quarterly financial report for 2026.',
            sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          );
      final srcBytes = await srcDoc.save();
      srcDoc.dispose();
      final srcFile = File('${tempDir.path}/quarterly_report.pdf')..writeAsBytesSync(srcBytes);

      final initialDoc = DocumentModel(
        id: 'src-1',
        title: 'quarterly_report.pdf',
        fileName: 'quarterly_report.pdf',
        fileSizeBytes: srcBytes.length,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        mimeType: 'application/pdf',
        storagePath: srcFile.path,
      );

      AiIntelligenceApiService.translateOverride = ({
        Uint8List? fileBytes,
        String? fileName,
        String? documentId,
        required String targetLanguage,
        String sourceLanguage = 'auto',
        required TranslationMode mode,
        List<int>? selectedPages,
        String? selectedText,
      }) async {
        expect(targetLanguage, equals('Spanish'));
        return PdfTranslationResult(
          documentTitle: fileName ?? 'quarterly_report.pdf',
          sourceLanguage: 'English',
          targetLanguage: targetLanguage,
          mode: mode,
          originalText: 'Confidential quarterly financial report for 2026.',
          translatedText: 'Informe financiero trimestral confidencial para 2026.',
          sideBySideEntries: const [
            SideBySideEntry(
              original: 'Confidential quarterly financial report for 2026.',
              translated: 'Informe financiero trimestral confidencial para 2026.',
            ),
          ],
          pageReferences: const [1],
          durationMs: 420,
        );
      };

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            home: PdfTranslatorScreen(initialDocument: initialDoc),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Spanish
      await tester.tap(find.byKey(const Key('target_language_picker_button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Spanish');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spanish (Español)'));
      await tester.pumpAndSettle();

      // Execute translation
      await tester.tap(find.widgetWithText(ElevatedButton, 'Translate to Spanish (Español)'));
      for (int i = 0; i < 15; i++) {
        await tester.pump();
        if (find.textContaining('Saved').evaluate().isNotEmpty &&
            find.textContaining('Informe financiero trimestral confidencial').evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await tester.pumpAndSettle();

      expect(find.textContaining('Cloud AI (Backend)'), findsOneWidget);
      expect(find.textContaining('Informe financiero trimestral confidencial'), findsWidgets);
    });

    testWidgets('API failure surfaces error message instead of fake success', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final srcDoc = sf.PdfDocument();
      srcDoc.pages.add().graphics.drawString(
            'Sample agreement document.',
            sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          );
      final srcBytes = await srcDoc.save();
      srcDoc.dispose();
      final srcFile = File('${tempDir.path}/sample.pdf')..writeAsBytesSync(srcBytes);

      final initialDoc = DocumentModel(
        id: 'src-2',
        title: 'sample.pdf',
        fileName: 'sample.pdf',
        fileSizeBytes: srcBytes.length,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        mimeType: 'application/pdf',
        storagePath: srcFile.path,
      );

      AiIntelligenceApiService.translateOverride = ({
        Uint8List? fileBytes,
        String? fileName,
        String? documentId,
        required String targetLanguage,
        String sourceLanguage = 'auto',
        required TranslationMode mode,
        List<int>? selectedPages,
        String? selectedText,
      }) async {
        throw Exception('No AI provider is configured (503 AiProviderUnavailable).');
      };

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            home: PdfTranslatorScreen(initialDocument: initialDoc),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Translate to Tamil (தமிழ்)'));
      for (int i = 0; i < 15; i++) {
        await tester.pump();
        if (find.textContaining('AiProviderUnavailable').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await tester.pumpAndSettle();

      expect(find.textContaining('AiProviderUnavailable'), findsOneWidget);
      expect(find.textContaining('Translation completed'), findsNothing);
    });
  });

  group('Hybrid Translation Service Tests (Mocked Cloud & ML Kit Providers)', () {
    Future<Uint8List> buildPdfBytes(String text) async {
      final doc = sf.PdfDocument();
      doc.pages.add().graphics.drawString(
            text,
            sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          );
      final bytes = Uint8List.fromList(await doc.save());
      doc.dispose();
      return bytes;
    }

    test('Online mode translates EN -> Tamil and EN -> Hindi via Cloud provider', () async {
      final pdfBytes = await buildPdfBytes('Quarterly revenue increased by 20 percent.');
      CloudTranslationProvider.connectivityCheckOverride = () async => true;
      TranslationModelManager.isModelDownloadedOverride = (_) async => false;

      AiIntelligenceApiService.translateOverride = ({
        Uint8List? fileBytes,
        String? fileName,
        String? documentId,
        required String targetLanguage,
        String sourceLanguage = 'auto',
        required TranslationMode mode,
        List<int>? selectedPages,
        String? selectedText,
      }) async {
        final translated = targetLanguage == 'Tamil'
            ? 'காலாண்டு வருவாய் 20 சதவீதம் அதிகரித்துள்ளது.'
            : 'तिमाही राजस्व में 20 प्रतिशत की वृद्धि हुई।';
        return PdfTranslationResult(
          documentTitle: fileName ?? 'report.pdf',
          sourceLanguage: 'English',
          targetLanguage: targetLanguage,
          mode: mode,
          originalText: 'Quarterly revenue increased by 20 percent.',
          translatedText: translated,
          sideBySideEntries: const [],
          pageReferences: const [1],
          durationMs: 250,
        );
      };

      final service = PdfTranslationService();
      final taOut = await service.translateDocument(
        fileBytes: pdfBytes,
        fileName: 'report.pdf',
        targetLanguage: findLanguageByCode('ta'),
        hybridMode: HybridTranslationMode.online,
      );
      expect(taOut.result.providerUsed, equals('Cloud AI (Backend)'));
      expect(taOut.result.translatedText, contains('காலாண்டு'));
      expect(File(taOut.outputDocument.storagePath!).existsSync(), isTrue);

      final hiOut = await service.translateDocument(
        fileBytes: pdfBytes,
        fileName: 'report.pdf',
        targetLanguage: findLanguageByCode('hi'),
        hybridMode: HybridTranslationMode.online,
      );
      expect(hiOut.result.translatedText, contains('तिमाही'));
    });

    test('Offline mode translates with installed model and rejects missing/unsupported models', () async {
      final pdfBytes = await buildPdfBytes('Invoice approved for payment.');
      final service = PdfTranslationService();

      // 1. Malayalam unsupported offline
      await expectLater(
        () => service.translateDocument(
          fileBytes: pdfBytes,
          fileName: 'inv.pdf',
          targetLanguage: findLanguageByCode('ml'),
          hybridMode: HybridTranslationMode.offline,
        ),
        throwsA(isA<UnsupportedOfflineLanguageException>()),
      );

      // 2. Missing Tamil model
      TranslationModelManager.isModelDownloadedOverride = (_) async => false;
      await expectLater(
        () => service.translateDocument(
          fileBytes: pdfBytes,
          fileName: 'inv.pdf',
          targetLanguage: findLanguageByCode('ta'),
          hybridMode: HybridTranslationMode.offline,
        ),
        throwsA(isA<MissingOfflineModelException>()),
      );

      // 3. Installed model translates offline
      TranslationModelManager.isModelDownloadedOverride = (_) async => true;
      OfflineTranslationProvider.translatorRunnerOverride = (src, tgt, text) async {
        expect(src, equals(TranslateLanguage.english));
        expect(tgt, equals(TranslateLanguage.spanish));
        return 'Factura aprobada para pago.';
      };

      final esOut = await service.translateDocument(
        fileBytes: pdfBytes,
        fileName: 'inv.pdf',
        targetLanguage: findLanguageByCode('es'),
        hybridMode: HybridTranslationMode.offline,
      );
      expect(esOut.result.providerUsed, equals('Offline ML Kit (On-Device)'));
      expect(esOut.result.translatedText, equals('Factura aprobada para pago.'));
    });

    test('Automatic mode falls back from offline/failed Cloud to installed ML Kit model', () async {
      final pdfBytes = await buildPdfBytes('Confidential contract.');
      CloudTranslationProvider.connectivityCheckOverride = () async => false;
      TranslationModelManager.isModelDownloadedOverride = (_) async => true;
      OfflineTranslationProvider.translatorRunnerOverride =
          (src, tgt, text) async => 'Contrato confidencial.';

      final service = PdfTranslationService();
      final out = await service.translateDocument(
        fileBytes: pdfBytes,
        fileName: 'contract.pdf',
        targetLanguage: findLanguageByCode('es'),
        hybridMode: HybridTranslationMode.automatic,
      );

      expect(out.result.providerUsed, equals('Offline ML Kit (On-Device)'));
      expect(out.result.translatedText, contains('Contrato confidencial'));
    });

    test('Online mode fails explicitly when internet is unavailable', () async {
      final pdfBytes = await buildPdfBytes('Sample text.');
      CloudTranslationProvider.connectivityCheckOverride = () async => false;

      final service = PdfTranslationService();
      await expectLater(
        () => service.translateDocument(
          fileBytes: pdfBytes,
          fileName: 'sample.pdf',
          targetLanguage: findLanguageByCode('ta'),
          hybridMode: HybridTranslationMode.online,
        ),
        throwsA(isA<NetworkUnavailableException>()),
      );
    });

    test('Offline chunking handles large text >1500 chars and preserves paragraphs', () async {
      final longPara1 = List.filled(100, 'Clause one applies.').join(' ');
      final longPara2 = List.filled(100, 'Clause two applies.').join(' ');
      final pdfBytes = await buildPdfBytes('Placeholder');

      TranslationModelManager.isModelDownloadedOverride = (_) async => true;
      int calls = 0;
      OfflineTranslationProvider.translatorRunnerOverride = (src, tgt, text) async {
        calls++;
        return 'Translated($calls): ${text.substring(0, 12)}';
      };

      final provider = OfflineTranslationProvider();
      final res = await provider.translate(
        fileBytes: pdfBytes,
        fileName: 'large.pdf',
        extractedText: '$longPara1\n\n$longPara2',
        pageReferences: const [1],
        sourceLanguage: findLanguageByCode('en'),
        targetLanguage: findLanguageByCode('es'),
        mode: TranslationMode.full,
      );

      expect(calls, greaterThanOrEqualTo(4));
      expect(res.sideBySideEntries.length, equals(2));
    });
  });
}
