import 'package:flutter/material.dart';

import '../../../core/theme/jm_editor_theme.dart';
import '../models/spreadsheet_models.dart';

/// Horizontally scrollable Google Sheets-style bottom formatting toolbar.
class SpreadsheetFormattingToolbar extends StatelessWidget {
  final SpreadsheetCellStyle activeStyle;
  final bool canMerge;
  final bool canPaste;
  final VoidCallback onToggleBold;
  final VoidCallback onToggleItalic;
  final VoidCallback onToggleUnderline;
  final ValueChanged<double> onFontSizeChanged;
  final ValueChanged<Color> onFontColorChanged;
  final ValueChanged<Color?> onBgColorChanged;
  final ValueChanged<SpreadsheetHAlign> onHAlignChanged;
  final ValueChanged<SpreadsheetVAlign> onVAlignChanged;
  final VoidCallback onToggleWrap;
  final VoidCallback onToggleBorder;
  final VoidCallback onToggleMerge;
  final ValueChanged<SpreadsheetNumberFormat> onNumberFormatChanged;
  final VoidCallback onCopy;
  final VoidCallback onCut;
  final VoidCallback onPaste;

  const SpreadsheetFormattingToolbar({
    super.key,
    required this.activeStyle,
    required this.canMerge,
    required this.canPaste,
    required this.onToggleBold,
    required this.onToggleItalic,
    required this.onToggleUnderline,
    required this.onFontSizeChanged,
    required this.onFontColorChanged,
    required this.onBgColorChanged,
    required this.onHAlignChanged,
    required this.onVAlignChanged,
    required this.onToggleWrap,
    required this.onToggleBorder,
    required this.onToggleMerge,
    required this.onNumberFormatChanged,
    required this.onCopy,
    required this.onCut,
    required this.onPaste,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: [
          _iconBtn(
            key: const ValueKey('sheet_fmt_bold'),
            icon: Icons.format_bold_rounded,
            tooltip: 'Bold',
            active: activeStyle.bold,
            onPressed: onToggleBold,
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_italic'),
            icon: Icons.format_italic_rounded,
            tooltip: 'Italic',
            active: activeStyle.italic,
            onPressed: onToggleItalic,
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_underline'),
            icon: Icons.format_underlined_rounded,
            tooltip: 'Underline',
            active: activeStyle.underline,
            onPressed: onToggleUnderline,
          ),
          _fontSizeChip(context),
          _colorPickerBtn(
            key: const ValueKey('sheet_fmt_font_color'),
            icon: Icons.format_color_text_rounded,
            tooltip: 'Font Color',
            current: activeStyle.fontColor,
            colors: const [
              Color(0xFF111827),
              Color(0xFFDC2626),
              Color(0xFF2563EB),
              Color(0xFF16A34A),
              Color(0xFF9333EA),
            ],
            onPicked: (c) => onFontColorChanged(c ?? const Color(0xFF111827)),
          ),
          _colorPickerBtn(
            key: const ValueKey('sheet_fmt_bg_color'),
            icon: Icons.format_color_fill_rounded,
            tooltip: 'Cell Fill Color',
            current: activeStyle.backgroundColor,
            allowClear: true,
            colors: const [
              Color(0xFFFEF08A),
              Color(0xFFDCFCE7),
              Color(0xFFDBEAFE),
              Color(0xFFFEE2E2),
              Color(0xFFF3E8FF),
            ],
            onPicked: onBgColorChanged,
          ),
          const VerticalDivider(width: 10, indent: 10, endIndent: 10),
          _iconBtn(
            key: const ValueKey('sheet_fmt_align_left'),
            icon: Icons.format_align_left_rounded,
            tooltip: 'Align Left',
            active: activeStyle.hAlign == SpreadsheetHAlign.left,
            onPressed: () => onHAlignChanged(SpreadsheetHAlign.left),
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_align_center'),
            icon: Icons.format_align_center_rounded,
            tooltip: 'Align Center',
            active: activeStyle.hAlign == SpreadsheetHAlign.center,
            onPressed: () => onHAlignChanged(SpreadsheetHAlign.center),
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_align_right'),
            icon: Icons.format_align_right_rounded,
            tooltip: 'Align Right',
            active: activeStyle.hAlign == SpreadsheetHAlign.right,
            onPressed: () => onHAlignChanged(SpreadsheetHAlign.right),
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_valign'),
            icon: Icons.vertical_align_center_rounded,
            tooltip: 'Cycle Vertical Align',
            active: activeStyle.vAlign != SpreadsheetVAlign.middle,
            onPressed: () {
              final next = switch (activeStyle.vAlign) {
                SpreadsheetVAlign.top => SpreadsheetVAlign.middle,
                SpreadsheetVAlign.middle => SpreadsheetVAlign.bottom,
                SpreadsheetVAlign.bottom => SpreadsheetVAlign.top,
              };
              onVAlignChanged(next);
            },
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_wrap'),
            icon: Icons.wrap_text_rounded,
            tooltip: 'Wrap Text',
            active: activeStyle.wrapText,
            onPressed: onToggleWrap,
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_border'),
            icon: Icons.border_all_rounded,
            tooltip: 'Borders',
            active: activeStyle.hasBorder,
            onPressed: onToggleBorder,
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_merge'),
            icon: Icons.call_merge_rounded,
            tooltip: 'Merge Cells',
            active: false,
            onPressed: canMerge ? onToggleMerge : null,
          ),
          const VerticalDivider(width: 10, indent: 10, endIndent: 10),
          _iconBtn(
            key: const ValueKey('sheet_fmt_currency'),
            icon: Icons.attach_money_rounded,
            tooltip: 'Currency',
            active:
                activeStyle.numberFormat == SpreadsheetNumberFormat.currency,
            onPressed: () =>
                onNumberFormatChanged(SpreadsheetNumberFormat.currency),
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_percent'),
            icon: Icons.percent_rounded,
            tooltip: 'Percentage',
            active:
                activeStyle.numberFormat == SpreadsheetNumberFormat.percentage,
            onPressed: () =>
                onNumberFormatChanged(SpreadsheetNumberFormat.percentage),
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_date'),
            icon: Icons.calendar_today_rounded,
            tooltip: 'Date Format',
            active: activeStyle.numberFormat == SpreadsheetNumberFormat.date,
            onPressed: () =>
                onNumberFormatChanged(SpreadsheetNumberFormat.date),
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_number'),
            icon: Icons.pin_outlined,
            tooltip: 'Number Format',
            active: activeStyle.numberFormat == SpreadsheetNumberFormat.number,
            onPressed: () =>
                onNumberFormatChanged(SpreadsheetNumberFormat.number),
          ),
          const VerticalDivider(width: 10, indent: 10, endIndent: 10),
          _iconBtn(
            key: const ValueKey('sheet_fmt_copy'),
            icon: Icons.copy_rounded,
            tooltip: 'Copy',
            active: false,
            onPressed: onCopy,
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_cut'),
            icon: Icons.content_cut_rounded,
            tooltip: 'Cut',
            active: false,
            onPressed: onCut,
          ),
          _iconBtn(
            key: const ValueKey('sheet_fmt_paste'),
            icon: Icons.paste_rounded,
            tooltip: 'Paste',
            active: false,
            onPressed: canPaste ? onPaste : null,
          ),
        ],
      ),
    );
  }

  Widget _iconBtn({
    Key? key,
    required IconData icon,
    required String tooltip,
    required bool active,
    required VoidCallback? onPressed,
  }) {
    return IconButton(
      key: key,
      icon: Icon(
        icon,
        size: 19,
        color: onPressed == null
            ? Colors.black26
            : active
            ? JmEditorTheme.forestGreen
            : Colors.black87,
      ),
      style: active
          ? IconButton.styleFrom(
              backgroundColor: JmEditorTheme.emerald.withValues(alpha: 0.14),
            )
          : null,
      tooltip: tooltip,
      onPressed: onPressed,
    );
  }

  Widget _fontSizeChip(BuildContext context) {
    return PopupMenuButton<double>(
      key: const ValueKey('sheet_fmt_font_size'),
      tooltip: 'Font Size',
      onSelected: onFontSizeChanged,
      itemBuilder: (_) => const [10.0, 11.0, 12.0, 14.0, 16.0, 18.0, 22.0]
          .map(
            (s) =>
                PopupMenuItem<double>(value: s, child: Text('${s.toInt()} pt')),
          )
          .toList(),
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '${activeStyle.fontSize.toInt()}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.black87,
            ),
          ),
        ),
      ),
    );
  }

  Widget _colorPickerBtn({
    Key? key,
    required IconData icon,
    required String tooltip,
    required Color? current,
    required List<Color> colors,
    required ValueChanged<Color?> onPicked,
    bool allowClear = false,
  }) {
    return PopupMenuButton<Color?>(
      key: key,
      tooltip: tooltip,
      onSelected: onPicked,
      itemBuilder: (_) => [
        if (allowClear)
          const PopupMenuItem<Color?>(
            value: null,
            child: Text('No Fill (Clear)'),
          ),
        for (final c in colors)
          PopupMenuItem<Color?>(
            value: c,
            child: Row(
              children: [
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: c,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.black26),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '#${c.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: Colors.black87),
            Container(
              width: 16,
              height: 3,
              color: current ?? Colors.transparent,
            ),
          ],
        ),
      ),
    );
  }
}
