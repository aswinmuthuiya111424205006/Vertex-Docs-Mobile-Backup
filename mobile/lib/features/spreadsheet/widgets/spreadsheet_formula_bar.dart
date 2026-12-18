import 'package:flutter/material.dart';

import '../../../core/theme/jm_editor_theme.dart';

/// Google Sheets-style formula bar with cell reference badge, `fx` icon, and
/// live editable formula/value field.
class SpreadsheetFormulaBar extends StatelessWidget {
  final String cellRefLabel;
  final bool readOnly;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onInsertFormulaTap;
  final VoidCallback? onCopyCell;

  const SpreadsheetFormulaBar({
    super.key,
    required this.cellRefLabel,
    this.readOnly = false,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onInsertFormulaTap,
    this.onCopyCell,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: Color(0xFFE5E7EB)),
          bottom: BorderSide(color: Color(0xFFE5E7EB)),
        ),
      ),
      child: Row(
        children: [
          Container(
            key: const ValueKey('spreadsheet_cell_ref_badge'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F8),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFD1D5DB)),
            ),
            child: Text(
              cellRefLabel,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: JmEditorTheme.forestGreen,
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            key: const ValueKey('spreadsheet_fx_btn'),
            onTap: readOnly ? null : onInsertFormulaTap,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text(
                'fx',
                style: TextStyle(
                  fontSize: 14,
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w800,
                  color: readOnly ? Colors.black38 : JmEditorTheme.forestGreen,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: TextField(
                key: const ValueKey('spreadsheet_formula_bar_field'),
                controller: controller,
                focusNode: focusNode,
                readOnly: readOnly,
                showCursor: !readOnly,
                style: const TextStyle(fontSize: 13, color: Color(0xFF111827)),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: readOnly
                      ? 'View Only (Tap Edit to modify)'
                      : 'Enter text or formula (=SUM(A1:A5))',
                  hintStyle: const TextStyle(
                    fontSize: 12,
                    color: Colors.black38,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                  border: InputBorder.none,
                ),
                onChanged: readOnly ? null : onChanged,
                onSubmitted: readOnly ? null : onSubmitted,
              ),
            ),
          ),
          if (readOnly && onCopyCell != null) ...[
            const SizedBox(width: 4),
            IconButton(
              key: const ValueKey('spreadsheet_view_copy_btn'),
              icon: const Icon(
                Icons.copy_rounded,
                size: 18,
                color: JmEditorTheme.forestGreen,
              ),
              tooltip: 'Copy Cell Value',
              onPressed: onCopyCell,
            ),
          ],
        ],
      ),
    );
  }
}
