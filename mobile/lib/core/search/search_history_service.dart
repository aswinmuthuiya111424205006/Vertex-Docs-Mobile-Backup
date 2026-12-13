import 'package:shared_preferences/shared_preferences.dart';

/// Isolated domain keys so Document search history and Tool search history
/// never bleed into each other.
enum SearchHistoryDomain { documents, tools }

/// Offline-only search history & privacy manager backed by SharedPreferences.
/// Never logs search queries and never transmits history to any backend.
class SearchHistoryService {
  static const String _toolRecentSearchesKey =
      'vertex_pdf_tool_recent_searches_v1';
  static const String _toolHistoryEnabledKey =
      'vertex_pdf_tool_search_history_enabled_v1';

  static const String _docRecentSearchesPrefix =
      'vertex_doc_recent_searches_v1';
  static const String _docHistoryEnabledPrefix =
      'vertex_doc_search_history_enabled_v1';

  static const int maxRecentSearches = 10;

  static String _historyKey(SearchHistoryDomain domain, String? userId) {
    if (domain == SearchHistoryDomain.tools) {
      return _toolRecentSearchesKey;
    }
    if (userId != null && userId.isNotEmpty) {
      return '${_docRecentSearchesPrefix}_$userId';
    }
    return _docRecentSearchesPrefix;
  }

  static String _enabledKey(SearchHistoryDomain domain, String? userId) {
    if (domain == SearchHistoryDomain.tools) {
      return _toolHistoryEnabledKey;
    }
    if (userId != null && userId.isNotEmpty) {
      return '${_docHistoryEnabledPrefix}_$userId';
    }
    return _docHistoryEnabledPrefix;
  }

  static Future<bool> isHistoryEnabled(
    SearchHistoryDomain domain, {
    String? userId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_enabledKey(domain, userId)) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setHistoryEnabled(
    SearchHistoryDomain domain,
    bool enabled, {
    String? userId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_enabledKey(domain, userId), enabled);
    } catch (_) {}
  }

  static Future<List<String>> getRecentSearches(
    SearchHistoryDomain domain, {
    String? userId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_historyKey(domain, userId)) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<List<String>> recordSearchQuery(
    SearchHistoryDomain domain,
    String query, {
    required bool historyEnabled,
    String? userId,
  }) async {
    final clean = query.trim();
    if (!historyEnabled || clean.length < 2) {
      return getRecentSearches(domain, userId: userId);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _historyKey(domain, userId);
      final current = List<String>.from(
        prefs.getStringList(key) ?? const <String>[],
      );
      current.removeWhere((e) => e.toLowerCase() == clean.toLowerCase());
      current.insert(0, clean);
      final trimmed = current.take(maxRecentSearches).toList();
      await prefs.setStringList(key, trimmed);
      return trimmed;
    } catch (_) {
      return const [];
    }
  }

  static Future<List<String>> removeSearchQuery(
    SearchHistoryDomain domain,
    String query, {
    String? userId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _historyKey(domain, userId);
      final current = List<String>.from(
        prefs.getStringList(key) ?? const <String>[],
      );
      current.removeWhere((e) => e.toLowerCase() == query.trim().toLowerCase());
      await prefs.setStringList(key, current);
      return current;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> clearSearchHistory(
    SearchHistoryDomain domain, {
    String? userId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_historyKey(domain, userId));
    } catch (_) {}
  }
}
