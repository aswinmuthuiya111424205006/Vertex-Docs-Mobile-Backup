import 'package:flutter/material.dart';
import '../../../core/theme/jm_editor_theme.dart';

enum EditorTab {
  home,
  format,
  insert,
  annotate,
  pages,
  sign,
  security,
  export,
}

class EditorTabPanelBar extends StatelessWidget {
  final EditorTab activeTab;
  final ValueChanged<EditorTab> onTabSelected;
  final bool isPdfMode;

  const EditorTabPanelBar({
    super.key,
    required this.activeTab,
    required this.onTabSelected,
    this.isPdfMode = false,
  });

  static const List<Map<String, dynamic>> tabs = [
    {'tab': EditorTab.home, 'label': 'Home', 'icon': Icons.home_rounded},
    {'tab': EditorTab.format, 'label': 'Format', 'icon': Icons.text_format_rounded},
    {'tab': EditorTab.insert, 'label': 'Insert', 'icon': Icons.add_circle_outline_rounded},
    {'tab': EditorTab.annotate, 'label': 'Annotate', 'icon': Icons.brush_rounded},
    {'tab': EditorTab.pages, 'label': 'Pages', 'icon': Icons.auto_awesome_mosaic_rounded},
    {'tab': EditorTab.sign, 'label': 'Sign', 'icon': Icons.draw_rounded},
    {'tab': EditorTab.security, 'label': 'Security', 'icon': Icons.shield_rounded},
    {'tab': EditorTab.export, 'label': 'Export', 'icon': Icons.file_upload_outlined},
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: JmEditorTheme.border),
          bottom: BorderSide(color: JmEditorTheme.border),
        ),
      ),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: tabs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (ctx, i) {
          final item = tabs[i];
          final tab = item['tab'] as EditorTab;
          final isSelected = activeTab == tab;

          return InkWell(
            onTap: () => onTabSelected(tab),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected ? JmEditorTheme.forestGreen : JmEditorTheme.lightBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isSelected ? JmEditorTheme.emerald : JmEditorTheme.border,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    item['icon'] as IconData,
                    size: 16,
                    color: isSelected ? JmEditorTheme.neonGreen : JmEditorTheme.black,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    item['label'] as String,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      color: isSelected ? Colors.white : JmEditorTheme.black,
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
