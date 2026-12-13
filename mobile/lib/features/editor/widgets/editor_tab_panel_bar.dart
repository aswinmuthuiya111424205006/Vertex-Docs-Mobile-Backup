import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';

enum EditorTab { home, format, insert, annotate, pages, sign, security, export }

class EditorTabPanelBar extends StatelessWidget {
  final EditorTab activeTab;
  final ValueChanged<EditorTab> onTabSelected;
  final bool isPdfMode;
  final bool useGroupedPdfCategories;

  const EditorTabPanelBar({
    super.key,
    required this.activeTab,
    required this.onTabSelected,
    this.isPdfMode = false,
    this.useGroupedPdfCategories = false,
  });

  static const List<Map<String, dynamic>> groupedPdfTabs = [
    {'tab': EditorTab.home, 'label': 'View', 'icon': Icons.visibility_rounded},
    {'tab': EditorTab.format, 'label': 'Edit', 'icon': Icons.edit_rounded},
    {
      'tab': EditorTab.annotate,
      'label': 'Annotate',
      'icon': Icons.brush_rounded,
    },
    {
      'tab': EditorTab.insert,
      'label': 'Insert',
      'icon': Icons.add_circle_outline_rounded,
    },
    {
      'tab': EditorTab.pages,
      'label': 'Organize',
      'icon': Icons.auto_awesome_mosaic_rounded,
    },
  ];

  static const List<Map<String, dynamic>> tabs = [
    {'tab': EditorTab.home, 'label': 'Home', 'icon': Icons.home_rounded},
    {
      'tab': EditorTab.format,
      'label': 'Format',
      'icon': Icons.text_format_rounded,
    },
    {
      'tab': EditorTab.insert,
      'label': 'Insert',
      'icon': Icons.add_circle_outline_rounded,
    },
    {
      'tab': EditorTab.annotate,
      'label': 'Annotate',
      'icon': Icons.brush_rounded,
    },
    {
      'tab': EditorTab.pages,
      'label': 'Pages',
      'icon': Icons.auto_awesome_mosaic_rounded,
    },
    {'tab': EditorTab.sign, 'label': 'Sign', 'icon': Icons.draw_rounded},
    {
      'tab': EditorTab.security,
      'label': 'Security',
      'icon': Icons.shield_rounded,
    },
    {
      'tab': EditorTab.export,
      'label': 'Export',
      'icon': Icons.file_upload_outlined,
    },
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDarkMode(context);
    final displayTabs = useGroupedPdfCategories ? groupedPdfTabs : tabs;
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? AppColors.darkBorder : JmEditorTheme.border,
          ),
          bottom: BorderSide(
            color: isDark ? AppColors.darkBorder : JmEditorTheme.border,
          ),
        ),
      ),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: displayTabs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (ctx, i) {
          final item = displayTabs[i];
          final tab = item['tab'] as EditorTab;
          final isSelected = activeTab == tab;

          return InkWell(
            onTap: () => onTabSelected(tab),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected
                    ? (isDark
                          ? AppColors.darkPrimary
                          : JmEditorTheme.forestGreen)
                    : (isDark
                          ? AppColors.darkSecondaryCard
                          : JmEditorTheme.lightBg),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isSelected
                      ? (isDark ? AppColors.darkPrimary : JmEditorTheme.emerald)
                      : (isDark ? AppColors.darkBorder : JmEditorTheme.border),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    item['icon'] as IconData,
                    size: 16,
                    color: isSelected
                        ? (isDark
                              ? AppColors.darkBackground
                              : JmEditorTheme.neonGreen)
                        : (isDark
                              ? AppColors.darkTextSecondary
                              : JmEditorTheme.black),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    item['label'] as String,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isSelected
                          ? (isDark ? AppColors.darkBackground : Colors.white)
                          : (isDark
                                ? AppColors.darkTextPrimary
                                : JmEditorTheme.black),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
