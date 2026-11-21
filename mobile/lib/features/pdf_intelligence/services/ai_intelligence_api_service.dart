import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/ai_document_history_model.dart';
import '../models/ai_summary_model.dart';
import '../models/markdown_conversion_model.dart';
import '../models/pdf_translation_model.dart';
import 'local_pdf_intelligence_service.dart';

class AiIntelligenceApiService {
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

  /// Calls the backend PDF Translator endpoint with robust fallback to on-device translation.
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

    final targetLangObj = findLanguageByName(targetLanguage);

    // Try backend translation first
    try {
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

      // Try dedicated translation endpoint without strict auth requirement
      final response = await ApiClient.multipartPost(
        ApiEndpoints.translationTranslatePdf,
        files: files,
        fields: fields,
        requiresAuth: false,
      );

      final data = response['data'] as Map<String, dynamic>;
      return PdfTranslationResult.fromJson(data);
    } catch (_) {
      try {
        // Secondary attempt via legacy pdfAiTranslate route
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
          requiresAuth: false,
        );

        final data = response['data'] as Map<String, dynamic>;
        return PdfTranslationResult.fromJson(data);
      } catch (_) {
        // Guaranteed local on-device translation fallback
        if (fileBytes != null && fileBytes.isNotEmpty) {
          return await LocalPdfIntelligenceService.translateOnDevice(
            pdfBytes: fileBytes,
            fileName: fileName ?? 'document.pdf',
            targetLanguage: targetLangObj,
            sourceLanguage: sourceLanguage,
            mode: mode,
            selectedPages: selectedPages,
            selectedText: selectedText,
          );
        }
        rethrow;
      }
    }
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
