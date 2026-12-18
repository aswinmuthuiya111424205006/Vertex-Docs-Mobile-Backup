import 'package:flutter/material.dart';

/// Formatted span inside an RTF document.
class RtfSpan {
  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final double fontSize;
  final Color color;

  const RtfSpan({
    required this.text,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.fontSize = 15.0,
    this.color = const Color(0xFF0F172A),
  });

  RtfSpan copyWith({
    String? text,
    bool? bold,
    bool? italic,
    bool? underline,
    double? fontSize,
    Color? color,
  }) {
    return RtfSpan(
      text: text ?? this.text,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      fontSize: fontSize ?? this.fontSize,
      color: color ?? this.color,
    );
  }
}

class _RtfState {
  bool bold;
  bool italic;
  bool underline;
  double fontSize;
  int colorIndex;
  int uc;
  bool skipGroup;

  _RtfState({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.fontSize = 15.0,
    this.colorIndex = 0,
    this.uc = 1,
    this.skipGroup = false,
  });

  _RtfState clone() => _RtfState(
    bold: bold,
    italic: italic,
    underline: underline,
    fontSize: fontSize,
    colorIndex: colorIndex,
    uc: uc,
    skipGroup: skipGroup,
  );
}

/// Parses and serializes `.rtf` documents while preserving bold, italic,
/// underline, font size, colors, paragraphs, and Unicode characters.
class RtfService {
  static const Set<String> _ignoredDestinations = {
    'fonttbl',
    'colortbl',
    'stylesheet',
    'info',
    'pict',
    'object',
    'header',
    'footer',
    'fldinst',
  };

  /// Parses raw RTF source into formatted [RtfSpan]s.
  static List<RtfSpan> parse(String raw) {
    if (!raw.trimLeft().startsWith(r'{\rtf')) {
      return [RtfSpan(text: raw)];
    }

    final colorTable = _parseColorTable(raw);
    final spans = <RtfSpan>[];
    final stack = <_RtfState>[];
    var state = _RtfState();
    final buf = StringBuffer();

    void flushBuf() {
      if (buf.isEmpty) return;
      final color =
          (state.colorIndex > 0 && state.colorIndex < colorTable.length)
          ? colorTable[state.colorIndex]
          : const Color(0xFF0F172A);
      spans.add(
        RtfSpan(
          text: buf.toString(),
          bold: state.bold,
          italic: state.italic,
          underline: state.underline,
          fontSize: state.fontSize,
          color: color,
        ),
      );
      buf.clear();
    }

    int i = 0;
    while (i < raw.length) {
      final ch = raw[i];
      if (ch == '{') {
        flushBuf();
        stack.add(state.clone());
        i++;
      } else if (ch == '}') {
        flushBuf();
        if (stack.isNotEmpty) {
          state = stack.removeLast();
        }
        i++;
      } else if (ch == '\\') {
        i++;
        if (i >= raw.length) break;
        final next = raw[i];
        if (next == '\\' || next == '{' || next == '}') {
          if (!state.skipGroup) buf.write(next);
          i++;
        } else if (next == "'") {
          if (i + 2 < raw.length) {
            final hex = raw.substring(i + 1, i + 3);
            final code = int.tryParse(hex, radix: 16);
            if (!state.skipGroup && code != null) {
              buf.writeCharCode(code);
            }
            i += 3;
          } else {
            i++;
          }
        } else if (next == '*') {
          state.skipGroup = true;
          i++;
        } else if (next == '~') {
          if (!state.skipGroup) buf.write(' ');
          i++;
        } else if (next == '\n' || next == '\r') {
          if (!state.skipGroup) buf.write('\n');
          i++;
        } else if (RegExp(r'[A-Za-z]').hasMatch(next)) {
          final wordStart = i;
          while (i < raw.length && RegExp(r'[A-Za-z]').hasMatch(raw[i])) {
            i++;
          }
          final word = raw.substring(wordStart, i);
          int? param;
          if (i < raw.length &&
              (raw[i] == '-' || RegExp(r'[0-9]').hasMatch(raw[i]))) {
            final numStart = i;
            if (raw[i] == '-') i++;
            while (i < raw.length && RegExp(r'[0-9]').hasMatch(raw[i])) {
              i++;
            }
            param = int.tryParse(raw.substring(numStart, i));
          }
          if (i < raw.length && raw[i] == ' ') {
            i++;
          }

          if (_ignoredDestinations.contains(word)) {
            state.skipGroup = true;
            continue;
          }
          if (state.skipGroup) continue;

          switch (word) {
            case 'par':
            case 'line':
              buf.write('\n');
              break;
            case 'tab':
              buf.write('\t');
              break;
            case 'b':
              flushBuf();
              state.bold = param != 0;
              break;
            case 'i':
              flushBuf();
              state.italic = param != 0;
              break;
            case 'ul':
              flushBuf();
              state.underline = param != 0;
              break;
            case 'ulnone':
              flushBuf();
              state.underline = false;
              break;
            case 'fs':
              if (param != null && param > 0) {
                flushBuf();
                state.fontSize = (param / 2.0).clamp(10.0, 48.0);
              }
              break;
            case 'cf':
              if (param != null && param >= 0) {
                flushBuf();
                state.colorIndex = param;
              }
              break;
            case 'uc':
              if (param != null && param >= 0) {
                state.uc = param;
              }
              break;
            case 'u':
              if (param != null) {
                final code = param < 0 ? param + 65536 : param;
                buf.writeCharCode(code);
                // Skip replacement characters
                int skipped = 0;
                while (skipped < state.uc &&
                    i < raw.length &&
                    raw[i] != '\\' &&
                    raw[i] != '{' &&
                    raw[i] != '}') {
                  i++;
                  skipped++;
                }
              }
              break;
            case 'plain':
              flushBuf();
              state.bold = false;
              state.italic = false;
              state.underline = false;
              state.fontSize = 15.0;
              state.colorIndex = 0;
              break;
          }
        } else {
          i++;
        }
      } else if (ch == '\r' || ch == '\n') {
        i++;
      } else {
        if (!state.skipGroup) buf.write(ch);
        i++;
      }
    }
    flushBuf();
    return spans.isEmpty ? [const RtfSpan(text: '')] : spans;
  }

  /// Extracts plain text from RTF spans.
  static String toPlainText(String raw) {
    return parse(raw).map((s) => s.text).join();
  }

  /// Builds a valid RTF document from formatted [spans].
  static String serialize(List<RtfSpan> spans) {
    final colors = <Color>[const Color(0xFF0F172A)];
    for (final s in spans) {
      if (!colors.contains(s.color)) {
        colors.add(s.color);
      }
    }

    final buf = StringBuffer();
    buf.write(r'{\rtf1\ansi\ansicpg1252\deff0');
    buf.write(r'{\fonttbl{\f0\fnil\fcharset0 Calibri;}}');
    buf.write(r'{\colortbl;');
    for (int i = 1; i < colors.length; i++) {
      final c = colors[i];
      final r = (c.r * 255).round().clamp(0, 255);
      final g = (c.g * 255).round().clamp(0, 255);
      final b = (c.b * 255).round().clamp(0, 255);
      buf.write('\\red$r\\green$g\\blue$b;');
    }
    buf.write('}');

    for (final s in spans) {
      final fs = (s.fontSize * 2).round();
      final cfIdx = colors.indexOf(s.color);
      buf.write('{');
      buf.write('\\fs$fs');
      if (cfIdx > 0) buf.write('\\cf$cfIdx');
      if (s.bold) buf.write(r'\b');
      if (s.italic) buf.write(r'\i');
      if (s.underline) buf.write(r'\ul');
      buf.write(' ');
      for (final rune in s.text.runes) {
        if (rune == 10) {
          buf.write(r'\par ');
        } else if (rune == 9) {
          buf.write(r'\tab ');
        } else if (rune == 92 || rune == 123 || rune == 125) {
          buf.write('\\${String.fromCharCode(rune)}');
        } else if (rune >= 32 && rune <= 126) {
          buf.writeCharCode(rune);
        } else {
          final signed = rune > 32767 ? rune - 65536 : rune;
          buf.write('\\u$signed?');
        }
      }
      buf.write('}');
    }
    buf.write('}');
    return buf.toString();
  }

  static List<Color> _parseColorTable(String raw) {
    final colors = <Color>[const Color(0xFF0F172A)];
    final idx = raw.indexOf(r'{\colortbl');
    if (idx < 0) return colors;
    final end = raw.indexOf('}', idx);
    if (end < 0) return colors;
    final tbl = raw.substring(idx, end);
    final entries = tbl.split(';');
    for (final entry in entries) {
      final rMatch = RegExp(r'\\red(\d+)').firstMatch(entry);
      final gMatch = RegExp(r'\\green(\d+)').firstMatch(entry);
      final bMatch = RegExp(r'\\blue(\d+)').firstMatch(entry);
      if (rMatch != null && gMatch != null && bMatch != null) {
        final r = int.parse(rMatch.group(1)!).clamp(0, 255);
        final g = int.parse(gMatch.group(1)!).clamp(0, 255);
        final b = int.parse(bMatch.group(1)!).clamp(0, 255);
        colors.add(Color.fromARGB(255, r, g, b));
      }
    }
    return colors;
  }
}
