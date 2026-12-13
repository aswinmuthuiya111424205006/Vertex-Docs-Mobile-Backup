import 'package:flutter/material.dart' show ChangeNotifier, DateTimeRange;

import '../../../core/search/search_filter_controller.dart';
import '../../../core/search/search_history_service.dart';
import '../../../core/search/search_index_manager.dart';
import '../../../core/search/unified_search_service.dart';
import '../models/document_model.dart';
import '../models/document_search_models.dart';
import '../services/document_api_service.dart';

/// Domain A search provider for Home Screen and Documents Library.
/// Shares [UnifiedSearchService], [SearchIndexManager], [SearchFilterController],
/// and [SearchHistoryService] with PDF & Document Tools Search while keeping
/// document data isolated.
class DocumentSearchProvider extends ChangeNotifier {
  static const int defaultPageSize = 20;

  final SearchIndexManager<DocumentModel> indexManager =
      SearchIndexManager<DocumentModel>();
  final SearchFilterController<DocumentSearchFilter> filterController =
      SearchFilterController<DocumentSearchFilter>(
        allFilterValue: DocumentSearchFilter.all,
      );
  final SearchDebouncer _debouncer = SearchDebouncer(
    delay: const Duration(milliseconds: 240),
  );

  DocumentFilterState _filterState = const DocumentFilterState();
  Set<String> _favoriteIds = {};
  List<String> _recentlyOpenedIds = [];
  final Map<String, String> _localIndexedTextByDocId = {};
  final Set<String> _failedContentIndexIds = {};

  String? _userId;
  String _query = '';
  bool _isSearchFocused = false;
  bool _isHistoryEnabled = true;
  bool _isCloudSearching = false;
  String? _cloudSearchError;
  List<String> _recentSearches = [];
  List<DocumentModel> _ephemeralCloudResults = [];

  int _pageSize = defaultPageSize;
  int _loadedCount = defaultPageSize;

  DocumentSearchProvider({int pageSize = defaultPageSize})
    : _pageSize = pageSize,
      _loadedCount = pageSize {
    filterController.addListener(_onFilterControllerChanged);
  }

  String get query => _query;
  bool get isSearchFocused => _isSearchFocused;
  bool get isHistoryEnabled => _isHistoryEnabled;
  bool get isCloudSearching => _isCloudSearching;
  String? get cloudSearchError => _cloudSearchError;
  List<String> get recentSearches => List<String>.unmodifiable(_recentSearches);
  DocumentFilterState get filterState => _filterState;
  int get pageSize => _pageSize;

  bool get isSearchActive =>
      _query.trim().isNotEmpty || !_filterState.isDefault;

  bool get hasActiveFilters => !_filterState.isDefault;
  int get activeFilterCount => _filterState.activeFilterCount;

  bool isFavorite(String docId) => _favoriteIds.contains(docId);

  bool isDocumentContentIndexed(DocumentModel doc) {
    final text = _resolvedIndexedText(doc);
    return text != null && text.trim().isNotEmpty;
  }

  void _onFilterControllerChanged() {
    _filterState = _filterState.copyWith(
      categories: filterController.selectedFilters,
    );
    _loadedCount = _pageSize;
    notifyListeners();
  }

  Future<void> loadHistory({String? userId}) async {
    _userId = userId ?? _userId;
    final enabled = await SearchHistoryService.isHistoryEnabled(
      SearchHistoryDomain.documents,
      userId: _userId,
    );
    final recent = await SearchHistoryService.getRecentSearches(
      SearchHistoryDomain.documents,
      userId: _userId,
    );
    _isHistoryEnabled = enabled;
    _recentSearches = recent;
    notifyListeners();
  }

  void setSearchFocused(bool focused) {
    if (_isSearchFocused == focused) return;
    _isSearchFocused = focused;
    notifyListeners();
  }

  /// Synchronizes cached documents cleanly into [SearchIndexManager].
  /// Avoids full churn if caller prefers incremental [upsertDocument] /
  /// [onDocumentRenamed] / [onDocumentDeleted].
  void syncDocuments(
    List<DocumentModel> docs, {
    String? userId,
    Set<String>? favoriteIds,
    List<String>? recentlyOpenedIds,
    bool notify = true,
  }) {
    if (userId != null) {
      _userId = userId;
    }
    if (favoriteIds != null) {
      _favoriteIds = Set<String>.from(favoriteIds);
    }
    if (recentlyOpenedIds != null) {
      _recentlyOpenedIds = List<String>.from(recentlyOpenedIds);
    }

    final merged = <String, DocumentModel>{};
    for (final doc in _ephemeralCloudResults) {
      merged[doc.id] = doc;
    }
    for (final doc in docs) {
      merged[doc.id] = doc;
    }

    indexManager.replaceAll(merged.values, adapter: _adaptDocument);
    if (notify) {
      notifyListeners();
    }
  }

  /// Incremental O(1) index addition/update when a document is created or edited.
  void upsertDocument(DocumentModel document) {
    indexManager.upsertItem(
      document,
      adapter: _adaptDocument,
      prependIfNew: true,
    );
    notifyListeners();
  }

  /// Incremental O(1) index update after a document is renamed.
  void onDocumentRenamed(DocumentModel updatedDocument) {
    indexManager.updateItem(updatedDocument, adapter: _adaptDocument);
    notifyListeners();
  }

  /// Incremental O(1) index removal after deletion.
  void onDocumentDeleted(String docId) {
    _localIndexedTextByDocId.remove(docId);
    _ephemeralCloudResults.removeWhere((d) => d.id == docId);
    if (indexManager.removeById(docId)) {
      notifyListeners();
    }
  }

  /// Registers verified extracted plain text locally so plain-text / draft /
  /// OCR-processed documents become full-text searchable without claiming full-text
  /// support for unindexed binary files.
  void indexDocumentText(String docId, String extractedText) {
    final trimmed = extractedText.trim();
    if (trimmed.isEmpty) return;
    _localIndexedTextByDocId[docId] = trimmed;
    final existing = indexManager.getById(docId);
    if (existing != null) {
      indexManager.updateItem(existing.entry.item, adapter: _adaptDocument);
      notifyListeners();
    }
  }

  String? _resolvedIndexedText(DocumentModel doc) {
    final cached = _localIndexedTextByDocId[doc.id];
    if (cached != null && cached.trim().isNotEmpty) return cached;
    if (doc.content != null && doc.content!.trim().isNotEmpty) {
      return doc.content;
    }
    return null;
  }

  SearchableEntry<DocumentModel> _adaptDocument(DocumentModel doc) {
    final indexedText = _resolvedIndexedText(doc);
    final ext = _resolvedExtension(doc);
    final typeKeywords = <String>[
      if (ext.isNotEmpty) ext,
      if (doc.isPdf) ...['pdf', 'portable document'],
      if (doc.isWord) ...['word', 'docx', 'doc', 'document'],
      if (doc.isExcel) ...['excel', 'xlsx', 'xls', 'csv', 'spreadsheet'],
      if (doc.isPowerPoint) ...['powerpoint', 'pptx', 'ppt', 'slides'],
      if (doc.isImage) ...['image', 'photo', 'picture', ext],
      if (doc.isText) ...['text', 'txt', 'note'],
      if (doc.isLocalDraft) ...['draft', 'local draft'],
      if (doc.isCloudAvailable) ...[
        'cloud',
        'cloud vault',
        doc.syncStatus.label,
      ],
      if (doc.isLocallyAvailable) ...['local', 'local vault'],
      if (doc.folder != null && doc.folder!.isNotEmpty) doc.folder!,
    ];

    final modifiedMonth = _monthNames[doc.updatedAt.month] ?? '';
    final createdMonth = _monthNames[doc.createdAt.month] ?? '';
    final metadataParts = [
      doc.mimeType,
      doc.syncStatus.label,
      if (doc.folder != null) doc.folder!,
      modifiedMonth,
      createdMonth,
      '${doc.updatedAt.year}',
      doc.formattedSize,
    ];

    return SearchableEntry<DocumentModel>(
      id: doc.id,
      title: doc.title,
      secondaryTitle: doc.fileName != doc.title ? doc.fileName : null,
      description: doc.description ?? '',
      metadataText: metadataParts.join(' '),
      keywords: typeKeywords,
      synonyms: const [],
      indexedText: indexedText,
      timestamp: doc.updatedAt,
      isFavorite: _favoriteIds.contains(doc.id),
      usageCount: _recentlyOpenedIds.contains(doc.id) ? 5 : 0,
      item: doc,
    );
  }

  void setQueryDebounced(String val) {
    final clean = val.trim();
    if (clean.isEmpty) {
      _debouncer.cancel();
      if (_query.isNotEmpty) {
        _query = '';
        _loadedCount = _pageSize;
        notifyListeners();
      }
      return;
    }

    _debouncer.run(() {
      _query = val;
      _loadedCount = _pageSize;
      _cloudSearchError = null;
      notifyListeners();
    });
  }

  void setQueryImmediate(String val) {
    _debouncer.cancel();
    _query = val;
    _loadedCount = _pageSize;
    _cloudSearchError = null;
    notifyListeners();
  }

  Future<void> submitQuery(String val) async {
    _debouncer.cancel();
    _query = val;
    _loadedCount = _pageSize;
    _cloudSearchError = null;
    notifyListeners();

    if (val.trim().length >= 2) {
      _recentSearches = await SearchHistoryService.recordSearchQuery(
        SearchHistoryDomain.documents,
        val,
        historyEnabled: _isHistoryEnabled,
        userId: _userId,
      );
      notifyListeners();
    }
  }

  void clearSearch({bool clearFilters = false}) {
    _debouncer.cancel();
    _query = '';
    _loadedCount = _pageSize;
    _cloudSearchError = null;
    if (clearFilters) {
      _filterState = const DocumentFilterState();
      filterController.reset();
    } else {
      notifyListeners();
    }
  }

  void applyFilterState(DocumentFilterState nextState) {
    _filterState = nextState;
    _loadedCount = _pageSize;
    filterController.setFilters(nextState.categories);
    notifyListeners();
  }

  void toggleQuickFilter(DocumentSearchFilter filter) {
    filterController.toggleFilter(filter);
  }

  void resetFilters() {
    _filterState = const DocumentFilterState();
    _loadedCount = _pageSize;
    filterController.reset();
  }

  Future<void> removeRecentSearch(String query) async {
    _recentSearches = await SearchHistoryService.removeSearchQuery(
      SearchHistoryDomain.documents,
      query,
      userId: _userId,
    );
    notifyListeners();
  }

  Future<void> clearRecentSearches() async {
    await SearchHistoryService.clearSearchHistory(
      SearchHistoryDomain.documents,
      userId: _userId,
    );
    _recentSearches = [];
    notifyListeners();
  }

  Future<void> setHistoryEnabled(bool enabled) async {
    await SearchHistoryService.setHistoryEnabled(
      SearchHistoryDomain.documents,
      enabled,
      userId: _userId,
    );
    _isHistoryEnabled = enabled;
    if (!enabled) {
      await SearchHistoryService.clearSearchHistory(
        SearchHistoryDomain.documents,
        userId: _userId,
      );
      _recentSearches = [];
    }
    notifyListeners();
  }

  void loadMore() {
    _loadedCount += _pageSize;
    notifyListeners();
  }

  void setPageSizeForTesting(int size) {
    _pageSize = size > 0 ? size : defaultPageSize;
    _loadedCount = _pageSize;
  }

  /// Queries authenticated backend metadata endpoint (`GET /api/documents?q=...`)
  /// without downloading file bytes. Used only when user triggers explicit cloud
  /// metadata search while online and subscribed.
  Future<void> searchCloudMetadata({
    required bool hasCloudAccess,
    String? overrideQuery,
  }) async {
    if (!hasCloudAccess) return;
    final target = (overrideQuery ?? _query).trim();
    _isCloudSearching = true;
    _cloudSearchError = null;
    notifyListeners();
    try {
      final remoteDocs = await DocumentApiService.searchCloudMetadata(target);
      _ephemeralCloudResults = remoteDocs;
      for (final doc in remoteDocs) {
        indexManager.upsertItem(doc, adapter: _adaptDocument);
      }
    } catch (e) {
      _cloudSearchError = 'Could not reach Cloud Vault right now.';
      _failedContentIndexIds.clear();
    } finally {
      _isCloudSearching = false;
      notifyListeners();
    }
  }

  void clear() {
    _debouncer.cancel();
    _userId = null;
    _query = '';
    _filterState = const DocumentFilterState();
    filterController.reset();
    _favoriteIds = {};
    _recentlyOpenedIds = [];
    _localIndexedTextByDocId.clear();
    _ephemeralCloudResults = [];
    _recentSearches = [];
    indexManager.clear();
    notifyListeners();
  }

  /// Executes current query + NLP translation + structured filters cleanly offline
  /// over the cached [SearchIndexManager].
  DocumentSearchExecution executeSearch({DateTime? referenceNow}) {
    final now = referenceNow ?? DateTime.now();
    final parsed = parseNaturalLanguageQuery(_query, now: now);

    // Merge manual filters with local NLP-inferred filters
    final mergedCategories = <DocumentSearchFilter>{
      ..._filterState.activeCategoryFilters,
      ...parsed.inferredFilters,
    };
    final effectiveSize = _filterState.sizeFilter != DocumentSizeFilter.any
        ? _filterState.sizeFilter
        : (parsed.inferredSizeFilter ?? DocumentSizeFilter.any);
    final effectiveDate = _filterState.dateFilter != DocumentDateFilter.any
        ? _filterState.dateFilter
        : (parsed.inferredDateFilter ?? DocumentDateFilter.any);
    final effectiveDateTarget =
        _filterState.dateFilter != DocumentDateFilter.any
        ? _filterState.dateTarget
        : (parsed.inferredDateTarget ?? _filterState.dateTarget);
    final effectiveMonth = _filterState.specificMonth ?? parsed.inferredMonth;

    final fileTypeFilters = mergedCategories
        .where((f) => f.isFileTypeFilter)
        .toSet();
    final storageFilters = mergedCategories
        .where((f) => f.isStorageFilter)
        .toSet();
    final requireFavorites = mergedCategories.contains(
      DocumentSearchFilter.favorites,
    );
    final requireRecent = mergedCategories.contains(
      DocumentSearchFilter.recentlyOpened,
    );

    final extraBoost = <String, double>{};
    if (parsed.sortByRecent || requireRecent) {
      for (int i = 0; i < _recentlyOpenedIds.length; i++) {
        extraBoost[_recentlyOpenedIds[i]] = (50 - i).clamp(1, 50).toDouble();
      }
    }

    final response = indexManager.search(
      query: parsed.residualKeywords,
      extraBoostById: extraBoost,
      referenceNow: now,
      predicate: (rec) {
        final doc = rec.entry.item;
        if (requireFavorites && !_favoriteIds.contains(doc.id)) {
          return false;
        }
        if (fileTypeFilters.isNotEmpty &&
            !fileTypeFilters.any((f) => _matchesTypeFilter(doc, f))) {
          return false;
        }
        if (storageFilters.isNotEmpty &&
            !storageFilters.any((f) => _matchesStorageFilter(doc, f))) {
          return false;
        }
        if (!effectiveSize.matches(doc.fileSizeBytes)) {
          return false;
        }
        if (!_matchesDateFilter(
          doc,
          filter: effectiveDate,
          target: effectiveDateTarget,
          specificMonth: effectiveMonth,
          specificYear: _filterState.specificYear,
          customRange: _filterState.customRange,
          now: now,
        )) {
          return false;
        }
        return true;
      },
    );

    final sortedResults = List<UnifiedSearchResult<DocumentModel>>.from(
      response.results,
    );
    if ((parsed.sortByRecent || requireRecent) &&
        parsed.residualKeywords.trim().isEmpty) {
      sortedResults.sort((a, b) {
        final recentIdxA = _recentlyOpenedIds.indexOf(a.id);
        final recentIdxB = _recentlyOpenedIds.indexOf(b.id);
        if (recentIdxA != -1 || recentIdxB != -1) {
          if (recentIdxA == -1) return 1;
          if (recentIdxB == -1) return -1;
          return recentIdxA.compareTo(recentIdxB);
        }
        return b.item.updatedAt.compareTo(a.item.updatedAt);
      });
    }

    final totalCount = sortedResults.length;
    final visible = sortedResults.take(_loadedCount).toList();
    final hasMore = visible.length < totalCount;

    return DocumentSearchExecution(
      parsedQuery: parsed,
      allResults: sortedResults,
      pagedResults: visible,
      totalCount: totalCount,
      hasMore: hasMore,
      didYouMean: response.didYouMean,
      alternativeKeywords: response.alternativeKeywords,
      elapsedMs: response.elapsedMs,
    );
  }

  /// Translates natural-language user searches locally into structured filters
  /// plus residual keywords without calling any remote AI/API.
  static ParsedDocumentQuery parseNaturalLanguageQuery(
    String rawQuery, {
    DateTime? now,
  }) {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) {
      return const ParsedDocumentQuery(originalQuery: '', residualKeywords: '');
    }

    var working = trimmed.toLowerCase();
    final inferredFilters = <DocumentSearchFilter>{};
    final labels = <String>[];
    DocumentSizeFilter? inferredSize;
    DocumentDateFilter? inferredDate;
    DocumentDateTarget? inferredTarget;
    int? inferredMonth;
    bool sortByRecent = false;

    void stripPattern(RegExp regex) {
      working = working.replaceAll(regex, ' ');
    }

    // 1. Compound & File-type phrases
    final typeMatchers =
        <({RegExp pattern, DocumentSearchFilter filter, String label})>[
          (
            pattern: RegExp(r'\b(pdf documents?|pdf files?|pdfs|pdf)\b'),
            filter: DocumentSearchFilter.pdf,
            label: 'PDF',
          ),
          (
            pattern: RegExp(r'\b(word documents?|word files?|docx|doc)\b'),
            filter: DocumentSearchFilter.word,
            label: 'Word',
          ),
          (
            pattern: RegExp(
              r'\b(excel spreadsheets?|excel sheets?|spreadsheets?|workbooks?|xlsx|xls)\b',
            ),
            filter: DocumentSearchFilter.excel,
            label: 'Excel',
          ),
          (
            pattern: RegExp(
              r'\b(powerpoint presentations?|presentations?|slides|pptx|ppt)\b',
            ),
            filter: DocumentSearchFilter.powerpoint,
            label: 'PowerPoint',
          ),
          (
            pattern: RegExp(
              r'\b(images?|photos?|pictures?|png|jpe?g|webp|scans?)\b',
            ),
            filter: DocumentSearchFilter.images,
            label: 'Images',
          ),
          (
            pattern: RegExp(r'\b(text files?|plain text|txt|csv)\b'),
            filter: DocumentSearchFilter.text,
            label: 'Text',
          ),
          (
            pattern: RegExp(r'\b(local drafts?|drafts?)\b'),
            filter: DocumentSearchFilter.drafts,
            label: 'Drafts',
          ),
        ];

    for (final m in typeMatchers) {
      if (m.pattern.hasMatch(working)) {
        inferredFilters.add(m.filter);
        labels.add(m.label);
        stripPattern(m.pattern);
      }
    }
    // Check standalone "word" only when accompanied by search/file context or plural/adjective
    final standaloneWord = RegExp(r'\bword\b');
    if (standaloneWord.hasMatch(working) &&
        RegExp(r'\b(find|show|all|my|get|open|document|documents|file|files)\b')
            .hasMatch(trimmed.toLowerCase())) {
      inferredFilters.add(DocumentSearchFilter.word);
      if (!labels.contains('Word')) labels.add('Word');
      stripPattern(standaloneWord);
    }

    // 2. Storage location & personalized intents
    final cloudRegex = RegExp(
      r'\b(cloud vault|cloud documents?|cloud files?|online documents?|synced|cloud)\b',
    );
    if (cloudRegex.hasMatch(working)) {
      inferredFilters.add(DocumentSearchFilter.cloudVault);
      labels.add('Cloud Vault');
      stripPattern(cloudRegex);
    }

    final localRegex = RegExp(
      r'\b(local vault|local documents?|local files?|on device|offline files?)\b',
    );
    if (localRegex.hasMatch(working)) {
      inferredFilters.add(DocumentSearchFilter.localVault);
      labels.add('Local Vault');
      stripPattern(localRegex);
    }

    final recentRegex = RegExp(
      r'\b(recently opened|recent documents?|recent files?|latest files?|recent)\b',
    );
    if (recentRegex.hasMatch(working)) {
      inferredFilters.add(DocumentSearchFilter.recentlyOpened);
      sortByRecent = true;
      labels.add('Recently Opened');
      stripPattern(recentRegex);
    }

    final favRegex = RegExp(r'\b(favorites?|starred)\b');
    if (favRegex.hasMatch(working)) {
      inferredFilters.add(DocumentSearchFilter.favorites);
      labels.add('Favorites');
      stripPattern(favRegex);
    }

    // 3. Size phrases
    final largeRegex = RegExp(
      r'\b(large files?|big files?|heavy files?|large|big)\b',
    );
    final mediumRegex = RegExp(r'\b(medium files?|medium sized)\b');
    final smallRegex = RegExp(r'\b(small files?|tiny files?)\b');
    if (largeRegex.hasMatch(working)) {
      inferredSize = DocumentSizeFilter.largeOver10Mb;
      labels.add('> 10 MB');
      stripPattern(largeRegex);
    } else if (mediumRegex.hasMatch(working)) {
      inferredSize = DocumentSizeFilter.medium1To10Mb;
      labels.add('1 – 10 MB');
      stripPattern(mediumRegex);
    } else if (smallRegex.hasMatch(working)) {
      inferredSize = DocumentSizeFilter.smallUnder1Mb;
      labels.add('< 1 MB');
      stripPattern(smallRegex);
    }

    // 4. Date target & date ranges
    if (RegExp(r'\bcreated\b').hasMatch(working)) {
      inferredTarget = DocumentDateTarget.created;
      stripPattern(RegExp(r'\bcreated\b'));
    } else if (RegExp(r'\b(modified|updated|edited)\b').hasMatch(working)) {
      inferredTarget = DocumentDateTarget.modified;
      stripPattern(RegExp(r'\b(modified|updated|edited)\b'));
    }

    final todayRegex = RegExp(r'\btoday\b');
    final weekRegex = RegExp(
      r'\b(this week|last 7 days|past 7 days|past week)\b',
    );
    final monthCurrentRegex = RegExp(r'\bthis month\b');
    final last30Regex = RegExp(r'\b(last 30 days|past 30 days|past month)\b');

    if (todayRegex.hasMatch(working)) {
      inferredDate = DocumentDateFilter.today;
      labels.add('Today');
      stripPattern(todayRegex);
    } else if (weekRegex.hasMatch(working)) {
      inferredDate = DocumentDateFilter.last7Days;
      labels.add('Last 7 Days');
      stripPattern(weekRegex);
    } else if (monthCurrentRegex.hasMatch(working)) {
      inferredDate = DocumentDateFilter.thisMonth;
      labels.add('This Month');
      stripPattern(monthCurrentRegex);
    } else if (last30Regex.hasMatch(working)) {
      inferredDate = DocumentDateFilter.last30Days;
      labels.add('Last 30 Days');
      stripPattern(last30Regex);
    } else {
      for (final entry in _monthRegexes.entries) {
        if (entry.value.hasMatch(working)) {
          inferredDate = DocumentDateFilter.specificMonth;
          inferredMonth = entry.key;
          labels.add(_monthNames[entry.key] ?? '');
          stripPattern(entry.value);
          break;
        }
      }
    }

    // 5. Strip natural-language filler verbs / pronouns leaving residual subject words
    final fillerPattern = RegExp(
      r'\b(find|show|all|search|get|open|list|give|look|for|my|me|the|a|an|in|on|from|with|documents?|files?|please)\b',
    );
    stripPattern(fillerPattern);

    final residual = working.replaceAll(RegExp(r'\s+'), ' ').trim();

    return ParsedDocumentQuery(
      originalQuery: trimmed,
      residualKeywords: residual,
      inferredFilters: inferredFilters,
      inferredSizeFilter: inferredSize,
      inferredDateFilter: inferredDate,
      inferredDateTarget: inferredTarget,
      inferredMonth: inferredMonth,
      sortByRecent: sortByRecent,
      interpretedLabels: labels,
    );
  }

  static String _resolvedExtension(DocumentModel doc) {
    if (doc.fileExtension != null && doc.fileExtension!.isNotEmpty) {
      return doc.fileExtension!.toLowerCase();
    }
    final dot = doc.fileName.lastIndexOf('.');
    if (dot != -1 && dot < doc.fileName.length - 1) {
      return doc.fileName.substring(dot + 1).toLowerCase();
    }
    return '';
  }

  static bool _matchesTypeFilter(
    DocumentModel doc,
    DocumentSearchFilter filter,
  ) {
    switch (filter) {
      case DocumentSearchFilter.pdf:
        return doc.isPdf;
      case DocumentSearchFilter.word:
        final ext = _resolvedExtension(doc);
        final lowerName = doc.fileName.toLowerCase();
        return ext == 'doc' ||
            ext == 'docx' ||
            ext == 'rtf' ||
            lowerName.endsWith('.doc') ||
            lowerName.endsWith('.docx') ||
            lowerName.endsWith('.rtf') ||
            doc.mimeType.contains('word') ||
            doc.mimeType.contains('msword');
      case DocumentSearchFilter.excel:
        return doc.isExcel;
      case DocumentSearchFilter.powerpoint:
        return doc.isPowerPoint;
      case DocumentSearchFilter.images:
        return doc.isImage;
      case DocumentSearchFilter.text:
        return doc.isText;
      case DocumentSearchFilter.drafts:
        return doc.isLocalDraft;
      default:
        return true;
    }
  }

  static bool _matchesStorageFilter(
    DocumentModel doc,
    DocumentSearchFilter filter,
  ) {
    switch (filter) {
      case DocumentSearchFilter.localVault:
        return doc.isLocallyAvailable;
      case DocumentSearchFilter.cloudVault:
        return doc.isCloudAvailable;
      default:
        return true;
    }
  }

  static bool _matchesDateFilter(
    DocumentModel doc, {
    required DocumentDateFilter filter,
    required DocumentDateTarget target,
    int? specificMonth,
    int? specificYear,
    DateTimeRange? customRange,
    required DateTime now,
  }) {
    if (filter == DocumentDateFilter.any) return true;
    final date = target == DocumentDateTarget.created
        ? doc.createdAt
        : doc.updatedAt;

    switch (filter) {
      case DocumentDateFilter.any:
        return true;
      case DocumentDateFilter.today:
        return date.year == now.year &&
            date.month == now.month &&
            date.day == now.day;
      case DocumentDateFilter.last7Days:
        final cutoff = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(const Duration(days: 7));
        return !date.isBefore(cutoff);
      case DocumentDateFilter.last30Days:
        final cutoff = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(const Duration(days: 30));
        return !date.isBefore(cutoff);
      case DocumentDateFilter.thisMonth:
        return date.year == now.year && date.month == now.month;
      case DocumentDateFilter.specificMonth:
        if (specificMonth == null) return true;
        final yearOk = specificYear == null || date.year == specificYear;
        return date.month == specificMonth && yearOk;
      case DocumentDateFilter.customRange:
        if (customRange == null) return true;
        final start = DateTime(
          customRange.start.year,
          customRange.start.month,
          customRange.start.day,
        );
        final end = DateTime(
          customRange.end.year,
          customRange.end.month,
          customRange.end.day,
          23,
          59,
          59,
          999,
        );
        return !date.isBefore(start) && !date.isAfter(end);
    }
  }

  static const Map<int, String> _monthNames = {
    1: 'January',
    2: 'February',
    3: 'March',
    4: 'April',
    5: 'May',
    6: 'June',
    7: 'July',
    8: 'August',
    9: 'September',
    10: 'October',
    11: 'November',
    12: 'December',
  };

  static final Map<int, RegExp> _monthRegexes = {
    1: RegExp(r'\b(january|jan)\b'),
    2: RegExp(r'\b(february|feb)\b'),
    3: RegExp(r'\b(march|mar)\b'),
    4: RegExp(r'\b(april|apr)\b'),
    5: RegExp(r'\bmay\b'),
    6: RegExp(r'\b(june|jun)\b'),
    7: RegExp(r'\b(july|jul)\b'),
    8: RegExp(r'\b(august|aug)\b'),
    9: RegExp(r'\b(september|sept|sep)\b'),
    10: RegExp(r'\b(october|oct)\b'),
    11: RegExp(r'\b(november|nov)\b'),
    12: RegExp(r'\b(december|dec)\b'),
  };

  @override
  void dispose() {
    _debouncer.cancel();
    filterController.removeListener(_onFilterControllerChanged);
    filterController.dispose();
    super.dispose();
  }
}

/// Complete search execution summary returned by [DocumentSearchProvider.executeSearch].
class DocumentSearchExecution {
  final ParsedDocumentQuery parsedQuery;
  final List<UnifiedSearchResult<DocumentModel>> allResults;
  final List<UnifiedSearchResult<DocumentModel>> pagedResults;
  final int totalCount;
  final bool hasMore;
  final String? didYouMean;
  final List<String> alternativeKeywords;
  final int elapsedMs;

  const DocumentSearchExecution({
    required this.parsedQuery,
    required this.allResults,
    required this.pagedResults,
    required this.totalCount,
    required this.hasMore,
    this.didYouMean,
    this.alternativeKeywords = const [],
    this.elapsedMs = 0,
  });
}
