import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';

class PdfPageThumbnailsSheet extends StatelessWidget {
  final int totalPages;
  final int currentPage;
  final Map<int, Uint8List> rasterCache;
  final Map<int, int> pageRotations;
  final ValueChanged<int> onPageSelected;
  final ValueChanged<int> onRotatePage;
  final ValueChanged<int> onDeletePage;
  final ValueChanged<int> onDuplicatePage;
  final VoidCallback onAddPage;

  const PdfPageThumbnailsSheet({
    super.key,
    required this.totalPages,
    required this.currentPage,
    required this.rasterCache,
    required this.pageRotations,
    required this.onPageSelected,
    required this.onRotatePage,
    required this.onDeletePage,
    required this.onDuplicatePage,
    required this.onAddPage,
  });

  static Future<void> show(
    BuildContext context, {
    required int totalPages,
    required int currentPage,
    required Map<int, Uint8List> rasterCache,
    required Map<int, int> pageRotations,
    required ValueChanged<int> onPageSelected,
    required ValueChanged<int> onRotatePage,
    required ValueChanged<int> onDeletePage,
    required ValueChanged<int> onDuplicatePage,
    required VoidCallback onAddPage,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PdfPageThumbnailsSheet(
        totalPages: totalPages,
        currentPage: currentPage,
        rasterCache: rasterCache,
        pageRotations: pageRotations,
        onPageSelected: (p) {
          Navigator.of(ctx).pop();
          onPageSelected(p);
        },
        onRotatePage: onRotatePage,
        onDeletePage: onDeletePage,
        onDuplicatePage: onDuplicatePage,
        onAddPage: () {
          Navigator.of(ctx).pop();
          onAddPage();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: JmEditorTheme.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(
                      Icons.auto_awesome_mosaic_rounded,
                      color: JmEditorTheme.forestGreen,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Page Manager ($totalPages Pages)',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: JmEditorTheme.emerald,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text(
                  'Add Page',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                onPressed: onAddPage,
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: JmEditorTheme.border),
          const SizedBox(height: 12),

          // Thumbnails Grid
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(4),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 12,
                childAspectRatio: 0.65,
              ),
              itemCount: totalPages,
              itemBuilder: (ctx, i) {
                final pageNum = i + 1;
                final isCurrent = pageNum == currentPage;
                final rotation = pageRotations[pageNum] ?? 0;
                final rasterBytes = rasterCache[pageNum];

                return InkWell(
                  onTap: () => onPageSelected(pageNum),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isCurrent
                            ? JmEditorTheme.emerald
                            : JmEditorTheme.border,
                        width: isCurrent ? 2.5 : 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: isCurrent
                              ? JmEditorTheme.forestGreen.withValues(
                                  alpha: 0.15,
                                )
                              : Colors.black.withValues(alpha: 0.05),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Page preview image
                        Expanded(
                          child: ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(6),
                            ),
                            child: Container(
                              color: JmEditorTheme.surfaceMuted,
                              child: rasterBytes != null
                                  ? RotatedBox(
                                      quarterTurns: (rotation / 90).round() % 4,
                                      child: Image.memory(
                                        rasterBytes,
                                        fit: BoxFit.contain,
                                      ),
                                    )
                                  : Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.picture_as_pdf_outlined,
                                            size: 28,
                                            color: JmEditorTheme.textMuted,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Page $pageNum',
                                            style: const TextStyle(
                                              fontSize: 10,
                                              color: JmEditorTheme.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                            ),
                          ),
                        ),

                        // Action bar under thumbnail
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          color: isCurrent
                              ? JmEditorTheme.emerald.withValues(alpha: 0.1)
                              : Colors.grey.shade50,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '$pageNum',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: isCurrent
                                      ? JmEditorTheme.forestGreen
                                      : JmEditorTheme.black,
                                ),
                              ),
                              Row(
                                children: [
                                  // Rotate button
                                  InkWell(
                                    onTap: () => onRotatePage(pageNum),
                                    child: const Padding(
                                      padding: EdgeInsets.all(2),
                                      child: Icon(
                                        Icons.rotate_right_rounded,
                                        size: 16,
                                        color: JmEditorTheme.forestGreen,
                                      ),
                                    ),
                                  ),
                                  // Duplicate button
                                  InkWell(
                                    onTap: () => onDuplicatePage(pageNum),
                                    child: const Padding(
                                      padding: EdgeInsets.all(2),
                                      child: Icon(
                                        Icons.copy_rounded,
                                        size: 14,
                                        color: JmEditorTheme.textMuted,
                                      ),
                                    ),
                                  ),
                                  // Delete button
                                  if (totalPages > 1)
                                    InkWell(
                                      onTap: () => onDeletePage(pageNum),
                                      child: const Padding(
                                        padding: EdgeInsets.all(2),
                                        child: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 16,
                                          color: Colors.red,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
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
}
