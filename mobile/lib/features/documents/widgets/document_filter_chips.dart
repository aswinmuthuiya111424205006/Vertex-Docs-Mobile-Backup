import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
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
            label: 'All Files',
            count: totalCount,
            isSelected: activeFilter == DocumentFilter.all,
            onTap: () => onFilterChanged(DocumentFilter.all),
          ),
          if (showCloudFilter) ...[
            const SizedBox(width: 8),
            _buildChip(
              label: 'Cloud Vault',
              count: cloudCount,
              isSelected: activeFilter == DocumentFilter.cloudOnly,
              badgeColor: AppColors.royalBlue,
              icon: Icons.cloud_done_rounded,
              onTap: () => onFilterChanged(DocumentFilter.cloudOnly),
            ),
          ],
          const SizedBox(width: 8),
          _buildChip(
            label: 'Local Device',
            count: localCount,
            isSelected: activeFilter == DocumentFilter.localOnly,
            badgeColor: AppColors.textSecondary,
            icon: Icons.phone_android_rounded,
            onTap: () => onFilterChanged(DocumentFilter.localOnly),
          ),
          const SizedBox(width: 8),
          _buildChip(
            label: 'PDF Documents',
            count: pdfCount,
            isSelected: activeFilter == DocumentFilter.pdf,
            badgeColor: AppColors.pdfRed,
            onTap: () => onFilterChanged(DocumentFilter.pdf),
          ),
          const SizedBox(width: 8),
          _buildChip(
            label: 'Word Documents',
            count: wordCount,
            isSelected: activeFilter == DocumentFilter.word,
            badgeColor: AppColors.wordBlue,
            onTap: () => onFilterChanged(DocumentFilter.word),
          ),
        ],
      ),
    );
  }

  Widget _buildChip({
    required String label,
    required int count,
    required bool isSelected,
    required VoidCallback onTap,
    Color? badgeColor,
    IconData? icon,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.navyPrimary : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.navyPrimary : AppColors.border,
          ),
          boxShadow: isSelected
              ? const [
                  BoxShadow(
                    color: Color(0x20081B3A),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ]
              : const [
                  BoxShadow(
                    color: Color(0x04081B3A),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: isSelected
                    ? Colors.white
                    : (badgeColor ?? AppColors.textSecondary),
              ),
              const SizedBox(width: 6),
            ] else if (badgeColor != null) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: isSelected ? Colors.white : badgeColor,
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
                color: isSelected ? Colors.white : AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isSelected ? Colors.white24 : AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isSelected ? Colors.white : AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
