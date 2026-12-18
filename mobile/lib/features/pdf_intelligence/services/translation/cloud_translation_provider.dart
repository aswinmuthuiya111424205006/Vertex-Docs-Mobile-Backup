import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../../models/pdf_translation_model.dart';
import '../ai_intelligence_api_service.dart';
import 'translation_provider.dart';

class CloudTranslationProvider implements PdfTranslationProvider {
  @visibleForTesting
  static Future<bool> Function()? connectivityCheckOverride;

  @override
  TranslationProviderType get providerType => TranslationProviderType.cloud;

  @override
  String get displayName => 'Cloud AI (Backend)';

  @override
  Future<bool> isAvailable() async {
    if (connectivityCheckOverride != null) {
      return connectivityCheckOverride!();
    }
    try {
      final result = await Connectivity().checkConnectivity();
      return !result.contains(ConnectivityResult.none);
    } catch (_) {
      // In headless test environments without platform channels, allow transport to decide
      return true;
    }
  }

  @override
  bool supportsLanguagePair(
    SupportedLanguage source,
    SupportedLanguage target,
  ) {
    return source.cloudSupported && target.cloudSupported;
  }

  @override
  Future<PdfTranslationResult> translate({
    Uint8List? fileBytes,
    required String fileName,
    String? documentId,
    required String extractedText,
    required List<int> pageReferences,
    required SupportedLanguage sourceLanguage,
    required SupportedLanguage targetLanguage,
    required TranslationMode mode,
    List<int>? selectedPages,
    String? selectedText,
  }) async {
    final online = await isAvailable();
    if (!online) {
      throw const NetworkUnavailableException();
    }

    if (mode != TranslationMode.selectedText &&
        ((fileBytes != null && fileBytes.isNotEmpty) || documentId != null)) {
      try {
        final layoutResult = await AiIntelligenceApiService.translateLayout(
          fileBytes: fileBytes,
          fileName: fileName,
          documentId: documentId,
          targetLanguage: targetLanguage.name,
          sourceLanguage: sourceLanguage.code,
          selectedPages: selectedPages,
          isRtl: targetLanguage.isRtl,
        );
        if (layoutResult.translatedPdfBytes != null &&
            layoutResult.translatedPdfBytes!.isNotEmpty) {
          return layoutResult.copyWith(providerUsed: 'Layout AI (Backend)');
        }
      } catch (_) {
        // Fall through to standard cloud translation if layout endpoint is unavailable
      }
    }

    final result = await AiIntelligenceApiService.translate(
      fileBytes: fileBytes,
      fileName: fileName,
      documentId: documentId,
      targetLanguage: targetLanguage.name,
      sourceLanguage: sourceLanguage.code,
      mode: mode,
      selectedPages: selectedPages,
      selectedText: selectedText ?? extractedText,
    );

    if (result.translatedText.trim().isEmpty) {
      throw const ProviderTranslationException(
        'Cloud translation returned empty text.',
      );
    }

    return result.copyWith(providerUsed: displayName);
  }
}
