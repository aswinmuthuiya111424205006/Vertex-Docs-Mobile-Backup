import 'package:flutter/foundation.dart';

import '../models/spreadsheet_models.dart';
import 'spreadsheet_calculation_service.dart';

/// Stateful controller & operation engine for [SpreadsheetWorkbook] with undo/redo.
class SpreadsheetService extends ChangeNotifier {
  SpreadsheetWorkbook _workbook;
  final List<SpreadsheetWorkbook> _undoStack = [];
  final List<SpreadsheetWorkbook> _redoStack = [];
  final Map<String, SpreadsheetCell> _clipboard = {};
  int _clipboardRows = 0;
  int _clipboardCols = 0;
  bool _hasUnsavedChanges = false;

  SpreadsheetService({required SpreadsheetWorkbook workbook})
    : _workbook = workbook;

  SpreadsheetWorkbook get workbook => _workbook;
  SpreadsheetSheet get activeSheet => _workbook.activeSheet;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  bool get hasUnsavedChanges => _hasUnsavedChanges;
  bool get hasClipboard => _clipboard.isNotEmpty;

  void _pushUndo() {
    _undoStack.add(_workbook.deepCopy());
    if (_undoStack.length > 40) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _markDirty({bool recalculate = false}) {
    if (recalculate) {
      SpreadsheetCalculationService.recalculateWorkbook(_workbook);
    }
    _hasUnsavedChanges = true;
    notifyListeners();
  }

  void markSaved() {
    _hasUnsavedChanges = false;
    notifyListeners();
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_workbook.deepCopy());
    _workbook = _undoStack.removeLast();
    _hasUnsavedChanges = true;
    notifyListeners();
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_workbook.deepCopy());
    _workbook = _redoStack.removeLast();
    _hasUnsavedChanges = true;
    notifyListeners();
  }

  void setCellInput(int row, int col, String input) {
    _pushUndo();
    final key = SpreadsheetSheet.keyFor(row, col);
    final existing = activeSheet.cells[key];
    final isFormula = input.startsWith('=');

    if (input.isEmpty &&
        (existing == null || existing.style == const SpreadsheetCellStyle())) {
      activeSheet.cells.remove(key);
    } else {
      activeSheet.cells[key] = (existing ?? const SpreadsheetCell()).copyWith(
        rawValue: isFormula ? '' : input,
        formula: isFormula ? input : null,
        clearFormula: !isFormula,
      );
    }
    _markDirty(recalculate: true);
  }

  void clearSelection(CellSelectionRange range) {
    _pushUndo();
    for (int r = range.minRow; r <= range.maxRow; r++) {
      for (int c = range.minCol; c <= range.maxCol; c++) {
        final key = SpreadsheetSheet.keyFor(r, c);
        final existing = activeSheet.cells[key];
        if (existing != null) {
          if (existing.style == const SpreadsheetCellStyle()) {
            activeSheet.cells.remove(key);
          } else {
            activeSheet.cells[key] = existing.copyWith(
              rawValue: '',
              clearFormula: true,
              computedValue: '',
            );
          }
        }
      }
    }
    _markDirty(recalculate: true);
  }

  void applyStyle(
    CellSelectionRange range,
    SpreadsheetCellStyle Function(SpreadsheetCellStyle current) transform,
  ) {
    _pushUndo();
    for (int r = range.minRow; r <= range.maxRow; r++) {
      for (int c = range.minCol; c <= range.maxCol; c++) {
        final key = SpreadsheetSheet.keyFor(r, c);
        final existing = activeSheet.cells[key] ?? const SpreadsheetCell();
        activeSheet.cells[key] = existing.copyWith(
          style: transform(existing.style),
        );
      }
    }
    _markDirty();
  }

  void copySelection(CellSelectionRange range) {
    _clipboard.clear();
    _clipboardRows = range.maxRow - range.minRow + 1;
    _clipboardCols = range.maxCol - range.minCol + 1;
    for (int r = range.minRow; r <= range.maxRow; r++) {
      for (int c = range.minCol; c <= range.maxCol; c++) {
        final cell = activeSheet.cellAt(r, c);
        if (cell != null) {
          _clipboard[SpreadsheetSheet.keyFor(
            r - range.minRow,
            c - range.minCol,
          )] = cell
              .copyWith();
        }
      }
    }
    notifyListeners();
  }

  void cutSelection(CellSelectionRange range) {
    copySelection(range);
    clearSelection(range);
  }

  void pasteAt(int startRow, int startCol) {
    if (_clipboard.isEmpty) return;
    _pushUndo();
    for (int dr = 0; dr < _clipboardRows; dr++) {
      for (int dc = 0; dc < _clipboardCols; dc++) {
        final src = _clipboard[SpreadsheetSheet.keyFor(dr, dc)];
        final targetKey = SpreadsheetSheet.keyFor(startRow + dr, startCol + dc);
        if (src != null) {
          activeSheet.cells[targetKey] = src.copyWith();
        }
      }
    }
    _markDirty(recalculate: true);
  }

  void toggleMergeSelection(CellSelectionRange range) {
    if (range.isSingleCell) return;
    _pushUndo();
    final existingIdx = activeSheet.mergedRanges.indexWhere(
      (m) =>
          m.startRow == range.minRow &&
          m.startCol == range.minCol &&
          m.endRow == range.maxRow &&
          m.endCol == range.maxCol,
    );
    if (existingIdx != -1) {
      activeSheet.mergedRanges.removeAt(existingIdx);
    } else {
      activeSheet.mergedRanges.removeWhere(
        (m) =>
            !(m.endRow < range.minRow ||
                m.startRow > range.maxRow ||
                m.endCol < range.minCol ||
                m.startCol > range.maxCol),
      );
      activeSheet.mergedRanges.add(
        MergedCellRange(
          startRow: range.minRow,
          startCol: range.minCol,
          endRow: range.maxRow,
          endCol: range.maxCol,
        ),
      );
    }
    _markDirty();
  }

  void resizeColumn(int col, double width) {
    _pushUndo();
    activeSheet.columnWidths[col] = width.clamp(44.0, 420.0);
    _markDirty();
  }

  void resizeRow(int row, double height) {
    _pushUndo();
    activeSheet.rowHeights[row] = height.clamp(24.0, 240.0);
    _markDirty();
  }

  void insertRow(int atRow) {
    _pushUndo();
    final updated = <String, SpreadsheetCell>{};
    for (final entry in activeSheet.cells.entries) {
      final parts = entry.key.split(':');
      final r = int.parse(parts[0]);
      final c = int.parse(parts[1]);
      final newR = r >= atRow ? r + 1 : r;
      updated[SpreadsheetSheet.keyFor(newR, c)] = entry.value;
    }
    activeSheet.cells
      ..clear()
      ..addAll(updated);

    final shiftedHeights = <int, double>{};
    for (final e in activeSheet.rowHeights.entries) {
      shiftedHeights[e.key >= atRow ? e.key + 1 : e.key] = e.value;
    }
    activeSheet.rowHeights
      ..clear()
      ..addAll(shiftedHeights);
    _markDirty(recalculate: true);
  }

  void deleteRow(int atRow) {
    _pushUndo();
    final updated = <String, SpreadsheetCell>{};
    for (final entry in activeSheet.cells.entries) {
      final parts = entry.key.split(':');
      final r = int.parse(parts[0]);
      final c = int.parse(parts[1]);
      if (r == atRow) continue;
      final newR = r > atRow ? r - 1 : r;
      updated[SpreadsheetSheet.keyFor(newR, c)] = entry.value;
    }
    activeSheet.cells
      ..clear()
      ..addAll(updated);
    _markDirty(recalculate: true);
  }

  void insertColumn(int atCol) {
    _pushUndo();
    final updated = <String, SpreadsheetCell>{};
    for (final entry in activeSheet.cells.entries) {
      final parts = entry.key.split(':');
      final r = int.parse(parts[0]);
      final c = int.parse(parts[1]);
      final newC = c >= atCol ? c + 1 : c;
      updated[SpreadsheetSheet.keyFor(r, newC)] = entry.value;
    }
    activeSheet.cells
      ..clear()
      ..addAll(updated);

    final shiftedWidths = <int, double>{};
    for (final e in activeSheet.columnWidths.entries) {
      shiftedWidths[e.key >= atCol ? e.key + 1 : e.key] = e.value;
    }
    activeSheet.columnWidths
      ..clear()
      ..addAll(shiftedWidths);
    _markDirty(recalculate: true);
  }

  void deleteColumn(int atCol) {
    _pushUndo();
    final updated = <String, SpreadsheetCell>{};
    for (final entry in activeSheet.cells.entries) {
      final parts = entry.key.split(':');
      final r = int.parse(parts[0]);
      final c = int.parse(parts[1]);
      if (c == atCol) continue;
      final newC = c > atCol ? c - 1 : c;
      updated[SpreadsheetSheet.keyFor(r, newC)] = entry.value;
    }
    activeSheet.cells
      ..clear()
      ..addAll(updated);
    _markDirty(recalculate: true);
  }

  void toggleHideRow(int row) {
    _pushUndo();
    if (activeSheet.hiddenRows.contains(row)) {
      activeSheet.hiddenRows.remove(row);
    } else {
      activeSheet.hiddenRows.add(row);
    }
    _markDirty();
  }

  void unhideAllRows() {
    if (activeSheet.hiddenRows.isEmpty) return;
    _pushUndo();
    activeSheet.hiddenRows.clear();
    _markDirty();
  }

  void toggleHideColumn(int col) {
    _pushUndo();
    if (activeSheet.hiddenCols.contains(col)) {
      activeSheet.hiddenCols.remove(col);
    } else {
      activeSheet.hiddenCols.add(col);
    }
    _markDirty();
  }

  void unhideAllColumns() {
    if (activeSheet.hiddenCols.isEmpty) return;
    _pushUndo();
    activeSheet.hiddenCols.clear();
    _markDirty();
  }

  void setFrozenPanes({required int rows, required int cols}) {
    _pushUndo();
    final idx = _workbook.activeSheetIndex;
    final s = activeSheet;
    _workbook.sheets[idx] = SpreadsheetSheet(
      name: s.name,
      sheetId: s.sheetId,
      cells: s.cells,
      columnWidths: s.columnWidths,
      rowHeights: s.rowHeights,
      hiddenRows: s.hiddenRows,
      hiddenCols: s.hiddenCols,
      frozenRows: rows.clamp(0, 20),
      frozenCols: cols.clamp(0, 10),
      mergedRanges: s.mergedRanges,
      isHidden: s.isHidden,
      activeFilterCol: s.activeFilterCol,
      activeFilterValue: s.activeFilterValue,
      preservedXmlExtras: s.preservedXmlExtras,
    );
    _markDirty();
  }

  void sortByColumn(int col, {bool ascending = true, bool hasHeader = true}) {
    final maxR = activeSheet.maxUsedRow;
    final maxC = activeSheet.maxUsedCol;
    final startRow = hasHeader ? 1 : 0;
    if (maxR <= startRow) return;

    _pushUndo();
    final rowIndices = List.generate(maxR - startRow + 1, (i) => startRow + i);
    rowIndices.sort((a, b) {
      final va = activeSheet.cellAt(a, col)?.displayText ?? '';
      final vb = activeSheet.cellAt(b, col)?.displayText ?? '';
      final na = num.tryParse(va);
      final nb = num.tryParse(vb);
      int cmp;
      if (na != null && nb != null) {
        cmp = na.compareTo(nb);
      } else {
        cmp = va.toLowerCase().compareTo(vb.toLowerCase());
      }
      return ascending ? cmp : -cmp;
    });

    final sortedCells = <String, SpreadsheetCell>{};
    for (final entry in activeSheet.cells.entries) {
      final parts = entry.key.split(':');
      final r = int.parse(parts[0]);
      if (r < startRow) sortedCells[entry.key] = entry.value;
    }
    for (int i = 0; i < rowIndices.length; i++) {
      final srcRow = rowIndices[i];
      final dstRow = startRow + i;
      for (int c = 0; c <= maxC; c++) {
        final cell = activeSheet.cellAt(srcRow, c);
        if (cell != null) {
          sortedCells[SpreadsheetSheet.keyFor(dstRow, c)] = cell;
        }
      }
    }
    activeSheet.cells
      ..clear()
      ..addAll(sortedCells);
    _markDirty(recalculate: true);
  }

  void filterByColumn(int col, String? query) {
    _pushUndo();
    activeSheet.hiddenRows.clear();
    if (query != null && query.trim().isNotEmpty) {
      final q = query.trim().toLowerCase();
      final maxR = activeSheet.maxUsedRow;
      for (int r = 1; r <= maxR; r++) {
        final txt = (activeSheet.cellAt(r, col)?.displayText ?? '')
            .toLowerCase();
        if (!txt.contains(q)) {
          activeSheet.hiddenRows.add(r);
        }
      }
    }
    _markDirty();
  }

  // --- Worksheet management ---

  void switchSheet(int index) {
    if (index < 0 || index >= _workbook.sheets.length) return;
    _workbook.activeSheetIndex = index;
    notifyListeners();
  }

  void addSheet({String? name}) {
    _pushUndo();
    int nextId = 1;
    for (final s in _workbook.sheets) {
      if (s.sheetId >= nextId) nextId = s.sheetId + 1;
    }
    String candidate = name ?? 'Sheet${_workbook.sheets.length + 1}';
    int suffix = 1;
    while (_workbook.sheets.any((s) => s.name == candidate)) {
      candidate = 'Sheet${_workbook.sheets.length + 1 + suffix++}';
    }
    _workbook.sheets.add(SpreadsheetSheet(name: candidate, sheetId: nextId));
    _workbook.activeSheetIndex = _workbook.sheets.length - 1;
    _markDirty();
  }

  void renameSheet(int index, String newName) {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || index < 0 || index >= _workbook.sheets.length)
      return;
    _pushUndo();
    final s = _workbook.sheets[index];
    _workbook.sheets[index] = SpreadsheetSheet(
      name: trimmed,
      sheetId: s.sheetId,
      cells: s.cells,
      columnWidths: s.columnWidths,
      rowHeights: s.rowHeights,
      hiddenRows: s.hiddenRows,
      hiddenCols: s.hiddenCols,
      frozenRows: s.frozenRows,
      frozenCols: s.frozenCols,
      mergedRanges: s.mergedRanges,
      isHidden: s.isHidden,
      preservedXmlExtras: s.preservedXmlExtras,
    );
    _markDirty();
  }

  void duplicateSheet(int index) {
    if (index < 0 || index >= _workbook.sheets.length) return;
    _pushUndo();
    final copy = _workbook.sheets[index].deepCopy();
    int nextId = 1;
    for (final s in _workbook.sheets) {
      if (s.sheetId >= nextId) nextId = s.sheetId + 1;
    }
    final baseName = '${copy.name} (Copy)';
    String candidate = baseName;
    int n = 2;
    while (_workbook.sheets.any((s) => s.name == candidate)) {
      candidate = '$baseName $n';
      n++;
    }
    _workbook.sheets.insert(
      index + 1,
      SpreadsheetSheet(
        name: candidate,
        sheetId: nextId,
        cells: copy.cells,
        columnWidths: copy.columnWidths,
        rowHeights: copy.rowHeights,
        hiddenRows: copy.hiddenRows,
        hiddenCols: copy.hiddenCols,
        frozenRows: copy.frozenRows,
        frozenCols: copy.frozenCols,
        mergedRanges: copy.mergedRanges,
        preservedXmlExtras: copy.preservedXmlExtras,
      ),
    );
    _workbook.activeSheetIndex = index + 1;
    _markDirty(recalculate: true);
  }

  void deleteSheet(int index) {
    if (_workbook.sheets.length <= 1 ||
        index < 0 ||
        index >= _workbook.sheets.length) {
      return;
    }
    _pushUndo();
    _workbook.sheets.removeAt(index);
    if (_workbook.activeSheetIndex >= _workbook.sheets.length) {
      _workbook.activeSheetIndex = _workbook.sheets.length - 1;
    }
    _markDirty();
  }

  void reorderSheet(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= _workbook.sheets.length ||
        newIndex < 0 ||
        newIndex >= _workbook.sheets.length ||
        oldIndex == newIndex) {
      return;
    }
    _pushUndo();
    final moved = _workbook.sheets.removeAt(oldIndex);
    _workbook.sheets.insert(newIndex, moved);
    _workbook.activeSheetIndex = newIndex;
    _markDirty();
  }
}
