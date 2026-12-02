import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/ai_document_history_model.dart';
import '../models/ai_summary_model.dart';
import '../models/markdown_conversion_model.dart';
import '../models/pdf_translation_model.dart';
import 'local_pdf_intelligence_service.dart';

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
  })? translateOverride;
  /// Calls the backend AI PDF Summarizer endpoint.
  static Future<AiSummaryResult> summarize({
    Uint8List? fileBytes,
    String? fileName,
    String? documentId,
    required SummaryMode mode,
    String? customInstruction,
  }) async {
    final fields = <String, String>{
      'mode': mode.apiValue,
    };
    if (customInstruction != null && customInstruction.trim().isNotEmpty) {
      fields['customInstruction'] = customInstruction.trim();
    }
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

    final response = await ApiClient.get(
      path,
      requiresAuth: true,
    );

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
}
