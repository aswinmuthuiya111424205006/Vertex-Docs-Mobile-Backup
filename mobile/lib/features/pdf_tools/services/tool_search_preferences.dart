import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/search/search_history_service.dart';

/// Local-only persistence for PDF & Document tool search analytics & personalization.
/// Never transmits search queries or usage telemetry to any external backend.
class ToolSearchPreferences {
  static const String favoritesKey = 'vertex_pdf_tools_favorites_v2';
  static const String recentToolsKey = 'vertex_pdf_tools_recent_v2';
  static const String recentSearchesKey = 'vertex_pdf_tool_recent_searches_v1';
  static const String usageCountsKey = 'vertex_pdf_tool_usage_counts_v1';
  static const String historyEnabledKey =
      'vertex_pdf_tool_search_history_enabled_v1';
  static const int maxRecentTools = 8;
  static const int maxRecentSearches = 8;

  static Future<ToolSearchSnapshot> loadAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final favs = (prefs.getStringList(favoritesKey) ?? const <String>[])
          .toSet();
      final recentTools =
          prefs.getStringList(recentToolsKey) ?? const <String>[];
      final recentSearches =
          prefs.getStringList(recentSearchesKey) ?? const <String>[];
      final historyEnabled = prefs.getBool(historyEnabledKey) ?? true;
      final countsJson = prefs.getString(usageCountsKey);
      final usageCounts = <String, int>{};
      if (countsJson != null && countsJson.isNotEmpty) {
        final decoded = jsonDecode(countsJson);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is num) usageCounts[k.toString()] = v.toInt();
          });
        }
      }
      return ToolSearchSnapshot(
        favoriteTitles: favs,
        recentToolTitles: List<String>.from(recentTools),
        recentSearches: List<String>.from(recentSearches),
        usageCounts: usageCounts,
        historyEnabled: historyEnabled,
      );
    } catch (_) {
      return const ToolSearchSnapshot();
    }
  }

  static Future<void> saveFavorites(Set<String> titles) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(favoritesKey, titles.toList());
    } catch (_) {}
  }

  static Future<void> saveRecentTools(List<String> titles) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        recentToolsKey,
        titles.take(maxRecentTools).toList(),
      );
    } catch (_) {}
  }

  static Future<void> saveUsageCounts(Map<String, int> counts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(usageCountsKey, jsonEncode(counts));
    } catch (_) {}
  }

  static Future<List<String>> recordSearchQuery(
    String query, {
    required bool historyEnabled,
  }) {
    return SearchHistoryService.recordSearchQuery(
      SearchHistoryDomain.tools,
      query,
      historyEnabled: historyEnabled,
    );
  }

  static Future<List<String>> getRecentSearches() {
    return SearchHistoryService.getRecentSearches(SearchHistoryDomain.tools);
  }

  static Future<List<String>> removeSearchQuery(String query) {
    return SearchHistoryService.removeSearchQuery(
      SearchHistoryDomain.tools,
      query,
    );
  }

  static Future<void> clearRecentSearches() {
    return SearchHistoryService.clearSearchHistory(SearchHistoryDomain.tools);
  }

  static Future<void> setHistoryEnabled(bool enabled) async {
    await SearchHistoryService.setHistoryEnabled(
      SearchHistoryDomain.tools,
      enabled,
    );
    if (!enabled) {
      await SearchHistoryService.clearSearchHistory(SearchHistoryDomain.tools);
    }
  }

  static Future<void> clearRecentToolsAndStats() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(recentToolsKey);
      await prefs.remove(usageCountsKey);
      await prefs.remove(recentSearchesKey);
    } catch (_) {}
  }
}

class ToolSearchSnapshot {
  final Set<String> favoriteTitles;
  final List<String> recentToolTitles;
  final List<String> recentSearches;
  final Map<String, int> usageCounts;
  final bool historyEnabled;

  const ToolSearchSnapshot({
    this.favoriteTitles = const {},
    this.recentToolTitles = const [],
    this.recentSearches = const [],
    this.usageCounts = const {},
    this.historyEnabled = true,
  });
}
