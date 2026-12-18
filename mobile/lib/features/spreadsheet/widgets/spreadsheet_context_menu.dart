import 'package:flutter/material.dart';

import '../models/spreadsheet_models.dart';

/// Contextual bottom sheet for row and column operations (insert, delete,
/// resize, hide/unhide, freeze, sort, filter).
class SpreadsheetContextMenu {
  static Future<void> showColumnMenu(
    BuildContext context, {
    required int col,
    required VoidCallback onInsertLeft,
    required VoidCallback onDeleteCol,
    required VoidCallback onResizeCol,
    required VoidCallback onHideCol,
    required VoidCallback onUnhideAllCols,
    required VoidCallback onFreezeUpToCol,
    required VoidCallback onSortAsc,
    required VoidCallback onSortDesc,
    required VoidCallback onFilterCol,
  }) {
    final letter = SpreadsheetCoord.colIndexToLetters(col);
    return showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(
                'Column $letter Actions',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.add_box_outlined),
              title: Text('Insert Column Left of $letter'),
              onTap: () {
                Navigator.of(ctx).pop();
                onInsertLeft();
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline_rounded,
                color: Colors.red,
              ),
              title: Text('Delete Column $letter'),
              onTap: () {
                Navigator.of(ctx).pop();
                onDeleteCol();
              },
            ),
            ListTile(
              leading: const Icon(Icons.width_normal_rounded),
              title: const Text('Resize Column Width'),
              onTap: () {
                Navigator.of(ctx).pop();
                onResizeCol();
              },
            ),
            ListTile(
              leading: const Icon(Icons.visibility_off_outlined),
              title: Text('Hide Column $letter'),
              onTap: () {
                Navigator.of(ctx).pop();
                onHideCol();
              },
            ),
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text('Unhide All Columns'),
              onTap: () {
                Navigator.of(ctx).pop();
                onUnhideAllCols();
              },
            ),
            ListTile(
              leading: const Icon(Icons.ac_unit_rounded),
              title: Text('Freeze Up to Column $letter'),
              onTap: () {
                Navigator.of(ctx).pop();
                onFreezeUpToCol();
              },
            ),
            ListTile(
              leading: const Icon(Icons.arrow_upward_rounded),
              title: Text('Sort Column $letter A → Z'),
              onTap: () {
                Navigator.of(ctx).pop();
                onSortAsc();
              },
            ),
            ListTile(
              leading: const Icon(Icons.arrow_downward_rounded),
              title: Text('Sort Column $letter Z → A'),
              onTap: () {
                Navigator.of(ctx).pop();
                onSortDesc();
              },
            ),
            ListTile(
              leading: const Icon(Icons.filter_alt_outlined),
              title: Text('Filter by Column $letter'),
              onTap: () {
                Navigator.of(ctx).pop();
                onFilterCol();
              },
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> showRowMenu(
    BuildContext context, {
    required int row,
    required VoidCallback onInsertAbove,
    required VoidCallback onDeleteRow,
    required VoidCallback onResizeRow,
    required VoidCallback onHideRow,
    required VoidCallback onUnhideAllRows,
    required VoidCallback onFreezeUpToRow,
  }) {
    final rowLabel = '${row + 1}';
    return showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(
                'Row $rowLabel Actions',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.add_box_outlined),
              title: Text('Insert Row Above $rowLabel'),
              onTap: () {
                Navigator.of(ctx).pop();
                onInsertAbove();
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline_rounded,
                color: Colors.red,
              ),
              title: Text('Delete Row $rowLabel'),
              onTap: () {
                Navigator.of(ctx).pop();
                onDeleteRow();
              },
            ),
            ListTile(
              leading: const Icon(Icons.height_rounded),
              title: const Text('Resize Row Height'),
              onTap: () {
                Navigator.of(ctx).pop();
                onResizeRow();
              },
            ),
            ListTile(
              leading: const Icon(Icons.visibility_off_outlined),
              title: Text('Hide Row $rowLabel'),
              onTap: () {
                Navigator.of(ctx).pop();
                onHideRow();
              },
            ),
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text('Unhide All Rows'),
              onTap: () {
                Navigator.of(ctx).pop();
                onUnhideAllRows();
              },
            ),
            ListTile(
              leading: const Icon(Icons.ac_unit_rounded),
              title: Text('Freeze Up to Row $rowLabel'),
              onTap: () {
                Navigator.of(ctx).pop();
                onFreezeUpToRow();
              },
            ),
          ],
        ),
      ),
    );
  }
}
