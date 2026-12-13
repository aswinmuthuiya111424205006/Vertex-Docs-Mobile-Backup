import 'package:flutter/material.dart';

import '../models/docx_document_model.dart';

/// Active character style used for newly typed text when the cursor is collapsed.
class TypingStyle {
  final String? fontFamily;
  final double? fontSize;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikethrough;
  final String? textColorHex;
  final String? highlightColorHex;

  const TypingStyle({
    this.fontFamily,
    this.fontSize,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strikethrough = false,
    this.textColorHex,
    this.highlightColorHex,
  });

  factory TypingStyle.fromRun(DocxRun run) => TypingStyle(
    fontFamily: run.fontFamily,
    fontSize: run.fontSize,
    bold: run.bold,
    italic: run.italic,
    underline: run.underline,
    strikethrough: run.strikethrough,
    textColorHex: run.textColorHex,
    highlightColorHex: run.highlightColorHex,
  );

  TypingStyle copyWith({
    String? fontFamily,
    bool clearFontFamily = false,
    double? fontSize,
    bool clearFontSize = false,
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strikethrough,
    String? textColorHex,
    bool clearTextColor = false,
    String? highlightColorHex,
    bool clearHighlightColor = false,
  }) {
    return TypingStyle(
      fontFamily: clearFontFamily ? null : (fontFamily ?? this.fontFamily),
      fontSize: clearFontSize ? null : (fontSize ?? this.fontSize),
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strikethrough: strikethrough ?? this.strikethrough,
      textColorHex: clearTextColor ? null : (textColorHex ?? this.textColorHex),
      highlightColorHex: clearHighlightColor
          ? null
          : (highlightColorHex ?? this.highlightColorHex),
    );
  }

  DocxRun toRun(String text) => DocxRun(
    text: text,
    fontFamily: fontFamily,
    fontSize: fontSize,
    bold: bold,
    italic: italic,
    underline: underline,
    strikethrough: strikethrough,
    textColorHex: textColorHex,
    highlightColorHex: highlightColorHex,
  );
}

/// Custom [TextEditingController] that renders rich [DocxRun] formatting inline
/// and preserves run-level formatting across cursor typing, selection edits,
/// backspace, and paste.
class RichParagraphController extends TextEditingController {
  List<DocxRun> _runs;
  String _lastSyncedText;
  TypingStyle typingStyle;
  String defaultFontFamily;
  double defaultFontSize;
  int headingLevel;
  bool hasResolvedHeadingStyle;
  String searchQuery;
  bool isActiveSearchBlock;

  RichParagraphController({
    required List<DocxRun> runs,
    this.defaultFontFamily = 'Calibri',
    this.defaultFontSize = 11.0,
    this.headingLevel = 0,
    this.hasResolvedHeadingStyle = false,
    this.searchQuery = '',
    this.isActiveSearchBlock = false,
  }) : _runs = List<DocxRun>.from(runs),
       _lastSyncedText = runs.map((r) => r.text).join(),
       typingStyle = runs.isNotEmpty
           ? TypingStyle.fromRun(runs.first)
           : const TypingStyle(),
       super(text: runs.map((r) => r.text).join());

  List<DocxRun> get runs => List.unmodifiable(_runs);

  void syncFromRuns(
    List<DocxRun> newRuns, {
    int? headingLevel,
    bool? hasResolvedHeadingStyle,
    String? defaultFontFamily,
    double? defaultFontSize,
    String? searchQuery,
    bool? isActiveSearchBlock,
  }) {
    if (headingLevel != null) this.headingLevel = headingLevel;
    if (hasResolvedHeadingStyle != null) {
      this.hasResolvedHeadingStyle = hasResolvedHeadingStyle;
    }
    if (defaultFontFamily != null) this.defaultFontFamily = defaultFontFamily;
    if (defaultFontSize != null) this.defaultFontSize = defaultFontSize;
    if (searchQuery != null) this.searchQuery = searchQuery;
    if (isActiveSearchBlock != null) {
      this.isActiveSearchBlock = isActiveSearchBlock;
    }

    _runs = List<DocxRun>.from(newRuns);
    final newText = _runs.map((r) => r.text).join();
    if (text != newText) {
      final sel = selection;
      final clampedOffset = sel.isValid
          ? sel.baseOffset.clamp(0, newText.length)
          : newText.length;
      _lastSyncedText = newText;
      value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: clampedOffset),
      );
    } else {
      _lastSyncedText = newText;
      notifyListeners();
    }
  }

  /// Applies text changes from user typing/deleting/pasting onto [_runs],
  /// returning the normalized updated run list.
  List<DocxRun> reconcileTextChange() {
    final currentText = text;
    if (currentText == _lastSyncedText) return _runs;

    final oldText = _lastSyncedText;
    int prefix = 0;
    while (prefix < oldText.length &&
        prefix < currentText.length &&
        oldText.codeUnitAt(prefix) == currentText.codeUnitAt(prefix)) {
      prefix++;
    }

    int oldSuffix = oldText.length;
    int newSuffix = currentText.length;
    while (oldSuffix > prefix &&
        newSuffix > prefix &&
        oldText.codeUnitAt(oldSuffix - 1) ==
            currentText.codeUnitAt(newSuffix - 1)) {
      oldSuffix--;
      newSuffix--;
    }

    final inserted = currentText.substring(prefix, newSuffix);
    final updated = _spliceRuns(
      runs: _runs,
      start: prefix,
      end: oldSuffix,
      replacement: inserted.isEmpty ? null : typingStyle.toRun(inserted),
    );
    _runs = DocxParagraphBlock.normalizeRuns(updated);
    _lastSyncedText = currentText;
    return _runs;
  }

  /// Returns the [DocxRun] under the current cursor (or [typingStyle] fallback).
  DocxRun runAtCursor() {
    final s = styleAtCursor();
    return s.toRun('');
  }

  /// Updates [typingStyle] to reflect the run under the current cursor.
  TypingStyle styleAtCursor() {
    final offset = selection.isValid ? selection.baseOffset : text.length;
    if (_runs.isEmpty) return typingStyle;
    int pos = 0;
    for (final run in _runs) {
      final next = pos + run.text.length;
      if (offset <= next) {
        typingStyle = TypingStyle.fromRun(run);
        return typingStyle;
      }
      pos = next;
    }
    typingStyle = TypingStyle.fromRun(_runs.last);
    return typingStyle;
  }

  /// Applies a transform to either the selected character range (if non-empty)
  /// or all runs in the paragraph if collapsed (while updating [typingStyle]).
  List<DocxRun> applyRunTransform(DocxRun Function(DocxRun run) transform) {
    final sel = selection;
    if (sel.isValid && !sel.isCollapsed) {
      final start = sel.start.clamp(0, text.length);
      final end = sel.end.clamp(0, text.length);
      if (start < end) {
        final nextRuns = <DocxRun>[];
        int pos = 0;
        for (final run in _runs) {
          final runEnd = pos + run.text.length;
          if (runEnd <= start || pos >= end) {
            nextRuns.add(run);
          } else {
            if (pos < start) {
              nextRuns.add(
                run.copyWith(text: run.text.substring(0, start - pos)),
              );
            }
            final midStart = (start - pos).clamp(0, run.text.length);
            final midEnd = (end - pos).clamp(0, run.text.length);
            if (midStart < midEnd) {
              nextRuns.add(
                transform(
                  run.copyWith(text: run.text.substring(midStart, midEnd)),
                ),
              );
            }
            if (runEnd > end) {
              nextRuns.add(run.copyWith(text: run.text.substring(end - pos)));
            }
          }
          pos = runEnd;
        }
        _runs = DocxParagraphBlock.normalizeRuns(nextRuns);
        styleAtCursor();
        notifyListeners();
        return _runs;
      }
    }

    // Collapsed selection: update typingStyle AND if paragraph is empty/single-style or user toggles paragraph-wide
    final sample = transform(typingStyle.toRun(''));
    typingStyle = TypingStyle.fromRun(sample);
    if (text.isNotEmpty) {
      _runs = DocxParagraphBlock.normalizeRuns(_runs.map(transform).toList());
      notifyListeners();
    }
    return _runs;
  }

  static List<DocxRun> _spliceRuns({
    required List<DocxRun> runs,
    required int start,
    required int end,
    DocxRun? replacement,
  }) {
    final result = <DocxRun>[];
    int pos = 0;
    bool inserted = false;

    for (final run in runs) {
      final runEnd = pos + run.text.length;
      if (runEnd <= start) {
        result.add(run);
      } else if (pos >= end) {
        if (!inserted && replacement != null) {
          result.add(replacement);
          inserted = true;
        }
        result.add(run);
      } else {
        if (pos < start) {
          result.add(run.copyWith(text: run.text.substring(0, start - pos)));
        }
        if (!inserted && replacement != null) {
          result.add(replacement);
          inserted = true;
        }
        if (runEnd > end) {
          result.add(run.copyWith(text: run.text.substring(end - pos)));
        }
      }
      pos = runEnd;
    }

    if (!inserted && replacement != null) {
      result.add(replacement);
    }
    return result;
  }

  static List<String>? resolveFontFallback(String? fontName) {
    final lower = (fontName ?? '').toLowerCase();
    if (lower.contains('times') ||
        lower.contains('georgia') ||
        lower.contains('cambria') ||
        lower.contains('garamond') ||
        lower.contains('palatino') ||
        lower.contains('serif')) {
      return const ['serif', 'Noto Serif'];
    }
    if (lower.contains('courier') ||
        lower.contains('consolas') ||
        lower.contains('mono') ||
        lower.contains('menlo')) {
      return const ['monospace', 'Roboto Mono'];
    }
    return null;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final fallbackHeadingSize = switch (headingLevel) {
      1 => 20.0,
      2 => 16.0,
      3 => 13.5,
      4 => 12.0,
      _ => defaultFontSize,
    };
    final baseFontSize = hasResolvedHeadingStyle
        ? defaultFontSize
        : fallbackHeadingSize;

    final query = searchQuery.trim().toLowerCase();
    final spans = <InlineSpan>[];

    for (final run in _runs) {
      if (run.text.isEmpty) continue;

      final decorations = <TextDecoration>[];
      if (run.underline || run.hyperlinkUrl != null) {
        decorations.add(TextDecoration.underline);
      }
      if (run.strikethrough) {
        decorations.add(TextDecoration.lineThrough);
      }

      final fg =
          DocxRun.parseHexColor(run.textColorHex) ??
          (run.hyperlinkUrl != null
              ? const Color(0xFF1D4ED8)
              : const Color(0xFF111827));
      final bg = DocxRun.parseHexColor(run.highlightColorHex);
      final effectiveFamily = run.fontFamily ?? defaultFontFamily;

      final runStyle = TextStyle(
        fontFamily: effectiveFamily,
        fontFamilyFallback: resolveFontFallback(effectiveFamily),
        fontSize:
            (run.fontSize ?? baseFontSize) *
            (run.superscript || run.subscript ? 0.78 : 1.0),
        fontWeight: (run.bold || (headingLevel > 0 && !hasResolvedHeadingStyle))
            ? FontWeight.bold
            : FontWeight.normal,
        fontStyle: run.italic ? FontStyle.italic : FontStyle.normal,
        decoration: decorations.isEmpty
            ? TextDecoration.none
            : TextDecoration.combine(decorations),
        color: fg,
        backgroundColor: bg,
        height: 1.35,
      );

      if (query.isEmpty) {
        spans.add(TextSpan(text: run.text, style: runStyle));
      } else {
        final lower = run.text.toLowerCase();
        int cursor = 0;
        while (cursor < run.text.length) {
          final matchIdx = lower.indexOf(query, cursor);
          if (matchIdx == -1) {
            spans.add(
              TextSpan(text: run.text.substring(cursor), style: runStyle),
            );
            break;
          }
          if (matchIdx > cursor) {
            spans.add(
              TextSpan(
                text: run.text.substring(cursor, matchIdx),
                style: runStyle,
              ),
            );
          }
          spans.add(
            TextSpan(
              text: run.text.substring(matchIdx, matchIdx + query.length),
              style: runStyle.copyWith(
                backgroundColor: isActiveSearchBlock
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFFFEF08A),
                color: Colors.black,
              ),
            ),
          );
          cursor = matchIdx + query.length;
        }
      }
    }

    if (spans.isEmpty) {
      return TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: defaultFontFamily,
          fontFamilyFallback: resolveFontFallback(defaultFontFamily),
          fontSize: baseFontSize,
          fontWeight: (headingLevel > 0 && !hasResolvedHeadingStyle)
              ? FontWeight.bold
              : FontWeight.normal,
          color: const Color(0xFF111827),
          height: 1.35,
        ),
      );
    }

    return TextSpan(children: spans, style: style);
  }
}
