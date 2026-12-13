import 'dart:typed_data';

import '../../../documents/models/document_model.dart';
import '../../models/pdf_translation_model.dart';
import 'cloud_translation_provider.dart';
import 'offline_translation_provider.dart';
import 'pdf_text_extraction_service.dart';
import 'translated_pdf_generator.dart';
import 'translation_model_manager.dart';
import 'translation_provider.dart';

class HybridTranslationOutput {
  final PdfTranslationResult result;
  final DocumentModel outputDocument;
  final bool usedOcr;

  const HybridTranslationOutput({
    required this.result,
    required this.outputDocument,
    required this.usedOcr,
  });
}

class PdfTranslationService {
  final CloudTranslationProvider cloudProvider;
  final OfflineTranslationProvider offlineProvider;
  final TranslationModelManager modelManager;

  PdfTranslationService({
    CloudTranslationProvider? cloudProvider,
    OfflineTranslationProvider? offlineProvider,
    TranslationModelManager? modelManager,
  }) : modelManager = modelManager ?? TranslationModelManager(),
       cloudProvider = cloudProvider ?? CloudTranslationProvider(),
       offlineProvider =
           offlineProvider ??
           OfflineTranslationProvider(modelManager: modelManager);

  Future<HybridTranslationOutput> translateDocument({
    Uint8List? fileBytes,
    required String fileName,
    String? documentId,
    required SupportedLanguage targetLanguage,
    HybridTranslationMode hybridMode = HybridTranslationMode.automatic,
    TranslationMode translationMode = TranslationMode.full,
    List<int>? selectedPages,
    String? selectedText,
    bool autoDownloadOfflineModel = false,
    void Function(
      TranslationProgressStage stage,
      String detail,
      double progress,
    )?
    onProgress,
  }) async {
    final overallStart = DateTime.now();

    void emit(TranslationProgressStage stage, [String? detail]) {
      onProgress?.call(stage, detail ?? stage.message, stage.progress);
    }

    // 1. Reading PDF
    emit(TranslationProgressStage.readingPdf);
    if (translationMode != TranslationMode.selectedText &&
        (fileBytes == null || fileBytes.isEmpty) &&
        documentId == null) {
      throw const ProviderTranslationException(
        'Please select a valid PDF document.',
      );
    }

    // 2. Extracting text
    emit(TranslationProgressStage.extractingText);
    String extractedText = '';
    List<int> pageRefs = const [1];
    bool usedOcr = false;
    TranslationMode effectiveMode = translationMode;
    String? effectiveSelectedText =
        translationMode == TranslationMode.selectedText
        ? selectedText?.trim()
        : null;

    if (translationMode == TranslationMode.selectedText) {
      extractedText = (selectedText ?? '').trim();
      if (extractedText.isEmpty) {
        throw const ProviderTranslationException(
          'Please enter text to translate.',
        );
      }
    } else if (fileBytes != null) {
      final inspection = await PdfTextExtractionService.extract(
        pdfBytes: fileBytes,
        selectedPages: selectedPages,
      );
      extractedText = inspection.combinedText;
      pageRefs = inspection.pagesText.keys.toList();
      usedOcr = inspection.usedOcr;
      if (usedOcr) {
        effectiveMode = TranslationMode.selectedText;
        effectiveSelectedText = extractedText;
      }
    }

    // 3. Detecting language
    emit(TranslationProgressStage.detectingLanguage);
    final detectedSource = extractedText.isNotEmpty
        ? PdfTextExtractionService.detectLanguage(extractedText)
        : findLanguageByCode('en');

    // 4. Checking translation provider
    emit(TranslationProgressStage.checkingProvider);
    late PdfTranslationResult translationResult;

    if (hybridMode == HybridTranslationMode.online) {
      emit(
        TranslationProgressStage.translatingContent,
        'Translating via ${cloudProvider.displayName}...',
      );
      translationResult = await cloudProvider.translate(
        fileBytes: fileBytes,
        fileName: fileName,
        documentId: documentId,
        extractedText: extractedText,
        pageReferences: pageRefs,
        sourceLanguage: detectedSource,
        targetLanguage: targetLanguage,
        mode: effectiveMode,
        selectedPages: selectedPages,
        selectedText: effectiveSelectedText,
      );
    } else if (hybridMode == HybridTranslationMode.offline) {
      if (!offlineProvider.supportsLanguagePair(
        detectedSource,
        targetLanguage,
      )) {
        throw UnsupportedOfflineLanguageException(
          targetLanguage,
          '${targetLanguage.name} is not supported for offline ML Kit translation. Switch to Online or Automatic mode.',
        );
      }

      emit(
        TranslationProgressStage.downloadingModel,
        'Checking offline models for ${detectedSource.name} → ${targetLanguage.name}...',
      );
      await offlineProvider.ensureModelsReady(
        detectedSource,
        targetLanguage,
        downloadIfMissing: autoDownloadOfflineModel,
        onStatus: (status) =>
            emit(TranslationProgressStage.downloadingModel, status),
      );

      emit(
        TranslationProgressStage.translatingContent,
        'Translating offline via ${offlineProvider.displayName}...',
      );
      translationResult = await offlineProvider.translate(
        fileBytes: fileBytes,
        fileName: fileName,
        documentId: documentId,
        extractedText: extractedText,
        pageReferences: pageRefs,
        sourceLanguage: detectedSource,
        targetLanguage: targetLanguage,
        mode: effectiveMode,
        selectedPages: selectedPages,
        selectedText: effectiveSelectedText,
      );
    } else {
      // Automatic mode: prefer Cloud when online; fall back to Offline ONLY if supported & model installed
      final hasInternet = await cloudProvider.isAvailable();
      Object? cloudError;

      if (hasInternet) {
        try {
          emit(
            TranslationProgressStage.translatingContent,
            'Translating via ${cloudProvider.displayName}...',
          );
          translationResult = await cloudProvider.translate(
            fileBytes: fileBytes,
            fileName: fileName,
            documentId: documentId,
            extractedText: extractedText,
            pageReferences: pageRefs,
            sourceLanguage: detectedSource,
            targetLanguage: targetLanguage,
            mode: effectiveMode,
            selectedPages: selectedPages,
            selectedText: effectiveSelectedText,
          );
          cloudError = null;
        } catch (e) {
          cloudError = e;
        }
      } else {
        cloudError = const NetworkUnavailableException();
      }

      if (cloudError != null) {
        // Attempt offline fallback only if supported and models are installed
        if (!offlineProvider.supportsLanguagePair(
          detectedSource,
          targetLanguage,
        )) {
          throw ProviderTranslationException(
            'Online translation failed ($cloudError) and ${targetLanguage.name} is not supported offline.',
          );
        }

        final srcReady = await modelManager.isModelDownloaded(detectedSource);
        final tgtReady = await modelManager.isModelDownloaded(targetLanguage);
        if (!srcReady || !tgtReady) {
          final missing = !tgtReady ? targetLanguage : detectedSource;
          throw MissingOfflineModelException(
            missing,
            'Online translation unavailable ($cloudError), and the offline model for ${missing.name} is not installed.',
          );
        }

        emit(
          TranslationProgressStage.translatingContent,
          'Cloud unavailable — translating offline via ${offlineProvider.displayName}...',
        );
        translationResult = await offlineProvider.translate(
          fileBytes: fileBytes,
          fileName: fileName,
          documentId: documentId,
          extractedText: extractedText,
          pageReferences: pageRefs,
          sourceLanguage: detectedSource,
          targetLanguage: targetLanguage,
          mode: effectiveMode,
          selectedPages: selectedPages,
          selectedText: effectiveSelectedText,
        );
      }
    }

    if (translationResult.translatedText.trim().isEmpty) {
      throw const ProviderTranslationException(
        'Translation returned empty output.',
      );
    }

    // 7. Generating PDF
    emit(TranslationProgressStage.generatingPdf);
    final docModel = await TranslatedPdfGenerator.generateAndSave(
      result: translationResult,
      targetLanguage: targetLanguage,
      mode: translationMode,
    );

    // 8. Verifying translated output
    emit(TranslationProgressStage.verifyingOutput);
    final verified = await TranslatedPdfGenerator.verifyTranslatedPdf(docModel);
    if (!verified) {
      throw const ProviderTranslationException(
        'Generated PDF verification failed: output file is missing or unreadable.',
      );
    }

    // 9. Saving to Local Vault
    emit(TranslationProgressStage.savingToVault);
    final totalDurationMs = DateTime.now()
        .difference(overallStart)
        .inMilliseconds;

    return HybridTranslationOutput(
      result: translationResult.copyWith(
        outputPdfPath: docModel.storagePath,
        durationMs: totalDurationMs,
      ),
      outputDocument: docModel,
      usedOcr: usedOcr,
    );
  }
}
