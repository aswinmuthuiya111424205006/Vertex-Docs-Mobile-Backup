import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/ai_document_history_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/ai_summary_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/markdown_conversion_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/pdf_translation_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/ai_document_history_screen.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/ai_pdf_summarizer_screen.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/pdf_to_markdown_screen.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/pdf_translator_screen.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/local_pdf_intelligence_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late List<int> samplePdfBytes;

  setUpAll(() async {
    // Generate a clean 2-page sample PDF with headings, lists, and tabular data
    final doc = sf.PdfDocument();
    final p1 = doc.pages.add();
    p1.graphics.drawString(
      'Vertex AI Annual Overview\nExecutive Summary of Q4 2026 Operations\n'
      'Item 1: High fidelity PDF rendering\nItem 2: Multi-cloud document sync\n'
      'Revenue | Growth | Status\n\$120M | 45% | Approved\n\$85M | 30% | In-Review',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    final p2 = doc.pages.add();
    p2.graphics.drawString(
      'Conclusion and Roadmap\nAll targets for 2026 achieved with 99.9% uptime.\n'
      'Key recommendation: expand regional language support including Tamil, Hindi, and Spanish.',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );

    samplePdfBytes = await doc.save();
    doc.dispose();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_p6_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );
  });

  tearDown(() async {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Phase 6: Data Models & Serialization Tests', () {
    test('AiSummaryResult serializes and deserializes accurately', () {
      final json = {
        'documentTitle': 'Quarterly Report.pdf',
        'totalPages': 2,
        'summary': 'Revenue grew by 45% in Q4 2026. Operations scaled seamlessly.',
        'keyTopics': ['Revenue', 'Scaling', 'Uptime'],
        'importantFindings': ['99.9% uptime achieved', 'Enterprise pipeline expanded'],
        'conclusion': 'Strong financial and operational close to the fiscal year.',
        'pageReferences': [
          {'page': 1, 'topic': 'Overview'},
          {'page': 2, 'topic': 'Roadmap'},
        ],
        'durationMs': 1240,
        'jobId': 'job-101',
      };

      final model = AiSummaryResult.fromJson(json);
      expect(model.documentTitle, 'Quarterly Report.pdf');
      expect(model.totalPages, 2);
      expect(model.summary, contains('Revenue grew by 45%'));
      expect(model.keyTopics.length, 3);
      expect(model.importantFindings.length, 2);
      expect(model.conclusion, contains('Strong financial'));
      expect(model.pageReferences.length, 2);
      expect(model.pageReferences.first.topic, 'Overview');
      expect(model.durationMs, 1240);
      expect(model.jobId, 'job-101');

      final serialized = model.toJson();
      expect(serialized['documentTitle'], 'Quarterly Report.pdf');
      expect(serialized['totalPages'], 2);
    });

    test('PdfTranslationResult handles side-by-side alignment and Unicode Indian scripts', () {
      final json = {
        'documentTitle': 'Legal Contract.pdf',
        'sourceLanguage': 'English',
        'targetLanguage': 'Tamil',
        'originalText': 'All parties agree to terms.\nConfidentiality must be preserved.',
        'translatedText': 'அனைத்து தரப்பினரும் விதிமுறைகளுக்கு ஒப்புக்கொள்கிறார்கள்.\nஇரகசியத்தன்மை பாதுகாக்கப்பட வேண்டும்.',
        'sideBySideEntries': [
          {
            'original': 'All parties agree to terms.',
            'translated': 'அனைத்து தரப்பினரும் விதிமுறைகளுக்கு ஒப்புக்கொள்கிறார்கள்.',
          },
          {
            'original': 'Confidentiality must be preserved.',
            'translated': 'இரகசியத்தன்மை பாதுகாக்கப்பட வேண்டும்.',
          }
        ],
        'pagesTranslated': 2,
        'mode': 'full',
      };

      final result = PdfTranslationResult.fromJson(json);
      expect(result.sourceLanguage, 'English');
      expect(result.targetLanguage, 'Tamil');
      expect(result.translatedText, contains('அனைத்து தரப்பினரும்'));
      expect(result.sideBySideEntries.length, 2);
      expect(result.sideBySideEntries.first.translated, contains('ஒப்புக்கொள்கிறார்கள்'));

      final serialized = result.toJson();
      expect(serialized['targetLanguage'], 'Tamil');
      expect((serialized['sideBySideEntries'] as List).length, 2);
    });

    test('MarkdownConversionResult validates markdown metrics and table detection', () {
      final json = {
        'documentTitle': 'Specs.pdf',
        'markdown': '# Specs\n\n| Item | Val |\n| --- | --- |\n| RAM | 16GB |',
        'headingCount': 1,
        'tableCount': 1,
        'wordCount': 12,
        'pageCount': 1,
        'unprocessablePages': <int>[],
        'durationMs': 320,
        'jobId': 'conv-101',
      };

      final result = MarkdownConversionResult.fromJson(json);
      expect(result.documentTitle, 'Specs.pdf');
      expect(result.markdown, contains('| RAM | 16GB |'));
      expect(result.headingCount, 1);
      expect(result.tableCount, 1);
      expect(result.wordCount, 12);
      expect(result.pageCount, 1);
      expect(result.unprocessablePages, isEmpty);
      expect(result.durationMs, 320);
      expect(result.jobId, 'conv-101');
    });

    test('AiHistoryEntry parses and isolates operation types', () {
      final jsonSummary = {
        'id': 'hist-1',
        'jobType': 'SUMMARIZATION',
        'status': 'COMPLETED',
        'documentId': 'doc-123',
        'createdAt': '2026-11-07T12:00:00.000Z',
        'metadata': {
          'title': 'AI Summary - Tech Spec.pdf',
          'summary': 'Summary content here...',
          'mode': 'QUICK',
        },
      };

      final entry = AiHistoryEntry.fromJson(jsonSummary);
      expect(entry.id, 'hist-1');
      expect(entry.jobType, 'SUMMARIZATION');
      expect(entry.title, 'AI Summary - Tech Spec.pdf');
      expect(entry.operationLabel, 'Summarizer');
      expect(entry.previewSnippet, contains('Summary content here'));
      expect(entry.createdAt.year, 2026);
    });
  });

  group('Phase 6: Local PDF Intelligence Service Tests', () {
    test('extractPagesText extracts all pages text accurately from PDF bytes', () async {
      final pages = await LocalPdfIntelligenceService.extractPagesText(samplePdfBytes);
      expect(pages.length, 2);
      expect(pages[1], contains('Executive Summary'));
      expect(pages[2], contains('Roadmap'));
    });

    test('convertToMarkdownOnDevice formats headings, bullet lists and page markers', () async {
      final result = await LocalPdfIntelligenceService.convertToMarkdownOnDevice(
        samplePdfBytes,
        'Vertex AI Annual Overview.pdf',
        includePageBreaks: true,
        detectTables: true,
      );

      expect(result.documentTitle, 'Vertex AI Annual Overview.pdf');
      expect(result.pageCount, 2);
      expect(result.markdown, contains('### Page 1'));
      expect(result.markdown, contains('### Page 2'));
      expect(result.markdown, contains('Executive Summary'));
      expect(result.wordCount, greaterThan(10));
    });

    test('saveMarkdownFile writes UTF-8 markdown file to local app storage', () async {
      const content = '# Vertex Docs\n\nAI Translation for Tamil: வணக்கம் தமிழ்நாடு!';
      final file = await LocalPdfIntelligenceService.saveMarkdownFile(content, 'test_tamil_doc');

      expect(file.existsSync(), isTrue);
      expect(file.path.endsWith('.md'), isTrue);
      final readBack = await file.readAsString();
      expect(readBack, contains('வணக்கம் தமிழ்நாடு!'));
    });

    test('exportTextToPdf generates a valid, styled PDF file in Local Vault', () async {
      final docModel = await LocalPdfIntelligenceService.exportTextToPdf(
        title: 'Q4 2026 Intelligence Summary',
        subtitle: 'Automated synthesis by Vertex AI Engine',
        textContent: 'All objectives for Q4 were accomplished with complete compliance.',
        keyTopics: ['Executive', 'Compliance', 'Q4'],
      );

      expect(docModel.title, 'Q4 2026 Intelligence Summary');
      expect(docModel.storagePath, isNotNull);
      final pdfFile = File(docModel.storagePath!);
      expect(pdfFile.existsSync(), isTrue);
      expect(pdfFile.lengthSync(), greaterThan(500));

      // Verify the generated PDF can be parsed back by Syncfusion
      final loadedDoc = sf.PdfDocument(inputBytes: await pdfFile.readAsBytes());
      expect(loadedDoc.pages.count, greaterThanOrEqualTo(1));
      loadedDoc.dispose();
    });
  });

  group('Phase 6: Flutter UI Screen Smoke & Widget Tests', () {
    Widget buildTestHarness(Widget child) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<DocumentProvider>(
            create: (_) => DocumentProvider(),
          ),
        ],
        child: MaterialApp(
          home: child,
        ),
      );
    }

    testWidgets('AiPdfSummarizerScreen renders correctly with controls', (tester) async {
      await tester.pumpWidget(buildTestHarness(const AiPdfSummarizerScreen()));
      await tester.pump();

      expect(find.text('AI PDF Summarizer'), findsOneWidget);
      expect(find.text('Select PDF Document'), findsOneWidget);
      expect(find.text('Summarization Mode'), findsOneWidget);
      expect(find.text('Quick'), findsOneWidget);
      expect(find.text('Detailed'), findsOneWidget);
      expect(find.text('Bullet Points'), findsOneWidget);
      expect(find.text('Executive'), findsOneWidget);
      expect(find.text('Chapter-wise'), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);
      expect(find.text('Generate AI Summary'), findsOneWidget);
    });

    testWidgets('PdfTranslatorScreen renders correctly with language selectors', (tester) async {
      await tester.pumpWidget(buildTestHarness(const PdfTranslatorScreen()));
      await tester.pump();

      expect(find.text('PDF Translator'), findsOneWidget);
      expect(find.text('Select PDF to Translate'), findsOneWidget);
      expect(find.text('Source Language'), findsOneWidget);
      expect(find.text('Auto Detect'), findsOneWidget);
      expect(find.text('Target Language'), findsOneWidget);
      expect(find.text('Translate to Tamil (தமிழ்)'), findsOneWidget);
    });

    testWidgets('PdfToMarkdownScreen renders correctly with markdown switches', (tester) async {
      await tester.pumpWidget(buildTestHarness(const PdfToMarkdownScreen()));
      await tester.pump();

      expect(find.text('PDF to Markdown'), findsOneWidget);
      expect(find.text('Select PDF to Convert'), findsOneWidget);
      expect(find.text('Include Page Break Markers'), findsOneWidget);
      expect(find.text('Detect & Format Tables'), findsOneWidget);
      expect(find.text('Convert PDF to Markdown'), findsOneWidget);
    });

    testWidgets('AiDocumentHistoryScreen renders history tabs and search bar', (tester) async {
      await tester.pumpWidget(buildTestHarness(const AiDocumentHistoryScreen()));
      await tester.pump();

      expect(find.text('AI Document History'), findsOneWidget);
      expect(find.text('All Operations'), findsOneWidget);
      expect(find.text('Summaries'), findsOneWidget);
      expect(find.text('Translations'), findsOneWidget);
      expect(find.text('Markdown'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });
  });
}
