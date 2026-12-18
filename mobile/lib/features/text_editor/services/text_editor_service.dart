import 'package:flutter/material.dart';

import '../models/text_file_model.dart';
import 'rtf_service.dart';
import 'syntax_highlighter_service.dart';

class _TextSnapshot {
  final String text;
  final TextSelection selection;

  const _TextSnapshot({required this.text, required this.selection});
}

/// Stateful controller for Text View Mode and Text Edit Mode.
///
/// Manages 50-step undo/redo, cursor line & column computation, find & replace,
/// go-to-line, auto-indentation, auto-closing brackets, and RTF span state.
class TextEditorService extends ChangeNotifier {
  static const int maxUndoSteps = 50;

  final TextFormatInfo format;
  final TextEncodingType encoding;
  final TextLineEnding lineEnding;
  final int originalByteLength;
  final bool isLargeFile;
  final bool isReadOnlyTooLarge;

  final TextEditingController controller;
  final List<_TextSnapshot> _undoStack = [];
  final List<_TextSnapshot> _redoStack = [];

  String _lastRecordedText;
  String _savedText;
  bool _isDirty = false;
  bool _suppressControllerNotification = false;

  // View/Editor display preferences
  double _fontSize = 14.5;
  bool _wordWrap = true;
  bool _showLineNumbers;

  // Search state
  String _searchQuery = '';
  bool _caseSensitive = false;
  List<TextRange> _searchMatches = const [];
  int _activeMatchIndex = -1;

  // RTF formatting state (for .rtf documents)
  List<RtfSpan> _rtfSpans;
  bool _rtfBold = false;
  bool _rtfItalic = false;
  bool _rtfUnderline = false;
  double _rtfFontSize = 15.0;
  Color _rtfColor = const Color(0xFF0F172A);

  TextEditorService({required this.format, required TextDocumentData data})
    : encoding = data.encoding,
      lineEnding = data.lineEnding,
      originalByteLength = data.byteLength,
      isLargeFile = data.isLargeFile,
      isReadOnlyTooLarge = data.isReadOnlyTooLarge,
      _showLineNumbers = format.showLineNumbersByDefault,
      _rtfSpans = format.isRtf
          ? RtfService.parse(data.text)
          : const <RtfSpan>[],
      _lastRecordedText = format.isRtf
          ? RtfService.toPlainText(data.text)
          : data.text,
      _savedText = format.isRtf ? RtfService.toPlainText(data.text) : data.text,
      controller = TextEditingController(
        text: format.isRtf ? RtfService.toPlainText(data.text) : data.text,
      ) {
    if (format.isRtf && _rtfSpans.isNotEmpty) {
      _rtfBold = _rtfSpans.first.bold;
      _rtfItalic = _rtfSpans.first.italic;
      _rtfUnderline = _rtfSpans.first.underline;
      _rtfFontSize = _rtfSpans.first.fontSize;
      _rtfColor = _rtfSpans.first.color;
    }
    controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    controller.removeListener(_onControllerChanged);
    controller.dispose();
    super.dispose();
  }

  String get text => controller.text;
  bool get isDirty => _isDirty;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  double get fontSize => _fontSize;
  bool get wordWrap => _wordWrap;
  bool get showLineNumbers => _showLineNumbers;

  String get searchQuery => _searchQuery;
  bool get caseSensitive => _caseSensitive;
  List<TextRange> get searchMatches => _searchMatches;
  int get activeMatchIndex => _activeMatchIndex;

  List<RtfSpan> get rtfSpans => _rtfSpans;
  bool get rtfBold => _rtfBold;
  bool get rtfItalic => _rtfItalic;
  bool get rtfUnderline => _rtfUnderline;
  double get rtfFontSize => _rtfFontSize;
  Color get rtfColor => _rtfColor;

  /// 1-based cursor line and column.
  ({int line, int column}) get cursorPosition {
    final sel = controller.selection;
    final offset = sel.isValid
        ? sel.baseOffset.clamp(0, text.length)
        : text.length;
    final before = text.substring(0, offset);
    final lines = before.split('\n');
    return (line: lines.length, column: lines.last.length + 1);
  }

  int? get matchingBracketIndex {
    final sel = controller.selection;
    if (!sel.isValid || format.category != TextFileCategory.code) return null;
    return SyntaxHighlighterService.findMatchingBracket(text, sel.baseOffset);
  }

  void _onControllerChanged() {
    if (_suppressControllerNotification) return;
    final current = controller.text;
    if (current != _lastRecordedText) {
      _undoStack.add(
        _TextSnapshot(text: _lastRecordedText, selection: controller.selection),
      );
      if (_undoStack.length > maxUndoSteps) {
        _undoStack.removeAt(0);
      }
      _redoStack.clear();
      _lastRecordedText = current;
      _isDirty = current != _savedText;
      if (_searchQuery.isNotEmpty) {
        _recomputeSearchMatches();
      }
    }
    notifyListeners();
  }

  void setTextProgrammatically(String nextText, {TextSelection? selection}) {
    _suppressControllerNotification = true;
    _undoStack.add(
      _TextSnapshot(text: _lastRecordedText, selection: controller.selection),
    );
    if (_undoStack.length > maxUndoSteps) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    controller.value = TextEditingValue(
      text: nextText,
      selection: selection ?? TextSelection.collapsed(offset: nextText.length),
    );
    _lastRecordedText = nextText;
    _isDirty = nextText != _savedText;
    if (_searchQuery.isNotEmpty) {
      _recomputeSearchMatches();
    }
    _suppressControllerNotification = false;
    notifyListeners();
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    _suppressControllerNotification = true;
    _redoStack.add(
      _TextSnapshot(text: controller.text, selection: controller.selection),
    );
    final prev = _undoStack.removeLast();
    controller.value = TextEditingValue(
      text: prev.text,
      selection: TextSelection.collapsed(
        offset: prev.selection.baseOffset.clamp(0, prev.text.length),
      ),
    );
    _lastRecordedText = prev.text;
    _isDirty = prev.text != _savedText;
    if (_searchQuery.isNotEmpty) _recomputeSearchMatches();
    _suppressControllerNotification = false;
    notifyListeners();
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _suppressControllerNotification = true;
    _undoStack.add(
      _TextSnapshot(text: controller.text, selection: controller.selection),
    );
    final next = _redoStack.removeLast();
    controller.value = TextEditingValue(
      text: next.text,
      selection: TextSelection.collapsed(
        offset: next.selection.baseOffset.clamp(0, next.text.length),
      ),
    );
    _lastRecordedText = next.text;
    _isDirty = next.text != _savedText;
    if (_searchQuery.isNotEmpty) _recomputeSearchMatches();
    _suppressControllerNotification = false;
    notifyListeners();
  }

  void markSaved() {
    _savedText = controller.text;
    _isDirty = false;
    notifyListeners();
  }

  void setFontSize(double size) {
    final clamped = size.clamp(10.0, 28.0);
    if ((_fontSize - clamped).abs() < 0.01) return;
    _fontSize = clamped;
    notifyListeners();
  }

  void toggleWordWrap() {
    _wordWrap = !_wordWrap;
    notifyListeners();
  }

  void toggleLineNumbers() {
    _showLineNumbers = !_showLineNumbers;
    notifyListeners();
  }

  void selectAll() {
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    notifyListeners();
  }

  void insertTab() {
    final sel = controller.selection;
    final start = sel.isValid ? sel.start : controller.text.length;
    final end = sel.isValid ? sel.end : controller.text.length;
    final next = controller.text.replaceRange(start, end, '  ');
    setTextProgrammatically(
      next,
      selection: TextSelection.collapsed(offset: start + 2),
    );
  }

  void insertAutoIndentedNewline() {
    final sel = controller.selection;
    final start = sel.isValid ? sel.start : controller.text.length;
    final end = sel.isValid ? sel.end : controller.text.length;
    final before = controller.text.substring(0, start);
    final lineStart = before.lastIndexOf('\n') + 1;
    final currentLine = before.substring(lineStart);
    final indentMatch = RegExp(r'^[ \t]*').firstMatch(currentLine);
    final indent = indentMatch?.group(0) ?? '';
    final extra =
        currentLine.trimRight().endsWith('{') ||
            currentLine.trimRight().endsWith(':')
        ? '  '
        : '';
    final insertion = '\n$indent$extra';
    final next = controller.text.replaceRange(start, end, insertion);
    setTextProgrammatically(
      next,
      selection: TextSelection.collapsed(offset: start + insertion.length),
    );
  }

  void insertBracketPair(String open, String close) {
    final sel = controller.selection;
    final start = sel.isValid ? sel.start : controller.text.length;
    final end = sel.isValid ? sel.end : controller.text.length;
    final selected = controller.text.substring(start, end);
    final next = controller.text.replaceRange(
      start,
      end,
      '$open$selected$close',
    );
    setTextProgrammatically(
      next,
      selection: TextSelection.collapsed(offset: start + open.length),
    );
  }

  void goToLine(int targetLine) {
    final lines = controller.text.split('\n');
    final clampedLine = targetLine.clamp(1, lines.length);
    int offset = 0;
    for (int i = 0; i < clampedLine - 1; i++) {
      offset += lines[i].length + 1;
    }
    controller.selection = TextSelection.collapsed(offset: offset);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Search & Replace
  // ---------------------------------------------------------------------------

  void updateSearch(String query, {bool? caseSensitive}) {
    _searchQuery = query;
    if (caseSensitive != null) _caseSensitive = caseSensitive;
    _recomputeSearchMatches();
    notifyListeners();
  }

  void _recomputeSearchMatches() {
    if (_searchQuery.isEmpty) {
      _searchMatches = const [];
      _activeMatchIndex = -1;
      return;
    }
    final haystack = _caseSensitive ? text : text.toLowerCase();
    final needle = _caseSensitive ? _searchQuery : _searchQuery.toLowerCase();
    final matches = <TextRange>[];
    int idx = 0;
    while (true) {
      final found = haystack.indexOf(needle, idx);
      if (found < 0) break;
      matches.add(TextRange(start: found, end: found + needle.length));
      idx = found + needle.length;
    }
    _searchMatches = matches;
    _activeMatchIndex = matches.isEmpty ? -1 : 0;
  }

  void nextMatch() {
    if (_searchMatches.isEmpty) return;
    _activeMatchIndex = (_activeMatchIndex + 1) % _searchMatches.length;
    final m = _searchMatches[_activeMatchIndex];
    controller.selection = TextSelection(
      baseOffset: m.start,
      extentOffset: m.end,
    );
    notifyListeners();
  }

  void previousMatch() {
    if (_searchMatches.isEmpty) return;
    _activeMatchIndex =
        (_activeMatchIndex - 1 + _searchMatches.length) % _searchMatches.length;
    final m = _searchMatches[_activeMatchIndex];
    controller.selection = TextSelection(
      baseOffset: m.start,
      extentOffset: m.end,
    );
    notifyListeners();
  }

  bool replaceCurrent(String replacement) {
    if (_searchMatches.isEmpty || _activeMatchIndex < 0) return false;
    final m = _searchMatches[_activeMatchIndex];
    final next = text.replaceRange(m.start, m.end, replacement);
    setTextProgrammatically(
      next,
      selection: TextSelection.collapsed(offset: m.start + replacement.length),
    );
    return true;
  }

  int replaceAll(String replacement) {
    if (_searchMatches.isEmpty) return 0;
    final count = _searchMatches.length;
    final buf = StringBuffer();
    int last = 0;
    for (final m in _searchMatches) {
      buf.write(text.substring(last, m.start));
      buf.write(replacement);
      last = m.end;
    }
    buf.write(text.substring(last));
    setTextProgrammatically(buf.toString());
    return count;
  }

  // ---------------------------------------------------------------------------
  // Formatting Helpers (JSON, XML, RTF)
  // ---------------------------------------------------------------------------

  bool formatStructuredDocument() {
    if (format.isJson) {
      final formatted = SyntaxHighlighterService.formatJson(text);
      setTextProgrammatically(formatted);
      return true;
    }
    if (format.isXml) {
      final formatted = SyntaxHighlighterService.formatXml(text);
      setTextProgrammatically(formatted);
      return true;
    }
    return false;
  }

  void toggleRtfBold() {
    _rtfBold = !_rtfBold;
    _isDirty = true;
    notifyListeners();
  }

  void toggleRtfItalic() {
    _rtfItalic = !_rtfItalic;
    _isDirty = true;
    notifyListeners();
  }

  void toggleRtfUnderline() {
    _rtfUnderline = !_rtfUnderline;
    _isDirty = true;
    notifyListeners();
  }

  void setRtfFontSize(double size) {
    _rtfFontSize = size.clamp(10.0, 48.0);
    _isDirty = true;
    notifyListeners();
  }

  void setRtfColor(Color color) {
    _rtfColor = color;
    _isDirty = true;
    notifyListeners();
  }

  /// Returns the text payload to write to disk (valid RTF for `.rtf`, or
  /// normalized LF text for all other formats).
  String buildPersistableContent() {
    if (!format.isRtf) return controller.text;
    final updatedSpans = [
      RtfSpan(
        text: controller.text,
        bold: _rtfBold,
        italic: _rtfItalic,
        underline: _rtfUnderline,
        fontSize: _rtfFontSize,
        color: _rtfColor,
      ),
    ];
    _rtfSpans = updatedSpans;
    return RtfService.serialize(updatedSpans);
  }
}
