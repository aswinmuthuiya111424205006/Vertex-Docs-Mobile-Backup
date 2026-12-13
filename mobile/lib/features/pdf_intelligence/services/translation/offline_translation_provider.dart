import 'package:flutter/foundation.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../../models/pdf_translation_model.dart';
import 'translation_model_manager.dart';
import 'translation_provider.dart';

typedef OnDeviceTranslatorRunner = Future<String> Function(
  TranslateLanguage source,
  TranslateLanguage target,
  String text,
);

class OfflineTranslationProvider implements PdfTranslationProvider {
  final TranslationModelManager modelManager;

  OfflineTranslationProvider({TranslationModelManager? modelManager})
    : modelManager = modelManager ?? TranslationModelManager();

  @visibleForTesting
  static OnDeviceTranslatorRunner? translatorRunnerOverride;

  @override
  TranslationProviderType get providerType => TranslationProviderType.offline;

  @override
  String get displayName => 'Offline ML Kit (On-Device)';

  @override
  Future<bool> isAvailable() async => true;

  @override
  bool supportsLanguagePair(
    SupportedLanguage source,
    SupportedLanguage target,
  ) {
    return source.offlineSupported &&
        target.offlineSupported &&
        source.mlKitLanguage != null &&
        target.mlKitLanguage != null;
  }

  Future<void> ensureModelsReady(
    SupportedLanguage source,
    SupportedLanguage target, {
    bool downloadIfMissing = false,
    void Function(String status)? onStatus,
  }) async {
    if (!source.offlineSupported || source.mlKitLanguage == null) {
      throw UnsupportedOfflineLanguageException(
        source,
        '${source.name} is not supported by the offline ML Kit translation engine.',
      );
    }
    if (!target.offlineSupported || target.mlKitLanguage == null) {
      throw UnsupportedOfflineLanguageException(
        target,
        '${target.name} is not supported by the offline ML Kit translation engine. Please use Online mode.',
      );
    }

    for (final lang in [source, target]) {
      final downloaded = await modelManager.isModelDownloaded(lang);
      if (!downloaded) {
        if (!downloadIfMissing) {
          throw MissingOfflineModelException(
            lang,
            'Offline translation model for ${lang.name} (${lang.nativeName}) is not installed. Please download it first.',
          );
        }
        onStatus?.call('Downloading ${lang.name} offline model...');
        final ok = await modelManager.downloadModel(
          lang,
          isWifiRequired: false,
        );
        if (!ok) {
          throw MissingOfflineModelException(
            lang,
            'Failed to download offline model for ${lang.name}. Check your internet connection and storage.',
          );
        }
        final verified = await modelManager.isModelDownloaded(lang);
        if (!verified) {
          throw MissingOfflineModelException(
            lang,
            'Offline model installation verification failed for ${lang.name}.',
          );
        }
      }
    }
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
    final startTime = DateTime.now();

    await ensureModelsReady(
      sourceLanguage,
      targetLanguage,
      downloadIfMissing: false,
    );

    final srcMl = sourceLanguage.mlKitLanguage!;
    final tgtMl = targetLanguage.mlKitLanguage!;

    final textToTranslate =
        (mode == TranslationMode.selectedText &&
            selectedText != null &&
            selectedText.trim().isNotEmpty)
        ? selectedText.trim()
        : extractedText.trim();

    if (textToTranslate.isEmpty) {
      throw const ProviderTranslationException(
        'No text provided for offline translation.',
      );
    }

    // Preserve page markers and paragraph structure while chunking safely
    final paragraphs = textToTranslate.split(RegExp(r'\n{2,}'));
    final translatedParagraphs = <String>[];
    final sideBySide = <SideBySideEntry>[];

    OnDeviceTranslator? nativeTranslator;
    try {
      if (translatorRunnerOverride == null) {
        nativeTranslator = OnDeviceTranslator(
          sourceLanguage: srcMl,
          targetLanguage: tgtMl,
        );
      }

      Future<String> runTranslate(String chunk) async {
        if (translatorRunnerOverride != null) {
          return translatorRunnerOverride!(srcMl, tgtMl, chunk);
        }
        return nativeTranslator!.translateText(chunk);
      }

      for (int i = 0; i < paragraphs.length; i++) {
        final para = paragraphs[i].trim();
        if (para.isEmpty) continue;

        final pageHeaderMatch = RegExp(
          r'^(<!--\s*Page\s+\d+\s*-->|---\s*Page\s+\d+\s*---)\s*',
        ).firstMatch(para);
        final pageHeader = pageHeaderMatch != null
            ? pageHeaderMatch.group(0)!.trim()
            : '';
        final body = pageHeaderMatch != null
            ? para.substring(pageHeaderMatch.end).trim()
            : para;

        if (body.isEmpty) {
          translatedParagraphs.add(pageHeader);
          continue;
        }

        final translatedBody = await _translateChunked(body, runTranslate);
        if (translatedBody.trim().isEmpty) {
          throw const ProviderTranslationException(
            'Offline ML Kit translator returned empty output.',
          );
        }

        final combined = pageHeader.isNotEmpty
            ? '$pageHeader\n$translatedBody'
            : translatedBody;
        translatedParagraphs.add(combined);
        sideBySide.add(
          SideBySideEntry(
            original: para,
            translated: combined,
            pageNumber: pageReferences.isNotEmpty
                ? pageReferences[i % pageReferences.length]
                : 1,
          ),
        );
      }
    } finally {
      await nativeTranslator?.close();
    }

    final translatedText = translatedParagraphs.join('\n\n').trim();
    if (translatedText.isEmpty) {
      throw const ProviderTranslationException(
        'Offline translation produced empty text.',
      );
    }

    final durationMs = DateTime.now().difference(startTime).inMilliseconds;
    return PdfTranslationResult(
      documentTitle: fileName,
      sourceLanguage: sourceLanguage.name,
      targetLanguage: targetLanguage.name,
      mode: mode,
      originalText: textToTranslate,
      translatedText: translatedText,
      sideBySideEntries: sideBySide,
      pageReferences: pageReferences.isNotEmpty ? pageReferences : const [1],
      durationMs: durationMs,
      providerUsed: displayName,
    );
  }

  Future<String> _translateChunked(
    String text,
    Future<String> Function(String) runTranslate,
  ) async {
    const maxChunk = 1500;
    if (text.length <= maxChunk) {
      return runTranslate(text);
    }

    final segments = text.contains('\n') ? text.split('\n') : text.split(' ');
    final separator = text.contains('\n') ? '\n' : ' ';
    final chunks = <String>[];
    var current = '';
    for (final seg in segments) {
      if (current.length + seg.length + 1 > maxChunk && current.isNotEmpty) {
        chunks.add(current);
        current = seg;
      } else {
        current = current.isEmpty ? seg : '$current$separator$seg';
      }
    }
    if (current.isNotEmpty) chunks.add(current);

    final out = <String>[];
    for (final c in chunks) {
      out.add(await runTranslate(c));
    }
    return out.join(separator);
  }
}
