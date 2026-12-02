import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

enum PageBadgeType { none, selected, remove, extract }

class PageCardItem {
  final int pageNumber; // 1-based current sequence number
  final int rotation; // 0, 90, 180, 270
  final bool isSelected;
  final bool isDeleted;
  final bool isDuplicate;
  final PageBadgeType badgeType;
  final Uint8List? thumbnailBytes;
  final String? subLabel; // e.g. "Orig: P1" or source file name
  final String? id;
  final String? label;

  const PageCardItem({
    required this.pageNumber,
    this.rotation = 0,
    this.isSelected = false,
    this.isDeleted = false,
    this.isDuplicate = false,
    this.badgeType = PageBadgeType.none,
    this.thumbnailBytes,
    this.subLabel,
    this.id,
    this.label,
  });

  PageCardItem copyWith({
    int? pageNumber,
    int? rotation,
    bool? isSelected,
    bool? isDeleted,
    bool? isDuplicate,
    PageBadgeType? badgeType,
    Uint8List? thumbnailBytes,
    String? subLabel,
    String? id,
    String? label,
  }) {
    return PageCardItem(
      pageNumber: pageNumber ?? this.pageNumber,
      rotation: rotation ?? this.rotation,
      isSelected: isSelected ?? this.isSelected,
      isDeleted: isDeleted ?? this.isDeleted,
      isDuplicate: isDuplicate ?? this.isDuplicate,
      badgeType: badgeType ?? this.badgeType,
      thumbnailBytes: thumbnailBytes ?? this.thumbnailBytes,
      subLabel: subLabel ?? this.subLabel,
      id: id ?? this.id,
      label: label ?? this.label,
    );
  }
}

class PdfPageThumbnailGrid extends StatelessWidget {
  final List<PageCardItem> pages;
  final ValueChanged<int>? onPageTap;
  final ValueChanged<int>? onRotatePage;
  final ValueChanged<int>? onDeletePage;
  final ValueChanged<int>? onDuplicatePage;
  final ValueChanged<int>? onMoveLeft;
  final ValueChanged<int>? onMoveRight;
  final void Function(int fromIndex, int toIndex)? onReorder;
  final bool enableDragAndDrop;
  final bool showActions;
  final String? emptyMessage;

  const PdfPageThumbnailGrid({
    super.key,
    required this.pages,
    this.onPageTap,
    this.onRotatePage,
    this.onDeletePage,
    this.onDuplicatePage,
    this.onMoveLeft,
    this.onMoveRight,
    this.onReorder,
    this.enableDragAndDrop = false,
    this.showActions = false,
    this.emptyMessage,
  });

  @override
  Widget build(BuildContext context) {
    if (pages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            emptyMessage ?? 'No pages found in this document.',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
        ),
      );
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 12,
        mainAxisSpacing: 16,
        childAspectRatio: 0.72,
      ),
      itemCount: pages.length,
      itemBuilder: (context, index) {
        final page = pages[index];
        if (enableDragAndDrop && onReorder != null) {
          return DragTarget<int>(
            onWillAcceptWithDetails: (details) => details.data != index,
            onAcceptWithDetails: (details) {
              onReorder!(details.data, index);
            },
            builder: (context, candidateData, rejectedData) {
              final isHovered = candidateData.isNotEmpty;
              final cardWidget = _buildPageCard(
                context,
                index,
                page,
                isHovered: isHovered,
              );

              return LongPressDraggable<int>(
                data: index,
                feedback: Material(
                  elevation: 12,
                  borderRadius: BorderRadius.circular(14),
                  color: Colors.transparent,
                  child: SizedBox(
                    width: 105,
                    height: 145,
                    child: Opacity(opacity: 0.92, child: cardWidget),
                  ),
                ),
                childWhenDragging: Opacity(opacity: 0.25, child: cardWidget),
                child: cardWidget,
              );
            },
          );
        }

        return _buildPageCard(context, index, page);
      },
    );
  }

  Widget _buildPageCard(
    BuildContext context,
    int index,
    PageCardItem page, {
    bool isHovered = false,
  }) {
    final bool isRemove =
        page.badgeType == PageBadgeType.remove || page.isDeleted;
    final bool isExtract = page.badgeType == PageBadgeType.extract;
    final bool isSelected = page.isSelected || isRemove || isExtract;
    final primary = AppColors.primaryColor(context);
    final errorColor = AppColors.errorColor(context);
    final defaultBorder = AppColors.borderColor(context);

    Color borderColor = isHovered ? primary : defaultBorder;
    Color cardBg = AppColors.surfaceCardColor(context);

    if (isRemove) {
      borderColor = errorColor;
      cardBg = errorColor.withValues(alpha: 0.12);
    } else if (isExtract) {
      borderColor = primary;
      cardBg = primary.withValues(alpha: 0.12);
    } else if (isSelected) {
      borderColor = primary;
      cardBg = primary.withValues(alpha: 0.12);
    } else if (isHovered) {
      borderColor = primary;
      cardBg = primary.withValues(alpha: 0.12);
    }

    return InkWell(
      onTap: onPageTap != null ? () => onPageTap!(index) : null,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: borderColor,
            width: isSelected || isHovered ? 2.0 : 1.0,
          ),
          boxShadow: isSelected
              ? AppColors.primaryGlow
              : AppColors.subtleShadow,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Stack(
            children: [
              // Page content: either actual rendered thumbnail or vector wireframe preview
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(8, 26, 8, showActions ? 28 : 10),
                  child: Center(
                    child: Transform.rotate(
                      angle: (page.rotation * 3.1415926535) / 180,
                      child: page.thumbnailBytes != null
                          ? Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppColors.border),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.04),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(5),
                                child: Image.memory(
                                  page.thumbnailBytes!,
                                  fit: BoxFit.contain,
                                ),
                              ),
                            )
                          : Container(
                              decoration: BoxDecoration(
                                color: AppColors.surfaceMutedColor(context),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: defaultBorder),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    isRemove
                                        ? Icons.delete_forever_rounded
                                        : Icons.article_rounded,
                                    size: 26,
                                    color: isRemove
                                        ? errorColor
                                        : isExtract
                                        ? primary
                                        : primary,
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    width: 32,
                                    height: 3,
                                    decoration: BoxDecoration(
                                      color: AppColors.isDarkMode(context)
                                          ? AppColors.darkTextMuted
                                          : AppColors.borderStrong,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    width: 22,
                                    height: 3,
                                    decoration: BoxDecoration(
                                      color: AppColors.isDarkMode(context)
                                          ? AppColors.darkTextMuted
                                          : AppColors.borderStrong,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ),
                ),
              ),

              // Page Number Badge (Top-Left: Sequential position #1, #2, ...)
              Positioned(
                top: 6,
                left: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.isDarkMode(context)
                        ? AppColors.darkBackground.withValues(alpha: 0.85)
                        : AppColors.text,
                    borderRadius: BorderRadius.circular(6),
                    border: AppColors.isDarkMode(context)
                        ? Border.all(color: defaultBorder, width: 0.8)
                        : null,
                  ),
                  child: Text(
                    page.label ?? 'P${page.pageNumber}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),

              // Sub-label (Original page number e.g. "Orig P1" or source)
              if (page.subLabel != null)
                Positioned(
                  top: 6,
                  left: 38,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      page.subLabel!,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),

              // Duplicate Tag
              if (page.isDuplicate)
                Positioned(
                  top: 6,
                  left: page.subLabel != null ? 82 : 36,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'DUP',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),

              // Selection / Action Status Badge (Top-Right)
              Positioned(
                top: 6,
                right: 6,
                child: _buildStatusBadge(
                  page,
                  isRemove,
                  isExtract,
                  page.isSelected,
                ),
              ),

              // Rotation Tag
              if (page.rotation > 0)
                Positioned(
                  bottom: showActions ? 28 : 6,
                  right: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accentViolet,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${page.rotation}°',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),

              // Actions Row (Move, Rotate, Duplicate, Delete)
              if (showActions)
                Positioned(
                  bottom: 2,
                  left: 2,
                  right: 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.95),
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(12),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 2,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        if (onMoveLeft != null && index > 0)
                          _buildMiniIconButton(
                            icon: Icons.chevron_left_rounded,
                            color: AppColors.textSecondary,
                            onPressed: () => onMoveLeft!(index),
                            tooltip: 'Move earlier',
                          ),
                        if (onRotatePage != null)
                          _buildMiniIconButton(
                            icon: Icons.rotate_right_rounded,
                            color: AppColors.accentViolet,
                            onPressed: () => onRotatePage!(index),
                            tooltip: 'Rotate 90°',
                          ),
                        if (onDuplicatePage != null)
                          _buildMiniIconButton(
                            icon: Icons.copy_rounded,
                            color: AppColors.primary,
                            onPressed: () => onDuplicatePage!(index),
                            tooltip: 'Duplicate page',
                          ),
                        if (onDeletePage != null)
                          _buildMiniIconButton(
                            icon: isRemove
                                ? Icons.undo_rounded
                                : Icons.delete_outline_rounded,
                            color: isRemove
                                ? AppColors.success
                                : AppColors.error,
                            onPressed: () => onDeletePage!(index),
                            tooltip: isRemove ? 'Restore page' : 'Delete page',
                          ),
                        if (onMoveRight != null && index < pages.length - 1)
                          _buildMiniIconButton(
                            icon: Icons.chevron_right_rounded,
                            color: AppColors.textSecondary,
                            onPressed: () => onMoveRight!(index),
                            tooltip: 'Move later',
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusBadge(
    PageCardItem page,
    bool isRemove,
    bool isExtract,
    bool isSelected,
  ) {
    if (isRemove) {
      return Container(
        width: 20,
        height: 20,
        decoration: const BoxDecoration(
          color: AppColors.error,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
      );
    }
    if (isExtract || isSelected) {
      return Container(
        width: 20,
        height: 20,
        decoration: const BoxDecoration(
          color: AppColors.primary,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
      );
    }
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.borderStrong, width: 1.8),
      ),
    );
  }

  Widget _buildMiniIconButton({
    required IconData icon,
    required Color color,
    required VoidCallback onPressed,
    String? tooltip,
  }) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Icon(icon, size: 16, color: color),
      ),
    );
  }
}
