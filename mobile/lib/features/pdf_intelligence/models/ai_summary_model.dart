import 'ai_document_history_model.dart';

enum SummaryMode { quick, detailed, bullet, executive, chapter, custom }

enum SummaryLength { quick, detailed, bullet }

enum SummaryType { executive, chapter, custom }

enum ExtractionStatus {
  idle,
  ready,
  extracting,
  ocrProcessing,
  completed,
  partial,
  failed,
}

enum PdfFailureCategory {
  corruptedPdf,
  passwordProtected,
  scannedPdf,
  ocrFailed,
  emptyPdf,
  unsupportedEncoding,
  fileTooLarge,
  aiProviderError,
  networkError,
  partialExtraction,
}

PdfFailureCategory parseFailureCategory(String? raw) {
  switch ((raw ?? '').toUpperCase()) {
    case 'CORRUPTED_PDF':
      return PdfFailureCategory.corruptedPdf;
    case 'PASSWORD_PROTECTED':
      return PdfFailureCategory.passwordProtected;
    case 'SCANNED_PDF':
      return PdfFailureCategory.scannedPdf;
    case 'OCR_FAILED':
      return PdfFailureCategory.ocrFailed;
    case 'EMPTY_PDF':
      return PdfFailureCategory.emptyPdf;
    case 'UNSUPPORTED_ENCODING':
      return PdfFailureCategory.unsupportedEncoding;
    case 'FILE_TOO_LARGE':
      return PdfFailureCategory.fileTooLarge;
    case 'AI_PROVIDER_ERROR':
      return PdfFailureCategory.aiProviderError;
    case 'NETWORK_ERROR':
      return PdfFailureCategory.networkError;
    case 'PARTIAL_EXTRACTION':
      return PdfFailureCategory.partialExtraction;
    default:
      return PdfFailureCategory.aiProviderError;
  }
}

extension SummaryLengthExt on SummaryLength {
  String get label {
    switch (this) {
      case SummaryLength.quick:
        return 'Quick';
      case SummaryLength.detailed:
        return 'Detailed';
      case SummaryLength.bullet:
        return 'Bullet Points';
    }
  }

  String get apiValue {
    switch (this) {
      case SummaryLength.quick:
        return 'QUICK';
      case SummaryLength.detailed:
        return 'DETAILED';
      case SummaryLength.bullet:
        return 'BULLET';
    }
  }
}

extension SummaryTypeExt on SummaryType {
  String get label {
    switch (this) {
      case SummaryType.executive:
        return 'Executive';
      case SummaryType.chapter:
        return 'Chapter-wise';
      case SummaryType.custom:
        return 'Custom';
    }
  }

  String get apiValue {
    switch (this) {
      case SummaryType.executive:
        return 'EXECUTIVE';
      case SummaryType.chapter:
        return 'CHAPTER';
      case SummaryType.custom:
        return 'CUSTOM';
    }
  }
}

extension SummaryModeExt on SummaryMode {
  String get label {
    switch (this) {
      case SummaryMode.quick:
        return 'Quick';
      case SummaryMode.detailed:
        return 'Detailed';
      case SummaryMode.bullet:
        return 'Bullet Points';
      case SummaryMode.executive:
        return 'Executive';
      case SummaryMode.chapter:
        return 'Chapter-wise';
      case SummaryMode.custom:
        return 'Custom';
    }
  }

  String get description {
    switch (this) {
      case SummaryMode.quick:
        return 'Short overview, main topic, and core takeaways';
      case SummaryMode.detailed:
        return 'Section-wise explanation, essential context, and conclusions';
      case SummaryMode.bullet:
        return 'Key points and facts formatted in structured bullets';
      case SummaryMode.executive:
        return 'Objectives, key findings, conclusions & recommendations';
      case SummaryMode.chapter:
        return 'Section-by-section breakdown with page citations';
      case SummaryMode.custom:
        return 'Dynamic summary guided by your custom instruction';
    }
  }

  String get apiValue {
    switch (this) {
      case SummaryMode.quick:
        return 'QUICK';
      case SummaryMode.detailed:
        return 'DETAILED';
      case SummaryMode.bullet:
        return 'BULLET';
      case SummaryMode.executive:
        return 'EXECUTIVE';
      case SummaryMode.chapter:
        return 'CHAPTER';
      case SummaryMode.custom:
        return 'CUSTOM';
    }
  }
}

class PdfFailureDiagnosis {
  final PdfFailureCategory category;
  final String whatHappened;
  final String whyItHappened;
  final List<int> affectedPages;
  final bool ocrAttempted;
  final String recommendedAction;

  const PdfFailureDiagnosis({
    required this.category,
    required this.whatHappened,
    required this.whyItHappened,
    this.affectedPages = const [],
    this.ocrAttempted = false,
    required this.recommendedAction,
  });

  factory PdfFailureDiagnosis.fromJson(Map<String, dynamic> json) {
    final pagesRaw = json['affectedPages'] as List<dynamic>? ?? [];
    return PdfFailureDiagnosis(
      category: parseFailureCategory(json['category'] as String?),
      whatHappened: json['whatHappened'] as String? ?? 'Processing failed.',
      whyItHappened:
          json['whyItHappened'] as String? ?? 'An unexpected error occurred.',
      affectedPages: pagesRaw.whereType<num>().map((e) => e.toInt()).toList(),
      ocrAttempted: json['ocrAttempted'] as bool? ?? false,
      recommendedAction:
          json['recommendedAction'] as String? ?? 'Please try again.',
    );
  }
}

class ExtractedPdfPage {
  final int pageNumber;
  final String text;
  final int charCount;
  final int wordCount;
  final bool isScanned;
  final bool usedOcr;
  final bool encodingIssue;
  final bool extractionFailed;
  final double confidence;

  const ExtractedPdfPage({
    required this.pageNumber,
    required this.text,
    required this.charCount,
    required this.wordCount,
    required this.isScanned,
    required this.usedOcr,
    required this.encodingIssue,
    required this.extractionFailed,
    required this.confidence,
  });

  Map<String, dynamic> toApiJson() => {
    'pageNumber': pageNumber,
    'text': text,
    'usedOcr': usedOcr,
    'extractionFailed': extractionFailed,
    'confidence': confidence,
  };
}

class ExtractionQuality {
  final int totalPages;
  final int extractedPages;
  final int ocrProcessedPages;
  final List<int> emptyPages;
  final List<int> failedPages;
  final int wordCount;
  final double confidence;
  final bool isSufficient;
  final bool isPartial;
  final String? insufficientReason;

  const ExtractionQuality({
    required this.totalPages,
    required this.extractedPages,
    required this.ocrProcessedPages,
    required this.emptyPages,
    required this.failedPages,
    required this.wordCount,
    required this.confidence,
    required this.isSufficient,
    required this.isPartial,
    this.insufficientReason,
  });

  factory ExtractionQuality.fromJson(Map<String, dynamic> json) {
    return ExtractionQuality(
      totalPages: json['totalPages'] as int? ?? 0,
      extractedPages: json['extractedPages'] as int? ?? 0,
      ocrProcessedPages: json['ocrProcessedPages'] as int? ?? 0,
      emptyPages: (json['emptyPages'] as List<dynamic>? ?? [])
          .whereType<num>()
          .map((e) => e.toInt())
          .toList(),
      failedPages: (json['failedPages'] as List<dynamic>? ?? [])
          .whereType<num>()
          .map((e) => e.toInt())
          .toList(),
      wordCount: json['wordCount'] as int? ?? 0,
      confidence: (json['confidence'] as num? ?? 0).toDouble(),
      isSufficient: json['isSufficient'] as bool? ?? false,
      isPartial: json['isPartial'] as bool? ?? false,
      insufficientReason: json['insufficientReason'] as String?,
    );
  }
}

class ChapterSummaryItem {
  final String chapterTitle;
  final String summary;
  final String pageRange;

  const ChapterSummaryItem({
    required this.chapterTitle,
    required this.summary,
    required this.pageRange,
  });

  factory ChapterSummaryItem.fromJson(Map<String, dynamic> json) {
    return ChapterSummaryItem(
      chapterTitle: json['chapterTitle'] as String? ?? 'Section',
      summary: json['summary'] as String? ?? '',
      pageRange: json['pageRange'] as String? ?? 'Pages 1+',
    );
  }
}

class DefinitionItem {
  final String term;
  final String definition;
  final int? page;

  const DefinitionItem({
    required this.term,
    required this.definition,
    this.page,
  });

  factory DefinitionItem.fromJson(Map<String, dynamic> json) {
    return DefinitionItem(
      term: json['term'] as String? ?? '',
      definition: json['definition'] as String? ?? '',
      page: (json['page'] as num?)?.toInt(),
    );
  }
}

class ImportantQuestionItem {
  final String question;
  final String? answerHint;
  final int? page;

  const ImportantQuestionItem({
    required this.question,
    this.answerHint,
    this.page,
  });

  factory ImportantQuestionItem.fromJson(Map<String, dynamic> json) {
    return ImportantQuestionItem(
      question: json['question'] as String? ?? '',
      answerHint: json['answerHint'] as String?,
      page: (json['page'] as num?)?.toInt(),
    );
  }
}

class PageReference {
  final int page;
  final String topic;

  const PageReference({required this.page, required this.topic});

  factory PageReference.fromJson(Map<String, dynamic> json) {
    return PageReference(
      page: json['page'] as int? ?? 1,
      topic: json['topic'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {'page': page, 'topic': topic};
}

class AskCitation {
  final int page;
  final String excerpt;

  const AskCitation({required this.page, required this.excerpt});

  factory AskCitation.fromJson(Map<String, dynamic> json) {
    return AskCitation(
      page: (json['page'] as num?)?.toInt() ?? 1,
      excerpt: json['excerpt'] as String? ?? '',
    );
  }
}

class AskDocumentResult {
  final String answer;
  final List<AskCitation> citations;
  final bool foundInDocument;
  final int durationMs;

  const AskDocumentResult({
    required this.answer,
    required this.citations,
    required this.foundInDocument,
    required this.durationMs,
  });

  factory AskDocumentResult.fromJson(Map<String, dynamic> json) {
    final rawCitations = json['citations'] as List<dynamic>? ?? [];
    return AskDocumentResult(
      answer: json['answer'] as String? ?? '',
      citations: rawCitations
          .whereType<Map<String, dynamic>>()
          .map(AskCitation.fromJson)
          .toList(),
      foundInDocument: json['foundInDocument'] as bool? ?? true,
      durationMs: json['durationMs'] as int? ?? 0,
    );
  }
}

class AiSummaryResult {
  final String documentTitle;
  final int totalPages;
  final String overview;
  final String executiveSummary;
  final String summary;
  final List<String> keyTopics;
  final List<String> importantFindings;
  final List<ChapterSummaryItem> chapterSummaries;
  final List<DefinitionItem> importantDefinitions;
  final List<ImportantQuestionItem> importantQuestions;
  final String conclusion;
  final List<PageReference> pageReferences;
  final ExtractionQuality? extractionQuality;
  final String? partialDisclosure;
  final String length;
  final String summaryType;
  final String language;
  final int chunksProcessed;
  final int durationMs;
  final String? jobId;

  const AiSummaryResult({
    required this.documentTitle,
    required this.totalPages,
    this.overview = '',
    this.executiveSummary = '',
    required this.summary,
    required this.keyTopics,
    required this.importantFindings,
    this.chapterSummaries = const [],
    this.importantDefinitions = const [],
    this.importantQuestions = const [],
    required this.conclusion,
    required this.pageReferences,
    this.extractionQuality,
    this.partialDisclosure,
    this.length = 'DETAILED',
    this.summaryType = 'EXECUTIVE',
    this.language = 'English',
    this.chunksProcessed = 1,
    required this.durationMs,
    this.jobId,
  });

  factory AiSummaryResult.fromJson(Map<String, dynamic> json) {
    final topicsRaw = json['keyTopics'] as List<dynamic>? ?? [];
    final findingsRaw =
        (json['keyFindings'] ?? json['importantFindings']) as List<dynamic>? ??
        [];
    final chaptersRaw = json['chapterSummaries'] as List<dynamic>? ?? [];
    final defsRaw = json['importantDefinitions'] as List<dynamic>? ?? [];
    final questionsRaw = json['importantQuestions'] as List<dynamic>? ?? [];
    final refsRaw = json['pageReferences'] as List<dynamic>? ?? [];
    final qualityRaw = json['extractionQuality'] as Map<String, dynamic>?;

    return AiSummaryResult(
      documentTitle: json['documentTitle'] as String? ?? 'Untitled Document',
      totalPages: json['totalPages'] as int? ?? 1,
      overview: json['overview'] as String? ?? '',
      executiveSummary:
          json['executiveSummary'] as String? ??
          (json['summary'] as String? ?? ''),
      summary: json['summary'] as String? ?? '',
      keyTopics: topicsRaw.map((e) => e.toString()).toList(),
      importantFindings: findingsRaw.map((e) => e.toString()).toList(),
      chapterSummaries: chaptersRaw
          .whereType<Map<String, dynamic>>()
          .map(ChapterSummaryItem.fromJson)
          .toList(),
      importantDefinitions: defsRaw
          .whereType<Map<String, dynamic>>()
          .map(DefinitionItem.fromJson)
          .toList(),
      importantQuestions: questionsRaw
          .whereType<Map<String, dynamic>>()
          .map(ImportantQuestionItem.fromJson)
          .toList(),
      conclusion: json['conclusion'] as String? ?? '',
      pageReferences: refsRaw
          .whereType<Map<String, dynamic>>()
          .map((e) => PageReference.fromJson(e))
          .toList(),
      extractionQuality: qualityRaw != null
          ? ExtractionQuality.fromJson(qualityRaw)
          : null,
      partialDisclosure: json['partialDisclosure'] as String?,
      length: json['length'] as String? ?? 'DETAILED',
      summaryType: json['summaryType'] as String? ?? 'EXECUTIVE',
      language: json['language'] as String? ?? 'English',
      chunksProcessed: json['chunksProcessed'] as int? ?? 1,
      durationMs: json['durationMs'] as int? ?? 0,
      jobId: json['jobId'] as String?,
    );
  }

  factory AiSummaryResult.fromHistoryEntry(AiHistoryEntry entry) {
    return AiSummaryResult.fromJson({
      ...entry.metadata,
      'documentTitle': entry.title,
      'jobId': entry.id,
    });
  }

  Map<String, dynamic> toJson() => {
    'documentTitle': documentTitle,
    'totalPages': totalPages,
    'overview': overview,
    'executiveSummary': executiveSummary,
    'summary': summary,
    'keyTopics': keyTopics,
    'importantFindings': importantFindings,
    'conclusion': conclusion,
    'pageReferences': pageReferences.map((e) => e.toJson()).toList(),
    'durationMs': durationMs,
    if (jobId != null) 'jobId': jobId,
  };
}
