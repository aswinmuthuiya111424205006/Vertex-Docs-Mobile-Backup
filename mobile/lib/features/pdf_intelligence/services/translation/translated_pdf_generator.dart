import 'dart:io';

import '../../../documents/models/document_model.dart';
import '../../models/pdf_translation_model.dart';
import '../local_pdf_intelligence_service.dart';

class TranslatedPdfGenerator {
  static Future<DocumentModel> generateAndSave({
    required PdfTranslationResult result,
    required SupportedLanguage targetLanguage,
    required TranslationMode mode,
  }) async {
    final docModel = await LocalPdfIntelligenceService.exportTextToPdf(
      title: '${result.documentTitle} - ${result.targetLanguage}',
      subtitle:
          'JM Doxs Translation (${result.sourceLanguage} → ${result.targetLanguage}) • ${result.providerUsed}',
      textContent: result.translatedText,
      keyTopics: [result.targetLanguage, mode.label, result.providerUsed],
      isRtl: targetLanguage.isRtl,
    );

    return docModel;
  }

  static Future<bool> verifyTranslatedPdf(DocumentModel docModel) async {
    if (docModel.storagePath == null) return false;
    final file = File(docModel.storagePath!);
    if (!file.existsSync() || file.lengthSync() == 0) return false;

    final extracted = await LocalPdfIntelligenceService.extractFullText(
      file.readAsBytesSync(),
    );
    return extracted.trim().isNotEmpty;
  }
}
