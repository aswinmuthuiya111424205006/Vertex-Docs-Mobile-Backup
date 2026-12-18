import 'dart:convert';
import 'dart:typed_data';

import 'package:google_mlkit_translation/google_mlkit_translation.dart';

enum HybridTranslationMode { automatic, online, offline }

extension HybridTranslationModeExt on HybridTranslationMode {
  String get label {
    switch (this) {
      case HybridTranslationMode.automatic:
        return 'Automatic';
      case HybridTranslationMode.online:
        return 'Online';
      case HybridTranslationMode.offline:
        return 'Offline';
    }
  }

  String get description {
    switch (this) {
      case HybridTranslationMode.automatic:
        return 'Uses Cloud AI when online; falls back to installed ML Kit model offline.';
      case HybridTranslationMode.online:
        return 'Uses Cloud AI translation on the backend (requires internet & sign-in).';
      case HybridTranslationMode.offline:
        return 'Uses on-device ML Kit models without internet after download.';
    }
  }
}

enum TranslationMode {
  full,
  selectedPages,
  selectedText,
  section,
  sideBySide,
  simplified,
}

extension TranslationModeExt on TranslationMode {
  String get label {
    switch (this) {
      case TranslationMode.full:
        return 'Full PDF';
      case TranslationMode.selectedPages:
        return 'Selected Pages';
      case TranslationMode.selectedText:
        return 'Selected Text';
      case TranslationMode.section:
        return 'Section-wise';
      case TranslationMode.sideBySide:
        return 'Side-by-side';
      case TranslationMode.simplified:
        return 'Simplified Explanation';
    }
  }

  String get description {
    switch (this) {
      case TranslationMode.full:
        return 'Translate the entire document while preserving structure';
      case TranslationMode.selectedPages:
        return 'Translate only the designated page numbers';
      case TranslationMode.selectedText:
        return 'Translate an excerpt or highlighted paragraph';
      case TranslationMode.section:
        return 'Translate section by section preserving headings';
      case TranslationMode.sideBySide:
        return 'View original and translated blocks side-by-side';
      case TranslationMode.simplified:
        return 'Translate with vocabulary simplification and explanatory notes';
    }
  }

  String get apiValue {
    switch (this) {
      case TranslationMode.full:
        return 'FULL';
      case TranslationMode.selectedPages:
        return 'SELECTED_PAGES';
      case TranslationMode.selectedText:
        return 'SELECTED_TEXT';
      case TranslationMode.section:
        return 'SECTION';
      case TranslationMode.sideBySide:
        return 'SIDE_BY_SIDE';
      case TranslationMode.simplified:
        return 'SIMPLIFIED';
    }
  }
}

class SupportedLanguage {
  final String code;
  final String name;
  final String nativeName;
  final bool isRtl;
  final bool cloudSupported;
  final bool offlineSupported;

  const SupportedLanguage({
    required this.code,
    required this.name,
    required this.nativeName,
    this.isRtl = false,
    this.cloudSupported = true,
    this.offlineSupported = true,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SupportedLanguage &&
          runtimeType == other.runtimeType &&
          code == other.code;

  @override
  int get hashCode => code.hashCode;

  TranslateLanguage? get mlKitLanguage {
    switch (code.toLowerCase()) {
      case 'en':
        return TranslateLanguage.english;
      case 'ta':
        return TranslateLanguage.tamil;
      case 'hi':
        return TranslateLanguage.hindi;
      case 'te':
        return TranslateLanguage.telugu;
      case 'kn':
        return TranslateLanguage.kannada;
      case 'bn':
        return TranslateLanguage.bengali;
      case 'mr':
        return TranslateLanguage.marathi;
      case 'ar':
        return TranslateLanguage.arabic;
      case 'fr':
        return TranslateLanguage.french;
      case 'gu':
        return TranslateLanguage.gujarati;
      case 'es':
        return TranslateLanguage.spanish;
      case 'de':
        return TranslateLanguage.german;
      case 'zh':
        return TranslateLanguage.chinese;
      case 'ja':
        return TranslateLanguage.japanese;
      default:
        return null;
    }
  }
}

const List<SupportedLanguage> kSupportedLanguages = [
  SupportedLanguage(code: 'en', name: 'English', nativeName: 'English'),
  SupportedLanguage(code: 'ta', name: 'Tamil', nativeName: 'தமிழ்'),
  SupportedLanguage(code: 'hi', name: 'Hindi', nativeName: 'हिन्दी'),
  SupportedLanguage(code: 'te', name: 'Telugu', nativeName: 'తెలుగు'),
  SupportedLanguage(
    code: 'ml',
    name: 'Malayalam',
    nativeName: 'മലയാളം',
    offlineSupported: false, // Not supported by google_mlkit_translation 0.13.1
  ),
  SupportedLanguage(code: 'kn', name: 'Kannada', nativeName: 'ಕನ್ನಡ'),
  SupportedLanguage(code: 'bn', name: 'Bengali', nativeName: 'বাংলা'),
  SupportedLanguage(code: 'mr', name: 'Marathi', nativeName: 'मराठी'),
  SupportedLanguage(
    code: 'ar',
    name: 'Arabic',
    nativeName: 'العربية',
    isRtl: true,
  ),
  SupportedLanguage(code: 'fr', name: 'French', nativeName: 'Français'),
  SupportedLanguage(code: 'gu', name: 'Gujarati', nativeName: 'ગુજરાતી'),
  SupportedLanguage(code: 'es', name: 'Spanish', nativeName: 'Español'),
  SupportedLanguage(code: 'de', name: 'German', nativeName: 'Deutsch'),
  SupportedLanguage(code: 'zh', name: 'Chinese', nativeName: '中文'),
  SupportedLanguage(code: 'ja', name: 'Japanese', nativeName: '日本語'),
];

class TranslationLanguageRegistry {
  static List<SupportedLanguage> get all => kSupportedLanguages;

  static List<SupportedLanguage> forMode(HybridTranslationMode mode) {
    switch (mode) {
      case HybridTranslationMode.online:
        return kSupportedLanguages.where((l) => l.cloudSupported).toList();
      case HybridTranslationMode.offline:
        return kSupportedLanguages.where((l) => l.offlineSupported).toList();
      case HybridTranslationMode.automatic:
        return kSupportedLanguages;
    }
  }
}

SupportedLanguage findLanguageByCode(String code) {
  final clean = code.trim().toLowerCase();
  return kSupportedLanguages.firstWhere(
    (l) => l.code.toLowerCase() == clean,
    orElse: () => kSupportedLanguages.first,
  );
}

SupportedLanguage findLanguageByName(String name) {
  final clean = name.trim().toLowerCase();
  return kSupportedLanguages.firstWhere(
    (l) => l.name.toLowerCase() == clean || l.nativeName.toLowerCase() == clean,
    orElse: () => kSupportedLanguages.first,
  );
}

bool isSupportedLanguage(String nameOrCode) {
  final clean = nameOrCode.trim().toLowerCase();
  if (clean.isEmpty) return false;
  return kSupportedLanguages.any(
    (l) =>
        l.code.toLowerCase() == clean ||
        l.name.toLowerCase() == clean ||
        l.nativeName.toLowerCase() == clean,
  );
}

class SideBySideEntry {
  final String original;
  final String translated;
  final int? pageNumber;

  const SideBySideEntry({
    required this.original,
    required this.translated,
    this.pageNumber,
  });

  factory SideBySideEntry.fromJson(Map<String, dynamic> json) {
    return SideBySideEntry(
      original: json['original'] as String? ?? '',
      translated: json['translated'] as String? ?? '',
      pageNumber: json['pageNumber'] as int?,
    );
  }

  Map<String, dynamic> toJson() => {
    'original': original,
    'translated': translated,
    'pageNumber': pageNumber,
  };
}

class PdfTranslationResult {
  final String documentTitle;
  final String sourceLanguage;
  final String targetLanguage;
  final TranslationMode mode;
  final String originalText;
  final String translatedText;
  final List<SideBySideEntry> sideBySideEntries;
  final List<int> pageReferences;
  final int durationMs;
  final String? jobId;
  final String? outputPdfPath;
  final String providerUsed;
  final Uint8List? translatedPdfBytes;
  final Map<String, dynamic>? layoutValidation;
  final List<Map<String, dynamic>> layoutAdjustments;

  const PdfTranslationResult({
    required this.documentTitle,
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.mode,
    required this.originalText,
    required this.translatedText,
    required this.sideBySideEntries,
    required this.pageReferences,
    required this.durationMs,
    this.jobId,
    this.outputPdfPath,
    this.providerUsed = 'Cloud AI (Backend)',
    this.translatedPdfBytes,
    this.layoutValidation,
    this.layoutAdjustments = const [],
  });

  factory PdfTranslationResult.fromJson(Map<String, dynamic> json) {
    final entriesRaw = json['sideBySideEntries'] as List<dynamic>? ?? [];
    final pagesRaw = json['pageReferences'] as List<dynamic>? ?? [];
    final adjRaw = json['adjustments'] as List<dynamic>? ?? [];
    final pdfB64 = json['translatedPdfBase64'] as String?;
    Uint8List? decodedPdf;
    if (pdfB64 != null && pdfB64.isNotEmpty) {
      try {
        decodedPdf = base64Decode(pdfB64);
      } catch (_) {}
    }

    TranslationMode resolvedMode = TranslationMode.full;
    final modeStr = json['mode'] as String? ?? 'FULL';
    for (final m in TranslationMode.values) {
      if (m.apiValue == modeStr) {
        resolvedMode = m;
        break;
      }
    }

    return PdfTranslationResult(
      documentTitle: json['documentTitle'] as String? ?? 'Untitled Document',
      sourceLanguage: json['sourceLanguage'] as String? ?? 'auto',
      targetLanguage: json['targetLanguage'] as String? ?? 'English',
      mode: resolvedMode,
      originalText: json['originalText'] as String? ?? '',
      translatedText: json['translatedText'] as String? ?? '',
      sideBySideEntries: entriesRaw
          .whereType<Map<String, dynamic>>()
          .map((e) => SideBySideEntry.fromJson(e))
          .toList(),
      pageReferences: pagesRaw
          .map((e) => int.tryParse(e.toString()) ?? 1)
          .toList(),
      durationMs: json['durationMs'] as int? ?? 0,
      jobId: json['jobId'] as String?,
      outputPdfPath: json['outputPdfPath'] as String?,
      providerUsed: json['providerUsed'] as String? ?? 'Cloud AI (Backend)',
      translatedPdfBytes: decodedPdf,
      layoutValidation: json['validation'] as Map<String, dynamic>?,
      layoutAdjustments: adjRaw.whereType<Map<String, dynamic>>().toList(),
    );
  }

  PdfTranslationResult copyWith({
    String? documentTitle,
    String? sourceLanguage,
    String? targetLanguage,
    TranslationMode? mode,
    String? originalText,
    String? translatedText,
    List<SideBySideEntry>? sideBySideEntries,
    List<int>? pageReferences,
    int? durationMs,
    String? jobId,
    String? outputPdfPath,
    String? providerUsed,
    Uint8List? translatedPdfBytes,
    Map<String, dynamic>? layoutValidation,
    List<Map<String, dynamic>>? layoutAdjustments,
  }) {
    return PdfTranslationResult(
      documentTitle: documentTitle ?? this.documentTitle,
      sourceLanguage: sourceLanguage ?? this.sourceLanguage,
      targetLanguage: targetLanguage ?? this.targetLanguage,
      mode: mode ?? this.mode,
      originalText: originalText ?? this.originalText,
      translatedText: translatedText ?? this.translatedText,
      sideBySideEntries: sideBySideEntries ?? this.sideBySideEntries,
      pageReferences: pageReferences ?? this.pageReferences,
      durationMs: durationMs ?? this.durationMs,
      jobId: jobId ?? this.jobId,
      outputPdfPath: outputPdfPath ?? this.outputPdfPath,
      providerUsed: providerUsed ?? this.providerUsed,
      translatedPdfBytes: translatedPdfBytes ?? this.translatedPdfBytes,
      layoutValidation: layoutValidation ?? this.layoutValidation,
      layoutAdjustments: layoutAdjustments ?? this.layoutAdjustments,
    );
  }

  Map<String, dynamic> toJson() => {
    'documentTitle': documentTitle,
    'sourceLanguage': sourceLanguage,
    'targetLanguage': targetLanguage,
    'mode': mode.apiValue,
    'originalText': originalText,
    'translatedText': translatedText,
    'sideBySideEntries': sideBySideEntries.map((e) => e.toJson()).toList(),
    'pageReferences': pageReferences,
    'durationMs': durationMs,
    'jobId': jobId,
    'outputPdfPath': outputPdfPath,
    'providerUsed': providerUsed,
  };
}
