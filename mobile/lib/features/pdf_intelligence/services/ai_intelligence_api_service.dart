import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/ai_document_history_model.dart';
import '../models/ai_summary_model.dart';
import '../models/markdown_conversion_model.dart';
import '../models/pdf_translation_model.dart';
import 'local_pdf_intelligence_service.dart';

class AiSummarizerApiException implements Exception {
  final PdfFailureDiagnosis diagnosis;

  const AiSummarizerApiException(this.diagnosis);

  @override
  String toString() =>
      '${diagnosis.whatHappened} ${diagnosis.whyItHappened} ${diagnosis.recommendedAction}';
}

class AiIntelligenceApiService {
  @visibleForTesting
  static Future<PdfTranslationResult> Function({
    Uint8List? fileBytes,
    String? fileName,
    String? documentId,
    required String targetLanguage,
    String sourceLanguage,
    required TranslationMode mode,
    List<int>? selectedPages,
    String? selectedText,
  })?
  translateOverride;

  @visibleForTesting
  static Future<AiSummaryResult> Function({
    Uint8List? fileBytes,
    String? fileName,
    String? documentId,
    required SummaryMode mode,
    SummaryLength length,
    String language,
    String? customInstruction,
    String? ocrText,
    List<Map<String, dynamic>>? pageTexts,
    bool allowPartial,
    String? password,
  })?
  summarizeOverride;

  /// Calls the backend AI PDF Summarizer endpoint.
  static Future<AiSummaryResult> summarize({
    Uint8List? fileBytes,
    String? fileName,
    String? documentId,
    required SummaryMode mode,
    SummaryLength length = SummaryLength.detailed,
    String language = 'en',
    String? customInstruction,
    String? ocrText,
    List<Map<String, dynamic>>? pageTexts,
    bool allowPartial = true,
    String? password,
  }) async {
    if (summarizeOverride != null) {
      return summarizeOverride!(
        fileBytes: fileBytes,
        fileName: fileName,
        documentId: documentId,
        mode: mode,
        length: length,
        language: language,
        customInstruction: customInstruction,
        ocrText: ocrText,
        pageTexts: pageTexts,
        allowPartial: allowPartial,
        password: password,
      );
    }

    final fields = <String, String>{
      'mode': mode.apiValue,
      'length': length.apiValue,
      'language': language,
      'allowPartial': allowPartial.toString(),
    };
    if (customInstruction != null && customInstruction.trim().isNotEmpty) {
      fields['customInstruction'] = customInstruction.trim();
    }
    if (documentId != null) {
      fields['documentId'] = documentId;
    }
    if (ocrText != null && ocrText.trim().isNotEmpty) {
      fields['ocrText'] = ocrText.trim();
    }
    if (pageTexts != null && pageTexts.isNotEmpty) {
      fields['pageTexts'] = jsonEncode(pageTexts);
    }
    if (password != null && password.isNotEmpty) {
      fields['password'] = password;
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
      ApiEndpoints.pdfAiSummarize,
      files: files,
      fields: fields,
      requiresAuth: true,
    );

    final data = response['data'] as Map<String, dynamic>;
    return AiSummaryResult.fromJson(data);
  }

  /// Calls the backend PDF Translator endpoint (/api/pdf/ai/translate) with authentication.
  /// Never falls back to fake dictionary replacements; surfaces provider/network/validation errors.
  static Future<PdfTranslationResult> translate({
    Uint8List? fileBytes,
    String? fileName,
    String? documentId,
    required String targetLanguage,
    String sourceLanguage = 'auto',
    required TranslationMode mode,
    List<int>? selectedPages,
    String? selectedText,
  }) async {
    if (!isSupportedLanguage(targetLanguage)) {
      throw Exception(
        'Target language "$targetLanguage" is not supported. '
        'Supported languages: ${kSupportedLanguages.map((l) => l.name).join(", ")}.',
      );
    }

    if (translateOverride != null) {
      final result = await translateOverride!(
        fileBytes: fileBytes,
        fileName: fileName,
        documentId: documentId,
        targetLanguage: targetLanguage,
        sourceLanguage: sourceLanguage,
        mode: mode,
        selectedPages: selectedPages,
        selectedText: selectedText,
      );
      if (result.translatedText.trim().isEmpty) {
        throw Exception('Translation provider returned empty output.');
      }
      return result;
    }

    final fields = <String, String>{
      'targetLanguage': targetLanguage,
      'sourceLanguage': sourceLanguage,
      'mode': mode.apiValue,
    };
    if (documentId != null) {
      fields['documentId'] = documentId;
    }
    if (selectedPages != null && selectedPages.isNotEmpty) {
      fields['selectedPages'] = selectedPages.join(',');
    }
    if (selectedText != null && selectedText.trim().isNotEmpty) {
      fields['selectedText'] = selectedText.trim();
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
      ApiEndpoints.pdfAiTranslate,
      files: files,
      fields: fields,
      requiresAuth: true,
    );

    final data = response['data'] as Map<String, dynamic>?;
    if (data == null) {
      throw Exception('Invalid response from translation server.');
    }

    final result = PdfTranslationResult.fromJson(data);
    if (result.translatedText.trim().isEmpty) {
      throw Exception('Translation server returned empty translated text.');
    }
    return result;
  }

  /// Detects the language of given text or document.
  static Future<SupportedLanguage> detectLanguage({
    String? text,
    Uint8List? fileBytes,
    String? fileName,
  }) async {
    try {
      if (text != null && text.trim().isNotEmpty) {
        final response = await ApiClient.post(
          ApiEndpoints.translationDetectLanguage,
          body: {'text': text.trim()},
          requiresAuth: false,
        );
        final data = response['data'] as Map<String, dynamic>;
        return findLanguageByCode(data['code'] as String? ?? 'en');
      }
    } catch (_) {
      // Local fallback
    }

    if (text != null && text.isNotEmpty) {
      return LocalPdfIntelligenceService.detectLanguage(text);
    }
    return kSupportedLanguages.first;
  }

  /// Calls the backend PDF to Markdown converter endpoint.
  static Future<MarkdownConversionResult> convertToMarkdown({
    Uint8List? fileBytes,
    String? fileName,
    String? documentId,
    bool includePageBreaks = true,
    bool detectTables = true,
  }) async {
    final fields = <String, String>{
      'includePageBreaks': includePageBreaks.toString(),
      'detectTables': detectTables.toString(),
    };
    if (documentId != null) {
      fields['documentId'] = documentId;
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
      ApiEndpoints.pdfAiMarkdown,
      files: files,
      fields: fields,
      requiresAuth: true,
    );

    final data = response['data'] as Map<String, dynamic>;
    return MarkdownConversionResult.fromJson(data);
  }

  /// Retrieves user AI document history.
  static Future<List<AiHistoryEntry>> getHistory({String? type}) async {
    final query = (type != null && type.isNotEmpty && type != 'ALL')
        ? '?type=$type'
        : '';
    final path = '${ApiEndpoints.pdfAiHistory}$query';

    final response = await ApiClient.get(path, requiresAuth: true);

    final list = response['data'] as List<dynamic>? ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .map((e) => AiHistoryEntry.fromJson(e))
        .toList();
  }

  /// Deletes a specific history record.
  static Future<void> deleteHistory(String id) async {
    await ApiClient.delete(
      ApiEndpoints.pdfAiHistoryItem(id),
      requiresAuth: true,
    );
  }

  /// Polls the status of an asynchronous background AI job.
  static Future<Map<String, dynamic>> getJobStatus(String jobId) async {
    final response = await ApiClient.get(
      ApiEndpoints.pdfAiJob(jobId),
      requiresAuth: true,
    );
    return response['data'] as Map<String, dynamic>;
  }

  /// Calls the new /api/ai/pdf/summarize endpoint with pre-extracted pages (or PDF file/docId).
  static Future<AiSummaryResult> summarizeSmart({
    List<ExtractedPdfPage>? pages,
    Uint8List? fileBytes,
    String? fileName,
    String? documentId,
    String? password,
    required SummaryLength length,
    required SummaryType summaryType,
    String? customInstruction,
    String language = 'English',
    bool includeKeyDefinitions = true,
    bool includeImportantQuestions = true,
  }) async {
    try {
      Map<String, dynamic> response;

      if (pages != null && pages.isNotEmpty) {
        response = await ApiClient.post(
          ApiEndpoints.aiPdfSummarize,
          body: {
            'fileName': fileName ?? 'document.pdf',
            'documentId': ?documentId,
            'pages': pages.map((p) => p.toApiJson()).toList(),
            'length': length.apiValue,
            'summaryType': summaryType.apiValue,
            if (customInstruction != null && customInstruction.trim().isNotEmpty)
              'customInstruction': customInstruction.trim(),
            'language': language,
            'includeKeyDefinitions': includeKeyDefinitions,
            'includeImportantQuestions': includeImportantQuestions,
          },
          requiresAuth: true,
          timeout: const Duration(seconds: 120),
        );
      } else {
        final fields = <String, String>{
          'length': length.apiValue,
          'summaryType': summaryType.apiValue,
          'language': language,
          'includeKeyDefinitions': includeKeyDefinitions.toString(),
          'includeImportantQuestions': includeImportantQuestions.toString(),
        };
        if (customInstruction != null && customInstruction.trim().isNotEmpty) {
          fields['customInstruction'] = customInstruction.trim();
        }
        if (documentId != null) {
          fields['documentId'] = documentId;
        }
        if (password != null && password.isNotEmpty) {
          fields['password'] = password;
        }
        final files = <http.MultipartFile>[];
        if (fileBytes != null && fileBytes.isNotEmpty) {
          files.add(
            http.MultipartFile.fromBytes(
              'file',
              fileBytes,
              filename: fileName ?? 'document.pdf',
            ),
          );
        }
        response = await ApiClient.multipartPost(
          ApiEndpoints.aiPdfSummarize,
          files: files,
          fields: fields,
          requiresAuth: true,
        );
      }

      final data = response['data'] as Map<String, dynamic>;
      return AiSummaryResult.fromJson(data);
    } on SocketException {
      throw const AiSummarizerApiException(
        PdfFailureDiagnosis(
          category: PdfFailureCategory.networkError,
          whatHappened: 'Could not reach the Vertex Docs backend.',
          whyItHappened: 'No active internet or server connection.',
          recommendedAction:
              'Your extracted text is preserved. Check your connection and retry.',
        ),
      );
    } catch (e) {
      if (e is AiSummarizerApiException) rethrow;
      final msg = e.toString().replaceFirst('Exception: ', '');
      final lower = msg.toLowerCase();
      if (lower.contains('socket') ||
          lower.contains('connection') ||
          lower.contains('timed out') ||
          lower.contains('network')) {
        throw AiSummarizerApiException(
          PdfFailureDiagnosis(
            category: PdfFailureCategory.networkError,
            whatHappened: 'Network error during AI summarization.',
            whyItHappened: msg,
            recommendedAction:
                'Your extracted text is preserved. Check your network and retry.',
          ),
        );
      }
      throw AiSummarizerApiException(
        PdfFailureDiagnosis(
          category: PdfFailureCategory.aiProviderError,
          whatHappened: 'AI summarization could not be completed.',
          whyItHappened: msg,
          recommendedAction:
              'Your extracted text is preserved. Tap Retry to try again safely.',
        ),
      );
    }
  }

  /// Grounded Q&A ("Ask AI about this document").
  static Future<AskDocumentResult> askAboutDocument({
    required String question,
    String? jobId,
    String? documentTitle,
    List<ExtractedPdfPage>? pages,
  }) async {
    final response = await ApiClient.post(
      ApiEndpoints.aiPdfAsk,
      body: {
        'question': question.trim(),
        'jobId': ?jobId,
        'documentTitle': ?documentTitle,
        if (pages != null && pages.isNotEmpty)
          'pages': pages
              .where((p) => p.text.trim().isNotEmpty)
              .map((p) => {'pageNumber': p.pageNumber, 'text': p.text})
              .toList(),
      },
      requiresAuth: true,
      timeout: const Duration(seconds: 60),
    );
    final data = response['data'] as Map<String, dynamic>;
    return AskDocumentResult.fromJson(data);
  }

  /// Fetches a full summary record from /api/ai/pdf/history/:id.
  static Future<AiSummaryResult> getPdfSummaryHistoryById(String id) async {
    final response = await ApiClient.get(
      ApiEndpoints.aiPdfHistoryItem(id),
      requiresAuth: true,
    );
    final data = response['data'] as Map<String, dynamic>;
    return AiSummaryResult.fromJson(data);
  }

  /// Exports a summary via /api/ai/pdf/export in PDF, DOCX, or TXT format.
  static Future<Uint8List> exportSummaryBytes({
    required String documentTitle,
    required String summaryText,
    List<String>? keyFindings,
    String? conclusion,
    required String format, // 'PDF' | 'DOCX' | 'TXT'
  }) async {
    final response = await ApiClient.postRaw(
      ApiEndpoints.aiPdfExport,
      body: {
        'documentTitle': documentTitle,
        'summaryText': summaryText,
        'keyFindings': ?keyFindings,
        'conclusion': ?conclusion,
        'format': format,
      },
      requiresAuth: true,
    );
    return response;
  }

  /// Calls the coordinate-aware layout-preserving PDF translation endpoint.
  static Future<PdfTranslationResult> translateLayout({
    Uint8List? fileBytes,
    String? fileName,
    String? documentId,
    required String targetLanguage,
    String sourceLanguage = 'auto',
    List<int>? selectedPages,
    bool isRtl = false,
  }) async {
    final fields = <String, String>{
      'targetLanguage': targetLanguage,
      'sourceLanguage': sourceLanguage,
      'isRtl': isRtl.toString(),
    };
    if (documentId != null) {
      fields['documentId'] = documentId;
    }
    if (selectedPages != null && selectedPages.isNotEmpty) {
      fields['selectedPages'] = selectedPages.join(',');
    }

    final files = <http.MultipartFile>[];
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
      ApiEndpoints.aiPdfTranslateLayout,
      files: files,
      fields: fields,
      requiresAuth: true,
    );

    final data = response['data'] as Map<String, dynamic>?;
    if (data == null) {
      throw Exception('Invalid response from layout translation server.');
    }
    return PdfTranslationResult.fromJson(data);
  }
}
