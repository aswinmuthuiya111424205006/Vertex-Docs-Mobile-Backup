import 'unified_search_service.dart';

/// Cached, incrementally updatable search index manager shared across domains.
/// Avoids re-tokenizing large collections on every keystroke and updates O(1)
/// when individual items are added, renamed, or deleted.
class SearchIndexManager<T> {
  final Map<String, NormalizedSearchRecord<T>> _recordsById = {};
  final List<String> _orderedIds = [];
  int _version = 0;

  /// Monotonically incremented whenever indexed items change.
  int get version => _version;

  int get length => _recordsById.length;
  bool get isEmpty => _recordsById.isEmpty;
  bool get isNotEmpty => _recordsById.isNotEmpty;

  Iterable<NormalizedSearchRecord<T>> get records sync* {
    for (final id in _orderedIds) {
      final rec = _recordsById[id];
      if (rec != null) yield rec;
    }
  }

  NormalizedSearchRecord<T>? getById(String id) => _recordsById[id];

  /// Replaces the full index in one pass.
  void replaceAll(
    Iterable<T> items, {
    required SearchableEntry<T> Function(T item) adapter,
  }) {
    _recordsById.clear();
    _orderedIds.clear();
    for (final item in items) {
      final entry = adapter(item);
      if (!_recordsById.containsKey(entry.id)) {
        _orderedIds.add(entry.id);
      }
      _recordsById[entry.id] = UnifiedSearchService.buildNormalizedRecord(
        entry,
      );
    }
    _version++;
  }

  /// Incrementally inserts or updates a single item (e.g. after rename,
  /// favorite toggle, cloud upload, or metadata edit) without rebuilding the
  /// rest of the index.
  void upsertItem(
    T item, {
    required SearchableEntry<T> Function(T item) adapter,
    bool prependIfNew = false,
  }) {
    final entry = adapter(item);
    final isNew = !_recordsById.containsKey(entry.id);
    _recordsById[entry.id] = UnifiedSearchService.buildNormalizedRecord(entry);
    if (isNew) {
      if (prependIfNew) {
        _orderedIds.insert(0, entry.id);
      } else {
        _orderedIds.add(entry.id);
      }
    }
    _version++;
  }

  /// Convenience alias for updating an existing renamed or edited item.
  void updateItem(
    T item, {
    required SearchableEntry<T> Function(T item) adapter,
  }) {
    upsertItem(item, adapter: adapter, prependIfNew: true);
  }

  /// Incrementally removes an item by ID without re-indexing other items.
  bool removeById(String id) {
    final removed = _recordsById.remove(id);
    if (removed != null) {
      _orderedIds.remove(id);
      _version++;
      return true;
    }
    return false;
  }

  void clear() {
    if (_recordsById.isEmpty) return;
    _recordsById.clear();
    _orderedIds.clear();
    _version++;
  }

  /// Queries only items matching [predicate] (if provided) and delegates
  /// scoring to [UnifiedSearchService.searchRecords].
  UnifiedSearchResponse<T> search({
    required String query,
    bool Function(NormalizedSearchRecord<T> record)? predicate,
    Map<String, double> extraBoostById = const {},
    List<String> expandedSynonymIds = const [],
    List<String> fallbackSuggestions = const [],
    DateTime? referenceNow,
  }) {
    final filtered = predicate == null ? records : records.where(predicate);

    return UnifiedSearchService.searchRecords<T>(
      records: filtered,
      query: query,
      extraBoostById: extraBoostById,
      expandedSynonymIds: expandedSynonymIds,
      fallbackSuggestions: fallbackSuggestions,
      referenceNow: referenceNow,
    );
  }
}
