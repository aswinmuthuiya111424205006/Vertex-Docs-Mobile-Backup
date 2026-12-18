import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:xml/xml.dart';

import '../models/text_file_model.dart';

/// Node for collapsible JSON / XML structured tree view.
class StructuredTreeNode {
  final String label;
  final String valuePreview;
  final List<StructuredTreeNode> children;

  const StructuredTreeNode({
    required this.label,
    required this.valuePreview,
    this.children = const [],
  });

  bool get isExpandable => children.isNotEmpty;
}

/// Lightweight, line-oriented syntax highlighter, formatter, and bracket matcher
/// for programming, markup, and configuration files.
class SyntaxHighlighterService {
  static const Color _commentColor = Color(0xFF64748B);
  static const Color _keywordColor = Color(0xFF15803D);
  static const Color _typeColor = Color(0xFF0369A1);
  static const Color _stringColor = Color(0xFFB45309);
  static const Color _numberColor = Color(0xFF7C3AED);
  static const Color _keyColor = Color(0xFF0F766E);
  static const Color _tagColor = Color(0xFF1D4ED8);
  static const Color _defaultColor = Color(0xFF0F172A);

  static const Set<String> _codeKeywords = {
    'abstract',
    'as',
    'assert',
    'async',
    'await',
    'break',
    'case',
    'catch',
    'class',
    'const',
    'continue',
    'def',
    'default',
    'defer',
    'do',
    'else',
    'enum',
    'export',
    'extends',
    'false',
    'final',
    'finally',
    'fn',
    'for',
    'from',
    'fun',
    'func',
    'function',
    'go',
    'if',
    'implements',
    'import',
    'in',
    'interface',
    'is',
    'late',
    'let',
    'match',
    'mixin',
    'mut',
    'new',
    'null',
    'nullptr',
    'None',
    'object',
    'override',
    'package',
    'private',
    'protected',
    'pub',
    'public',
    'raise',
    'return',
    'sealed',
    'select',
    'self',
    'static',
    'struct',
    'super',
    'switch',
    'this',
    'throw',
    'throws',
    'trait',
    'true',
    'True',
    'False',
    'try',
    'type',
    'typeof',
    'using',
    'val',
    'var',
    'void',
    'when',
    'where',
    'while',
    'with',
    'yield',
    'SELECT',
    'FROM',
    'WHERE',
    'INSERT',
    'INTO',
    'VALUES',
    'UPDATE',
    'SET',
    'DELETE',
    'CREATE',
    'TABLE',
    'ALTER',
    'DROP',
    'JOIN',
    'LEFT',
    'RIGHT',
    'INNER',
    'ON',
    'GROUP',
    'BY',
    'ORDER',
    'LIMIT',
    'AS',
    'AND',
    'OR',
    'NOT',
    'insert',
    'into',
    'values',
    'update',
    'set',
    'delete',
    'create',
    'table',
    'join',
    'group',
    'order',
    'limit',
  };

  static const Set<String> _types = {
    'int',
    'double',
    'float',
    'bool',
    'boolean',
    'String',
    'string',
    'void',
    'char',
    'byte',
    'short',
    'long',
    'List',
    'Map',
    'Set',
    'Future',
    'Stream',
    'Widget',
    'BuildContext',
    'State',
    'Uint8List',
    'dynamic',
    'num',
    'any',
    'number',
    'object',
    'u32',
    'u64',
    'i32',
    'i64',
    'usize',
    'str',
    'Vec',
  };

  /// Highlights a single [line] according to [format].
  static List<TextSpan> highlightLine(
    String line,
    TextFormatInfo format,
    TextStyle baseStyle,
  ) {
    if (line.isEmpty) return [TextSpan(text: '', style: baseStyle)];

    final ext = format.extension;
    if (ext == 'json') {
      return _highlightJsonLine(line, baseStyle);
    }
    if (ext == 'xml' || ext == 'html') {
      return _highlightMarkupLine(line, baseStyle);
    }
    if (ext == 'yaml' ||
        ext == 'yml' ||
        ext == 'toml' ||
        ext == 'ini' ||
        ext == 'env' ||
        ext == 'properties' ||
        ext == 'config' ||
        ext == 'conf') {
      return _highlightConfigLine(line, baseStyle);
    }
    if (format.category == TextFileCategory.code) {
      return _highlightCodeLine(line, ext, baseStyle);
    }
    return [TextSpan(text: line, style: baseStyle)];
  }

  static List<TextSpan> _highlightCodeLine(
    String line,
    String ext,
    TextStyle baseStyle,
  ) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('//') ||
        trimmed.startsWith('--') ||
        (const {'py', 'rb', 'sh', 'ps1'}.contains(ext) &&
            trimmed.startsWith('#'))) {
      return [
        TextSpan(
          text: line,
          style: baseStyle.copyWith(
            color: _commentColor,
            fontStyle: FontStyle.italic,
          ),
        ),
      ];
    }

    final pattern = RegExp(
      r'''(\/\/.*$|#.*$|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`[^`]*`|\b\d+(?:\.\d+)?\b|@[A-Za-z_]\w*|\b[A-Za-z_]\w*\b)''',
    );
    return _tokenizeWithRegex(line, pattern, baseStyle, (token) {
      if (token.startsWith('//') ||
          (token.startsWith('#') &&
              const {'py', 'rb', 'sh', 'ps1'}.contains(ext))) {
        return baseStyle.copyWith(
          color: _commentColor,
          fontStyle: FontStyle.italic,
        );
      }
      if (token.startsWith('"') ||
          token.startsWith("'") ||
          token.startsWith('`')) {
        return baseStyle.copyWith(color: _stringColor);
      }
      if (token.startsWith('@')) {
        return baseStyle.copyWith(color: _typeColor);
      }
      if (RegExp(r'^\d').hasMatch(token)) {
        return baseStyle.copyWith(color: _numberColor);
      }
      if (_codeKeywords.contains(token)) {
        return baseStyle.copyWith(
          color: _keywordColor,
          fontWeight: FontWeight.w600,
        );
      }
      if (_types.contains(token)) {
        return baseStyle.copyWith(color: _typeColor);
      }
      return baseStyle.copyWith(color: _defaultColor);
    });
  }

  static List<TextSpan> _highlightJsonLine(String line, TextStyle baseStyle) {
    final pattern = RegExp(
      r'''("(?:\\.|[^"\\])*"\s*:|"(?:\\.|[^"\\])*"|\b(?:true|false|null)\b|-?\d+(?:\.\d+)?)''',
    );
    return _tokenizeWithRegex(line, pattern, baseStyle, (token) {
      if (token.endsWith(':')) {
        return baseStyle.copyWith(
          color: _keyColor,
          fontWeight: FontWeight.w600,
        );
      }
      if (token.startsWith('"')) {
        return baseStyle.copyWith(color: _stringColor);
      }
      if (token == 'true' || token == 'false' || token == 'null') {
        return baseStyle.copyWith(
          color: _keywordColor,
          fontWeight: FontWeight.w600,
        );
      }
      return baseStyle.copyWith(color: _numberColor);
    });
  }

  static List<TextSpan> _highlightMarkupLine(String line, TextStyle baseStyle) {
    final pattern = RegExp(
      r'''(<!--.*?-->|<\/?[A-Za-z_][\w:.-]*|\/?>|"(?:\\.|[^"\\])*"|\b[A-Za-z_:][\w:.-]*(?==))''',
    );
    return _tokenizeWithRegex(line, pattern, baseStyle, (token) {
      if (token.startsWith('<!--')) {
        return baseStyle.copyWith(
          color: _commentColor,
          fontStyle: FontStyle.italic,
        );
      }
      if (token.startsWith('<') || token == '>' || token == '/>') {
        return baseStyle.copyWith(
          color: _tagColor,
          fontWeight: FontWeight.w600,
        );
      }
      if (token.startsWith('"')) {
        return baseStyle.copyWith(color: _stringColor);
      }
      return baseStyle.copyWith(color: _keyColor);
    });
  }

  static List<TextSpan> _highlightConfigLine(String line, TextStyle baseStyle) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('#') || trimmed.startsWith(';')) {
      return [
        TextSpan(
          text: line,
          style: baseStyle.copyWith(
            color: _commentColor,
            fontStyle: FontStyle.italic,
          ),
        ),
      ];
    }
    if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
      return [
        TextSpan(
          text: line,
          style: baseStyle.copyWith(
            color: _tagColor,
            fontWeight: FontWeight.w700,
          ),
        ),
      ];
    }

    final sep = line.indexOf(RegExp(r'[:=]'));
    if (sep > 0) {
      final keyPart = line.substring(0, sep + 1);
      final valPart = line.substring(sep + 1);
      return [
        TextSpan(
          text: keyPart,
          style: baseStyle.copyWith(
            color: _keyColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        TextSpan(
          text: valPart,
          style: baseStyle.copyWith(color: _stringColor),
        ),
      ];
    }
    return [TextSpan(text: line, style: baseStyle)];
  }

  static List<TextSpan> _tokenizeWithRegex(
    String line,
    RegExp pattern,
    TextStyle baseStyle,
    TextStyle Function(String token) styleFor,
  ) {
    final spans = <TextSpan>[];
    int last = 0;
    for (final m in pattern.allMatches(line)) {
      if (m.start > last) {
        spans.add(
          TextSpan(text: line.substring(last, m.start), style: baseStyle),
        );
      }
      final tok = m.group(0)!;
      spans.add(TextSpan(text: tok, style: styleFor(tok)));
      last = m.end;
    }
    if (last < line.length) {
      spans.add(TextSpan(text: line.substring(last), style: baseStyle));
    }
    return spans;
  }

  /// Pretty-prints valid JSON with 2-space indentation.
  static String formatJson(String raw) {
    final decoded = jsonDecode(raw);
    return const JsonEncoder.withIndent('  ').convert(decoded);
  }

  /// Pretty-prints valid XML with 2-space indentation.
  static String formatXml(String raw) {
    final doc = XmlDocument.parse(raw);
    return doc.toXmlString(pretty: true, indent: '  ');
  }

  /// Builds expandable tree nodes for JSON View Mode.
  static List<StructuredTreeNode> buildJsonTree(String raw) {
    final decoded = jsonDecode(raw);
    return [_jsonNode('root', decoded)];
  }

  static StructuredTreeNode _jsonNode(String key, dynamic val) {
    if (val is Map<String, dynamic>) {
      return StructuredTreeNode(
        label: key,
        valuePreview: '{${val.length} keys}',
        children: [for (final e in val.entries) _jsonNode(e.key, e.value)],
      );
    }
    if (val is List) {
      return StructuredTreeNode(
        label: key,
        valuePreview: '[${val.length} items]',
        children: [
          for (int i = 0; i < val.length; i++) _jsonNode('[$i]', val[i]),
        ],
      );
    }
    return StructuredTreeNode(label: key, valuePreview: jsonEncode(val));
  }

  /// Builds expandable tree nodes for XML View Mode.
  static List<StructuredTreeNode> buildXmlTree(String raw) {
    final doc = XmlDocument.parse(raw);
    return [_xmlNode(doc.rootElement)];
  }

  static StructuredTreeNode _xmlNode(XmlElement el) {
    final childElements = el.childElements.toList();
    final attrs = el.attributes
        .map((a) => '${a.name.qualified}="${a.value}"')
        .join(' ');
    final text = childElements.isEmpty ? el.innerText.trim() : '';
    final preview = [
      if (attrs.isNotEmpty) attrs,
      if (text.isNotEmpty) text,
    ].join(' • ');
    return StructuredTreeNode(
      label: '<${el.name.qualified}>',
      valuePreview: preview,
      children: [for (final c in childElements) _xmlNode(c)],
    );
  }

  /// Finds the matching bracket index for the character at or before [offset].
  static int? findMatchingBracket(String text, int offset) {
    if (text.isEmpty) return null;
    int? targetPos;
    if (offset >= 0 && offset < text.length && _isBracket(text[offset])) {
      targetPos = offset;
    } else if (offset > 0 &&
        offset - 1 < text.length &&
        _isBracket(text[offset - 1])) {
      targetPos = offset - 1;
    }
    if (targetPos == null) return null;

    final ch = text[targetPos];
    const openToClose = {'(': ')', '{': '}', '[': ']'};
    const closeToOpen = {')': '(', '}': '{', ']': '['};

    if (openToClose.containsKey(ch)) {
      final close = openToClose[ch]!;
      int depth = 0;
      for (int i = targetPos; i < text.length; i++) {
        if (text[i] == ch) depth++;
        if (text[i] == close) {
          depth--;
          if (depth == 0) return i;
        }
      }
    } else if (closeToOpen.containsKey(ch)) {
      final open = closeToOpen[ch]!;
      int depth = 0;
      for (int i = targetPos; i >= 0; i--) {
        if (text[i] == ch) depth++;
        if (text[i] == open) {
          depth--;
          if (depth == 0) return i;
        }
      }
    }
    return null;
  }

  static bool _isBracket(String ch) =>
      ch == '(' ||
      ch == ')' ||
      ch == '{' ||
      ch == '}' ||
      ch == '[' ||
      ch == ']';
}
