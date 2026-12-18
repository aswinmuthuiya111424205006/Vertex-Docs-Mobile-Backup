import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../providers/document_provider.dart';

class DocumentFilterChips extends StatelessWidget {
  final DocumentFilter activeFilter;
  final int totalCount;
  final int favoriteCount;
  final int recentlyImportedCount;
  final int pdfCount;
  final int wordCount;
  final int excelCount;
  final int powerpointCount;
  final int textCount;
  final int imageCount;
  final int cloudCount;
  final int localCount;
  final bool showCloudFilter;
  final void Function(DocumentFilter) onFilterChanged;

  const DocumentFilterChips({
    super.key,
    required this.activeFilter,
    required this.totalCount,
    this.favoriteCount = 0,
    this.recentlyImportedCount = 0,
    required this.pdfCount,
    required this.wordCount,
    this.excelCount = 0,
    this.powerpointCount = 0,
    this.textCount = 0,
    this.imageCount = 0,
    this.cloudCount = 0,
    this.localCount = 0,
    this.showCloudFilter = true,
    required this.onFilterChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          _buildChip(
            context,
            label: 'All Files',
            count: totalCount,
            isSelected: activeFilter == DocumentFilter.all,
            onTap: () => onFilterChanged(DocumentFilter.all),
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            label: 'Favorites',
            count: favoriteCount,
            isSelected: activeFilter == DocumentFilter.favorites,
            badgeColor: Colors.amber.shade700,
            icon: Icons.star_rounded,
            onTap: () => onFilterChanged(DocumentFilter.favorites),
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            label: 'Recently Imported',
            count: recentlyImportedCount,
            isSelected: activeFilter == DocumentFilter.recentlyImported,
            badgeColor: AppColors.primaryColor(context),
            icon: Icons.history_rounded,
            onTap: () => onFilterChanged(DocumentFilter.recentlyImported),
          ),
          if (showCloudFilter) ...[
            const SizedBox(width: 8),
            _buildChip(
              context,
              label: 'Cloud Vault',
              count: cloudCount,
              isSelected: activeFilter == DocumentFilter.cloudOnly,
              badgeColor: AppColors.primaryColor(context),
              icon: Icons.cloud_done_rounded,
              onTap: () => onFilterChanged(DocumentFilter.cloudOnly),
            ),
          ],
          const SizedBox(width: 8),
          _buildChip(
            context,
            label: 'Local Device',
            count: localCount,
            isSelected: activeFilter == DocumentFilter.localOnly,
            badgeColor: AppColors.textSecondaryColor(context),
            icon: Icons.phone_android_rounded,
            onTap: () => onFilterChanged(DocumentFilter.localOnly),
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            label: 'PDF Documents',
            count: pdfCount,
            isSelected: activeFilter == DocumentFilter.pdf,
            badgeColor: AppColors.pdfRed,
            onTap: () => onFilterChanged(DocumentFilter.pdf),
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            label: 'Word Documents',
            count: wordCount,
            isSelected: activeFilter == DocumentFilter.word,
            badgeColor: AppColors.primaryColor(context),
            onTap: () => onFilterChanged(DocumentFilter.word),
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            label: 'Excel',
            count: excelCount,
            isSelected: activeFilter == DocumentFilter.excel,
            badgeColor: AppColors.success,
            onTap: () => onFilterChanged(DocumentFilter.excel),
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            label: 'PowerPoint',
            count: powerpointCount,
            isSelected: activeFilter == DocumentFilter.powerpoint,
            badgeColor: Colors.deepOrange,
            onTap: () => onFilterChanged(DocumentFilter.powerpoint),
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            label: 'Text & CSV',
            count: textCount,
            isSelected: activeFilter == DocumentFilter.text,
            badgeColor: AppColors.textSecondaryColor(context),
            onTap: () => onFilterChanged(DocumentFilter.text),
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            label: 'Images',
            count: imageCount,
            isSelected: activeFilter == DocumentFilter.images,
            badgeColor: Colors.teal,
            onTap: () => onFilterChanged(DocumentFilter.images),
          ),
        ],
      ),
    );
  }

  Widget _buildChip(
    BuildContext context, {
    required String label,
    required int count,
    required bool isSelected,
    required VoidCallback onTap,
    Color? badgeColor,
    IconData? icon,
  }) {
    final isDark = AppColors.isDarkMode(context);
    final primary = AppColors.primaryColor(context);
    final selectedFg = isDark ? AppColors.darkBackground : Colors.white;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.input),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? primary : AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(AppRadius.input),
          border: Border.all(
            color: isSelected ? primary : AppColors.borderColor(context),
          ),
          boxShadow: isSelected
              ? AppColors.primaryGlow
              : AppColors.subtleShadow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: isSelected
                    ? selectedFg
                    : (badgeColor ?? AppColors.textSecondaryColor(context)),
              ),
              const SizedBox(width: 6),
            ] else if (badgeColor != null) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: isSelected ? selectedFg : badgeColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? selectedFg : AppColors.textColor(context),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isSelected
                    ? (isDark
                          ? AppColors.darkBackground.withValues(alpha: 0.2)
                          : Colors.white24)
                    : (isDark
                          ? AppColors.darkSecondaryCard
                          : AppColors.lightPurple),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isSelected ? selectedFg : primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
