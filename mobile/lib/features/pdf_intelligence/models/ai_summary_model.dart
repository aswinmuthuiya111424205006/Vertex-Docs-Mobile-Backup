enum SummaryMode {
  quick,
  detailed,
  bullet,
  executive,
  chapter,
  custom,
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

class PageReference {
  final int page;
  final String topic;

  const PageReference({
    required this.page,
    required this.topic,
  });

  factory PageReference.fromJson(Map<String, dynamic> json) {
    return PageReference(
      page: json['page'] as int? ?? 1,
      topic: json['topic'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'page': page,
        'topic': topic,
      };
}

class AiSummaryResult {
  final String documentTitle;
  final int totalPages;
  final String summary;
  final List<String> keyTopics;
  final List<String> importantFindings;
  final String conclusion;
  final List<PageReference> pageReferences;
  final int durationMs;
  final String? jobId;

  const AiSummaryResult({
    required this.documentTitle,
    required this.totalPages,
    required this.summary,
    required this.keyTopics,
    required this.importantFindings,
    required this.conclusion,
    required this.pageReferences,
    required this.durationMs,
    this.jobId,
  });

  factory AiSummaryResult.fromJson(Map<String, dynamic> json) {
    final topicsRaw = json['keyTopics'] as List<dynamic>? ?? [];
    final findingsRaw = json['importantFindings'] as List<dynamic>? ?? [];
    final refsRaw = json['pageReferences'] as List<dynamic>? ?? [];

    return AiSummaryResult(
      documentTitle: json['documentTitle'] as String? ?? 'Untitled Document',
      totalPages: json['totalPages'] as int? ?? 1,
      summary: json['summary'] as String? ?? '',
      keyTopics: topicsRaw.map((e) => e.toString()).toList(),
      importantFindings: findingsRaw.map((e) => e.toString()).toList(),
      conclusion: json['conclusion'] as String? ?? '',
      pageReferences: refsRaw
          .whereType<Map<String, dynamic>>()
          .map((e) => PageReference.fromJson(e))
          .toList(),
      durationMs: json['durationMs'] as int? ?? 0,
      jobId: json['jobId'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'documentTitle': documentTitle,
        'totalPages': totalPages,
        'summary': summary,
        'keyTopics': keyTopics,
        'importantFindings': importantFindings,
        'conclusion': conclusion,
        'pageReferences': pageReferences.map((e) => e.toJson()).toList(),
        'durationMs': durationMs,
        'jobId': jobId,
      };
}
