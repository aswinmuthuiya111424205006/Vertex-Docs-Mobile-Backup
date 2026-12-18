import 'package:flutter/material.dart';

import '../../../core/theme/jm_editor_theme.dart';
import '../models/spreadsheet_models.dart';

/// Bottom worksheet tab bar for switching, adding, renaming, duplicating,
/// reordering, and deleting sheets.
class SpreadsheetSheetTabs extends StatelessWidget {
  final List<SpreadsheetSheet> sheets;
  final int activeIndex;
  final bool readOnly;
  final ValueChanged<int> onSelectSheet;
  final VoidCallback onAddSheet;
  final ValueChanged<int> onRenameSheet;
  final ValueChanged<int> onDuplicateSheet;
  final ValueChanged<int> onDeleteSheet;
  final void Function(int oldIndex, int newIndex) onReorderSheet;

  const SpreadsheetSheetTabs({
    super.key,
    required this.sheets,
    required this.activeIndex,
    this.readOnly = false,
    required this.onSelectSheet,
    required this.onAddSheet,
    required this.onRenameSheet,
    required this.onDuplicateSheet,
    required this.onDeleteSheet,
    required this.onReorderSheet,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      decoration: const BoxDecoration(
        color: Color(0xFFF9FAFB),
        border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
      ),
      child: Row(
        children: [
          if (!readOnly)
            IconButton(
              key: const ValueKey('sheet_add_tab_btn'),
              icon: const Icon(
                Icons.add_rounded,
                size: 20,
                color: JmEditorTheme.forestGreen,
              ),
              tooltip: 'Add Sheet',
              onPressed: onAddSheet,
            ),
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: sheets.length,
              itemBuilder: (context, idx) {
                final sheet = sheets[idx];
                if (sheet.isHidden) return const SizedBox.shrink();
                final isActive = idx == activeIndex;
                return GestureDetector(
                  key: ValueKey('sheet_tab_$idx'),
                  onTap: () => onSelectSheet(idx),
                  onLongPress: readOnly
                      ? null
                      : () => _showSheetMenu(context, idx),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isActive ? Colors.white : Colors.transparent,
                      border: Border(
                        right: const BorderSide(color: Color(0xFFE5E7EB)),
                        bottom: BorderSide(
                          color: isActive
                              ? JmEditorTheme.forestGreen
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          sheet.name,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: isActive
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isActive
                                ? JmEditorTheme.forestGreen
                                : Colors.black87,
                          ),
                        ),
                        if (isActive && !readOnly) ...[
                          const SizedBox(width: 4),
                          GestureDetector(
                            onTap: () => _showSheetMenu(context, idx),
                            child: const Icon(
                              Icons.arrow_drop_down_rounded,
                              size: 18,
                              color: JmEditorTheme.forestGreen,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showSheetMenu(BuildContext context, int idx) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: const Text('Rename Sheet'),
              onTap: () {
                Navigator.of(ctx).pop();
                onRenameSheet(idx);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_all_rounded),
              title: const Text('Duplicate Sheet'),
              onTap: () {
                Navigator.of(ctx).pop();
                onDuplicateSheet(idx);
              },
            ),
            if (idx > 0)
              ListTile(
                leading: const Icon(Icons.arrow_back_rounded),
                title: const Text('Move Left'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onReorderSheet(idx, idx - 1);
                },
              ),
            if (idx < sheets.length - 1)
              ListTile(
                leading: const Icon(Icons.arrow_forward_rounded),
                title: const Text('Move Right'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onReorderSheet(idx, idx + 1);
                },
              ),
            if (sheets.length > 1)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.red,
                ),
                title: const Text(
                  'Delete Sheet',
                  style: TextStyle(color: Colors.red),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onDeleteSheet(idx);
                },
              ),
          ],
        ),
      ),
    );
  }
}
