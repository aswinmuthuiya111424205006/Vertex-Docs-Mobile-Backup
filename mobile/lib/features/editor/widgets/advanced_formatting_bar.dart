import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';

class FormattingState {
  final bool isBold;
  final bool isItalic;
  final bool isUnderline;
  final bool isStrikethrough;
  final bool isSuperscript;
  final bool isSubscript;
  final String fontFamily;
  final double fontSize;
  final Color textColor;
  final Color? highlightColor;
  final TextAlign alignment;
  final double lineSpacing;
  final int indentLevel;
  final bool isBullet;
  final bool isNumbered;

  const FormattingState({
    this.isBold = false,
    this.isItalic = false,
    this.isUnderline = false,
    this.isStrikethrough = false,
    this.isSuperscript = false,
    this.isSubscript = false,
    this.fontFamily = 'Roboto',
    this.fontSize = 14.0,
    this.textColor = JmEditorTheme.black,
    this.highlightColor,
    this.alignment = TextAlign.left,
    this.lineSpacing = 1.4,
    this.indentLevel = 0,
    this.isBullet = false,
    this.isNumbered = false,
  });

  FormattingState copyWith({
    bool? isBold,
    bool? isItalic,
    bool? isUnderline,
    bool? isStrikethrough,
    bool? isSuperscript,
    bool? isSubscript,
    String? fontFamily,
    double? fontSize,
    Color? textColor,
    Color? highlightColor,
    bool clearHighlight = false,
    TextAlign? alignment,
    double? lineSpacing,
    int? indentLevel,
    bool? isBullet,
    bool? isNumbered,
  }) {
    return FormattingState(
      isBold: isBold ?? this.isBold,
      isItalic: isItalic ?? this.isItalic,
      isUnderline: isUnderline ?? this.isUnderline,
      isStrikethrough: isStrikethrough ?? this.isStrikethrough,
      isSuperscript: isSuperscript ?? this.isSuperscript,
      isSubscript: isSubscript ?? this.isSubscript,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      textColor: textColor ?? this.textColor,
      highlightColor: clearHighlight
          ? null
          : (highlightColor ?? this.highlightColor),
      alignment: alignment ?? this.alignment,
      lineSpacing: lineSpacing ?? this.lineSpacing,
      indentLevel: indentLevel ?? this.indentLevel,
      isBullet: isBullet ?? this.isBullet,
      isNumbered: isNumbered ?? this.isNumbered,
    );
  }
}

class AdvancedFormattingBar extends StatelessWidget {
  final FormattingState state;
  final ValueChanged<FormattingState> onChanged;
  final VoidCallback onClearFormatting;

  const AdvancedFormattingBar({
    super.key,
    required this.state,
    required this.onChanged,
    required this.onClearFormatting,
  });

  static const List<String> fontFamilies = [
    'Roboto',
    'Calibri',
    'Arial',
    'Times New Roman',
    'Georgia',
    'Courier',
  ];

  static const List<double> fontSizes = [
    10.0,
    11.0,
    12.0,
    14.0,
    16.0,
    18.0,
    20.0,
    24.0,
    28.0,
    32.0,
  ];

  static const List<double> lineSpacings = [1.0, 1.15, 1.4, 1.5, 2.0];

  void _showColorPicker(BuildContext context, bool isHighlight) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceColor(context),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isHighlight ? 'Highlight Color' : 'Text Color',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                if (isHighlight)
                  InkWell(
                    onTap: () {
                      onChanged(state.copyWith(clearHighlight: true));
                      Navigator.of(ctx).pop();
                    },
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.grey.shade400),
                      ),
                      child: const Icon(
                        Icons.format_color_reset_rounded,
                        size: 20,
                        color: Colors.grey,
                      ),
                    ),
                  ),
                ...(isHighlight
                        ? JmEditorTheme.highlightPalette
                        : JmEditorTheme.editorPalette)
                    .map((color) {
                      final isSelected = isHighlight
                          ? state.highlightColor == color
                          : state.textColor == color;
                      return InkWell(
                        onTap: () {
                          if (isHighlight) {
                            onChanged(state.copyWith(highlightColor: color));
                          } else {
                            onChanged(state.copyWith(textColor: color));
                          }
                          Navigator.of(ctx).pop();
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected
                                  ? JmEditorTheme.neonGreen
                                  : Colors.grey.shade300,
                              width: isSelected ? 3 : 1,
                            ),
                            boxShadow: [
                              if (isSelected)
                                BoxShadow(
                                  color: JmEditorTheme.forestGreen.withValues(
                                    alpha: 0.2,
                                  ),
                                  blurRadius: 4,
                                ),
                            ],
                          ),
                          child: isSelected
                              ? Icon(
                                  Icons.check,
                                  size: 20,
                                  color: color.computeLuminance() > 0.5
                                      ? Colors.black
                                      : Colors.white,
                                )
                              : null,
                        ),
                      );
                    }),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textColor = AppColors.textColor(context);
    final borderColor = AppColors.borderColor(context);
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        children: [
          // Bold
          _buildToolButton(
            icon: Icons.format_bold_rounded,
            isActive: state.isBold,
            tooltip: 'Bold',
            onTap: () => onChanged(state.copyWith(isBold: !state.isBold)),
          ),
          // Italic
          _buildToolButton(
            icon: Icons.format_italic_rounded,
            isActive: state.isItalic,
            tooltip: 'Italic',
            onTap: () => onChanged(state.copyWith(isItalic: !state.isItalic)),
          ),
          // Underline
          _buildToolButton(
            icon: Icons.format_underlined_rounded,
            isActive: state.isUnderline,
            tooltip: 'Underline',
            onTap: () =>
                onChanged(state.copyWith(isUnderline: !state.isUnderline)),
          ),
          // Strikethrough
          _buildToolButton(
            icon: Icons.format_strikethrough_rounded,
            isActive: state.isStrikethrough,
            tooltip: 'Strikethrough',
            onTap: () => onChanged(
              state.copyWith(isStrikethrough: !state.isStrikethrough),
            ),
          ),
          const VerticalDivider(
            width: 14,
            indent: 8,
            endIndent: 8,
            color: JmEditorTheme.border,
          ),

          // Font Family Dropdown
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.center,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: state.fontFamily,
                isDense: true,
                style: TextStyle(
                  fontSize: 12,
                  color: textColor,
                  fontWeight: FontWeight.w600,
                ),
                items: fontFamilies
                    .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) onChanged(state.copyWith(fontFamily: val));
                },
              ),
            ),
          ),
          const VerticalDivider(
            width: 14,
            indent: 8,
            endIndent: 8,
            color: JmEditorTheme.border,
          ),

          // Font Size Dropdown
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.center,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<double>(
                value: state.fontSize,
                isDense: true,
                style: TextStyle(
                  fontSize: 12,
                  color: textColor,
                  fontWeight: FontWeight.bold,
                ),
                items: fontSizes
                    .map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text('${s.toInt()}pt'),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) onChanged(state.copyWith(fontSize: val));
                },
              ),
            ),
          ),
          const VerticalDivider(
            width: 14,
            indent: 8,
            endIndent: 8,
            color: JmEditorTheme.border,
          ),

          // Text Color
          _buildToolButton(
            icon: Icons.format_color_text_rounded,
            isActive: state.textColor != JmEditorTheme.black,
            tooltip: 'Text Color',
            badgeColor: state.textColor,
            onTap: () => _showColorPicker(context, false),
          ),
          // Highlight Color
          _buildToolButton(
            icon: Icons.border_color_rounded,
            isActive: state.highlightColor != null,
            tooltip: 'Highlight Color',
            badgeColor: state.highlightColor,
            onTap: () => _showColorPicker(context, true),
          ),
          const VerticalDivider(
            width: 14,
            indent: 8,
            endIndent: 8,
            color: JmEditorTheme.border,
          ),

          // Alignment Left
          _buildToolButton(
            icon: Icons.format_align_left_rounded,
            isActive: state.alignment == TextAlign.left,
            tooltip: 'Align Left',
            onTap: () => onChanged(state.copyWith(alignment: TextAlign.left)),
          ),
          // Alignment Center
          _buildToolButton(
            icon: Icons.format_align_center_rounded,
            isActive: state.alignment == TextAlign.center,
            tooltip: 'Align Center',
            onTap: () => onChanged(state.copyWith(alignment: TextAlign.center)),
          ),
          // Alignment Right
          _buildToolButton(
            icon: Icons.format_align_right_rounded,
            isActive: state.alignment == TextAlign.right,
            tooltip: 'Align Right',
            onTap: () => onChanged(state.copyWith(alignment: TextAlign.right)),
          ),
          // Alignment Justify
          _buildToolButton(
            icon: Icons.format_align_justify_rounded,
            isActive: state.alignment == TextAlign.justify,
            tooltip: 'Justify',
            onTap: () =>
                onChanged(state.copyWith(alignment: TextAlign.justify)),
          ),
          const VerticalDivider(
            width: 14,
            indent: 8,
            endIndent: 8,
            color: JmEditorTheme.border,
          ),

          // Line Spacing
          PopupMenuButton<double>(
            tooltip: 'Line Spacing',
            icon: Icon(
              Icons.format_line_spacing_rounded,
              size: 18,
              color: textColor,
            ),
            onSelected: (val) => onChanged(state.copyWith(lineSpacing: val)),
            itemBuilder: (ctx) => lineSpacings.map((ls) {
              return PopupMenuItem<double>(
                value: ls,
                child: Row(
                  children: [
                    if (state.lineSpacing == ls)
                      const Icon(
                        Icons.check,
                        size: 16,
                        color: JmEditorTheme.emerald,
                      )
                    else
                      const SizedBox(width: 16),
                    const SizedBox(width: 8),
                    Text('${ls}x'),
                  ],
                ),
              );
            }).toList(),
          ),

          // Bullets
          _buildToolButton(
            icon: Icons.format_list_bulleted_rounded,
            isActive: state.isBullet,
            tooltip: 'Bullet List',
            onTap: () => onChanged(
              state.copyWith(isBullet: !state.isBullet, isNumbered: false),
            ),
          ),
          // Numbering
          _buildToolButton(
            icon: Icons.format_list_numbered_rounded,
            isActive: state.isNumbered,
            tooltip: 'Numbered List',
            onTap: () => onChanged(
              state.copyWith(isNumbered: !state.isNumbered, isBullet: false),
            ),
          ),

          // Indent Decrease
          _buildToolButton(
            icon: Icons.format_indent_decrease_rounded,
            isActive: false,
            tooltip: 'Decrease Indent',
            onTap: () {
              if (state.indentLevel > 0) {
                onChanged(state.copyWith(indentLevel: state.indentLevel - 1));
              }
            },
          ),
          // Indent Increase
          _buildToolButton(
            icon: Icons.format_indent_increase_rounded,
            isActive: false,
            tooltip: 'Increase Indent',
            onTap: () =>
                onChanged(state.copyWith(indentLevel: state.indentLevel + 1)),
          ),
          const VerticalDivider(
            width: 14,
            indent: 8,
            endIndent: 8,
            color: JmEditorTheme.border,
          ),

          // Superscript
          _buildToolButton(
            icon: Icons.superscript_rounded,
            isActive: state.isSuperscript,
            tooltip: 'Superscript',
            onTap: () => onChanged(
              state.copyWith(
                isSuperscript: !state.isSuperscript,
                isSubscript: false,
              ),
            ),
          ),
          // Subscript
          _buildToolButton(
            icon: Icons.subscript_rounded,
            isActive: state.isSubscript,
            tooltip: 'Subscript',
            onTap: () => onChanged(
              state.copyWith(
                isSubscript: !state.isSubscript,
                isSuperscript: false,
              ),
            ),
          ),
          // Clear Formatting
          _buildToolButton(
            icon: Icons.format_clear_rounded,
            isActive: false,
            tooltip: 'Clear Formatting',
            onTap: onClearFormatting,
          ),
        ],
      ),
    );
  }

  Widget _buildToolButton({
    required IconData icon,
    required bool isActive,
    required String tooltip,
    required VoidCallback onTap,
    Color? badgeColor,
  }) {
    return Builder(
      builder: (context) => Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            width: 36,
            height: 36,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: isActive
                  ? AppColors.primaryColor(context)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: isActive
                      ? (AppColors.isDarkMode(context)
                            ? AppColors.darkBackground
                            : Colors.white)
                      : AppColors.textColor(context),
                ),
                if (badgeColor != null)
                  Positioned(
                    bottom: 4,
                    child: Container(
                      width: 14,
                      height: 3,
                      decoration: BoxDecoration(
                        color: badgeColor,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
