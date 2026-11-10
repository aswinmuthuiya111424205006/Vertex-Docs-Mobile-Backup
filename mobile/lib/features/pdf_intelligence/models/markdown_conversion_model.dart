class MarkdownConversionResult {
  final String documentTitle;
  final String markdown;
  final int headingCount;
  final int tableCount;
  final int wordCount;
  final int pageCount;
  final List<int> unprocessablePages;
  final int durationMs;
  final String? jobId;

  const MarkdownConversionResult({
    required this.documentTitle,
    required this.markdown,
    required this.headingCount,
    required this.tableCount,
    required this.wordCount,
    required this.pageCount,
    required this.unprocessablePages,
    required this.durationMs,
    this.jobId,
  });

  factory MarkdownConversionResult.fromJson(Map<String, dynamic> json) {
    final unprocRaw = json['unprocessablePages'] as List<dynamic>? ?? [];

    return MarkdownConversionResult(
      documentTitle: json['documentTitle'] as String? ?? 'Converted Document',
      markdown: json['markdown'] as String? ?? '',
      headingCount: json['headingCount'] as int? ?? 0,
      tableCount: json['tableCount'] as int? ?? 0,
      wordCount: json['wordCount'] as int? ?? 0,
      pageCount: json['pageCount'] as int? ?? 1,
      unprocessablePages: unprocRaw.map((e) => int.tryParse(e.toString()) ?? 1).toList(),
      durationMs: json['durationMs'] as int? ?? 0,
      jobId: json['jobId'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'documentTitle': documentTitle,
        'markdown': markdown,
        'headingCount': headingCount,
        'tableCount': tableCount,
        'wordCount': wordCount,
        'pageCount': pageCount,
        'unprocessablePages': unprocessablePages,
        'durationMs': durationMs,
        'jobId': jobId,
      };
}
