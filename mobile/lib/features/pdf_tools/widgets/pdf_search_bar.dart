import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';

class PdfSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final int totalMatches;
  final int currentMatchIndex;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onPreviousMatch;
  final VoidCallback onNextMatch;
  final VoidCallback onClose;

  const PdfSearchBar({
    super.key,
    required this.controller,
    required this.totalMatches,
    required this.currentMatchIndex,
    required this.onQueryChanged,
    required this.onPreviousMatch,
    required this.onNextMatch,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        border: Border(
          bottom: BorderSide(color: AppColors.borderColor(context)),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.search_rounded,
            size: 20,
            color: isDark ? AppColors.neonGreen : JmEditorTheme.forestGreen,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: true,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textColor(context),
              ),
              decoration: InputDecoration(
                hintText: 'Search text in document...',
                hintStyle: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondaryColor(context),
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              onChanged: onQueryChanged,
            ),
          ),
          if (controller.text.isNotEmpty) ...[
            Text(
              totalMatches > 0
                  ? '${currentMatchIndex + 1} of $totalMatches'
                  : '0 found',
              style: const TextStyle(
                fontSize: 11,
                color: JmEditorTheme.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
              tooltip: 'Previous match',
              onPressed: totalMatches > 0 ? onPreviousMatch : null,
            ),
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
              tooltip: 'Next match',
              onPressed: totalMatches > 0 ? onNextMatch : null,
            ),
          ],
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(Icons.close_rounded, size: 18, color: Colors.grey),
            tooltip: 'Close search',
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}
