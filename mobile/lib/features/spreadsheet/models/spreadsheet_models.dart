import 'dart:typed_data';
import 'dart:ui';

/// Supported number display formats for spreadsheet cells.
enum SpreadsheetNumberFormat { general, number, currency, percentage, date }

/// Horizontal text alignment inside a cell.
enum SpreadsheetHAlign { left, center, right }

/// Vertical text alignment inside a cell.
enum SpreadsheetVAlign { top, middle, bottom }

/// Immutable formatting metadata for a single cell.
class SpreadsheetCellStyle {
  final bool bold;
  final bool italic;
  final bool underline;
  final double fontSize;
  final Color fontColor;
  final Color? backgroundColor;
  final SpreadsheetHAlign hAlign;
  final SpreadsheetVAlign vAlign;
  final bool wrapText;
  final bool hasBorder;
  final SpreadsheetNumberFormat numberFormat;

  const SpreadsheetCellStyle({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.fontSize = 11.0,
    this.fontColor = const Color(0xFF111827),
    this.backgroundColor,
    this.hAlign = SpreadsheetHAlign.left,
    this.vAlign = SpreadsheetVAlign.middle,
    this.wrapText = false,
    this.hasBorder = false,
    this.numberFormat = SpreadsheetNumberFormat.general,
  });

  SpreadsheetCellStyle copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    double? fontSize,
    Color? fontColor,
    Color? backgroundColor,
    bool clearBackgroundColor = false,
    SpreadsheetHAlign? hAlign,
    SpreadsheetVAlign? vAlign,
    bool? wrapText,
    bool? hasBorder,
    SpreadsheetNumberFormat? numberFormat,
  }) {
    return SpreadsheetCellStyle(
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      fontSize: fontSize ?? this.fontSize,
      fontColor: fontColor ?? this.fontColor,
      backgroundColor: clearBackgroundColor
          ? null
          : (backgroundColor ?? this.backgroundColor),
      hAlign: hAlign ?? this.hAlign,
      vAlign: vAlign ?? this.vAlign,
      wrapText: wrapText ?? this.wrapText,
      hasBorder: hasBorder ?? this.hasBorder,
      numberFormat: numberFormat ?? this.numberFormat,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SpreadsheetCellStyle &&
        other.bold == bold &&
        other.italic == italic &&
        other.underline == underline &&
        other.fontSize == fontSize &&
        other.fontColor == fontColor &&
        other.backgroundColor == backgroundColor &&
        other.hAlign == hAlign &&
        other.vAlign == vAlign &&
        other.wrapText == wrapText &&
        other.hasBorder == hasBorder &&
        other.numberFormat == numberFormat;
  }

  @override
  int get hashCode => Object.hash(
    bold,
    italic,
    underline,
    fontSize,
    fontColor,
    backgroundColor,
    hAlign,
    vAlign,
    wrapText,
    hasBorder,
    numberFormat,
  );
}

/// Represents a single cell in a worksheet.
class SpreadsheetCell {
  final String rawValue;
  final String? formula;
  final dynamic computedValue;
  final SpreadsheetCellStyle style;
  final String? hyperlink;

  const SpreadsheetCell({
    this.rawValue = '',
    this.formula,
    this.computedValue,
    this.style = const SpreadsheetCellStyle(),
    this.hyperlink,
  });

  bool get hasFormula => formula != null && formula!.startsWith('=');

  /// The text shown in the formula bar when this cell is selected.
  String get formulaBarText => hasFormula ? formula! : rawValue;

  /// The formatted string rendered inside the grid cell.
  String get displayText {
    final val = hasFormula ? (computedValue ?? '') : _parsedRawValue();
    if (val == null) return '';
    if (val is num) {
      return _formatNumber(val);
    }
    return val.toString();
  }

  dynamic _parsedRawValue() {
    if (rawValue.isEmpty) return '';
    final n = num.tryParse(rawValue);
    if (n != null) return n;
    return rawValue;
  }

  String _formatNumber(num n) {
    switch (style.numberFormat) {
      case SpreadsheetNumberFormat.currency:
        return '\$${n.toStringAsFixed(2)}';
      case SpreadsheetNumberFormat.percentage:
        return '${(n * 100).toStringAsFixed(1)}%';
      case SpreadsheetNumberFormat.number:
        return n is int ? '$n.00' : n.toStringAsFixed(2);
      case SpreadsheetNumberFormat.date:
        // Excel serial date (days since 1899-12-30)
        if (n >= 1 && n < 2958466) {
          final dt = DateTime(1899, 12, 30).add(Duration(days: n.round()));
          return '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
        }
        return n.toString();
      case SpreadsheetNumberFormat.general:
        if (n is double && n == n.roundToDouble()) {
          return n.toInt().toString();
        }
        return n.toString();
    }
  }

  SpreadsheetCell copyWith({
    String? rawValue,
    String? formula,
    bool clearFormula = false,
    dynamic computedValue,
    SpreadsheetCellStyle? style,
    String? hyperlink,
  }) {
    return SpreadsheetCell(
      rawValue: rawValue ?? this.rawValue,
      formula: clearFormula ? null : (formula ?? this.formula),
      computedValue: computedValue ?? this.computedValue,
      style: style ?? this.style,
      hyperlink: hyperlink ?? this.hyperlink,
    );
  }
}

/// Rectangular merged cell region (0-based inclusive indices).
class MergedCellRange {
  final int startRow;
  final int startCol;
  final int endRow;
  final int endCol;

  const MergedCellRange({
    required this.startRow,
    required this.startCol,
    required this.endRow,
    required this.endCol,
  });

  bool contains(int row, int col) =>
      row >= startRow && row <= endRow && col >= startCol && col <= endCol;

  bool isAnchor(int row, int col) => row == startRow && col == startCol;

  String toA1Range() =>
      '${SpreadsheetCoord.cellRef(startRow, startCol)}:${SpreadsheetCoord.cellRef(endRow, endCol)}';
}

/// Active rectangular selection in a worksheet (0-based inclusive).
class CellSelectionRange {
  final int anchorRow;
  final int anchorCol;
  final int focusRow;
  final int focusCol;

  const CellSelectionRange({
    required this.anchorRow,
    required this.anchorCol,
    required this.focusRow,
    required this.focusCol,
  });

  const CellSelectionRange.single(int row, int col)
    : anchorRow = row,
      anchorCol = col,
      focusRow = row,
      focusCol = col;

  int get minRow => anchorRow < focusRow ? anchorRow : focusRow;
  int get maxRow => anchorRow > focusRow ? anchorRow : focusRow;
  int get minCol => anchorCol < focusCol ? anchorCol : focusCol;
  int get maxCol => anchorCol > focusCol ? anchorCol : focusCol;

  bool get isSingleCell => anchorRow == focusRow && anchorCol == focusCol;

  bool contains(int row, int col) =>
      row >= minRow && row <= maxRow && col >= minCol && col <= maxCol;

  String get referenceLabel {
    final start = SpreadsheetCoord.cellRef(minRow, minCol);
    if (isSingleCell) return start;
    return '$start:${SpreadsheetCoord.cellRef(maxRow, maxCol)}';
  }
}

/// Sparse worksheet model supporting 10,000+ rows efficiently.
class SpreadsheetSheet {
  final String name;
  final int sheetId;
  final Map<String, SpreadsheetCell> cells;
  final Map<int, double> columnWidths;
  final Map<int, double> rowHeights;
  final Set<int> hiddenRows;
  final Set<int> hiddenCols;
  final int frozenRows;
  final int frozenCols;
  final List<MergedCellRange> mergedRanges;
  final bool isHidden;
  final int? activeFilterCol;
  final String? activeFilterValue;
  final List<String> preservedXmlExtras;

  SpreadsheetSheet({
    required this.name,
    required this.sheetId,
    Map<String, SpreadsheetCell>? cells,
    Map<int, double>? columnWidths,
    Map<int, double>? rowHeights,
    Set<int>? hiddenRows,
    Set<int>? hiddenCols,
    this.frozenRows = 0,
    this.frozenCols = 0,
    List<MergedCellRange>? mergedRanges,
    this.isHidden = false,
    this.activeFilterCol,
    this.activeFilterValue,
    List<String>? preservedXmlExtras,
  }) : cells = cells ?? <String, SpreadsheetCell>{},
       columnWidths = columnWidths ?? <int, double>{},
       rowHeights = rowHeights ?? <int, double>{},
       hiddenRows = hiddenRows ?? <int>{},
       hiddenCols = hiddenCols ?? <int>{},
       mergedRanges = mergedRanges ?? <MergedCellRange>[],
       preservedXmlExtras = preservedXmlExtras ?? <String>[];

  static String keyFor(int row, int col) => '$row:$col';

  SpreadsheetCell? cellAt(int row, int col) => cells[keyFor(row, col)];

  double columnWidth(int col) => columnWidths[col] ?? 100.0;

  double rowHeight(int row) => rowHeights[row] ?? 32.0;

  int get maxUsedRow {
    int maxR = 0;
    for (final k in cells.keys) {
      final sep = k.indexOf(':');
      if (sep > 0) {
        final r = int.tryParse(k.substring(0, sep)) ?? 0;
        if (r > maxR) maxR = r;
      }
    }
    return maxR;
  }

  int get maxUsedCol {
    int maxC = 0;
    for (final k in cells.keys) {
      final sep = k.indexOf(':');
      if (sep > 0) {
        final c = int.tryParse(k.substring(sep + 1)) ?? 0;
        if (c > maxC) maxC = c;
      }
    }
    return maxC;
  }

  /// Ensures smooth virtualization for up to 10,000+ rows.
  int get virtualRowCount => (maxUsedRow + 100).clamp(100, 10000);

  int get virtualColCount => (maxUsedCol + 12).clamp(26, 256);

  SpreadsheetSheet deepCopy() {
    return SpreadsheetSheet(
      name: name,
      sheetId: sheetId,
      cells: Map<String, SpreadsheetCell>.from(cells),
      columnWidths: Map<int, double>.from(columnWidths),
      rowHeights: Map<int, double>.from(rowHeights),
      hiddenRows: Set<int>.from(hiddenRows),
      hiddenCols: Set<int>.from(hiddenCols),
      frozenRows: frozenRows,
      frozenCols: frozenCols,
      mergedRanges: List<MergedCellRange>.from(mergedRanges),
      isHidden: isHidden,
      activeFilterCol: activeFilterCol,
      activeFilterValue: activeFilterValue,
      preservedXmlExtras: List<String>.from(preservedXmlExtras),
    );
  }
}

/// Complete workbook container.
class SpreadsheetWorkbook {
  final String fileName;
  final String sourceFormat; // 'xlsx' | 'csv'
  final List<SpreadsheetSheet> sheets;
  int activeSheetIndex;
  final Uint8List? originalArchiveBytes;

  SpreadsheetWorkbook({
    required this.fileName,
    required this.sourceFormat,
    required this.sheets,
    this.activeSheetIndex = 0,
    this.originalArchiveBytes,
  });

  SpreadsheetSheet get activeSheet =>
      sheets[activeSheetIndex.clamp(0, sheets.length - 1)];

  SpreadsheetWorkbook deepCopy() {
    return SpreadsheetWorkbook(
      fileName: fileName,
      sourceFormat: sourceFormat,
      sheets: sheets.map((s) => s.deepCopy()).toList(),
      activeSheetIndex: activeSheetIndex,
      originalArchiveBytes: originalArchiveBytes,
    );
  }
}

/// Coordinate utilities (0-based row/col <-> A1 notation).
class SpreadsheetCoord {
  static String colIndexToLetters(int col) {
    int n = col + 1;
    final buf = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      buf.writeCharCode(65 + rem);
      n = (n - 1) ~/ 26;
    }
    return buf.toString().split('').reversed.join();
  }

  static int? lettersToColIndex(String letters) {
    if (letters.isEmpty) return null;
    final upper = letters.toUpperCase();
    int res = 0;
    for (int i = 0; i < upper.length; i++) {
      final code = upper.codeUnitAt(i);
      if (code < 65 || code > 90) return null;
      res = res * 26 + (code - 64);
    }
    return res - 1;
  }

  static String cellRef(int row, int col) =>
      '${colIndexToLetters(col)}${row + 1}';

  static ({int row, int col})? parseCellRef(String ref) {
    final clean = ref.replaceAll('\$', '').trim();
    final match = RegExp(r'^([A-Za-z]+)(\d+)$').firstMatch(clean);
    if (match == null) return null;
    final col = lettersToColIndex(match.group(1)!);
    final rowNum = int.tryParse(match.group(2)!);
    if (col == null || rowNum == null || rowNum < 1) return null;
    return (row: rowNum - 1, col: col);
  }
}
