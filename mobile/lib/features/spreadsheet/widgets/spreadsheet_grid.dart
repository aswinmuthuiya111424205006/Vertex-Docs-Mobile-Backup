import 'package:flutter/material.dart';

import '../models/spreadsheet_models.dart';
import 'spreadsheet_cell.dart';

/// Lazy, virtualized 2D spreadsheet grid supporting 10,000+ rows, frozen
/// headers, variable column widths & row heights, inline editing, and
/// multi-cell drag selection.
class SpreadsheetGrid extends StatefulWidget {
  final SpreadsheetSheet sheet;
  final CellSelectionRange selection;
  final bool isInlineEditing;
  final bool readOnly;
  final double zoomScale;
  final TextEditingController inlineController;
  final FocusNode inlineFocusNode;
  final ValueChanged<CellSelectionRange> onSelectionChanged;
  final void Function(int row, int col) onStartInlineEdit;
  final ValueChanged<String> onInlineChanged;
  final ValueChanged<String> onInlineSubmitted;
  final VoidCallback onTabNext;
  final void Function(int col, double newWidth) onResizeColumn;
  final void Function(int row, double newHeight) onResizeRow;
  final void Function(int col) onColumnMenu;
  final void Function(int row) onRowMenu;

  const SpreadsheetGrid({
    super.key,
    required this.sheet,
    required this.selection,
    required this.isInlineEditing,
    this.readOnly = false,
    this.zoomScale = 1.0,
    required this.inlineController,
    required this.inlineFocusNode,
    required this.onSelectionChanged,
    required this.onStartInlineEdit,
    required this.onInlineChanged,
    required this.onInlineSubmitted,
    required this.onTabNext,
    required this.onResizeColumn,
    required this.onResizeRow,
    required this.onColumnMenu,
    required this.onRowMenu,
  });

  @override
  State<SpreadsheetGrid> createState() => _SpreadsheetGridState();
}

class _SpreadsheetGridState extends State<SpreadsheetGrid> {
  static const double _rowHeaderWidth = 44.0;
  static const double _colHeaderHeight = 28.0;
  static const Color _headerBg = Color(0xFFF3F4F8);
  static const Color _headerSelectedBg = Color(0xFFE0E7FF);
  static const Color _headerBorder = Color(0xFFD1D5DB);

  final ScrollController _headerHScroll = ScrollController();
  final ScrollController _bodyHScroll = ScrollController();
  final ScrollController _rowHeaderVScroll = ScrollController();
  final ScrollController _bodyVScroll = ScrollController();

  bool _syncingH = false;
  bool _syncingV = false;
  double _hOffset = 0.0;

  @override
  void initState() {
    super.initState();
    _bodyHScroll.addListener(() {
      if (!_syncingH && _headerHScroll.hasClients) {
        _syncingH = true;
        _headerHScroll.jumpTo(_bodyHScroll.offset);
        _syncingH = false;
      }
      if ((_bodyHScroll.offset - _hOffset).abs() > 40) {
        setState(() => _hOffset = _bodyHScroll.offset);
      }
    });
    _headerHScroll.addListener(() {
      if (!_syncingH && _bodyHScroll.hasClients) {
        _syncingH = true;
        _bodyHScroll.jumpTo(_headerHScroll.offset);
        _syncingH = false;
      }
    });
    _bodyVScroll.addListener(() {
      if (!_syncingV && _rowHeaderVScroll.hasClients) {
        _syncingV = true;
        _rowHeaderVScroll.jumpTo(_bodyVScroll.offset);
        _syncingV = false;
      }
    });
    _rowHeaderVScroll.addListener(() {
      if (!_syncingV && _bodyVScroll.hasClients) {
        _syncingV = true;
        _bodyVScroll.jumpTo(_rowHeaderVScroll.offset);
        _syncingV = false;
      }
    });
  }

  @override
  void dispose() {
    _headerHScroll.dispose();
    _bodyHScroll.dispose();
    _rowHeaderVScroll.dispose();
    _bodyVScroll.dispose();
    super.dispose();
  }

  List<int> _visibleColumns() {
    final total = widget.sheet.virtualColCount;
    final cols = <int>[];
    for (int c = 0; c < total; c++) {
      if (!widget.sheet.hiddenCols.contains(c)) {
        cols.add(c);
      }
    }
    return cols;
  }

  List<int> _visibleRows({required int startFrom}) {
    final total = widget.sheet.virtualRowCount;
    final rows = <int>[];
    for (int r = startFrom; r < total; r++) {
      if (!widget.sheet.hiddenRows.contains(r)) {
        rows.add(r);
      }
    }
    return rows;
  }

  ({int startIdx, int endIdx, double leftPad, double rightPad}) _windowCols(
    List<int> cols,
    double viewportWidth,
  ) {
    final minX = (_hOffset - 160).clamp(0.0, double.infinity);
    final maxX = _hOffset + viewportWidth + 160;
    double x = 0.0;
    int startIdx = 0;
    int endIdx = cols.length;
    double leftPad = 0.0;
    double rightPad = 0.0;
    bool foundStart = false;

    for (int i = 0; i < cols.length; i++) {
      final w = widget.sheet.columnWidth(cols[i]) * widget.zoomScale;
      if (!foundStart) {
        if (x + w >= minX) {
          startIdx = i;
          leftPad = x;
          foundStart = true;
        }
      } else if (x > maxX) {
        endIdx = i;
        break;
      }
      x += w;
    }

    if (endIdx < cols.length) {
      for (int i = endIdx; i < cols.length; i++) {
        rightPad += widget.sheet.columnWidth(cols[i]) * widget.zoomScale;
      }
    }
    return (
      startIdx: startIdx,
      endIdx: endIdx,
      leftPad: leftPad,
      rightPad: rightPad,
    );
  }

  void _handleSelectionHandleDrag(
    DragUpdateDetails details,
    List<int> cols,
    List<int> rows,
  ) {
    final deltaX = details.delta.dx;
    final deltaY = details.delta.dy;
    int nextRow = widget.selection.focusRow;
    int nextCol = widget.selection.focusCol;
    if (deltaY.abs() > 10) {
      nextRow = (nextRow + (deltaY > 0 ? 1 : -1)).clamp(
        0,
        widget.sheet.virtualRowCount - 1,
      );
    }
    if (deltaX.abs() > 14) {
      nextCol = (nextCol + (deltaX > 0 ? 1 : -1)).clamp(
        0,
        widget.sheet.virtualColCount - 1,
      );
    }
    if (nextRow != widget.selection.focusRow ||
        nextCol != widget.selection.focusCol) {
      widget.onSelectionChanged(
        CellSelectionRange(
          anchorRow: widget.selection.anchorRow,
          anchorCol: widget.selection.anchorCol,
          focusRow: nextRow,
          focusCol: nextCol,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cols = _visibleColumns();
    final frozenRowCount = widget.sheet.frozenRows.clamp(0, 10);
    final frozenRows = _visibleRows(startFrom: 0)
        .where((r) => r < frozenRowCount)
        .toList();
    final scrollRows = _visibleRows(startFrom: frozenRowCount);

    return LayoutBuilder(
      builder: (context, constraints) {
        final gridViewportW = (constraints.maxWidth - _rowHeaderWidth).clamp(
          120.0,
          4000.0,
        );
        final win = _windowCols(cols, gridViewportW);
        final windowedCols = cols.sublist(win.startIdx, win.endIdx);

        double totalWidth = 0;
        for (final c in cols) {
          totalWidth += widget.sheet.columnWidth(c) * widget.zoomScale;
        }

        Widget buildRowCells(int r, double h) {
          final scaledH = h * widget.zoomScale;
          return SizedBox(
            width: totalWidth,
            height: scaledH,
            child: Row(
              children: [
                if (win.leftPad > 0) SizedBox(width: win.leftPad),
                for (final c in windowedCols)
                  SpreadsheetCellWidget(
                    row: r,
                    col: c,
                    cell: widget.sheet.cellAt(r, c),
                    width: widget.sheet.columnWidth(c) * widget.zoomScale,
                    height: scaledH,
                    isActive:
                        widget.selection.anchorRow == r &&
                        widget.selection.anchorCol == c,
                    isInSelection: widget.selection.contains(r, c),
                    isEditing:
                        !widget.readOnly &&
                        widget.isInlineEditing &&
                        widget.selection.anchorRow == r &&
                        widget.selection.anchorCol == c,
                    readOnly: widget.readOnly,
                    zoomScale: widget.zoomScale,
                    inlineController: widget.inlineController,
                    inlineFocusNode: widget.inlineFocusNode,
                    onTap: () => widget.onSelectionChanged(
                      CellSelectionRange.single(r, c),
                    ),
                    onDoubleTap: () {
                      if (!widget.readOnly) {
                        widget.onStartInlineEdit(r, c);
                      }
                    },
                    onInlineChanged: widget.onInlineChanged,
                    onInlineSubmitted: widget.onInlineSubmitted,
                    onTabNext: widget.onTabNext,
                    onSelectionHandleDrag: widget.readOnly
                        ? null
                        : (d) =>
                              _handleSelectionHandleDrag(d, cols, scrollRows),
                  ),
                if (win.rightPad > 0) SizedBox(width: win.rightPad),
              ],
            ),
          );
        }

        return Column(
          children: [
            // Top frozen Column Header Row (A, B, C...)
            SizedBox(
              height: _colHeaderHeight,
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => widget.onSelectionChanged(
                      CellSelectionRange(
                        anchorRow: 0,
                        anchorCol: 0,
                        focusRow: widget.sheet.maxUsedRow,
                        focusCol: widget.sheet.maxUsedCol,
                      ),
                    ),
                    child: Container(
                      width: _rowHeaderWidth,
                      height: _colHeaderHeight,
                      decoration: const BoxDecoration(
                        color: _headerBg,
                        border: Border(
                          right: BorderSide(color: _headerBorder),
                          bottom: BorderSide(color: _headerBorder),
                        ),
                      ),
                      child: const Icon(
                        Icons.select_all_rounded,
                        size: 14,
                        color: Colors.black45,
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _headerHScroll,
                      scrollDirection: Axis.horizontal,
                      physics: const ClampingScrollPhysics(),
                      child: SizedBox(
                        width: totalWidth,
                        height: _colHeaderHeight,
                        child: Row(
                          children: [
                            if (win.leftPad > 0) SizedBox(width: win.leftPad),
                            for (final c in windowedCols) _buildColumnHeader(c),
                            if (win.rightPad > 0) SizedBox(width: win.rightPad),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Frozen rows (if user enabled Freeze Rows)
            if (frozenRows.isNotEmpty)
              SizedBox(
                height: frozenRows.fold<double>(
                  0,
                  (sum, r) => sum + widget.sheet.rowHeight(r),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: _rowHeaderWidth,
                      child: Column(
                        children: [
                          for (final r in frozenRows)
                            _buildRowHeader(r, widget.sheet.rowHeight(r)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        physics: const NeverScrollableScrollPhysics(),
                        child: Column(
                          children: [
                            for (final r in frozenRows)
                              buildRowCells(r, widget.sheet.rowHeight(r)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Scrollable Virtualized Body
            Expanded(
              child: Row(
                children: [
                  // Frozen Left Row Header Column (1, 2, 3...)
                  SizedBox(
                    width: _rowHeaderWidth,
                    child: ListView.builder(
                      controller: _rowHeaderVScroll,
                      physics: const ClampingScrollPhysics(),
                      itemCount: scrollRows.length,
                      itemBuilder: (_, idx) {
                        final r = scrollRows[idx];
                        return _buildRowHeader(r, widget.sheet.rowHeight(r));
                      },
                    ),
                  ),
                  // Horizontal + Vertical Virtualized Grid Body
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _bodyHScroll,
                      scrollDirection: Axis.horizontal,
                      physics: const ClampingScrollPhysics(),
                      child: SizedBox(
                        width: totalWidth,
                        child: ListView.builder(
                          controller: _bodyVScroll,
                          physics: const ClampingScrollPhysics(),
                          itemCount: scrollRows.length,
                          itemBuilder: (_, idx) {
                            final r = scrollRows[idx];
                            final h = widget.sheet.rowHeight(r);
                            return buildRowCells(r, h);
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildColumnHeader(int col) {
    final w = widget.sheet.columnWidth(col) * widget.zoomScale;
    final isSelected =
        col >= widget.selection.minCol && col <= widget.selection.maxCol;
    return GestureDetector(
      key: ValueKey('col_header_$col'),
      onTap: () => widget.onSelectionChanged(
        CellSelectionRange(
          anchorRow: 0,
          anchorCol: col,
          focusRow: widget.sheet.maxUsedRow.clamp(10, 9999),
          focusCol: col,
        ),
      ),
      onLongPress: widget.readOnly ? null : () => widget.onColumnMenu(col),
      child: Stack(
        children: [
          Container(
            width: w,
            height: _colHeaderHeight,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected ? _headerSelectedBg : _headerBg,
              border: const Border(
                right: BorderSide(color: _headerBorder),
                bottom: BorderSide(color: _headerBorder),
              ),
            ),
            child: Text(
              SpreadsheetCoord.colIndexToLetters(col),
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                color: isSelected
                    ? const Color(0xFF1D4ED8)
                    : const Color(0xFF374151),
              ),
            ),
          ),
          if (!widget.readOnly)
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 10,
              child: GestureDetector(
                key: ValueKey('col_resize_$col'),
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (d) => widget.onResizeColumn(
                  col,
                  (widget.sheet.columnWidth(col) +
                      d.delta.dx / widget.zoomScale),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRowHeader(int row, double h) {
    final scaledH = h * widget.zoomScale;
    final isSelected =
        row >= widget.selection.minRow && row <= widget.selection.maxRow;
    return GestureDetector(
      key: ValueKey('row_header_$row'),
      onTap: () => widget.onSelectionChanged(
        CellSelectionRange(
          anchorRow: row,
          anchorCol: 0,
          focusRow: row,
          focusCol: widget.sheet.maxUsedCol.clamp(10, 255),
        ),
      ),
      onLongPress: widget.readOnly ? null : () => widget.onRowMenu(row),
      child: Stack(
        children: [
          Container(
            width: _rowHeaderWidth,
            height: scaledH,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected ? _headerSelectedBg : _headerBg,
              border: const Border(
                right: BorderSide(color: _headerBorder),
                bottom: BorderSide(color: _headerBorder),
              ),
            ),
            child: Text(
              '${row + 1}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected
                    ? const Color(0xFF1D4ED8)
                    : const Color(0xFF4B5563),
              ),
            ),
          ),
          if (!widget.readOnly)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 8,
              child: GestureDetector(
                key: ValueKey('row_resize_$row'),
                behavior: HitTestBehavior.translucent,
                onVerticalDragUpdate: (d) => widget.onResizeRow(
                  row,
                  (h + d.delta.dy / widget.zoomScale),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
