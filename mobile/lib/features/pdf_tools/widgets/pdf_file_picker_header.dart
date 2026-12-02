import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';

class PdfFilePickerHeader extends StatelessWidget {
  final File file;
  final String fileName;
  final int fileSize;
  final int pageCount;
  final String sourceLabel;
  final VoidCallback onChangeFile;

  const PdfFilePickerHeader({
    super.key,
    required this.file,
    required this.fileName,
    required this.fileSize,
    required this.pageCount,
    required this.sourceLabel,
    required this.onChangeFile,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: isDark ? null : AppColors.subtleShadow,
      ),
      child: Row(
        children: [
          // PDF Icon Badge
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primary, AppColors.deepPurple],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.picture_as_pdf_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),

          // File Info
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textColor(context),
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: sourceLabel == 'Local Vault'
                            ? AppColors.success.withValues(alpha: 0.12)
                            : (isDark
                                  ? AppColors.neonGreen.withValues(alpha: 0.15)
                                  : AppColors.accentViolet.withValues(
                                      alpha: 0.12,
                                    )),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        sourceLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: sourceLabel == 'Local Vault'
                              ? (isDark
                                    ? AppColors.neonGreen
                                    : AppColors.success)
                              : (isDark
                                    ? AppColors.neonGreen
                                    : AppColors.accentViolet),
                        ),
                      ),
                    ),
                    Text(
                      '${FileUtils.formatBytes(fileSize)}  •  $pageCount ${pageCount == 1 ? "page" : "pages"}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Change File Button
          IconButton(
            onPressed: onChangeFile,
            icon: Icon(
              Icons.swap_horizontal_circle_outlined,
              color: isDark ? AppColors.neonGreen : AppColors.primary,
              size: 24,
            ),
            tooltip: 'Change Selected PDF',
          ),
        ],
      ),
    );
  }
}
