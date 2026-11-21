import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/pdf_translation_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/pdf_translator_screen.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/local_pdf_intelligence_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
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

  group('On-Device Translation Engine Tests', () {
    test('Translates sample text into Tamil (ta) offline', () async {
      final targetLang = findLanguageByCode('ta');
      final result = await LocalPdfIntelligenceService.translateOnDevice(
        pdfBytes: [],
        fileName: 'test.pdf',
        targetLanguage: targetLang,
        sourceLanguage: 'en',
        mode: TranslationMode.selectedText,
        selectedText: 'JM Doxs provides secure local document storage.',
      );

      expect(result.targetLanguage, equals('Tamil'));
      expect(result.translatedText, contains('ஜேஎம் டாக்ஸ்'));
      expect(result.sideBySideEntries.isNotEmpty, isTrue);
      expect(result.sideBySideEntries.first.translated, contains('ஜேஎம் டாக்ஸ்'));
    });

    test('Translates into Arabic (ar) and supports Simplified Explanation mode', () async {
      final targetLang = findLanguageByCode('ar');
      final result = await LocalPdfIntelligenceService.translateOnDevice(
        pdfBytes: [],
        fileName: 'contract.pdf',
        targetLanguage: targetLang,
        sourceLanguage: 'en',
        mode: TranslationMode.simplified,
        selectedText: 'Terms and conditions are applicable to all users.',
      );

      expect(result.targetLanguage, equals('Arabic'));
      expect(result.translatedText, contains('الشروط والأحكام'));
      expect(result.translatedText, contains('💡 Arabic Summary'));
    });
  });

  group('PDF Export and Local Vault Saving Tests', () {
    test('Generates official JM Doxs PDF document in Local Vault', () async {
      final tempDir = Directory.systemTemp.createTempSync('jm_doxs_trans_test');

      try {
        final doc = await LocalPdfIntelligenceService.exportTextToPdf(
          title: 'Invoice Summary - Tamil',
          subtitle: 'JM Doxs Translation (English → Tamil)',
          textContent: 'விலைப்பட்டியல் மற்றும் ரசீது சுருக்கம்.\nமொத்த தொகை: \$150.00',
          keyTopics: ['Tamil', 'Full PDF'],
        );

        expect(doc.id.isNotEmpty, isTrue);
        expect(doc.title, equals('Invoice Summary - Tamil'));
        expect(doc.storagePath, isNotNull);
        expect(doc.fileSizeBytes, greaterThan(100));

        final file = File(doc.storagePath!);
        expect(file.existsSync(), isTrue);
        expect(file.lengthSync(), equals(doc.fileSizeBytes));
      } finally {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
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
  });
}
