import 'dart:typed_data';

import '../../models/pdf_translation_model.dart';

enum TranslationProviderType { cloud, offline }

enum TranslationProgressStage {
  readingPdf,
  extractingText,
  detectingLanguage,
  checkingProvider,
  downloadingModel,
  translatingContent,
  generatingPdf,
  verifyingOutput,
  savingToVault,
}

extension TranslationProgressStageExt on TranslationProgressStage {
  String get message {
    switch (this) {
      case TranslationProgressStage.readingPdf:
        return 'Reading PDF...';
      case TranslationProgressStage.extractingText:
        return 'Extracting text...';
      case TranslationProgressStage.detectingLanguage:
        return 'Detecting language...';
      case TranslationProgressStage.checkingProvider:
        return 'Checking translation provider...';
      case TranslationProgressStage.downloadingModel:
        return 'Downloading offline translation model...';
      case TranslationProgressStage.translatingContent:
        return 'Translating content...';
      case TranslationProgressStage.generatingPdf:
        return 'Generating translated PDF...';
      case TranslationProgressStage.verifyingOutput:
        return 'Verifying translated output...';
      case TranslationProgressStage.savingToVault:
        return 'Saving to Local Vault...';
    }
  }

  double get progress {
    switch (this) {
      case TranslationProgressStage.readingPdf:
        return 0.10;
      case TranslationProgressStage.extractingText:
        return 0.22;
      case TranslationProgressStage.detectingLanguage:
        return 0.32;
      case TranslationProgressStage.checkingProvider:
        return 0.42;
      case TranslationProgressStage.downloadingModel:
        return 0.52;
      case TranslationProgressStage.translatingContent:
        return 0.68;
      case TranslationProgressStage.generatingPdf:
        return 0.82;
      case TranslationProgressStage.verifyingOutput:
        return 0.92;
      case TranslationProgressStage.savingToVault:
        return 0.98;
    }
  }
}

class MissingOfflineModelException implements Exception {
  final SupportedLanguage language;
  final String message;

  const MissingOfflineModelException(this.language, this.message);

  @override
  String toString() => message;
}

class UnsupportedOfflineLanguageException implements Exception {
  final SupportedLanguage language;
  final String message;

  const UnsupportedOfflineLanguageException(this.language, this.message);

  @override
  String toString() => message;
}

class NetworkUnavailableException implements Exception {
  final String message;
  const NetworkUnavailableException([
    this.message =
        'No internet connection is available for online translation.',
  ]);
  @override
  String toString() => message;
}

class ProviderTranslationException implements Exception {
  final String message;
  const ProviderTranslationException(this.message);
  @override
  String toString() => message;
}

abstract class PdfTranslationProvider {
  TranslationProviderType get providerType;
  String get displayName;

  Future<bool> isAvailable();

  bool supportsLanguagePair(SupportedLanguage source, SupportedLanguage target);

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
  });
}
