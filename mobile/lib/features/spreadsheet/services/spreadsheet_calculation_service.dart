import 'dart:math' as math;

import '../models/spreadsheet_models.dart';

/// Pure-Dart spreadsheet formula evaluator with dependency cycle detection.
class SpreadsheetCalculationService {
  /// Recalculates all formula cells across every worksheet in [workbook].
  static void recalculateWorkbook(SpreadsheetWorkbook workbook) {
    final cache = <String, dynamic>{};
    final visiting = <String>{};

    for (int sIdx = 0; sIdx < workbook.sheets.length; sIdx++) {
      final sheet = workbook.sheets[sIdx];
      final keys = sheet.cells.keys.toList();
      for (final k in keys) {
        final cell = sheet.cells[k];
        if (cell == null || !cell.hasFormula) continue;
        final parts = k.split(':');
        if (parts.length != 2) continue;
        final row = int.tryParse(parts[0]);
        final col = int.tryParse(parts[1]);
        if (row == null || col == null) continue;
        final val = _evaluateCell(workbook, sIdx, row, col, cache, visiting);
        sheet.cells[k] = cell.copyWith(computedValue: val);
      }
    }
  }

  /// Evaluates a single formula string in the context of [sheetIndex].
  static dynamic evaluateFormula(
    SpreadsheetWorkbook workbook,
    int sheetIndex,
    String formula,
  ) {
    final cache = <String, dynamic>{};
    final visiting = <String>{};
    return _evalExpression(
      workbook,
      sheetIndex,
      formula.startsWith('=') ? formula.substring(1).trim() : formula.trim(),
      cache,
      visiting,
    );
  }

  static dynamic _evaluateCell(
    SpreadsheetWorkbook workbook,
    int sheetIndex,
    int row,
    int col,
    Map<String, dynamic> cache,
    Set<String> visiting,
  ) {
    final cacheKey = '$sheetIndex:$row:$col';
    if (cache.containsKey(cacheKey)) return cache[cacheKey];
    if (visiting.contains(cacheKey)) return '#REF!';

    if (sheetIndex < 0 || sheetIndex >= workbook.sheets.length) return '#REF!';
    final sheet = workbook.sheets[sheetIndex];
    final cell = sheet.cellAt(row, col);
    if (cell == null) return 0;

    if (!cell.hasFormula) {
      final raw = cell.rawValue.trim();
      if (raw.isEmpty) return '';
      final n = num.tryParse(raw);
      if (n != null) return n;
      if (raw.toUpperCase() == 'TRUE') return true;
      if (raw.toUpperCase() == 'FALSE') return false;
      return raw;
    }

    visiting.add(cacheKey);
    final result = _evalExpression(
      workbook,
      sheetIndex,
      cell.formula!.substring(1).trim(),
      cache,
      visiting,
    );
    visiting.remove(cacheKey);
    cache[cacheKey] = result;
    return result;
  }

  static dynamic _evalExpression(
    SpreadsheetWorkbook workbook,
    int sheetIndex,
    String expr,
    Map<String, dynamic> cache,
    Set<String> visiting,
  ) {
    if (expr.isEmpty) return '';
    try {
      final parser = _FormulaParser(
        expr: expr,
        workbook: workbook,
        sheetIndex: sheetIndex,
        cache: cache,
        visiting: visiting,
      );
      final val = parser.parseComparison();
      if (!parser.isAtEnd) return '#VALUE!';
      return val;
    } on _FormulaError catch (e) {
      return e.code;
    } catch (_) {
      return '#VALUE!';
    }
  }
}

class _FormulaError implements Exception {
  final String code;
  const _FormulaError(this.code);
}

class _FormulaParser {
  final String expr;
  final SpreadsheetWorkbook workbook;
  final int sheetIndex;
  final Map<String, dynamic> cache;
  final Set<String> visiting;
  int pos = 0;

  _FormulaParser({
    required this.expr,
    required this.workbook,
    required this.sheetIndex,
    required this.cache,
    required this.visiting,
  });

  bool get isAtEnd {
    _skipWs();
    return pos >= expr.length;
  }

  void _skipWs() {
    while (pos < expr.length && expr.codeUnitAt(pos) <= 32) {
      pos++;
    }
  }

  bool _match(String token) {
    _skipWs();
    if (expr.startsWith(token, pos)) {
      pos += token.length;
      return true;
    }
    return false;
  }

  dynamic parseComparison() {
    var left = parseAddSub();
    _skipWs();
    if (_match('<>') || _match('!=')) {
      final right = parseAddSub();
      return _compareValues(left, right) != 0;
    }
    if (_match('<=')) {
      final right = parseAddSub();
      return _compareValues(left, right) <= 0;
    }
    if (_match('>=')) {
      final right = parseAddSub();
      return _compareValues(left, right) >= 0;
    }
    if (_match('=')) {
      final right = parseAddSub();
      return _compareValues(left, right) == 0;
    }
    if (_match('<')) {
      final right = parseAddSub();
      return _compareValues(left, right) < 0;
    }
    if (_match('>')) {
      final right = parseAddSub();
      return _compareValues(left, right) > 0;
    }
    return left;
  }

  dynamic parseAddSub() {
    var left = parseMulDiv();
    while (true) {
      if (_match('+')) {
        final right = parseMulDiv();
        left = _toNum(left) + _toNum(right);
      } else if (_match('-')) {
        final right = parseMulDiv();
        left = _toNum(left) - _toNum(right);
      } else if (_match('&')) {
        final right = parseMulDiv();
        left = '${_toStr(left)}${_toStr(right)}';
      } else {
        break;
      }
    }
    return left;
  }

  dynamic parseMulDiv() {
    var left = parsePower();
    while (true) {
      if (_match('*')) {
        final right = parsePower();
        left = _toNum(left) * _toNum(right);
      } else if (_match('/')) {
        final right = _toNum(parsePower());
        if (right == 0) throw const _FormulaError('#DIV/0!');
        left = _toNum(left) / right;
      } else {
        break;
      }
    }
    return left;
  }

  dynamic parsePower() {
    var left = parseUnary();
    if (_match('^')) {
      final right = parsePower();
      return math.pow(_toNum(left), _toNum(right));
    }
    return left;
  }

  dynamic parseUnary() {
    if (_match('-')) {
      return -_toNum(parseUnary());
    }
    if (_match('+')) {
      return _toNum(parseUnary());
    }
    return parsePrimary();
  }

  dynamic parsePrimary() {
    _skipWs();
    if (pos >= expr.length) throw const _FormulaError('#VALUE!');

    if (_match('(')) {
      final val = parseComparison();
      if (!_match(')')) throw const _FormulaError('#VALUE!');
      return val;
    }

    // String literal "..."
    if (expr[pos] == '"') {
      pos++;
      final buf = StringBuffer();
      while (pos < expr.length) {
        if (expr[pos] == '"') {
          if (pos + 1 < expr.length && expr[pos + 1] == '"') {
            buf.write('"');
            pos += 2;
          } else {
            pos++;
            return buf.toString();
          }
        } else {
          buf.write(expr[pos++]);
        }
      }
      throw const _FormulaError('#VALUE!');
    }

    // Number literal
    final numMatch = RegExp(r'\d+(?:\.\d+)?').matchAsPrefix(expr, pos);
    if (numMatch != null) {
      pos = numMatch.end;
      final s = numMatch.group(0)!;
      return int.tryParse(s) ?? double.parse(s);
    }

    // Identifier: Sheet!Ref, Function(...), Boolean, or CellRef
    final identMatch = RegExp(
      r"('?[A-Za-z0-9_ ]+'?!)?\$?[A-Za-z]+\$?\d*|[A-Za-z_][A-Za-z0-9_\.]*",
    ).matchAsPrefix(expr, pos);
    if (identMatch != null) {
      final rawToken = identMatch.group(0)!;
      pos = identMatch.end;
      _skipWs();

      // Function call
      if (pos < expr.length && expr[pos] == '(') {
        pos++;
        return _evalFunction(rawToken.toUpperCase());
      }

      if (rawToken.toUpperCase() == 'TRUE') return true;
      if (rawToken.toUpperCase() == 'FALSE') return false;

      // Cell reference (possibly with sheet prefix)
      final resolved = _resolveSingleRef(rawToken);
      if (resolved == null) throw const _FormulaError('#NAME?');
      return SpreadsheetCalculationService._evaluateCell(
        workbook,
        resolved.sheetIndex,
        resolved.row,
        resolved.col,
        cache,
        visiting,
      );
    }

    throw const _FormulaError('#VALUE!');
  }

  dynamic _evalFunction(String name) {
    final args = <dynamic>[];
    final rangeArgs = <List<dynamic>>[];

    _skipWs();
    if (!_match(')')) {
      while (true) {
        _skipWs();
        // Check if this argument is a range like A1:B10 or Sheet2!A1:B10
        final rangeMatch = RegExp(
          r"('?[A-Za-z0-9_ ]+'?!)?\$?[A-Za-z]+\$?\d+:\$?[A-Za-z]+\$?\d+",
        ).matchAsPrefix(expr, pos);
        if (rangeMatch != null) {
          pos = rangeMatch.end;
          final values = _resolveRangeValues(rangeMatch.group(0)!);
          args.add(values);
          rangeArgs.add(values);
        } else {
          final v = parseComparison();
          args.add(v);
          rangeArgs.add([v]);
        }
        _skipWs();
        if (_match(',')) continue;
        if (_match(')')) break;
        throw const _FormulaError('#VALUE!');
      }
    }

    List<dynamic> flatten() {
      final out = <dynamic>[];
      for (final a in args) {
        if (a is List) {
          out.addAll(a);
        } else {
          out.add(a);
        }
      }
      return out;
    }

    switch (name) {
      case 'SUM':
        num total = 0;
        for (final v in flatten()) {
          if (v is num) total += v;
          if (v is String && v.startsWith('#')) throw _FormulaError(v);
        }
        return total;

      case 'AVERAGE':
        num total = 0;
        int count = 0;
        for (final v in flatten()) {
          if (v is num) {
            total += v;
            count++;
          } else if (v is String && v.startsWith('#')) {
            throw _FormulaError(v);
          }
        }
        if (count == 0) throw const _FormulaError('#DIV/0!');
        return total / count;

      case 'COUNT':
        int count = 0;
        for (final v in flatten()) {
          if (v is num) count++;
        }
        return count;

      case 'COUNTA':
        int count = 0;
        for (final v in flatten()) {
          if (v != null && v.toString().isNotEmpty) count++;
        }
        return count;

      case 'MAX':
        num? best;
        for (final v in flatten()) {
          if (v is num && (best == null || v > best)) best = v;
        }
        return best ?? 0;

      case 'MIN':
        num? best;
        for (final v in flatten()) {
          if (v is num && (best == null || v < best)) best = v;
        }
        return best ?? 0;

      case 'IF':
        if (args.length < 2) throw const _FormulaError('#VALUE!');
        final cond = _toBool(args[0]);
        if (cond) return args[1];
        return args.length >= 3 ? args[2] : false;

      case 'AND':
        for (final v in flatten()) {
          if (!_toBool(v)) return false;
        }
        return true;

      case 'OR':
        for (final v in flatten()) {
          if (_toBool(v)) return true;
        }
        return false;

      case 'CONCATENATE':
      case 'CONCAT':
        return flatten().map(_toStr).join();

      case 'COUNTIF':
        if (args.length < 2) throw const _FormulaError('#VALUE!');
        final list = args[0] is List ? args[0] as List : [args[0]];
        final criteria = args[1];
        int matches = 0;
        for (final v in list) {
          if (_matchesCriteria(v, criteria)) matches++;
        }
        return matches;

      case 'SUMIF':
        if (args.length < 2) throw const _FormulaError('#VALUE!');
        final range = args[0] is List ? args[0] as List : [args[0]];
        final criteria = args[1];
        final sumRange = args.length >= 3
            ? (args[2] is List ? args[2] as List : [args[2]])
            : range;
        num total = 0;
        for (int i = 0; i < range.length && i < sumRange.length; i++) {
          if (_matchesCriteria(range[i], criteria)) {
            final sv = sumRange[i];
            if (sv is num) total += sv;
          }
        }
        return total;

      case 'ROUND':
        if (args.isEmpty) throw const _FormulaError('#VALUE!');
        final val = _toNum(args[0]);
        final digits = args.length >= 2 ? _toNum(args[1]).toInt() : 0;
        final factor = math.pow(10, digits);
        return (val * factor).round() / factor;

      case 'ABS':
        if (args.isEmpty) throw const _FormulaError('#VALUE!');
        return _toNum(args[0]).abs();

      case 'LEN':
        if (args.isEmpty) throw const _FormulaError('#VALUE!');
        return _toStr(args[0]).length;

      case 'UPPER':
        if (args.isEmpty) throw const _FormulaError('#VALUE!');
        return _toStr(args[0]).toUpperCase();

      case 'LOWER':
        if (args.isEmpty) throw const _FormulaError('#VALUE!');
        return _toStr(args[0]).toLowerCase();

      default:
        throw const _FormulaError('#NAME?');
    }
  }

  ({int sheetIndex, int row, int col})? _resolveSingleRef(String token) {
    int targetSheet = sheetIndex;
    String cellPart = token;
    final bang = token.indexOf('!');
    if (bang > 0) {
      final rawSheet = token
          .substring(0, bang)
          .replaceAll("'", '')
          .trim()
          .toLowerCase();
      cellPart = token.substring(bang + 1);
      final idx = workbook.sheets.indexWhere(
        (s) => s.name.toLowerCase() == rawSheet,
      );
      if (idx == -1) throw const _FormulaError('#REF!');
      targetSheet = idx;
    }
    final parsed = SpreadsheetCoord.parseCellRef(cellPart);
    if (parsed == null) return null;
    return (sheetIndex: targetSheet, row: parsed.row, col: parsed.col);
  }

  List<dynamic> _resolveRangeValues(String token) {
    int targetSheet = sheetIndex;
    String rangePart = token;
    final bang = token.indexOf('!');
    if (bang > 0) {
      final rawSheet = token
          .substring(0, bang)
          .replaceAll("'", '')
          .trim()
          .toLowerCase();
      rangePart = token.substring(bang + 1);
      final idx = workbook.sheets.indexWhere(
        (s) => s.name.toLowerCase() == rawSheet,
      );
      if (idx == -1) throw const _FormulaError('#REF!');
      targetSheet = idx;
    }
    final parts = rangePart.split(':');
    if (parts.length != 2) throw const _FormulaError('#REF!');
    final start = SpreadsheetCoord.parseCellRef(parts[0]);
    final end = SpreadsheetCoord.parseCellRef(parts[1]);
    if (start == null || end == null) throw const _FormulaError('#REF!');

    final minR = math.min(start.row, end.row);
    final maxR = math.max(start.row, end.row);
    final minC = math.min(start.col, end.col);
    final maxC = math.max(start.col, end.col);

    final values = <dynamic>[];
    for (int r = minR; r <= maxR; r++) {
      for (int c = minC; c <= maxC; c++) {
        values.add(
          SpreadsheetCalculationService._evaluateCell(
            workbook,
            targetSheet,
            r,
            c,
            cache,
            visiting,
          ),
        );
      }
    }
    return values;
  }

  num _toNum(dynamic v) {
    if (v is num) return v;
    if (v is bool) return v ? 1 : 0;
    if (v is String) {
      if (v.startsWith('#')) throw _FormulaError(v);
      if (v.trim().isEmpty) return 0;
      final n = num.tryParse(v.trim());
      if (n != null) return n;
    }
    throw const _FormulaError('#VALUE!');
  }

  String _toStr(dynamic v) => v == null ? '' : v.toString();

  bool _toBool(dynamic v) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) {
      final u = v.trim().toUpperCase();
      if (u == 'TRUE') return true;
      if (u == 'FALSE' || u.isEmpty) return false;
      return true;
    }
    return false;
  }

  int _compareValues(dynamic a, dynamic b) {
    if (a is num && b is num) return a.compareTo(b);
    return _toStr(a).compareTo(_toStr(b));
  }

  bool _matchesCriteria(dynamic val, dynamic criteria) {
    final critStr = _toStr(criteria).trim();
    for (final op in const ['>=', '<=', '<>', '!=', '>', '<', '=']) {
      if (critStr.startsWith(op)) {
        final rhsStr = critStr.substring(op.length).trim();
        final rhsNum = num.tryParse(rhsStr);
        final valNum = val is num ? val : num.tryParse(_toStr(val));
        if (rhsNum != null && valNum != null) {
          switch (op) {
            case '>=':
              return valNum >= rhsNum;
            case '<=':
              return valNum <= rhsNum;
            case '>':
              return valNum > rhsNum;
            case '<':
              return valNum < rhsNum;
            case '=':
              return valNum == rhsNum;
            case '<>':
            case '!=':
              return valNum != rhsNum;
          }
        }
        final cmp = _toStr(val).compareTo(rhsStr);
        switch (op) {
          case '=':
            return cmp == 0;
          case '<>':
          case '!=':
            return cmp != 0;
          case '>':
            return cmp > 0;
          case '<':
            return cmp < 0;
          case '>=':
            return cmp >= 0;
          case '<=':
            return cmp <= 0;
        }
      }
    }
    if (criteria is num && val is num) return val == criteria;
    return _toStr(val).toLowerCase() == critStr.toLowerCase();
  }
}
