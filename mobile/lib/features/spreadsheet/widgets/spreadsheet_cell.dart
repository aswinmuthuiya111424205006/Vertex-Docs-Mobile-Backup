import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/spreadsheet_models.dart';

/// Renders a single spreadsheet cell with selection border, styling, and
/// optional inline editing [TextField].
class SpreadsheetCellWidget extends StatelessWidget {
  final int row;
  final int col;
  final SpreadsheetCell? cell;
  final double width;
  final double height;
  final bool isActive;
  final bool isInSelection;
  final bool isEditing;
  final bool readOnly;
  final double zoomScale;
  final TextEditingController? inlineController;
  final FocusNode? inlineFocusNode;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final ValueChanged<String>? onInlineChanged;
  final ValueChanged<String>? onInlineSubmitted;
  final VoidCallback? onTabNext;
  final GestureDragUpdateCallback? onSelectionHandleDrag;

  const SpreadsheetCellWidget({
    super.key,
    required this.row,
    required this.col,
    required this.cell,
    required this.width,
    required this.height,
    required this.isActive,
    required this.isInSelection,
    required this.isEditing,
    this.readOnly = false,
    this.zoomScale = 1.0,
    this.inlineController,
    this.inlineFocusNode,
    required this.onTap,
    required this.onDoubleTap,
    this.onInlineChanged,
    this.onInlineSubmitted,
    this.onTabNext,
    this.onSelectionHandleDrag,
  });

  static const Color activeBlue = Color(0xFF1A73E8);
  static const Color rangeTint = Color(0x221A73E8);

  @override
  Widget build(BuildContext context) {
    final style = cell?.style ?? const SpreadsheetCellStyle();
    final bgColor = isInSelection && !isActive
        ? (style.backgroundColor ?? Colors.white).withValues(alpha: 0.75)
        : (style.backgroundColor ?? Colors.white);

    final alignment = switch (style.hAlign) {
      SpreadsheetHAlign.center => switch (style.vAlign) {
        SpreadsheetVAlign.top => Alignment.topCenter,
        SpreadsheetVAlign.bottom => Alignment.bottomCenter,
        SpreadsheetVAlign.middle => Alignment.center,
      },
      SpreadsheetHAlign.right => switch (style.vAlign) {
        SpreadsheetVAlign.top => Alignment.topRight,
        SpreadsheetVAlign.bottom => Alignment.bottomRight,
        SpreadsheetVAlign.middle => Alignment.centerRight,
      },
      SpreadsheetHAlign.left => switch (style.vAlign) {
        SpreadsheetVAlign.top => Alignment.topLeft,
        SpreadsheetVAlign.bottom => Alignment.bottomLeft,
        SpreadsheetVAlign.middle => Alignment.centerLeft,
      },
    };

    final textAlign = switch (style.hAlign) {
      SpreadsheetHAlign.center => TextAlign.center,
      SpreadsheetHAlign.right => TextAlign.right,
      SpreadsheetHAlign.left => TextAlign.left,
    };

    return GestureDetector(
      key: ValueKey('cell_${row}_$col'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onDoubleTap: readOnly ? null : onDoubleTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: width,
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            alignment: alignment,
            decoration: BoxDecoration(
              color: bgColor,
              border: isActive
                  ? Border.all(color: activeBlue, width: 2.0)
                  : style.hasBorder
                  ? Border.all(color: const Color(0xFF374151), width: 1.0)
                  : const Border(
                      right: BorderSide(color: Color(0xFFE5E7EB), width: 0.75),
                      bottom: BorderSide(color: Color(0xFFE5E7EB), width: 0.75),
                    ),
            ),
            foregroundDecoration: isInSelection && !isActive
                ? const BoxDecoration(color: rangeTint)
                : null,
            child: !readOnly && isEditing && inlineController != null
                ? Focus(
                    onKeyEvent: (_, event) {
                      if (event is KeyDownEvent &&
                          event.logicalKey == LogicalKeyboardKey.tab) {
                        onTabNext?.call();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      key: const ValueKey('spreadsheet_inline_cell_field'),
                      controller: inlineController,
                      focusNode: inlineFocusNode,
                      autofocus: true,
                      textAlign: textAlign,
                      maxLines: style.wrapText ? null : 1,
                      style: TextStyle(
                        fontSize: style.fontSize * zoomScale,
                        fontWeight: style.bold
                            ? FontWeight.bold
                            : FontWeight.normal,
                        fontStyle: style.italic
                            ? FontStyle.italic
                            : FontStyle.normal,
                        decoration: style.underline
                            ? TextDecoration.underline
                            : null,
                        color: style.fontColor,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                      ),
                      onChanged: onInlineChanged,
                      onSubmitted: onInlineSubmitted,
                    ),
                  )
                : Text(
                    cell?.displayText ?? '',
                    textAlign: textAlign,
                    maxLines: style.wrapText ? 3 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: style.fontSize * zoomScale,
                      fontWeight: style.bold
                          ? FontWeight.bold
                          : FontWeight.normal,
                      fontStyle: style.italic
                          ? FontStyle.italic
                          : FontStyle.normal,
                      decoration: style.underline
                          ? TextDecoration.underline
                          : null,
                      color: (cell?.displayText ?? '').startsWith('#')
                          ? Colors.red.shade700
                          : style.fontColor,
                    ),
                  ),
          ),
          if (!readOnly &&
              isActive &&
              !isEditing &&
              onSelectionHandleDrag != null)
            Positioned(
              right: -4,
              bottom: -4,
              child: GestureDetector(
                key: const ValueKey('spreadsheet_selection_handle'),
                onPanUpdate: onSelectionHandleDrag,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: activeBlue,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
