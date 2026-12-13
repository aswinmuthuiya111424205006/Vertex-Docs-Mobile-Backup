import 'package:flutter/foundation.dart';

/// Generic multi-select filter state controller reused by both Document Search
/// and Tool Search domains.
class SearchFilterController<F extends Enum> extends ChangeNotifier {
  final F? allFilterValue;
  late Set<F> _selectedFilters;

  SearchFilterController({this.allFilterValue, Set<F>? initialFilters}) {
    _selectedFilters = Set<F>.from(initialFilters ?? const {});
    if (_selectedFilters.isEmpty && allFilterValue != null) {
      _selectedFilters.add(allFilterValue as F);
    }
  }

  Set<F> get selectedFilters => Set<F>.unmodifiable(_selectedFilters);

  bool isSelected(F filter) => _selectedFilters.contains(filter);

  bool get hasActiveFilters {
    if (allFilterValue == null) return _selectedFilters.isNotEmpty;
    return _selectedFilters.any((f) => f != allFilterValue);
  }

  int get activeFilterCount {
    if (allFilterValue == null) return _selectedFilters.length;
    return _selectedFilters.where((f) => f != allFilterValue).length;
  }

  void toggleFilter(F filter) {
    final allVal = allFilterValue;
    if (allVal != null && filter == allVal) {
      _selectedFilters = {allVal};
      notifyListeners();
      return;
    }
    if (allVal != null) {
      _selectedFilters.remove(allVal);
    }
    if (_selectedFilters.contains(filter)) {
      _selectedFilters.remove(filter);
      if (_selectedFilters.isEmpty && allVal != null) {
        _selectedFilters.add(allVal);
      }
    } else {
      _selectedFilters.add(filter);
    }
    notifyListeners();
  }

  void setFilters(Set<F> filters) {
    final next = Set<F>.from(filters);
    final allVal = allFilterValue;
    if (next.isEmpty && allVal != null) {
      next.add(allVal);
    } else if (next.length > 1 && allVal != null) {
      next.remove(allVal);
    }
    _selectedFilters = next;
    notifyListeners();
  }

  void reset() {
    final allVal = allFilterValue;
    _selectedFilters = allVal != null ? {allVal} : <F>{};
    notifyListeners();
  }
}
