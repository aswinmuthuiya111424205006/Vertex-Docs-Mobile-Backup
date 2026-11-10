class PageCitationModel {
  final int page;
  final String snippet;
  final double? confidence;

  const PageCitationModel({
    required this.page,
    required this.snippet,
    this.confidence,
  });

  factory PageCitationModel.fromJson(Map<String, dynamic> json) {
    return PageCitationModel(
      page: (json['page'] as num?)?.toInt() ?? 1,
      snippet: json['snippet'] as String? ?? json['excerpt'] as String? ?? '',
      confidence: (json['confidence'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
    'page': page,
    'snippet': snippet,
    if (confidence != null) 'confidence': confidence,
  };
}
