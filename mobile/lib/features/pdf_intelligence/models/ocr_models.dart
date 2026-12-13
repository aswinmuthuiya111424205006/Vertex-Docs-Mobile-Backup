import '../../documents/models/document_model.dart';

enum OcrMode {
  standard, // Free: printed text, normal scans, fast processing
  advanced, // Pro: deskew, contrast enhancement, layout/table recognition, handwriting
}

enum DocumentQuality { high, medium, low }

enum OcrStage {
  validatingPdf,
  analyzingDocument,
  detectingLanguages,
  preparingPages,
  enhancingImages,
  recognizingText,
  organizingExtractedText,
  generatingOutput,
  validatingSearchablePdf,
  completed,
}

extension OcrStageExtension on OcrStage {
  String get displayTitle {
    switch (this) {
      case OcrStage.validatingPdf:
        return 'Validating PDF integrity...';
      case OcrStage.analyzingDocument:
        return 'Analyzing page structures & scan quality...';
      case OcrStage.detectingLanguages:
        return 'Automatically detecting document languages...';
      case OcrStage.preparingPages:
        return 'Rasterizing & preparing high-res pages...';
      case OcrStage.enhancingImages:
        return 'Applying image enhancements & deskewing...';
      case OcrStage.recognizingText:
        return 'Recognizing text & character boundaries...';
      case OcrStage.organizingExtractedText:
        return 'Organizing layout & reading order...';
      case OcrStage.generatingOutput:
        return 'Synthesizing searchable PDF & text layers...';
      case OcrStage.validatingSearchablePdf:
        return 'Validating searchable PDF output...';
      case OcrStage.completed:
        return 'OCR Completed Successfully';
    }
  }
}

class OcrLanguage {
  final String
  code; // e.g. 'eng', 'tam', 'hin', 'spa', 'fra', 'deu', 'tel', 'mal'
  final String name; // English
  final String nativeName; // தமிழ், हिन्दी, etc.
  final String script; // latin, devanagari, tamil, etc.
  final bool isSupportedOffline;

  const OcrLanguage({
    required this.code,
    required this.name,
    required this.nativeName,
    required this.script,
    this.isSupportedOffline = true,
  });

  static const OcrLanguage english = OcrLanguage(
    code: 'eng',
    name: 'English',
    nativeName: 'English',
    script: 'latin',
  );

  static const OcrLanguage tamil = OcrLanguage(
    code: 'tam',
    name: 'Tamil',
    nativeName: 'தமிழ்',
    script: 'tamil',
  );

  static const OcrLanguage hindi = OcrLanguage(
    code: 'hin',
    name: 'Hindi',
    nativeName: 'हिन्दी',
    script: 'devanagari',
  );

  static const OcrLanguage telugu = OcrLanguage(
    code: 'tel',
    name: 'Telugu',
    nativeName: 'తెలుగు',
    script: 'telugu',
  );

  static const OcrLanguage malayalam = OcrLanguage(
    code: 'mal',
    name: 'Malayalam',
    nativeName: 'മലയാളം',
    script: 'malayalam',
  );

  static const OcrLanguage spanish = OcrLanguage(
    code: 'spa',
    name: 'Spanish',
    nativeName: 'Español',
    script: 'latin',
  );

  static const OcrLanguage french = OcrLanguage(
    code: 'fra',
    name: 'French',
    nativeName: 'Français',
    script: 'latin',
  );

  static const OcrLanguage german = OcrLanguage(
    code: 'deu',
    name: 'German',
    nativeName: 'Deutsch',
    script: 'latin',
  );

  static const List<OcrLanguage> allSupported = [
    english,
    tamil,
    hindi,
    telugu,
    malayalam,
    spanish,
    french,
    german,
  ];

  static OcrLanguage fromCode(String code) {
    final clean = code.toLowerCase().trim();
    return allSupported.firstWhere(
      (l) =>
          l.code == clean ||
          l.code.startsWith(clean) ||
          clean.startsWith(l.code),
      orElse: () => english,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OcrLanguage &&
          runtimeType == other.runtimeType &&
          code == other.code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => '$name ($nativeName)';
}

class LanguageDetectionResult {
  final List<OcrLanguage> detectedLanguages;
  final double confidence; // 0.0 to 1.0
  final bool isMixedLanguage;
  final String detectedSample;
  final String message;
  final bool isLowConfidence;

  const LanguageDetectionResult({
    required this.detectedLanguages,
    required this.confidence,
    required this.isMixedLanguage,
    required this.detectedSample,
    required this.message,
    this.isLowConfidence = false,
  });

  String get summaryLabel {
    if (detectedLanguages.isEmpty) return 'English (Default Fallback)';
    return detectedLanguages.map((l) => l.name).join(' + ');
  }
}

class DocumentAnalysisResult {
  final int totalPages;
  final List<int> scannedPages; // 1-indexed
  final List<int> digitalPages; // 1-indexed
  final Map<int, int> rotatedPages; // pageNum -> rotation degrees
  final List<int> lowQualityPages;
  final List<int> tablePages;
  final DocumentQuality estimatedQuality;
  final List<String> recommendations;
  final bool isMixedPdf;

  const DocumentAnalysisResult({
    required this.totalPages,
    required this.scannedPages,
    required this.digitalPages,
    required this.rotatedPages,
    required this.lowQualityPages,
    required this.tablePages,
    required this.estimatedQuality,
    required this.recommendations,
    required this.isMixedPdf,
  });

  bool get hasScannedPages => scannedPages.isNotEmpty;
  bool get hasRotatedPages => rotatedPages.isNotEmpty;
  bool get hasTables => tablePages.isNotEmpty;
}

class OcrWordBox {
  final String text;
  final double left;
  final double top;
  final double width;
  final double height;
  final double confidence;

  const OcrWordBox({
    required this.text,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    this.confidence = 1.0,
  });
}

class OcrPageOutput {
  final int pageNumber;
  final String text;
  final List<OcrWordBox> words;
  final double confidence;
  final bool isScanned;
  final String detectedLanguage;
  final bool hasTables;
  final List<List<String>>? extractedTable;

  const OcrPageOutput({
    required this.pageNumber,
    required this.text,
    required this.words,
    required this.confidence,
    required this.isScanned,
    required this.detectedLanguage,
    this.hasTables = false,
    this.extractedTable,
  });

  int get wordCount => words.isNotEmpty
      ? words.length
      : text.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).length;
}

class OcrAdvancedOptions {
  final bool autoRotate;
  final bool imageEnhancement;
  final bool noiseRemoval;
  final bool contrastImprovement;
  final bool deskew;
  final bool preserveLayout;
  final bool tableDetection;
  final bool readingOrderDetection;
  final String? pageRange; // e.g. "1-5, 8"
  final int dpi; // e.g. 150 (standard) or 300 (advanced)

  const OcrAdvancedOptions({
    this.autoRotate = true,
    this.imageEnhancement = true,
    this.noiseRemoval = true,
    this.contrastImprovement = true,
    this.deskew = true,
    this.preserveLayout = true,
    this.tableDetection = true,
    this.readingOrderDetection = true,
    this.pageRange,
    this.dpi = 200,
  });

  static const OcrAdvancedOptions standardDefault = OcrAdvancedOptions(
    autoRotate: true,
    imageEnhancement: false,
    noiseRemoval: false,
    contrastImprovement: true,
    deskew: false,
    preserveLayout: true,
    tableDetection: false,
    readingOrderDetection: true,
    dpi: 150,
  );

  static const OcrAdvancedOptions proDefault = OcrAdvancedOptions(
    autoRotate: true,
    imageEnhancement: true,
    noiseRemoval: true,
    contrastImprovement: true,
    deskew: true,
    preserveLayout: true,
    tableDetection: true,
    readingOrderDetection: true,
    dpi: 300,
  );
}

class OcrProcessingResult {
  final DocumentModel document;
  final List<OcrPageOutput> pages;
  final String fullExtractedText;
  final String searchablePdfPath;
  final String? txtFilePath;
  final String? docxFilePath;
  final int totalWords;
  final int scannedPagesCount;
  final int durationMs;
  final List<OcrLanguage> detectedLanguages;
  final OcrMode mode;
  final List<String> warnings;

  const OcrProcessingResult({
    required this.document,
    required this.pages,
    required this.fullExtractedText,
    required this.searchablePdfPath,
    this.txtFilePath,
    this.docxFilePath,
    required this.totalWords,
    required this.scannedPagesCount,
    required this.durationMs,
    required this.detectedLanguages,
    required this.mode,
    this.warnings = const [],
  });
}
