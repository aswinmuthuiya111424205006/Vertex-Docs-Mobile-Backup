import 'dart:async';

import 'package:flutter/material.dart';

/// Shared match categories returned by [UnifiedSearchService] across all domains.
enum UnifiedMatchReason {
  exactTitle,
  exactKeyword,
  partialTitle,
  prefix,
  token,
  synonym,
  description,
  metadata,
  indexedContent,
  fuzzy,
}

extension UnifiedMatchReasonX on UnifiedMatchReason {
  String get label {
    switch (this) {
      case UnifiedMatchReason.exactTitle:
        return 'Exact Match';
      case UnifiedMatchReason.exactKeyword:
        return 'Keyword';
      case UnifiedMatchReason.partialTitle:
        return 'Name Match';
      case UnifiedMatchReason.prefix:
        return 'Prefix Match';
      case UnifiedMatchReason.token:
        return 'Relevant';
      case UnifiedMatchReason.synonym:
        return 'Synonym';
      case UnifiedMatchReason.description:
        return 'Description';
      case UnifiedMatchReason.metadata:
        return 'Metadata';
      case UnifiedMatchReason.indexedContent:
        return 'Indexed Text';
      case UnifiedMatchReason.fuzzy:
        return 'Did You Mean';
    }
  }
}

/// Domain-agnostic adapter descriptor supplied by any feature domain
/// (Documents or Tools) so [UnifiedSearchService] can index and rank items
/// without coupling to domain models.
class SearchableEntry<T> {
  final String id;
  final String title;
  final String? secondaryTitle;
  final String description;
  final String metadataText;
  final List<String> keywords;
  final List<String> synonyms;

  /// Populated ONLY when plain text content has actually been indexed locally
  /// (e.g. local drafts, text files, or locally cached extracted text).
  final String? indexedText;

  final DateTime? timestamp;
  final bool isFavorite;
  final int usageCount;
  final T item;

  const SearchableEntry({
    required this.id,
    required this.title,
    this.secondaryTitle,
    this.description = '',
    this.metadataText = '',
    this.keywords = const [],
    this.synonyms = const [],
    this.indexedText,
    this.timestamp,
    this.isFavorite = false,
    this.usageCount = 0,
    required this.item,
  });

  bool get hasIndexedText =>
      indexedText != null && indexedText!.trim().isNotEmpty;
}

/// Normalized cached entry stored inside `SearchIndexManager`.
class NormalizedSearchRecord<T> {
  final SearchableEntry<T> entry;
  final String titleLower;
  final String secondaryTitleLower;
  final String descriptionLower;
  final String metadataLower;
  final String indexedTextLower;
  final List<String> titleWords;
  final List<String> secondaryWords;
  final List<String> keywordsLower;
  final List<String> synonymsLower;
  final Set<String> searchableTokens;

  NormalizedSearchRecord({
    required this.entry,
    required this.titleLower,
    required this.secondaryTitleLower,
    required this.descriptionLower,
    required this.metadataLower,
    required this.indexedTextLower,
    required this.titleWords,
    required this.secondaryWords,
    required this.keywordsLower,
    required this.synonymsLower,
    required this.searchableTokens,
  });
}

/// Generic scored result produced by [UnifiedSearchService].
class UnifiedSearchResult<T> {
  final T item;
  final String id;
  final double score;
  final UnifiedMatchReason matchReason;
  final List<String> matchedTerms;

  const UnifiedSearchResult({
    required this.item,
    required this.id,
    required this.score,
    required this.matchReason,
    required this.matchedTerms,
  });
}

/// Generic search response returned by [UnifiedSearchService].
class UnifiedSearchResponse<T> {
  final List<UnifiedSearchResult<T>> results;
  final String? didYouMean;
  final List<String> alternativeKeywords;
  final int elapsedMs;

  const UnifiedSearchResponse({
    required this.results,
    this.didYouMean,
    this.alternativeKeywords = const [],
    this.elapsedMs = 0,
  });
}

/// Simple cancellable debounce timer shared by all search UI bars.
class SearchDebouncer {
  final Duration delay;
  Timer? _timer;

  SearchDebouncer({this.delay = const Duration(milliseconds: 240)});

  void run(VoidCallback action) {
    _timer?.cancel();
    _timer = Timer(delay, action);
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    cancel();
  }
}

/// Centralized, offline-first Smart Search engine shared across all JM Vertex Docs
/// domains (Home Document Search + PDF & Document Tools Search).
class UnifiedSearchService {
  static const Set<String> defaultStopWords = {
    'a',
    'an',
    'the',
    'to',
    'of',
    'in',
    'on',
    'for',
    'my',
    'me',
    'please',
    'with',
    'from',
    'into',
    'your',
    'all',
    'show',
    'find',
    'search',
    'get',
    'i',
    'want',
    'need',
    'how',
    'can',
    'files',
    'file',
  };

  /// Lowercases, collapses punctuation/whitespace, and preserves extension hints cleanly.
  static String normalize(String input) {
    final lower = input.toLowerCase().trim();
    if (lower.isEmpty) return '';
    return lower
        .replaceAll(RegExp(r'[^a-z0-9\s._-]'), ' ')
        .replaceAll(RegExp(r'[_\s]+'), ' ')
        .trim();
  }

  /// Tokenizes [input] into normalized words, optionally removing common stop words.
  static List<String> tokenize(
    String input, {
    bool stripStopWords = false,
    bool preserveSlash = false,
  }) {
    final pattern = preserveSlash
        ? RegExp(r'[^a-z0-9/]+')
        : RegExp(r'[^a-z0-9]+');
    final cleaned = input
        .toLowerCase()
        .split(pattern)
        .where((w) => w.isNotEmpty)
        .toList();

    if (!stripStopWords) return cleaned;
    final filtered = cleaned
        .where((w) => !defaultStopWords.contains(w))
        .toList();
    return filtered.isEmpty ? cleaned : filtered;
  }

  /// Prepares an optimized [NormalizedSearchRecord] for cached index lookup.
  static NormalizedSearchRecord<T> buildNormalizedRecord<T>(
    SearchableEntry<T> entry,
  ) {
    final titleLower = entry.title.toLowerCase().trim();
    final secondaryLower = (entry.secondaryTitle ?? '').toLowerCase().trim();
    final descLower = entry.description.toLowerCase().trim();
    final metadataLower = entry.metadataText.toLowerCase().trim();
    final indexedLower = entry.hasIndexedText
        ? entry.indexedText!.toLowerCase().trim()
        : '';

    final titleWords = tokenize(entry.title);
    final secondaryWords = entry.secondaryTitle != null
        ? tokenize(entry.secondaryTitle!)
        : <String>[];
    final keywordsLower = entry.keywords
        .map((k) => normalize(k))
        .where((k) => k.isNotEmpty)
        .toList();
    final synonymsLower = entry.synonyms
        .map((s) => normalize(s))
        .where((s) => s.isNotEmpty)
        .toList();

    final tokens = <String>{
      ...titleWords,
      ...secondaryWords,
      for (final kw in keywordsLower) ...tokenize(kw),
      for (final syn in synonymsLower) ...tokenize(syn),
      ...tokenize(metadataLower),
    };

    return NormalizedSearchRecord<T>(
      entry: entry,
      titleLower: titleLower,
      secondaryTitleLower: secondaryLower,
      descriptionLower: descLower,
      metadataLower: metadataLower,
      indexedTextLower: indexedLower,
      titleWords: titleWords,
      secondaryWords: secondaryWords,
      keywordsLower: keywordsLower,
      synonymsLower: synonymsLower,
      searchableTokens: tokens,
    );
  }

  /// Optimal string alignment (Damerau-Levenshtein) distance supporting
  /// adjacent transpositions, substitutions, insertions, and deletions.
  static int damerauLevenshtein(String a, String b) {
    final n = a.length;
    final m = b.length;
    if (n == 0) return m;
    if (m == 0) return n;

    final dp = List<List<int>>.generate(
      n + 1,
      (_) => List<int>.filled(m + 1, 0),
    );
    for (int i = 0; i <= n; i++) {
      dp[i][0] = i;
    }
    for (int j = 0; j <= m; j++) {
      dp[0][j] = j;
    }

    for (int i = 1; i <= n; i++) {
      for (int j = 1; j <= m; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var val = dp[i - 1][j] + 1;
        final ins = dp[i][j - 1] + 1;
        final sub = dp[i - 1][j - 1] + cost;
        if (ins < val) val = ins;
        if (sub < val) val = sub;

        if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
          final trans = dp[i - 2][j - 2] + 1;
          if (trans < val) val = trans;
        }
        dp[i][j] = val;
      }
    }
    return dp[n][m];
  }

  /// Scores and ranks [records] against [query] using consistent priority tiers:
  /// 1. Exact title / filename (1000+)
  /// 2. Exact keyword / extension match (860+)
  /// 3. Prefix match on title/words (760+)
  /// 4. Partial substring match (640+)
  /// 5. Token / Synonym match (500+)
  /// 6. Description / Metadata match (380+)
  /// 7. Indexed text content match (300+) — only when locally indexed
  /// 8. Damerau-Levenshtein typo tolerance (180+)
  static UnifiedSearchResponse<T> searchRecords<T>({
    required Iterable<NormalizedSearchRecord<T>> records,
    required String query,
    Map<String, double> extraBoostById = const {},
    List<String> expandedSynonymIds = const [],
    List<String> fallbackSuggestions = const [],
    DateTime? referenceNow,
  }) {
    final sw = Stopwatch()..start();
    final trimmedQuery = query.trim();
    final normalizedQuery = normalize(trimmedQuery);
    final rawLower = trimmedQuery.toLowerCase();
    final queryTokens = tokenize(trimmedQuery, stripStopWords: true);

    if (normalizedQuery.isEmpty) {
      final list = records.map((rec) {
        final entry = rec.entry;
        var boost = extraBoostById[entry.id] ?? 0.0;
        if (entry.isFavorite) boost += 30;
        boost += (entry.usageCount.clamp(0, 50)) * 2.0;
        if (entry.timestamp != null && referenceNow != null) {
          final hoursAgo = referenceNow
              .difference(entry.timestamp!)
              .inHours
              .clamp(0, 720);
          boost += (720 - hoursAgo) * 0.05;
        }
        return UnifiedSearchResult<T>(
          item: entry.item,
          id: entry.id,
          score: 100 + boost,
          matchReason: UnifiedMatchReason.token,
          matchedTerms: const [],
        );
      }).toList()..sort((a, b) => b.score.compareTo(a.score));

      sw.stop();
      return UnifiedSearchResponse<T>(
        results: list,
        elapsedMs: sw.elapsedMilliseconds,
      );
    }

    final expandedIdSet = expandedSynonymIds.toSet();
    final scored = <UnifiedSearchResult<T>>[];

    for (final rec in records) {
      final entry = rec.entry;
      double score = 0;
      UnifiedMatchReason? reason;
      final matchedTerms = <String>{};

      // 1. Exact title or exact file name
      if (rec.titleLower == normalizedQuery ||
          rec.titleLower == rawLower ||
          (rec.secondaryTitleLower.isNotEmpty &&
              (rec.secondaryTitleLower == normalizedQuery ||
                  rec.secondaryTitleLower == rawLower))) {
        score = 1000;
        reason = UnifiedMatchReason.exactTitle;
        matchedTerms.add(trimmedQuery);
      }

      // 2. Exact primary keyword phrase match
      if (score == 0 &&
          (rec.keywordsLower.contains(normalizedQuery) ||
              rec.keywordsLower.contains(rawLower))) {
        score = 860;
        reason = UnifiedMatchReason.exactKeyword;
        matchedTerms.add(trimmedQuery);
      }

      // 3. Prefix match on title or secondary filename
      if (score == 0 &&
          (rec.titleLower.startsWith(normalizedQuery) ||
              rec.titleWords.any((w) => w.startsWith(normalizedQuery)) ||
              (rec.secondaryTitleLower.isNotEmpty &&
                  (rec.secondaryTitleLower.startsWith(normalizedQuery) ||
                      rec.secondaryWords.any(
                        (w) => w.startsWith(normalizedQuery),
                      ))))) {
        score = 760;
        reason = UnifiedMatchReason.prefix;
        matchedTerms.addAll(queryTokens);
      }

      // 4. Partial substring match in title or filename
      if (score == 0 &&
          (rec.titleLower.contains(normalizedQuery) ||
              rec.titleLower.contains(rawLower) ||
              (rec.secondaryTitleLower.isNotEmpty &&
                  (rec.secondaryTitleLower.contains(normalizedQuery) ||
                      rec.secondaryTitleLower.contains(rawLower))))) {
        score = 650;
        reason = UnifiedMatchReason.partialTitle;
        matchedTerms.addAll(queryTokens);
      }

      // 5. Expanded synonym / intent dictionary match
      if (expandedIdSet.contains(entry.id) ||
          rec.synonymsLower.any(
            (s) => s == normalizedQuery || s.contains(normalizedQuery),
          )) {
        final synScore = 540.0 + (queryTokens.length * 10);
        if (synScore > score) {
          score = synScore;
          reason ??= UnifiedMatchReason.synonym;
        }
        matchedTerms.addAll(queryTokens);
      }

      // 6. Multi-token match across title + filename + keywords
      if (queryTokens.isNotEmpty) {
        int matchedTokenCount = 0;
        int keywordHits = 0;
        for (final token in queryTokens) {
          final inTitle = rec.titleWords.any(
            (w) => w == token || w.startsWith(token) || w.contains(token),
          );
          final inSecondary = rec.secondaryWords.any(
            (w) => w == token || w.startsWith(token) || w.contains(token),
          );
          final inKeywords = rec.keywordsLower.any(
            (k) => k == token || k.contains(token),
          );
          if (inTitle || inSecondary) {
            matchedTokenCount++;
            matchedTerms.add(token);
          } else if (inKeywords) {
            keywordHits++;
            matchedTerms.add(token);
          }
        }

        final totalHits = matchedTokenCount + keywordHits;
        if (totalHits > 0) {
          final allMatched = totalHits >= queryTokens.length;
          final tokenScore =
              (allMatched ? 610.0 : 410.0) +
              (matchedTokenCount * 35) +
              (keywordHits * 25);
          if (tokenScore > score) {
            score = tokenScore;
            reason = matchedTokenCount > 0
                ? UnifiedMatchReason.partialTitle
                : UnifiedMatchReason.token;
          }
        }
      }

      // 7. Description match
      if (score == 0 && rec.descriptionLower.isNotEmpty) {
        if (rec.descriptionLower.contains(normalizedQuery)) {
          score = 390;
          reason = UnifiedMatchReason.description;
          matchedTerms.addAll(queryTokens);
        } else if (queryTokens.isNotEmpty) {
          final hits = queryTokens
              .where((t) => rec.descriptionLower.contains(t))
              .toList();
          if (hits.length == queryTokens.length) {
            score = 370;
            reason = UnifiedMatchReason.description;
            matchedTerms.addAll(hits);
          } else if (hits.isNotEmpty) {
            score = 260 + hits.length * 15;
            reason = UnifiedMatchReason.description;
            matchedTerms.addAll(hits);
          }
        }
      }

      // 8. Metadata match (folder, sync location, month, format tags)
      if (score == 0 && rec.metadataLower.isNotEmpty) {
        if (rec.metadataLower.contains(normalizedQuery) ||
            (queryTokens.isNotEmpty &&
                queryTokens.every((t) => rec.metadataLower.contains(t)))) {
          score = 350;
          reason = UnifiedMatchReason.metadata;
          matchedTerms.addAll(queryTokens);
        }
      }

      // 9. Indexed plain-text content match (ONLY if locally indexed!)
      if (score == 0 && rec.indexedTextLower.isNotEmpty) {
        if (rec.indexedTextLower.contains(normalizedQuery)) {
          score = 315;
          reason = UnifiedMatchReason.indexedContent;
          matchedTerms.addAll(queryTokens);
        } else if (queryTokens.isNotEmpty) {
          final hits = queryTokens
              .where((t) => rec.indexedTextLower.contains(t))
              .toList();
          if (hits.isNotEmpty) {
            score = 250 + (hits.length * 20);
            reason = UnifiedMatchReason.indexedContent;
            matchedTerms.addAll(hits);
          }
        }
      }

      // 10. Damerau-Levenshtein typo tolerance
      if (score == 0 && queryTokens.isNotEmpty) {
        int fuzzyTokenMatches = 0;
        int totalDistance = 0;
        final fuzzyTargets = <String>[
          ...rec.titleWords,
          ...rec.secondaryWords,
          for (final kw in rec.keywordsLower) ...tokenize(kw),
        ];

        for (final qt in queryTokens) {
          if (qt.length < 3) continue;
          final maxAllowed = qt.length >= 6 ? 2 : 1;
          int bestDist = 99;
          for (final cand in fuzzyTargets) {
            if ((cand.length - qt.length).abs() > maxAllowed) continue;
            final dist = damerauLevenshtein(qt, cand);
            if (dist < bestDist) bestDist = dist;
          }
          if (bestDist <= maxAllowed) {
            fuzzyTokenMatches++;
            totalDistance += bestDist;
            matchedTerms.add(qt);
          }
        }

        if (fuzzyTokenMatches > 0 &&
            (queryTokens.length == 1 ||
                fuzzyTokenMatches >= (queryTokens.length / 2).ceil())) {
          score = 210.0 + (fuzzyTokenMatches * 32) - (totalDistance * 12);
          reason = UnifiedMatchReason.fuzzy;
        }
      }

      if (score > 0 && reason != null) {
        // Apply personalization, recency, and domain tie-breakers without
        // overpowering primary relevance tiers.
        if (entry.isFavorite) score += 18;
        score += (entry.usageCount.clamp(0, 40)) * 0.8;
        score += (extraBoostById[entry.id] ?? 0.0);
        if (entry.timestamp != null && referenceNow != null) {
          final daysAgo = referenceNow
              .difference(entry.timestamp!)
              .inDays
              .clamp(0, 365);
          score += (365 - daysAgo) * 0.02;
        }
        // Favor shorter tighter title matches when ties occur
        score -= (entry.title.length * 0.02);

        scored.add(
          UnifiedSearchResult<T>(
            item: entry.item,
            id: entry.id,
            score: score,
            matchReason: reason,
            matchedTerms: matchedTerms.toList(),
          ),
        );
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));

    String? didYouMean;
    List<String> alternatives = const [];
    if (scored.isEmpty && trimmedQuery.isNotEmpty) {
      didYouMean = findClosestSuggestion(
        trimmedQuery,
        candidates: records
            .map((r) => r.entry.title)
            .followedBy(fallbackSuggestions),
      );
      alternatives = records.take(4).map((r) => r.entry.title).toList();
    }

    sw.stop();
    return UnifiedSearchResponse<T>(
      results: scored,
      didYouMean: didYouMean,
      alternativeKeywords: alternatives,
      elapsedMs: sw.elapsedMilliseconds,
    );
  }

  /// Finds the closest spelling correction candidate using Damerau-Levenshtein.
  static String? findClosestSuggestion(
    String rawQuery, {
    required Iterable<String> candidates,
  }) {
    final norm = normalize(rawQuery);
    if (norm.isEmpty) return null;
    final tokens = tokenize(norm, stripStopWords: true);

    String? bestTitle;
    int bestDistance = 999;

    for (final candidate in candidates) {
      final candidateNorm = normalize(candidate);
      if (candidateNorm.isEmpty) continue;
      final candidateWords = tokenize(candidateNorm);

      var score = damerauLevenshtein(norm, candidateNorm);
      if (tokens.isNotEmpty && candidateWords.isNotEmpty) {
        int wordDistSum = 0;
        for (final qt in tokens) {
          var bestW = 99;
          for (final tw in candidateWords) {
            final d = damerauLevenshtein(qt, tw);
            if (d < bestW) bestW = d;
          }
          wordDistSum += bestW;
        }
        if (wordDistSum < score) {
          score = wordDistSum;
        }
      }

      if (score < bestDistance) {
        bestDistance = score;
        bestTitle = candidate;
      }
    }

    final threshold = norm.length <= 5 ? 2 : (norm.length ~/ 2) + 1;
    if (bestTitle != null && bestDistance <= threshold) {
      return bestTitle;
    }
    return null;
  }

  /// Builds case-insensitive highlighted [TextSpan] list marking [terms].
  static List<TextSpan> buildHighlightedTextSpans({
    required String text,
    required List<String> terms,
    required TextStyle baseStyle,
    required TextStyle highlightStyle,
  }) {
    final cleanTerms =
        terms
            .map((t) => t.trim().toLowerCase())
            .where((t) => t.isNotEmpty)
            .toSet()
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length));

    if (cleanTerms.isEmpty || text.isEmpty) {
      return [TextSpan(text: text, style: baseStyle)];
    }

    final lower = text.toLowerCase();
    final spans = <TextSpan>[];
    int cursor = 0;

    while (cursor < text.length) {
      int bestIndex = -1;
      int bestLen = 0;

      for (final term in cleanTerms) {
        final idx = lower.indexOf(term, cursor);
        if (idx != -1 && (bestIndex == -1 || idx < bestIndex)) {
          bestIndex = idx;
          bestLen = term.length;
        }
      }

      if (bestIndex == -1) {
        spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
        break;
      }

      if (bestIndex > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, bestIndex), style: baseStyle),
        );
      }

      spans.add(
        TextSpan(
          text: text.substring(bestIndex, bestIndex + bestLen),
          style: highlightStyle,
        ),
      );
      cursor = bestIndex + bestLen;
    }

    return spans;
  }
}
