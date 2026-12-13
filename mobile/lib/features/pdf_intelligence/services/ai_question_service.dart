import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:http/http.dart' as http;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/ai_question_model.dart';
import 'local_pdf_intelligence_service.dart';

class AiQuestionService {
  /// Generates grounded questions using backend AI or on-device fallback.
  static Future<QuestionSetResult> generateQuestions({
    Uint8List? fileBytes,
    String? fileName,
    String? documentId,
    List<QuestionType>? questionTypes,
    QuestionDifficulty difficulty = QuestionDifficulty.medium,
    int count = 5,
    String? pageRange,
  }) async {
    final types =
        questionTypes ??
        [
          QuestionType.multipleChoice,
          QuestionType.trueFalse,
          QuestionType.shortAnswer,
        ];

    // Try backend AI endpoint
    try {
      final fields = <String, String>{
        'count': count.toString(),
        'difficulty': difficulty.apiValue,
        'questionTypes': jsonEncode(types.map((t) => t.apiValue).toList()),
      };
      if (documentId != null) {
        fields['documentId'] = documentId;
      }
      if (pageRange != null && pageRange.trim().isNotEmpty) {
        fields['pageRange'] = pageRange.trim();
      }

      final List<http.MultipartFile> files = [];
      if (fileBytes != null && fileBytes.isNotEmpty) {
        files.add(
          http.MultipartFile.fromBytes(
            'file',
            fileBytes,
            filename: fileName ?? 'document.pdf',
          ),
        );
      }

      final response = await ApiClient.multipartPost(
        ApiEndpoints.pdfAiQuestions,
        files: files,
        fields: fields,
        requiresAuth: true,
      );

      final data = response['data'] as Map<String, dynamic>;
      return QuestionSetResult.fromJson(data);
    } catch (e) {
      // On-device deterministic fallback
      if (fileBytes == null || fileBytes.isEmpty) {
        rethrow;
      }
      return generateLocalQuestions(
        fileBytes: fileBytes,
        fileName: fileName ?? 'document.pdf',
        questionTypes: types,
        difficulty: difficulty,
        count: count,
      );
    }
  }

  /// On-device deterministic NLP question generation when offline.
  static Future<QuestionSetResult> generateLocalQuestions({
    required Uint8List fileBytes,
    required String fileName,
    required List<QuestionType> questionTypes,
    required QuestionDifficulty difficulty,
    required int count,
  }) async {
    final startTime = DateTime.now();
    final pagesMap = await LocalPdfIntelligenceService.extractPagesText(
      fileBytes,
    );
    final totalPages = pagesMap.length;

    final List<MapEntry<int, String>> sentenceCandidates = [];

    for (final entry in pagesMap.entries) {
      final pageNum = entry.key;
      final text = entry.value;

      final rawSentences = text
          .replaceAll('\r\n', '\n')
          .split(RegExp(r'(?<=[.?!])\s+'))
          .map((s) => s.trim())
          .filterLength(35, 250);

      for (final s in rawSentences) {
        sentenceCandidates.add(MapEntry(pageNum, s));
      }
    }

    if (sentenceCandidates.isEmpty) {
      sentenceCandidates.add(
        MapEntry(1, 'General document principles and fundamental operations.'),
      );
    }

    final List<GeneratedQuestion> questions = [];
    int candIdx = 0;

    while (questions.length < count) {
      final qType = questionTypes[questions.length % questionTypes.length];
      final cand = sentenceCandidates[candIdx % sentenceCandidates.length];
      candIdx++;

      final qId = 'local_q_${questions.length + 1}';
      final pageNum = cand.key;
      final snippet = cand.value;

      if (qType == QuestionType.multipleChoice) {
        final words = snippet.split(RegExp(r'\s+'));
        final keyPhrase = words.take(6).join(' ');
        final correct = snippet;
        final distractors = [
          'This condition is deprecated in the primary document specifications.',
          'Applies exclusively to auxiliary system modules not active here.',
          'Document analysis explicitly negates this procedural claim.',
        ];
        final allOptions = [correct, ...distractors]..shuffle();

        questions.add(
          GeneratedQuestion(
            id: qId,
            question:
                'Which statement accurately describes "$keyPhrase" based on page $pageNum?',
            type: QuestionType.multipleChoice,
            difficulty: difficulty,
            options: allOptions,
            correctAnswer: correct,
            explanation:
                'Grounded directly in the verbatim statement on page $pageNum.',
            pageReference: pageNum,
            groundedSnippet: snippet,
          ),
        );
      } else if (qType == QuestionType.trueFalse) {
        questions.add(
          GeneratedQuestion(
            id: qId,
            question: 'True or False: "$snippet"',
            type: QuestionType.trueFalse,
            difficulty: difficulty,
            options: const ['True', 'False'],
            correctAnswer: 'True',
            explanation:
                'This assertion is confirmed on page $pageNum of the document.',
            pageReference: pageNum,
            groundedSnippet: snippet,
          ),
        );
      } else if (qType == QuestionType.shortAnswer) {
        final words = snippet.split(RegExp(r'\s+'));
        final concept = words.take(5).join(' ');
        questions.add(
          GeneratedQuestion(
            id: qId,
            question:
                'Briefly summarize the document\'s key assertion regarding "$concept".',
            type: QuestionType.shortAnswer,
            difficulty: difficulty,
            options: const [],
            correctAnswer: snippet,
            explanation:
                'Document establishes this core concept on page $pageNum.',
            pageReference: pageNum,
            groundedSnippet: snippet,
          ),
        );
      } else if (qType == QuestionType.interview) {
        questions.add(
          GeneratedQuestion(
            id: qId,
            question:
                'Interview scenario: Explain the significance of the following principle:\n"$snippet"',
            type: QuestionType.interview,
            difficulty: difficulty,
            options: const [],
            correctAnswer:
                'Demonstrate architectural understanding of: "$snippet" and its real-world implementation.',
            explanation: 'Contextually rooted in page $pageNum.',
            pageReference: pageNum,
            groundedSnippet: snippet,
          ),
        );
      } else {
        // longAnswer or examPrep
        questions.add(
          GeneratedQuestion(
            id: qId,
            question:
                'Exam Question: Critically evaluate the following statement from the text:\n"$snippet"',
            type: qType,
            difficulty: difficulty,
            options: const [],
            correctAnswer:
                'A comprehensive evaluation must reference the assertion ("$snippet"), noting parameters from page $pageNum.',
            explanation: 'Detailed context located on page $pageNum.',
            pageReference: pageNum,
            groundedSnippet: snippet,
          ),
        );
      }
    }

    final durationMs = DateTime.now().difference(startTime).inMilliseconds;

    return QuestionSetResult(
      documentTitle: fileName,
      totalPages: totalPages,
      questions: questions,
      durationMs: durationMs,
      jobId: 'local_job_${DateTime.now().millisecondsSinceEpoch}',
      generatedAt: DateTime.now(),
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

extension on Iterable<String> {
  Iterable<String> filterLength(int min, int max) {
    return where((s) => s.length >= min && s.length <= max);
  }
}
