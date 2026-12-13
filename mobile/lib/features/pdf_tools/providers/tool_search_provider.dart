import 'package:flutter/foundation.dart';

import '../../../core/search/search_filter_controller.dart';
import '../../../core/search/search_history_service.dart';
import '../../../core/search/search_index_manager.dart';
import '../../../core/search/unified_search_service.dart';
import '../services/smart_tool_search_engine.dart';
import '../services/tool_search_preferences.dart';

/// Domain B provider connecting PDF & Document Tools to the centralized
/// [UnifiedSearchService], [SearchIndexManager], [SearchFilterController], and
/// [SearchHistoryService] architecture.
class ToolSearchProvider extends ChangeNotifier {
  final SmartToolSearchEngine<Object> _engine = SmartToolSearchEngine<Object>();
  final SearchFilterController<ToolSearchFilter> filterController =
      SearchFilterController<ToolSearchFilter>(
        allFilterValue: ToolSearchFilter.allTools,
      );
  final SearchDebouncer _debouncer = SearchDebouncer(
    delay: const Duration(milliseconds: 220),
  );

  List<SearchableToolDescriptor<Object>> _tools = const [];
  String _query = '';
  bool _showAllResults = false;
  bool _prefsLoaded = false;

  Set<String> _favoriteTitles = <String>{};
  List<String> _recentToolTitles = <String>[];
  List<String> _recentSearches = <String>[];
  Map<String, int> _usageCounts = <String, int>{};
  bool _historyEnabled = true;

  ToolSearchProvider() {
    filterController.addListener(_onFiltersChanged);
  }

  SearchIndexManager<SearchableToolDescriptor<Object>> get indexManager =>
      _engine.indexManager;

  String get query => _query;
  bool get showAllResults => _showAllResults;
  Set<ToolSearchFilter> get activeFilters => filterController.selectedFilters
      .where((f) => f != ToolSearchFilter.allTools)
      .toSet();
  int get activeFilterCount => filterController.activeFilterCount;
  Set<String> get favoriteTitles => Set<String>.unmodifiable(_favoriteTitles);
  List<String> get recentToolTitles =>
      List<String>.unmodifiable(_recentToolTitles);
  List<String> get recentSearches => List<String>.unmodifiable(_recentSearches);
  Map<String, int> get usageCounts =>
      Map<String, int>.unmodifiable(_usageCounts);
  bool get historyEnabled => _historyEnabled;
  bool get isSearchActive =>
      _query.trim().isNotEmpty || filterController.hasActiveFilters;

  void _onFiltersChanged() {
    _showAllResults = false;
    notifyListeners();
  }

  /// Registers the UI's tools into the shared [SearchIndexManager] and loads
  /// offline preferences once.
  Future<void> initialize({
    required List<SearchableToolDescriptor<Object>> tools,
  }) async {
    syncTools(tools);
    if (!_prefsLoaded) {
      _prefsLoaded = true;
      await loadPreferences();
    }
  }

  void syncTools(List<SearchableToolDescriptor<Object>> tools) {
    _tools = tools;
    _engine.indexManager.replaceAll(
      tools,
      adapter: (t) => SearchableEntry<SearchableToolDescriptor<Object>>(
        id: t.title.trim().toLowerCase(),
        title: t.title,
        description: t.description,
        metadataText: '${t.categoryName} ${t.badge}',
        keywords: [...t.inputFormats, ...t.outputFormats],
        isFavorite: _favoriteTitles.contains(t.title),
        usageCount: _usageCounts[t.title] ?? 0,
        item: t,
      ),
    );
  }

  Future<void> loadPreferences() async {
    final snapshot = await ToolSearchPreferences.loadAll();
    _favoriteTitles = Set<String>.from(snapshot.favoriteTitles);
    _recentToolTitles = List<String>.from(snapshot.recentToolTitles);
    _recentSearches = List<String>.from(snapshot.recentSearches);
    _usageCounts = Map<String, int>.from(snapshot.usageCounts);
    _historyEnabled = snapshot.historyEnabled;
    if (_tools.isNotEmpty) {
      syncTools(_tools);
    }
    notifyListeners();
  }

  void setQueryDebounced(String val) {
    final trimmed = val.trim();
    if (trimmed.isEmpty) {
      _debouncer.cancel();
      if (_query.isNotEmpty || _showAllResults) {
        _query = '';
        _showAllResults = false;
        notifyListeners();
      }
      return;
    }

    _debouncer.run(() {
      _query = val;
      _showAllResults = false;
      notifyListeners();
    });
  }

  void setQueryImmediate(String val) {
    _debouncer.cancel();
    _query = val;
    _showAllResults = false;
    notifyListeners();
  }

  Future<void> submitQuery(String val) async {
    _debouncer.cancel();
    _query = val;
    _showAllResults = false;
    notifyListeners();
    if (val.trim().length >= 2) {
      _recentSearches = await SearchHistoryService.recordSearchQuery(
        SearchHistoryDomain.tools,
        val,
        historyEnabled: _historyEnabled,
      );
      notifyListeners();
    }
  }

  void clearSearch({bool clearFilters = false}) {
    _debouncer.cancel();
    _query = '';
    _showAllResults = false;
    if (clearFilters) {
      filterController.reset();
    } else {
      notifyListeners();
    }
  }

  void toggleShowAllResults() {
    _showAllResults = !_showAllResults;
    notifyListeners();
  }

  void setFilters(Set<ToolSearchFilter> filters) {
    filterController.setFilters(filters);
  }

  void removeFilter(ToolSearchFilter filter) {
    filterController.toggleFilter(filter);
  }

  Future<void> toggleFavorite(String title) async {
    if (_favoriteTitles.contains(title)) {
      _favoriteTitles.remove(title);
    } else {
      _favoriteTitles.add(title);
    }
    notifyListeners();
    await ToolSearchPreferences.saveFavorites(_favoriteTitles);
  }

  Future<void> markToolOpened(String title) async {
    if (_query.trim().length >= 2) {
      _recentSearches = await SearchHistoryService.recordSearchQuery(
        SearchHistoryDomain.tools,
        _query,
        historyEnabled: _historyEnabled,
      );
    }
    _recentToolTitles.remove(title);
    _recentToolTitles.insert(0, title);
    if (_recentToolTitles.length > ToolSearchPreferences.maxRecentTools) {
      _recentToolTitles = _recentToolTitles.sublist(
        0,
        ToolSearchPreferences.maxRecentTools,
      );
    }
    _usageCounts[title] = (_usageCounts[title] ?? 0) + 1;
    notifyListeners();

    await Future.wait([
      ToolSearchPreferences.saveRecentTools(_recentToolTitles),
      ToolSearchPreferences.saveUsageCounts(_usageCounts),
    ]);
  }

  Future<void> removeRecentSearch(String query) async {
    _recentSearches = await SearchHistoryService.removeSearchQuery(
      SearchHistoryDomain.tools,
      query,
    );
    notifyListeners();
  }

  Future<void> clearRecentSearches() async {
    await SearchHistoryService.clearSearchHistory(SearchHistoryDomain.tools);
    _recentSearches = <String>[];
    notifyListeners();
  }

  Future<void> setHistoryEnabled(bool enabled) async {
    await SearchHistoryService.setHistoryEnabled(
      SearchHistoryDomain.tools,
      enabled,
    );
    _historyEnabled = enabled;
    if (!enabled) {
      await SearchHistoryService.clearSearchHistory(SearchHistoryDomain.tools);
      _recentSearches = <String>[];
    }
    notifyListeners();
  }

  ToolSearchResponse<Object> executeSearch([
    List<SearchableToolDescriptor<Object>>? overrideTools,
  ]) {
    final target = overrideTools ?? _tools;
    return _engine.search(
      tools: target,
      query: _query,
      activeFilters: activeFilters,
      favoriteTitles: _favoriteTitles,
      recentTitles: _recentToolTitles,
      usageCounts: _usageCounts,
    );
  }

  List<SearchableToolDescriptor<Object>> getPopularTools([
    List<SearchableToolDescriptor<Object>>? overrideTools,
  ]) {
    return _engine.getPopularTools(
      overrideTools ?? _tools,
      usageCounts: _usageCounts,
    );
  }

  @override
  void dispose() {
    _debouncer.cancel();
    filterController.removeListener(_onFiltersChanged);
    filterController.dispose();
    super.dispose();
  }
}
