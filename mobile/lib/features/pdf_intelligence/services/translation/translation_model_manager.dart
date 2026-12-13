import 'package:flutter/foundation.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../../models/pdf_translation_model.dart';

/// Manages Google ML Kit on-device translation models (availability, download, deletion).
class TranslationModelManager {
  final OnDeviceTranslatorModelManager? nativeManager;

  TranslationModelManager({this.nativeManager});

  @visibleForTesting
  static Future<bool> Function(String bcpCode)? isModelDownloadedOverride;

  @visibleForTesting
  static Future<bool> Function(String bcpCode, bool isWifiRequired)?
  downloadModelOverride;

  @visibleForTesting
  static Future<bool> Function(String bcpCode)? deleteModelOverride;

  OnDeviceTranslatorModelManager get _manager =>
      nativeManager ?? OnDeviceTranslatorModelManager();

  Future<bool> isModelDownloaded(SupportedLanguage language) async {
    if (!language.offlineSupported || language.mlKitLanguage == null) {
      return false;
    }
    final bcp = language.mlKitLanguage!.bcpCode;
    if (isModelDownloadedOverride != null) {
      return isModelDownloadedOverride!(bcp);
    }
    try {
      return await _manager.isModelDownloaded(bcp);
    } catch (_) {
      return false;
    }
  }

  Future<bool> downloadModel(
    SupportedLanguage language, {
    bool isWifiRequired = false,
  }) async {
    if (!language.offlineSupported || language.mlKitLanguage == null) {
      return false;
    }
    final bcp = language.mlKitLanguage!.bcpCode;
    if (downloadModelOverride != null) {
      return downloadModelOverride!(bcp, isWifiRequired);
    }
    return await _manager.downloadModel(bcp, isWifiRequired: isWifiRequired);
  }

  Future<bool> deleteModel(SupportedLanguage language) async {
    if (!language.offlineSupported || language.mlKitLanguage == null) {
      return false;
    }
    final bcp = language.mlKitLanguage!.bcpCode;
    if (deleteModelOverride != null) {
      return deleteModelOverride!(bcp);
    }
    return await _manager.deleteModel(bcp);
  }

  Future<Map<String, bool>> getAllModelStatuses() async {
    final statuses = <String, bool>{};
    for (final lang in kSupportedLanguages) {
      if (!lang.offlineSupported) {
        statuses[lang.code] = false;
      } else {
        statuses[lang.code] = await isModelDownloaded(lang);
      }
    }
    return statuses;
  }
}
