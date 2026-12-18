import 'dart:io';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/ai_assistant/services/ai_tool_orchestrator.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/local_pdf_intelligence_service.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/translation/cloud_translation_provider.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/translation/offline_translation_provider.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/translation/translation_model_manager.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/organize_pdf_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf1;
  late File samplePdf2;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      'vertex_user_cache': '{"id":"mock-user-1"}',
    });
    tempDir = await Directory.systemTemp.createTemp('vertex_test_multi_step_');

    // Create Sample PDF 1 with 3 pages of extractable text
    final doc1 = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      final page = doc1.pages.add();
      final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
      page.graphics.drawString(
        'JM Vertex Docs Multi-Step Page $i.\nInvoice Total: \$1,250.00.\nDue date: 2026-12-01.',
        font,
        bounds: const Rect.fromLTWH(20, 20, 400, 100),
      );
    }
    final bytes1 = await doc1.save();
    doc1.dispose();
    samplePdf1 = File('${tempDir.path}/sample_invoice.pdf');
    await samplePdf1.writeAsBytes(bytes1);

    // Create Sample PDF 2 with 2 pages
    final doc2 = sf.PdfDocument();
    for (int i = 1; i <= 2; i++) {
      final page = doc2.pages.add();
      final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12);
      page.graphics.drawString(
        'Attachment Appendix Page $i.\nVerified and approved terms.',
        font,
        bounds: const Rect.fromLTWH(20, 20, 400, 100),
      );
    }
    final bytes2 = await doc2.save();
    doc2.dispose();
    samplePdf2 = File('${tempDir.path}/sample_appendix.pdf');
    await samplePdf2.writeAsBytes(bytes2);
  });

  tearDownAll(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('JM Vertex Docs AI – Intent & Guardrail Verification', () {
    test('General and explanation questions return null (routed to Qwen3)', () {
      expect(AiToolOrchestrator.detectIntent('Hello.'), isNull);
      expect(AiToolOrchestrator.detectIntent('How can you help me?'), isNull);
      expect(AiToolOrchestrator.detectIntent('Explain the PDF compression feature.'), isNull);
      expect(AiToolOrchestrator.detectIntent('What is artificial intelligence?'), isNull);
      expect(AiToolOrchestrator.detectIntent('How do I convert PDF into Word?'), isNull);
      expect(AiToolOrchestrator.detectIntent('What are the benefits of OCR?'), isNull);
      expect(AiToolOrchestrator.detectIntent('Can you explain how merging works?'), isNull);
    });

    test('Tool execution commands are correctly detected and mapped', () {
      final wordIntent = AiToolOrchestrator.detectIntent('Convert this PDF to Word');
      expect(wordIntent, isNotNull);
      expect(wordIntent!.toolId, 'pdf_to_word');
      expect(wordIntent.targetFormat, 'docx');

      final compressIntent = AiToolOrchestrator.detectIntent('Compress this document please');
      expect(compressIntent, isNotNull);
      expect(compressIntent!.toolId, 'pdf_compress');

      final protectIntent = AiToolOrchestrator.detectIntent('Protect with password secret99');
      expect(protectIntent, isNotNull);
      expect(protectIntent!.toolId, 'pdf_protect');
      expect(protectIntent.params['password'], 'secret99');

      final translateIntent = AiToolOrchestrator.detectIntent('Translate this PDF to Tamil');
      expect(translateIntent, isNotNull);
      expect(translateIntent!.toolId, 'pdf_translate');
      expect(translateIntent.params['targetLanguage'], 'ta');

      final ocrIntent = AiToolOrchestrator.detectIntent('Recognize text with OCR');
      expect(ocrIntent, isNotNull);
      expect(ocrIntent!.toolId, 'pdf_ocr');
    });
  });

  group('JM Vertex Docs AI – Multi-Step Automation Workflows', () {
    test('Workflow 1: Merge multiple PDFs then compress the result', () async {
      // Step 1: Merge PDFs
      final mergeRes = await LocalPdfService.mergePdfs(files: [samplePdf1, samplePdf2]);
      expect(mergeRes.document.storagePath, isNotNull);
      final mergedFile = File(mergeRes.document.storagePath!);
      expect(mergedFile.existsSync(), isTrue);

      // Verify merged page count: 3 + 2 = 5 pages
      final mergedDoc = sf.PdfDocument(inputBytes: await mergedFile.readAsBytes());
      expect(mergedDoc.pages.count, 5);
      mergedDoc.dispose();

      // Step 2: Compress the merged output file
      final stages = <String>[];
      final compressRes = await AiToolOrchestrator.executeTool(
        toolId: 'pdf_compress',
        inputFile: mergedFile,
        onStageChange: (s) => stages.add(s),
      );

      expect(compressRes.success, isTrue);
      expect(compressRes.outputFilePath, isNotNull);
      final compressedFile = File(compressRes.outputFilePath!);
      expect(compressedFile.existsSync(), isTrue);
      expect(compressedFile.lengthSync(), greaterThan(0));
      expect(stages.isNotEmpty, isTrue);
    });

    test('Workflow 2: Extract selected pages and save the result', () async {
      // Extract page 2 from samplePdf1
      final extractRes = await OrganizePdfEngine.extractPages(
        file: samplePdf1,
        selectedPages: [OrganizePageItem(originalPageIndex: 1)], // 0-based for page 2
      );

      expect(extractRes.document.storagePath, isNotNull);
      final extractedFile = File(extractRes.document.storagePath!);
      expect(extractedFile.existsSync(), isTrue);

      final extractedDoc = sf.PdfDocument(inputBytes: await extractedFile.readAsBytes());
      expect(extractedDoc.pages.count, 1);
      extractedDoc.dispose();
    });

    test('Workflow 3: OCR / text extraction and summarize content', () async {
      // Step 1: Extract full text via Intelligence Engine
      final bytes = await samplePdf1.readAsBytes();
      final fullText = await LocalPdfIntelligenceService.extractFullText(bytes);
      expect(fullText.contains('Invoice Total'), isTrue);

      // Step 2: Generate executive summary
      final sumStages = <String>[];
      final sumRes = await AiToolOrchestrator.executeTool(
        toolId: 'pdf_summarize',
        inputFile: samplePdf1,
        onStageChange: (s) => sumStages.add(s),
      );

      expect(sumRes.success, isTrue);
      expect(sumRes.outputFilePath, isNotNull);
      final summaryFile = File(sumRes.outputFilePath!);
      expect(summaryFile.existsSync(), isTrue);
      final summaryText = await summaryFile.readAsString();
      expect(summaryText.contains('EXECUTIVE SUMMARY'), isTrue);
    });

    test('Workflow 4: Translate document into Tamil on-device', () async {
      TranslationModelManager.isModelDownloadedOverride = (_) async => true;
      CloudTranslationProvider.connectivityCheckOverride = () async => false;
      OfflineTranslationProvider.translatorRunnerOverride =
          (src, tgt, text) async {
            return 'JM Vertex Docs விலைப்பட்டியல் மொத்தம் \$1,250.00. ஆவணம் சரிபார்க்கப்பட்டது.';
          };
      addTearDown(() {
        TranslationModelManager.isModelDownloadedOverride = null;
        CloudTranslationProvider.connectivityCheckOverride = null;
        OfflineTranslationProvider.translatorRunnerOverride = null;
      });

      final transStages = <String>[];
      final transRes = await AiToolOrchestrator.executeTool(
        toolId: 'pdf_translate',
        inputFile: samplePdf1,
        params: {
          'targetLanguage': 'ta',
          'languageName': 'Tamil',
          'hybridMode': 'offline',
        },
        onStageChange: (s) => transStages.add(s),
      );

      expect(transRes.success, isTrue, reason: transRes.errorMessage);
      expect(transRes.outputFilePath, isNotNull);
      final transFile = File(transRes.outputFilePath!);
      expect(transFile.existsSync(), isTrue);
      final content = await transFile.readAsString();
      expect(content.isNotEmpty, isTrue);
      // Verify Tamil vocabulary translation was produced
      expect(
        content.contains('விலைப்பட்டியல்') ||
            content.contains('ஆவணம்') ||
            content.contains('மொத்தம்'),
        isTrue,
      );
    });

    test('Workflow 4b: Translation fails cleanly when offline models are missing', () async {
      TranslationModelManager.isModelDownloadedOverride = (_) async => false;
      CloudTranslationProvider.connectivityCheckOverride = () async => false;
      addTearDown(() {
        TranslationModelManager.isModelDownloadedOverride = null;
        CloudTranslationProvider.connectivityCheckOverride = null;
      });

      final transRes = await AiToolOrchestrator.executeTool(
        toolId: 'pdf_translate',
        inputFile: samplePdf1,
        params: {
          'targetLanguage': 'ta',
          'languageName': 'Tamil',
          'hybridMode': 'offline',
        },
      );

      expect(transRes.success, isFalse);
      expect(transRes.errorMessage, isNotNull);
      expect(transRes.errorMessage!.toLowerCase(), contains('offline'));
    });

    test('Workflow 5: Invert page order (Reverse Pages)', () async {
      final revStages = <String>[];
      final revRes = await AiToolOrchestrator.executeTool(
        toolId: 'pdf_reverse_pages',
        inputFile: samplePdf1,
        onStageChange: (s) => revStages.add(s),
      );

      expect(revRes.success, isTrue);
      expect(revRes.outputFilePath, isNotNull);
      final revFile = File(revRes.outputFilePath!);
      expect(revFile.existsSync(), isTrue);

      final revDoc = sf.PdfDocument(inputBytes: await revFile.readAsBytes());
      expect(revDoc.pages.count, 3);
      revDoc.dispose();
    });
  });
}
