import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../../../core/storage/local_storage_service.dart';
import '../../../documents/models/document_model.dart';
import '../../models/pdf_translation_model.dart';
import '../local_pdf_intelligence_service.dart';

class TranslatedPdfGenerator {
  static Future<DocumentModel> generateAndSave({
    required PdfTranslationResult result,
    required SupportedLanguage targetLanguage,
    required TranslationMode mode,
  }) async {
    // Prefer the exact layout-preserved PDF bytes rendered by the backend
    if (result.translatedPdfBytes != null &&
        result.translatedPdfBytes!.isNotEmpty) {
      final bytes = result.translatedPdfBytes!;
      final cleanBase = result.documentTitle
          .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_');
      final ts = DateTime.now().millisecondsSinceEpoch;
      final fileName =
          '${cleanBase}_${targetLanguage.code}_layout_$ts.pdf';

      final savedFile = await LocalStorageService.writeBytesToManagedVault(
        targetFileName: fileName,
        bytes: bytes,
      );
      final checksum = sha256.convert(bytes).toString();
      final now = DateTime.now();

      return DocumentModel(
        id: 'trans_${ts}_${checksum.substring(0, 6)}',
        title: '${result.documentTitle} (${targetLanguage.name})',
        fileName: savedFile.file.path.split(Platform.pathSeparator).last,
        mimeType: 'application/pdf',
        fileSizeBytes: bytes.length,
        storagePath: savedFile.file.path,
        checksumSha256: checksum,
        fileExtension: 'pdf',
        syncStatus: SyncStatus.localOnly,
        createdAt: now,
        updatedAt: now,
      );
    }

    // Fallback for offline / selected-text translation without source PDF layout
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
    if (!await file.exists() || await file.length() == 0) return false;

    final bytes = await file.readAsBytes();
    final extracted = await LocalPdfIntelligenceService.extractFullText(bytes);
    return extracted.trim().isNotEmpty;
  }
}
