import 'dart:typed_data';

import '../../models/pdf_translation_model.dart';
import '../local_pdf_intelligence_service.dart';

class PdfTextExtractionService {
  static Future<PdfExtractionInspection> extract({
    required Uint8List pdfBytes,
    List<int>? selectedPages,
    bool attemptOcrIfEmpty = true,
  }) {
    return LocalPdfIntelligenceService.inspectPdfForTranslation(
      pdfBytes,
      selectedPages: selectedPages,
      attemptOcrIfEmpty: attemptOcrIfEmpty,
    );
  }

  static SupportedLanguage detectLanguage(String text) {
    return LocalPdfIntelligenceService.detectLanguage(text);
  }
}
