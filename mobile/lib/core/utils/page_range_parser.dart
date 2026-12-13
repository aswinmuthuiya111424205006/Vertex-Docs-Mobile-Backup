/// Utility to parse, validate, and format PDF page ranges and page selection strings.
class PageRangeParser {
  /// Parses a comma-separated range string (e.g. "1-3, 5, 7-9") into a unique, sorted list of 1-based page numbers.
  static List<int> parse(String input, int maxPages) {
    if (input.trim().isEmpty || maxPages <= 0) return [];

    final Set<int> result = {};
    final parts = input
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty);

    for (final part in parts) {
      if (part.contains('-')) {
        final bounds = part
            .split('-')
            .map((s) => int.tryParse(s.trim()))
            .toList();
        if (bounds.length == 2 && bounds[0] != null && bounds[1] != null) {
          final start = bounds[0]!;
          final end = bounds[1]!;
          if (start <= end && start >= 1 && end <= maxPages) {
            for (int p = start; p <= end; p++) {
              result.add(p);
            }
          }
        }
      } else {
        final p = int.tryParse(part);
        if (p != null && p >= 1 && p <= maxPages) {
          result.add(p);
        }
      }
    }

    final list = result.toList()..sort();
    return list;
  }

  /// Parses input into groups of page ranges for multi-part splitting (e.g. "1-2, 3-5" -> [[1,2], [3,4,5]]).
  static List<List<int>> parseGroups(String input, int maxPages) {
    if (input.trim().isEmpty || maxPages <= 0) return [];

    final List<List<int>> groups = [];
    final parts = input
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty);

    for (final part in parts) {
      final group = <int>[];
      if (part.contains('-')) {
        final bounds = part
            .split('-')
            .map((s) => int.tryParse(s.trim()))
            .toList();
        if (bounds.length == 2 && bounds[0] != null && bounds[1] != null) {
          final start = bounds[0]!;
          final end = bounds[1]!;
          if (start <= end && start >= 1 && end <= maxPages) {
            for (int p = start; p <= end; p++) {
              group.add(p);
            }
          }
        }
      } else {
        final p = int.tryParse(part);
        if (p != null && p >= 1 && p <= maxPages) {
          group.add(p);
        }
      }
      if (group.isNotEmpty) {
        groups.add(group);
      }
    }

    return groups;
  }

  /// Validates whether a range string is syntactically sound and within 1..maxPages bounds.
  static String? validate(String input, int maxPages) {
    if (input.trim().isEmpty) {
      return 'Please enter page numbers or ranges (e.g. 1-3, 5)';
    }

    final parts = input
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty);
    if (parts.isEmpty) return 'Invalid range format';

    for (final part in parts) {
      if (part.contains('-')) {
        final bounds = part
            .split('-')
            .map((s) => int.tryParse(s.trim()))
            .toList();
        if (bounds.length != 2 || bounds[0] == null || bounds[1] == null) {
          return 'Invalid range syntax in "$part"';
        }
        final start = bounds[0]!;
        final end = bounds[1]!;
        if (start < 1) return 'Page numbers must start from 1';
        if (end > maxPages)
          return 'Page $end exceeds document length ($maxPages pages)';
        if (start > end)
          return 'Range start ($start) cannot be greater than end ($end)';
      } else {
        final p = int.tryParse(part);
        if (p == null) return 'Invalid page number "$part"';
        if (p < 1) return 'Page numbers must start from 1';
        if (p > maxPages)
          return 'Page $p exceeds document length ($maxPages pages)';
      }
    }

    return null;
  }

  /// Formats a list of 1-based page numbers into compact range string (e.g. [1,2,3,5] -> "1-3, 5").
  static String format(List<int> pages) {
    if (pages.isEmpty) return '';
    final sorted = pages.toSet().toList()..sort();

    final List<String> segments = [];
    int start = sorted[0];
    int end = start;

    for (int i = 1; i < sorted.length; i++) {
      if (sorted[i] == end + 1) {
        end = sorted[i];
      } else {
        segments.add(start == end ? '$start' : '$start-$end');
        start = sorted[i];
        end = start;
      }
    }
    segments.add(start == end ? '$start' : '$start-$end');
    return segments.join(', ');
  }
}
