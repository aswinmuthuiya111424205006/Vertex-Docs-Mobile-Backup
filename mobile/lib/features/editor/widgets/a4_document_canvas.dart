import 'package:flutter/material.dart';

import '../../../core/theme/jm_editor_theme.dart';
import 'advanced_formatting_bar.dart';

/// Realistic Multi-Page A4 Document Canvas
///
/// Features:
/// - True A4 aspect ratio (595.28 x 841.89)
/// - Natural drop shadow and margin guides
/// - Multiple page support with visual page breaks
/// - Header, footer and page number indicators
/// - Zoomable viewport with TransformationController
/// - Smooth keyboard-aware text editing
class A4DocumentCanvas extends StatefulWidget {
  final TextEditingController contentController;
  final FocusNode focusNode;
  final FormattingState formatting;
  final String title;
  final String? headerText;
  final String? footerText;
  final String? watermarkText;
  final List<List<String>>? insertedTable;
  final List<Widget>? inlineAttachments;
  final ValueChanged<int>? onPageChanged;

  const A4DocumentCanvas({
    super.key,
    required this.contentController,
    required this.focusNode,
    required this.formatting,
    required this.title,
    this.headerText,
    this.footerText,
    this.watermarkText,
    this.insertedTable,
    this.inlineAttachments,
    this.onPageChanged,
  });

  @override
  State<A4DocumentCanvas> createState() => _A4DocumentCanvasState();
}

class _A4DocumentCanvasState extends State<A4DocumentCanvas> {
  final TransformationController _transformationController =
      TransformationController();
  double _currentScale = 1.0;
  int _estimatedPageCount = 1;

  @override
  void initState() {
    super.initState();
    _transformationController.addListener(_onTransformationChanged);
    widget.contentController.addListener(_calculatePages);
    _calculatePages();
  }

  void _onTransformationChanged() {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    if (scale != _currentScale) {
      setState(() => _currentScale = scale);
    }
  }

  void _calculatePages() {
    final text = widget.contentController.text;
    // Standard A4 page holds ~2200 characters or ~40 lines with margins
    final lineCount = text.split('\n').length;
    final charCount = text.length;
    final tableBonus = (widget.insertedTable?.length ?? 0) * 80;
    final totalWeight = charCount + tableBonus + (lineCount * 30);
    final pages = (totalWeight / 2200).ceil();
    final safePages = pages < 1 ? 1 : pages;
    if (safePages != _estimatedPageCount) {
      if (mounted) {
        setState(() {
          _estimatedPageCount = safePages;
        });
      } else {
        _estimatedPageCount = safePages;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onPageChanged?.call(_estimatedPageCount);
        }
      });
    }
  }

  @override
  void dispose() {
    _transformationController.removeListener(_onTransformationChanged);
    _transformationController.dispose();
    widget.contentController.removeListener(_calculatePages);
    super.dispose();
  }

  void _zoomIn() {
    final newScale = (_currentScale + 0.15).clamp(0.6, 2.5);
    _transformationController.value = Matrix4.diagonal3Values(
      newScale,
      newScale,
      1.0,
    );
  }

  void _zoomOut() {
    final newScale = (_currentScale - 0.15).clamp(0.6, 2.5);
    _transformationController.value = Matrix4.diagonal3Values(
      newScale,
      newScale,
      1.0,
    );
  }

  void _resetZoom() {
    _transformationController.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Zoom and Page Info Ribbon
        Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          color: JmEditorTheme.surfaceMuted,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: JmEditorTheme.border),
                ),
                child: Text(
                  'A4 • $_estimatedPageCount Page${_estimatedPageCount > 1 ? "s" : ""}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: JmEditorTheme.forestGreen,
                  ),
                ),
              ),
              const Spacer(),
              // Zoom Controls
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                icon: const Icon(
                  Icons.remove_circle_outline_rounded,
                  size: 18,
                  color: JmEditorTheme.black,
                ),
                tooltip: 'Zoom Out',
                onPressed: _zoomOut,
              ),
              InkWell(
                onTap: _resetZoom,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    '${(_currentScale * 100).toInt()}%',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                icon: const Icon(
                  Icons.add_circle_outline_rounded,
                  size: 18,
                  color: JmEditorTheme.black,
                ),
                tooltip: 'Zoom In',
                onPressed: _zoomIn,
              ),
            ],
          ),
        ),

        // Interactive Viewport
        Expanded(
          child: Container(
            color: JmEditorTheme.lightBg,
            child: InteractiveViewer(
              transformationController: _transformationController,
              minScale: 0.6,
              maxScale: 2.5,
              boundaryMargin: const EdgeInsets.all(40),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 24,
                ),
                child: Column(
                  children: List.generate(_estimatedPageCount, (pageIndex) {
                    return _buildA4Page(context, pageIndex + 1);
                  }),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildA4Page(BuildContext context, int pageNum) {
    final screenWidth = MediaQuery.of(context).size.width;
    // Standard A4 ratio: width / height = 1 / 1.4142
    final pageWidth = (screenWidth - 40).clamp(320.0, 700.0);
    final pageHeight = pageWidth * 1.4142;

    return Container(
      width: pageWidth,
      constraints: BoxConstraints(minHeight: pageHeight),
      margin: const EdgeInsets.only(bottom: 28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Optional Watermark
          if (widget.watermarkText != null && widget.watermarkText!.isNotEmpty)
            Positioned.fill(
              child: Center(
                child: Transform.rotate(
                  angle: -0.5,
                  child: Text(
                    widget.watermarkText!.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: pageWidth * 0.12,
                      fontWeight: FontWeight.w900,
                      color: Colors.grey.withValues(alpha: 0.12),
                      letterSpacing: 6,
                    ),
                  ),
                ),
              ),
            ),

          Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Page Header
                Container(
                  padding: const EdgeInsets.only(bottom: 8),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: JmEditorTheme.border,
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        (widget.headerText?.isNotEmpty == true
                                ? widget.headerText!
                                : widget.title)
                            .toUpperCase(),
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: JmEditorTheme.textMuted,
                        ),
                      ),
                      const Text(
                        'JM DOXS DOCUMENT',
                        style: TextStyle(
                          fontSize: 8,
                          color: JmEditorTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Page 1 Title Display
                if (pageNum == 1) ...[
                  Text(
                    widget.title,
                    textAlign: widget.formatting.alignment,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: JmEditorTheme.forestGreen,
                      fontFamily: widget.formatting.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Content / Editable Text (rendered in page 1, with overflow indicators)
                if (pageNum == 1) ...[
                  TextField(
                    controller: widget.contentController,
                    focusNode: widget.focusNode,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    textAlign: widget.formatting.alignment,
                    style: TextStyle(
                      fontSize: widget.formatting.fontSize,
                      fontFamily: widget.formatting.fontFamily,
                      fontWeight: widget.formatting.isBold
                          ? FontWeight.bold
                          : FontWeight.normal,
                      fontStyle: widget.formatting.isItalic
                          ? FontStyle.italic
                          : FontStyle.normal,
                      decoration: TextDecoration.combine([
                        if (widget.formatting.isUnderline)
                          TextDecoration.underline,
                        if (widget.formatting.isStrikethrough)
                          TextDecoration.lineThrough,
                      ]),
                      color: widget.formatting.textColor,
                      backgroundColor: widget.formatting.highlightColor,
                      height: widget.formatting.lineSpacing,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Tap here to begin drafting your document...',
                      hintStyle: TextStyle(
                        color: JmEditorTheme.textMuted,
                        fontSize: 14,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),

                  // Embedded Table
                  if (widget.insertedTable != null &&
                      widget.insertedTable!.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _buildTableWidget(widget.insertedTable!),
                  ],

                  // Inline Attachments (Images, Shapes)
                  if (widget.inlineAttachments != null &&
                      widget.inlineAttachments!.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    ...widget.inlineAttachments!,
                  ],
                ] else ...[
                  // Continuation page visual guidance
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        'Page $pageNum Content flows automatically upon PDF/Word export.',
                        style: const TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                          color: JmEditorTheme.textMuted,
                        ),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 24),

                // Page Footer & Number
                Container(
                  padding: const EdgeInsets.only(top: 8),
                  decoration: const BoxDecoration(
                    border: Border(
                      top: BorderSide(color: JmEditorTheme.border, width: 0.5),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        widget.footerText?.isNotEmpty == true
                            ? widget.footerText!
                            : 'Created with JM Doxs',
                        style: const TextStyle(
                          fontSize: 8,
                          color: JmEditorTheme.textMuted,
                        ),
                      ),
                      Text(
                        'Page $pageNum of $_estimatedPageCount',
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: JmEditorTheme.forestGreen,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableWidget(List<List<String>> tableData) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: JmEditorTheme.emerald, width: 1.5),
      ),
      child: Table(
        border: TableBorder.all(color: JmEditorTheme.border, width: 0.8),
        children: tableData.asMap().entries.map((rowEntry) {
          final isHeader = rowEntry.key == 0;
          return TableRow(
            decoration: BoxDecoration(
              color: isHeader
                  ? JmEditorTheme.emerald.withValues(alpha: 0.1)
                  : Colors.transparent,
            ),
            children: rowEntry.value.map((cellText) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  cellText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isHeader ? FontWeight.bold : FontWeight.normal,
                    color: isHeader
                        ? JmEditorTheme.forestGreen
                        : JmEditorTheme.black,
                  ),
                ),
              );
            }).toList(),
          );
        }).toList(),
      ),
    );
  }
}
