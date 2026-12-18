import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/ai_question_model.dart';
import '../models/ai_summary_model.dart';
import 'pdf_smart_extraction_service.dart';

class AiQuestionService {
  /// Generates verified, source-grounded questions using on-device smart extraction
  /// (with OCR fallback for scanned PDFs) + backend AI quality control.
  /// Never fabricates placeholder distractors on failure.
  static Future<QuestionSetResult> generateQuestions({
    Uint8List? fileBytes,
    String? fileName,
    String? documentId,
    List<ExtractedPdfPage>? preExtractedPages,
    List<QuestionType>? questionTypes,
    QuestionDifficulty difficulty = QuestionDifficulty.medium,
    int count = 5,
    String language = 'English',
    String? topic,
    String? pageRange,
    void Function(String status)? onStatus,
  }) async {
    final types =
        questionTypes ??
        [
          QuestionType.multipleChoice,
          QuestionType.trueFalse,
          QuestionType.shortAnswer,
        ];

    List<ExtractedPdfPage>? pages = preExtractedPages;
    if ((pages == null || pages.isEmpty) &&
        fileBytes != null &&
        fileBytes.isNotEmpty) {
      onStatus?.call('Extracting text & running OCR fallback if needed...');
      final extracted = await PdfSmartExtractionService.extract(
        pdfBytes: fileBytes,
        fileName: fileName ?? 'document.pdf',
      );
      pages = extracted.pages;
    }

    onStatus?.call('Generating & validating grounded AI questions...');
    final response = await ApiClient.post(
      ApiEndpoints.aiPdfQuestions,
      body: {
        'fileName': fileName ?? 'document.pdf',
        'documentId': ?documentId,
        if (pages != null && pages.isNotEmpty)
          'pages': pages.map((p) => p.toApiJson()).toList(),
        'count': count,
        'difficulty': difficulty.apiValue,
        'questionTypes': types.map((t) => t.apiValue).toList(),
        'language': language,
        if (topic != null && topic.trim().isNotEmpty) 'topic': topic.trim(),
        if (pageRange != null && pageRange.trim().isNotEmpty)
          'pageRange': pageRange.trim(),
      },
      requiresAuth: true,
      timeout: const Duration(seconds: 120),
    );

    final data = response['data'] as Map<String, dynamic>;
    return QuestionSetResult.fromJson(data);
  }

  /// Exports selected questions via /api/ai/pdf/questions/export in PDF or DOCX
  /// supporting WITH_EXPLANATIONS, QUESTIONS_ONLY, or ANSWER_KEY_ONLY.
  static Future<Uint8List> exportQuestionsBytes({
    required String documentTitle,
    required List<GeneratedQuestion> questions,
    required String format, // 'PDF' | 'DOCX'
    required QuestionExportVariant variant,
  }) async {
    return ApiClient.postRaw(
      ApiEndpoints.aiPdfQuestionsExport,
      body: {
        'documentTitle': documentTitle,
        'questions': questions.map((q) => q.toJson()).toList(),
        'format': format,
        'variant': variant.apiValue,
      },
      requiresAuth: true,
    );
  }

  /// Exports the generated question set into a beautifully formatted PDF document.
  static Uint8List exportToPdf(QuestionSetResult result) {
    final document = sf.PdfDocument();
    final fontTitle = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      18,
      style: sf.PdfFontStyle.bold,
    );
    final fontSub = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      10,
      style: sf.PdfFontStyle.italic,
    );
    final fontQuestion = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      11,
      style: sf.PdfFontStyle.bold,
    );
    final fontBody = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 10);
    final fontSnippet = sf.PdfStandardFont(
      sf.PdfFontFamily.helvetica,
      9,
      style: sf.PdfFontStyle.italic,
    );

    final titleBrush = sf.PdfSolidBrush(
      sf.PdfColor(79, 70, 229),
    ); // Purple #4F46E5
    final darkBrush = sf.PdfSolidBrush(sf.PdfColor(15, 23, 42));
    final grayBrush = sf.PdfSolidBrush(sf.PdfColor(100, 116, 139));
    final greenBrush = sf.PdfSolidBrush(sf.PdfColor(16, 185, 129));

    sf.PdfPage page = document.pages.add();
    double cursorY = 20;

    // Header Title
    page.graphics.drawString(
      'VERTEX DOCS — AI QUESTION SET',
      fontTitle,
      brush: titleBrush,
      bounds: Rect.fromLTWH(0, cursorY, page.getClientSize().width, 24),
    );
    cursorY += 28;

    page.graphics.drawString(
      'Document: ${result.documentTitle}  •  Questions: ${result.questions.length}  •  Generated: ${result.generatedAt.toLocal().toString().split('.').first}',
      fontSub,
      brush: grayBrush,
      bounds: Rect.fromLTWH(0, cursorY, page.getClientSize().width, 16),
    );
    cursorY += 24;

    // Divider line
    page.graphics.drawLine(
      sf.PdfPen(sf.PdfColor(226, 232, 240), width: 1.5),
      Offset(0, cursorY),
      Offset(page.getClientSize().width, cursorY),
    );
    cursorY += 16;

    for (int i = 0; i < result.questions.length; i++) {
      final q = result.questions[i];

      // Check remaining page space
      if (cursorY > page.getClientSize().height - 140) {
        page = document.pages.add();
        cursorY = 20;
      }

      // Question Number & Badge
      final qHeader =
          'Q${i + 1}. [${q.type.displayName} - ${q.difficulty.displayName} - Page ${q.pageReference}]';
      page.graphics.drawString(
        qHeader,
        fontSub,
        brush: titleBrush,
        bounds: Rect.fromLTWH(0, cursorY, page.getClientSize().width, 14),
      );
      cursorY += 16;

      // Question Text
      final qTextElement = sf.PdfTextElement(
        text: q.question,
        font: fontQuestion,
        brush: darkBrush,
      );
      final qLayoutResult = qTextElement.draw(
        page: page,
        bounds: Rect.fromLTWH(
          0,
          cursorY,
          page.getClientSize().width,
          page.getClientSize().height - cursorY,
        ),
      );
      page = qLayoutResult!.page;
      cursorY = qLayoutResult.bounds.bottom + 8;

      // Options if MCQ or True/False
      if (q.options.isNotEmpty) {
        for (int optIdx = 0; optIdx < q.options.length; optIdx++) {
          final optText =
              '   ${String.fromCharCode(65 + optIdx)}) ${q.options[optIdx]}';
          final optElement = sf.PdfTextElement(
            text: optText,
            font: fontBody,
            brush: darkBrush,
          );
          final optLayout = optElement.draw(
            page: page,
            bounds: Rect.fromLTWH(
              0,
              cursorY,
              page.getClientSize().width,
              page.getClientSize().height - cursorY,
            ),
          );
          page = optLayout!.page;
          cursorY = optLayout.bounds.bottom + 4;
        }
      }

      cursorY += 4;
      // Correct Answer & Explanation
      final ansText =
          'Answer: ${q.correctAnswer}\nExplanation: ${q.explanation}';
      final ansElement = sf.PdfTextElement(
        text: ansText,
        font: fontBody,
        brush: greenBrush,
      );
      final ansLayout = ansElement.draw(
        page: page,
        bounds: Rect.fromLTWH(
          0,
          cursorY,
          page.getClientSize().width,
          page.getClientSize().height - cursorY,
        ),
      );
      page = ansLayout!.page;
      cursorY = ansLayout.bounds.bottom + 6;

      // Grounded Snippet
      if (q.groundedSnippet.isNotEmpty) {
        final snippetText =
            'Grounded Context (Page ${q.pageReference}): "${q.groundedSnippet}"';
        final snipElement = sf.PdfTextElement(
          text: snippetText,
          font: fontSnippet,
          brush: grayBrush,
        );
        final snipLayout = snipElement.draw(
          page: page,
          bounds: Rect.fromLTWH(
            0,
            cursorY,
            page.getClientSize().width,
            page.getClientSize().height - cursorY,
          ),
        );
        page = snipLayout!.page;
        cursorY = snipLayout.bounds.bottom + 14;
      } else {
        cursorY += 10;
      }
    }

    final bytes = document.saveSync();
    document.dispose();
    return Uint8List.fromList(bytes);
  }

  /// Exports the question set as structured plain text.
  static String exportToTxt(QuestionSetResult result) {
    final buffer = StringBuffer();
    buffer.writeln('====================================================');
    buffer.writeln('VERTEX DOCS — AI QUESTION SET');
    buffer.writeln('Document: ${result.documentTitle}');
    buffer.writeln('Questions: ${result.questions.length}');
    buffer.writeln('Generated: ${result.generatedAt.toLocal()}');
    buffer.writeln('====================================================\n');

    for (int i = 0; i < result.questions.length; i++) {
      final q = result.questions[i];
      buffer.writeln(
        'Q${i + 1}. [${q.type.displayName} | ${q.difficulty.displayName} | Page ${q.pageReference}]',
      );
      buffer.writeln(q.question);
      if (q.options.isNotEmpty) {
        for (int optIdx = 0; optIdx < q.options.length; optIdx++) {
          buffer.writeln(
            '   ${String.fromCharCode(65 + optIdx)}) ${q.options[optIdx]}',
          );
        }
      }
      buffer.writeln('\nCorrect Answer: ${q.correctAnswer}');
      buffer.writeln('Explanation: ${q.explanation}');
      if (q.groundedSnippet.isNotEmpty) {
        buffer.writeln(
          'Grounded Quote (p. ${q.pageReference}): "${q.groundedSnippet}"',
        );
      }
      buffer.writeln('----------------------------------------------------\n');
    }

    return buffer.toString();
  }
}
