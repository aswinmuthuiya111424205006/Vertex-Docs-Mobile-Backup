import 'package:flutter/material.dart';

/// Filter dimensions available in the Home & Documents Smart Search Filter Sheet.
enum DocumentSearchFilter {
  all('All Files'),
  pdf('PDF'),
  word('Word'),
  excel('Excel'),
  powerpoint('PowerPoint'),
  images('Images'),
  text('Text'),
  drafts('Drafts'),
  localVault('Local Vault'),
  cloudVault('Cloud Vault'),
  favorites('Favorites'),
  recentlyOpened('Recently Opened');

  final String label;
  const DocumentSearchFilter(this.label);

  bool get isFileTypeFilter =>
      this == DocumentSearchFilter.pdf ||
      this == DocumentSearchFilter.word ||
      this == DocumentSearchFilter.excel ||
      this == DocumentSearchFilter.powerpoint ||
      this == DocumentSearchFilter.images ||
      this == DocumentSearchFilter.text ||
      this == DocumentSearchFilter.drafts;

  bool get isStorageFilter =>
      this == DocumentSearchFilter.localVault ||
      this == DocumentSearchFilter.cloudVault;
}

/// File size filter presets.
enum DocumentSizeFilter {
  any('Any Size'),
  smallUnder1Mb('< 1 MB'),
  medium1To10Mb('1 – 10 MB'),
  largeOver10Mb('> 10 MB');

  final String label;
  const DocumentSizeFilter(this.label);

  bool matches(int bytes) {
    switch (this) {
      case DocumentSizeFilter.any:
        return true;
      case DocumentSizeFilter.smallUnder1Mb:
        return bytes < 1024 * 1024;
      case DocumentSizeFilter.medium1To10Mb:
        return bytes >= 1024 * 1024 && bytes <= 10 * 1024 * 1024;
      case DocumentSizeFilter.largeOver10Mb:
        return bytes > 10 * 1024 * 1024;
    }
  }
}

/// Whether date filters evaluate [DocumentModel.updatedAt] or [DocumentModel.createdAt].
enum DocumentDateTarget {
  modified('Modified Date'),
  created('Created Date');

  final String label;
  const DocumentDateTarget(this.label);
}

/// Date range presets for document search.
enum DocumentDateFilter {
  any('Any Time'),
  today('Today'),
  last7Days('Last 7 Days'),
  last30Days('Last 30 Days'),
  thisMonth('This Month'),
  specificMonth('Month'),
  customRange('Custom Range');

  final String label;
  const DocumentDateFilter(this.label);
}

/// Complete multi-filter state for Document Search.
class DocumentFilterState {
  final Set<DocumentSearchFilter> categories;
  final DocumentSizeFilter sizeFilter;
  final DocumentDateFilter dateFilter;
  final DocumentDateTarget dateTarget;
  final int? specificMonth; // 1..12
  final int? specificYear;
  final DateTimeRange? customRange;

  const DocumentFilterState({
    this.categories = const {DocumentSearchFilter.all},
    this.sizeFilter = DocumentSizeFilter.any,
    this.dateFilter = DocumentDateFilter.any,
    this.dateTarget = DocumentDateTarget.modified,
    this.specificMonth,
    this.specificYear,
    this.customRange,
  });

  Set<DocumentSearchFilter> get activeCategoryFilters =>
      categories.where((c) => c != DocumentSearchFilter.all).toSet();

  bool get isDefault =>
      activeCategoryFilters.isEmpty &&
      sizeFilter == DocumentSizeFilter.any &&
      dateFilter == DocumentDateFilter.any;

  int get activeFilterCount {
    var count = activeCategoryFilters.length;
    if (sizeFilter != DocumentSizeFilter.any) count++;
    if (dateFilter != DocumentDateFilter.any) count++;
    return count;
  }

  DocumentFilterState copyWith({
    Set<DocumentSearchFilter>? categories,
    DocumentSizeFilter? sizeFilter,
    DocumentDateFilter? dateFilter,
    DocumentDateTarget? dateTarget,
    int? specificMonth,
    bool clearSpecificMonth = false,
    int? specificYear,
    bool clearSpecificYear = false,
    DateTimeRange? customRange,
    bool clearCustomRange = false,
  }) {
    final nextCats = categories ?? this.categories;
    return DocumentFilterState(
      categories: nextCats.isEmpty
          ? const {DocumentSearchFilter.all}
          : nextCats,
      sizeFilter: sizeFilter ?? this.sizeFilter,
      dateFilter: dateFilter ?? this.dateFilter,
      dateTarget: dateTarget ?? this.dateTarget,
      specificMonth: clearSpecificMonth
          ? null
          : (specificMonth ?? this.specificMonth),
      specificYear: clearSpecificYear
          ? null
          : (specificYear ?? this.specificYear),
      customRange: clearCustomRange ? null : (customRange ?? this.customRange),
    );
  }
}

/// Structured output from parsing a natural-language user search query locally.
class ParsedDocumentQuery {
  final String originalQuery;
  final String residualKeywords;
  final Set<DocumentSearchFilter> inferredFilters;
  final DocumentSizeFilter? inferredSizeFilter;
  final DocumentDateFilter? inferredDateFilter;
  final DocumentDateTarget? inferredDateTarget;
  final int? inferredMonth;
  final bool sortByRecent;
  final List<String> interpretedLabels;

  const ParsedDocumentQuery({
    required this.originalQuery,
    required this.residualKeywords,
    this.inferredFilters = const {},
    this.inferredSizeFilter,
    this.inferredDateFilter,
    this.inferredDateTarget,
    this.inferredMonth,
    this.sortByRecent = false,
    this.interpretedLabels = const [],
  });

  bool get hasNaturalLanguageFilters =>
      inferredFilters.isNotEmpty ||
      inferredSizeFilter != null ||
      inferredDateFilter != null;
}
