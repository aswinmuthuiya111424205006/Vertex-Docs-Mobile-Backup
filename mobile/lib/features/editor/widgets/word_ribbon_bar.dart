import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../models/docx_document_model.dart';

enum WordRibbonTab { home, insert, layout, review, view }

extension WordRibbonTabX on WordRibbonTab {
  String get label {
    switch (this) {
      case WordRibbonTab.home:
        return 'Home';
      case WordRibbonTab.insert:
        return 'Insert';
      case WordRibbonTab.layout:
        return 'Layout';
      case WordRibbonTab.review:
        return 'Review';
      case WordRibbonTab.view:
        return 'View';
    }
  }
}

class WordRibbonBar extends StatelessWidget {
  final WordRibbonTab activeTab;
  final ValueChanged<WordRibbonTab> onTabChanged;
  final WordEditorMode mode;
  final bool isPageView;
  final double zoomScale;

  // Active formatting state
  final String activeFontFamily;
  final double activeFontSize;
  final bool isBold;
  final bool isItalic;
  final bool isUnderline;
  final bool isStrikethrough;
  final String? activeTextColorHex;
  final String? activeHighlightHex;
  final DocxAlignment alignment;
  final DocxListType listType;
  final int indentLevel;
  final int headingLevel;
  final double lineSpacing;
  final double spaceAfterPt;
  final DocxPageSettings pageSettings;
  final bool showPageNumbers;
  final int wordCount;
  final int pageCount;

  // Callbacks - Home
  final ValueChanged<String> onFontFamilyChanged;
  final ValueChanged<double> onFontSizeChanged;
  final VoidCallback onToggleBold;
  final VoidCallback onToggleItalic;
  final VoidCallback onToggleUnderline;
  final VoidCallback onToggleStrikethrough;
  final ValueChanged<String?> onTextColorChanged;
  final ValueChanged<String?> onHighlightColorChanged;
  final ValueChanged<DocxAlignment> onAlignmentChanged;
  final VoidCallback onToggleBullet;
  final VoidCallback onToggleNumbered;
  final VoidCallback onDecreaseIndent;
  final VoidCallback onIncreaseIndent;
  final ValueChanged<int> onHeadingLevelChanged;
  final VoidCallback onClearFormatting;

  // Callbacks - Insert
  final VoidCallback onInsertImage;
  final VoidCallback onInsertTable;
  final VoidCallback onInsertHyperlink;
  final VoidCallback onTogglePageNumber;
  final VoidCallback onEditHeader;
  final VoidCallback onEditFooter;
  final VoidCallback onInsertPageBreak;

  // Callbacks - Layout
  final ValueChanged<DocxPageSize> onPageSizeChanged;
  final ValueChanged<DocxOrientation> onOrientationChanged;
  final ValueChanged<DocxMarginPreset> onMarginPresetChanged;
  final ValueChanged<double> onParagraphSpacingChanged;
  final ValueChanged<double> onLineSpacingChanged;
  final ValueChanged<DocxBorderStyle> onPageBorderChanged;

  // Callbacks - Review
  final VoidCallback onToggleFindReplace;
  final VoidCallback onShowWordCount;
  final VoidCallback onShowDocumentInfo;

  // Callbacks - View
  final ValueChanged<WordEditorMode> onModeChanged;
  final ValueChanged<bool> onPageViewChanged;
  final ValueChanged<double> onZoomChanged;
  final bool isFullScreen;
  final VoidCallback? onFitWidth;
  final VoidCallback? onFitPage;
  final VoidCallback? onToggleFullScreen;

  const WordRibbonBar({
    super.key,
    required this.activeTab,
    required this.onTabChanged,
    required this.mode,
    required this.isPageView,
    required this.zoomScale,
    required this.activeFontFamily,
    required this.activeFontSize,
    required this.isBold,
    required this.isItalic,
    required this.isUnderline,
    required this.isStrikethrough,
    required this.activeTextColorHex,
    required this.activeHighlightHex,
    required this.alignment,
    required this.listType,
    required this.indentLevel,
    required this.headingLevel,
    required this.lineSpacing,
    required this.spaceAfterPt,
    required this.pageSettings,
    required this.showPageNumbers,
    required this.wordCount,
    required this.pageCount,
    required this.onFontFamilyChanged,
    required this.onFontSizeChanged,
    required this.onToggleBold,
    required this.onToggleItalic,
    required this.onToggleUnderline,
    required this.onToggleStrikethrough,
    required this.onTextColorChanged,
    required this.onHighlightColorChanged,
    required this.onAlignmentChanged,
    required this.onToggleBullet,
    required this.onToggleNumbered,
    required this.onDecreaseIndent,
    required this.onIncreaseIndent,
    required this.onHeadingLevelChanged,
    required this.onClearFormatting,
    required this.onInsertImage,
    required this.onInsertTable,
    required this.onInsertHyperlink,
    required this.onTogglePageNumber,
    required this.onEditHeader,
    required this.onEditFooter,
    required this.onInsertPageBreak,
    required this.onPageSizeChanged,
    required this.onOrientationChanged,
    required this.onMarginPresetChanged,
    required this.onParagraphSpacingChanged,
    required this.onLineSpacingChanged,
    required this.onPageBorderChanged,
    required this.onToggleFindReplace,
    required this.onShowWordCount,
    required this.onShowDocumentInfo,
    required this.onModeChanged,
    required this.onPageViewChanged,
    required this.onZoomChanged,
    this.isFullScreen = false,
    this.onFitWidth,
    this.onFitPage,
    this.onToggleFullScreen,
  });

  static const List<String> fontFamilies = [
    'Calibri',
    'Roboto',
    'Arial',
    'Times New Roman',
    'Georgia',
    'Verdana',
    'Segoe UI',
    'Courier New',
  ];

  static const List<double> fontSizes = [
    8,
    9,
    10,
    11,
    12,
    14,
    16,
    18,
    20,
    24,
    28,
    36,
    48,
  ];

  static const List<String> textColorPalette = [
    '111827',
    '1B5E20',
    '1D4ED8',
    'B91C1C',
    '7C3AED',
    'B45309',
    '475569',
  ];

  static const List<String> highlightPalette = [
    'FEF08A',
    'BBF7D0',
    'BAE6FD',
    'FBCFE8',
    'FECACA',
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDarkMode(context);
    final surface = AppColors.surfaceColor(context);
    final border = AppColors.borderColor(context);

    return Container(
      decoration: BoxDecoration(
        color: surface,
        border: Border(bottom: BorderSide(color: border)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Tab Strip
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : const Color(0xFFF6F9F7),
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: WordRibbonTab.values.map((tab) {
                  final selected = tab == activeTab;
                  return Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: InkWell(
                      key: ValueKey('word_ribbon_tab_${tab.name}'),
                      onTap: () => onTabChanged(tab),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? JmEditorTheme.forestGreen
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          tab.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selected
                                ? Colors.white
                                : AppColors.textColor(context),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          // Active Tab Ribbon Strip
          SizedBox(
            height: 48,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: _buildTabContent(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabContent(BuildContext context) {
    switch (activeTab) {
      case WordRibbonTab.home:
        return _buildHomeRibbon(context);
      case WordRibbonTab.insert:
        return _buildInsertRibbon(context);
      case WordRibbonTab.layout:
        return _buildLayoutRibbon(context);
      case WordRibbonTab.review:
        return _buildReviewRibbon(context);
      case WordRibbonTab.view:
        return _buildViewRibbon(context);
    }
  }

  Widget _buildHomeRibbon(BuildContext context) {
    final availableFonts = fontFamilies.contains(activeFontFamily)
        ? fontFamilies
        : [activeFontFamily, ...fontFamilies];
    final availableSizes =
        (activeFontSize > 0 && !fontSizes.contains(activeFontSize))
        ? ([...fontSizes, activeFontSize]..sort())
        : fontSizes;

    return Row(
      children: [
        // Heading Style
        _DropdownChip<int>(
          value: headingLevel,
          items: const [0, 1, 2, 3],
          labelBuilder: (v) => v == 0 ? 'Normal' : 'H$v',
          onChanged: onHeadingLevelChanged,
        ),
        const SizedBox(width: 6),
        // Font Family
        _DropdownChip<String>(
          value: activeFontFamily,
          items: availableFonts,
          labelBuilder: (v) => v,
          onChanged: onFontFamilyChanged,
        ),
        const SizedBox(width: 6),
        // Font Size
        _DropdownChip<double>(
          value: availableSizes.contains(activeFontSize)
              ? activeFontSize
              : availableSizes.first,
          items: availableSizes,
          labelBuilder: (v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v',
          onChanged: onFontSizeChanged,
        ),
        _divider(),
        _ToggleIconBtn(
          key: const ValueKey('ribbon_bold_btn'),
          icon: Icons.format_bold_rounded,
          tooltip: 'Bold',
          active: isBold,
          onTap: onToggleBold,
        ),
        _ToggleIconBtn(
          key: const ValueKey('ribbon_italic_btn'),
          icon: Icons.format_italic_rounded,
          tooltip: 'Italic',
          active: isItalic,
          onTap: onToggleItalic,
        ),
        _ToggleIconBtn(
          key: const ValueKey('ribbon_underline_btn'),
          icon: Icons.format_underlined_rounded,
          tooltip: 'Underline',
          active: isUnderline,
          onTap: onToggleUnderline,
        ),
        _ToggleIconBtn(
          key: const ValueKey('ribbon_strike_btn'),
          icon: Icons.strikethrough_s_rounded,
          tooltip: 'Strikethrough',
          active: isStrikethrough,
          onTap: onToggleStrikethrough,
        ),
        _divider(),
        // Text Color Menu
        PopupMenuButton<String>(
          tooltip: 'Font Color',
          onSelected: (hex) => onTextColorChanged(hex == 'CLEAR' ? null : hex),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'CLEAR', child: Text('Default Color')),
            ...textColorPalette.map(
              (hex) => PopupMenuItem(
                value: hex,
                child: Row(
                  children: [
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: DocxRun.parseHexColor(hex),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('#$hex'),
                  ],
                ),
              ),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Icon(
              Icons.format_color_text_rounded,
              size: 17,
              color:
                  DocxRun.parseHexColor(activeTextColorHex) ??
                  AppColors.textColor(context),
            ),
          ),
        ),
        const SizedBox(width: 4),
        // Highlight Color Menu
        PopupMenuButton<String>(
          tooltip: 'Text Highlight',
          onSelected: (hex) =>
              onHighlightColorChanged(hex == 'CLEAR' ? null : hex),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'CLEAR', child: Text('No Highlight')),
            ...highlightPalette.map(
              (hex) => PopupMenuItem(
                value: hex,
                child: Row(
                  children: [
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: DocxRun.parseHexColor(hex),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.black26),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('#$hex'),
                  ],
                ),
              ),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: DocxRun.parseHexColor(activeHighlightHex),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Icon(
              Icons.border_color_rounded,
              size: 16,
              color: AppColors.textColor(context),
            ),
          ),
        ),
        _divider(),
        _ToggleIconBtn(
          icon: Icons.format_align_left_rounded,
          tooltip: 'Align Left',
          active: alignment == DocxAlignment.left,
          onTap: () => onAlignmentChanged(DocxAlignment.left),
        ),
        _ToggleIconBtn(
          icon: Icons.format_align_center_rounded,
          tooltip: 'Align Center',
          active: alignment == DocxAlignment.center,
          onTap: () => onAlignmentChanged(DocxAlignment.center),
        ),
        _ToggleIconBtn(
          icon: Icons.format_align_right_rounded,
          tooltip: 'Align Right',
          active: alignment == DocxAlignment.right,
          onTap: () => onAlignmentChanged(DocxAlignment.right),
        ),
        _ToggleIconBtn(
          icon: Icons.format_align_justify_rounded,
          tooltip: 'Justify',
          active: alignment == DocxAlignment.justify,
          onTap: () => onAlignmentChanged(DocxAlignment.justify),
        ),
        _divider(),
        _ToggleIconBtn(
          key: const ValueKey('ribbon_bullet_btn'),
          icon: Icons.format_list_bulleted_rounded,
          tooltip: 'Bullets',
          active: listType == DocxListType.bullet,
          onTap: onToggleBullet,
        ),
        _ToggleIconBtn(
          key: const ValueKey('ribbon_numbered_btn'),
          icon: Icons.format_list_numbered_rounded,
          tooltip: 'Numbering',
          active: listType == DocxListType.numbered,
          onTap: onToggleNumbered,
        ),
        _ToggleIconBtn(
          icon: Icons.format_indent_decrease_rounded,
          tooltip: 'Decrease Indent',
          active: false,
          onTap: indentLevel > 0 ? onDecreaseIndent : null,
        ),
        _ToggleIconBtn(
          icon: Icons.format_indent_increase_rounded,
          tooltip: 'Increase Indent',
          active: indentLevel > 0,
          onTap: onIncreaseIndent,
        ),
        _divider(),
        _ToggleIconBtn(
          icon: Icons.format_clear_rounded,
          tooltip: 'Clear Formatting',
          active: false,
          onTap: onClearFormatting,
        ),
      ],
    );
  }

  Widget _buildInsertRibbon(BuildContext context) {
    return Row(
      children: [
        _ActionPill(
          key: const ValueKey('ribbon_insert_image_btn'),
          icon: Icons.image_outlined,
          label: 'Image',
          onTap: onInsertImage,
        ),
        _ActionPill(
          key: const ValueKey('ribbon_insert_table_btn'),
          icon: Icons.table_chart_outlined,
          label: 'Table',
          onTap: onInsertTable,
        ),
        _ActionPill(
          key: const ValueKey('ribbon_insert_link_btn'),
          icon: Icons.link_rounded,
          label: 'Hyperlink',
          onTap: onInsertHyperlink,
        ),
        _ActionPill(
          icon: Icons.tag_rounded,
          label: showPageNumbers ? 'Page # On' : 'Page #',
          active: showPageNumbers,
          onTap: onTogglePageNumber,
        ),
        _ActionPill(
          icon: Icons.vertical_align_top_rounded,
          label: 'Header',
          onTap: onEditHeader,
        ),
        _ActionPill(
          icon: Icons.vertical_align_bottom_rounded,
          label: 'Footer',
          onTap: onEditFooter,
        ),
        _ActionPill(
          key: const ValueKey('ribbon_insert_page_break_btn'),
          icon: Icons.insert_page_break_outlined,
          label: 'Page Break',
          onTap: onInsertPageBreak,
        ),
      ],
    );
  }

  Widget _buildLayoutRibbon(BuildContext context) {
    final availableLineSpacings =
        const [1.0, 1.15, 1.5, 2.0].contains(lineSpacing)
        ? const [1.0, 1.15, 1.5, 2.0]
        : ([1.0, 1.15, 1.5, 2.0, lineSpacing]..sort());
    final availableParaSpacings =
        const [0.0, 4.0, 6.0, 12.0].contains(spaceAfterPt)
        ? const [0.0, 4.0, 6.0, 12.0]
        : ([0.0, 4.0, 6.0, 12.0, spaceAfterPt]..sort());

    return Row(
      children: [
        _DropdownChip<DocxPageSize>(
          value: pageSettings.pageSize,
          items: DocxPageSize.values,
          labelBuilder: (v) => 'Size: ${v.label}',
          onChanged: onPageSizeChanged,
        ),
        const SizedBox(width: 6),
        _ActionPill(
          icon: pageSettings.orientation == DocxOrientation.portrait
              ? Icons.crop_portrait_rounded
              : Icons.crop_landscape_rounded,
          label: pageSettings.orientation == DocxOrientation.portrait
              ? 'Portrait'
              : 'Landscape',
          onTap: () => onOrientationChanged(
            pageSettings.orientation == DocxOrientation.portrait
                ? DocxOrientation.landscape
                : DocxOrientation.portrait,
          ),
        ),
        PopupMenuButton<DocxMarginPreset>(
          tooltip: 'Page Margins',
          onSelected: onMarginPresetChanged,
          itemBuilder: (_) => DocxMarginPreset.values
              .map((m) => PopupMenuItem(value: m, child: Text(m.label)))
              .toList(),
          child: const _ActionPillVisual(
            icon: Icons.padding_rounded,
            label: 'Margins',
          ),
        ),
        const SizedBox(width: 4),
        _DropdownChip<double>(
          value: lineSpacing,
          items: availableLineSpacings,
          labelBuilder: (v) =>
              'Line ${v.toStringAsFixed(v == v.roundToDouble() ? 1 : 2)}x',
          onChanged: onLineSpacingChanged,
        ),
        const SizedBox(width: 6),
        _DropdownChip<double>(
          value: spaceAfterPt,
          items: availableParaSpacings,
          labelBuilder: (v) => 'Para ${v.toInt()}pt',
          onChanged: onParagraphSpacingChanged,
        ),
        const SizedBox(width: 6),
        _DropdownChip<DocxBorderStyle>(
          value: pageSettings.pageBorderStyle,
          items: DocxBorderStyle.values,
          labelBuilder: (v) => 'Border: ${v.label}',
          onChanged: onPageBorderChanged,
        ),
      ],
    );
  }

  Widget _buildReviewRibbon(BuildContext context) {
    return Row(
      children: [
        _ActionPill(
          key: const ValueKey('ribbon_find_replace_btn'),
          icon: Icons.find_replace_rounded,
          label: 'Find & Replace',
          onTap: onToggleFindReplace,
        ),
        _ActionPill(
          key: const ValueKey('ribbon_word_count_btn'),
          icon: Icons.analytics_outlined,
          label: '$wordCount Words • $pageCount Pg',
          onTap: onShowWordCount,
        ),
        _ActionPill(
          key: const ValueKey('ribbon_doc_info_btn'),
          icon: Icons.info_outline_rounded,
          label: 'Document Info',
          onTap: onShowDocumentInfo,
        ),
      ],
    );
  }

  Widget _buildViewRibbon(BuildContext context) {
    return Row(
      children: [
        _ActionPill(
          key: const ValueKey('ribbon_view_reading_btn'),
          icon: Icons.menu_book_rounded,
          label: 'Reading Mode',
          active: mode == WordEditorMode.reading,
          onTap: () => onModeChanged(WordEditorMode.reading),
        ),
        _ActionPill(
          key: const ValueKey('ribbon_view_editing_btn'),
          icon: Icons.edit_document,
          label: 'Editing Mode',
          active: mode == WordEditorMode.editing,
          onTap: () => onModeChanged(WordEditorMode.editing),
        ),
        _ActionPill(
          icon: isPageView
              ? Icons.article_outlined
              : Icons.view_stream_outlined,
          label: isPageView ? 'Page View' : 'Continuous',
          active: isPageView,
          onTap: () => onPageViewChanged(!isPageView),
        ),
        _divider(),
        _ToggleIconBtn(
          key: const ValueKey('ribbon_view_zoom_out_btn'),
          icon: Icons.zoom_out_rounded,
          tooltip: 'Zoom Out',
          active: false,
          onTap: zoomScale > 0.5
              ? () => onZoomChanged((zoomScale - 0.15).clamp(0.5, 3.0))
              : null,
        ),
        InkWell(
          key: const ValueKey('ribbon_view_zoom_reset_btn'),
          onTap: () => onZoomChanged(1.0),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Text(
              '${(zoomScale * 100).round()}%',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.textColor(context),
              ),
            ),
          ),
        ),
        _ToggleIconBtn(
          key: const ValueKey('ribbon_view_zoom_in_btn'),
          icon: Icons.zoom_in_rounded,
          tooltip: 'Zoom In',
          active: false,
          onTap: zoomScale < 3.0
              ? () => onZoomChanged((zoomScale + 0.15).clamp(0.5, 3.0))
              : null,
        ),
        if (onFitWidth != null)
          _ActionPill(
            key: const ValueKey('ribbon_view_fit_width_btn'),
            icon: Icons.fit_screen_rounded,
            label: 'Fit Width',
            onTap: onFitWidth!,
          ),
        if (onFitPage != null)
          _ActionPill(
            key: const ValueKey('ribbon_view_fit_page_btn'),
            icon: Icons.fullscreen_rounded,
            label: 'Fit Page',
            onTap: onFitPage!,
          ),
        if (onToggleFullScreen != null)
          _ActionPill(
            key: const ValueKey('ribbon_view_fullscreen_btn'),
            icon: isFullScreen
                ? Icons.fullscreen_exit_rounded
                : Icons.open_in_full_rounded,
            label: isFullScreen ? 'Exit Full' : 'Full Screen',
            active: isFullScreen,
            onTap: onToggleFullScreen!,
          ),
      ],
    );
  }

  Widget _divider() => Container(
    width: 1,
    height: 22,
    margin: const EdgeInsets.symmetric(horizontal: 6),
    color: const Color(0xFFD1D5DB),
  );
}

class _ToggleIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback? onTap;

  const _ToggleIconBtn({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 32,
          height: 32,
          margin: const EdgeInsets.symmetric(horizontal: 1.5),
          decoration: BoxDecoration(
            color: active
                ? JmEditorTheme.forestGreen.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: active
                ? Border.all(
                    color: JmEditorTheme.forestGreen.withValues(alpha: 0.4),
                  )
                : null,
          ),
          child: Icon(
            icon,
            size: 18,
            color: onTap == null
                ? Colors.grey
                : (active
                      ? JmEditorTheme.forestGreen
                      : AppColors.textColor(context)),
          ),
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ActionPill({
    super.key,
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: _ActionPillVisual(icon: icon, label: label, active: active),
      ),
    );
  }
}

class _ActionPillVisual extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;

  const _ActionPillVisual({
    required this.icon,
    required this.label,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: active
            ? JmEditorTheme.forestGreen.withValues(alpha: 0.14)
            : AppColors.surfaceColor(context),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: active
              ? JmEditorTheme.forestGreen
              : AppColors.borderColor(context),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 15,
            color: active
                ? JmEditorTheme.forestGreen
                : AppColors.textColor(context),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: active
                  ? JmEditorTheme.forestGreen
                  : AppColors.textColor(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _DropdownChip<T> extends StatelessWidget {
  final T value;
  final List<T> items;
  final String Function(T) labelBuilder;
  final ValueChanged<T> onChanged;

  const _DropdownChip({
    required this.value,
    required this.items,
    required this.labelBuilder,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isDense: true,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textColor(context),
          ),
          items: items
              .map(
                (item) => DropdownMenuItem<T>(
                  value: item,
                  child: Text(labelBuilder(item)),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}
