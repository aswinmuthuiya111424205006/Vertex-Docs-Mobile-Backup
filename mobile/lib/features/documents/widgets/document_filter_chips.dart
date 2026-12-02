import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../providers/document_provider.dart';

class DocumentFilterChips extends StatelessWidget {
  final DocumentFilter activeFilter;
  final int totalCount;
  final int pdfCount;
  final int wordCount;
  final int cloudCount;
  final int localCount;
  final bool showCloudFilter;
  final void Function(DocumentFilter) onFilterChanged;

  const DocumentFilterChips({
    super.key,
    required this.activeFilter,
    required this.totalCount,
    required this.pdfCount,
    required this.wordCount,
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
