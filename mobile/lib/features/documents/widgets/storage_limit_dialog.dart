import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../core/utils/file_utils.dart';
import '../../subscription/screens/cloud_storage_upgrade_screen.dart';

/// Modal dialog presented when local storage reaches or approaches the 100 MB limit.
/// Fully preserves original files and existing documents with zero data loss.
class StorageLimitDialog extends StatelessWidget {
  final int currentUsageBytes;
  final int requiredBytes;
  final int quotaBytes;
  final bool isPostExecutionWarning;

  const StorageLimitDialog({
    super.key,
    required this.currentUsageBytes,
    required this.requiredBytes,
    required this.quotaBytes,
    this.isPostExecutionWarning = false,
  });

  /// Displays the storage limit alert. Returns true if user chose to proceed anyway,
  /// or false if cancelled.
  static Future<bool> show(
    BuildContext context, {
    required int currentUsageBytes,
    required int requiredBytes,
    required int quotaBytes,
    bool isPostExecutionWarning = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StorageLimitDialog(
        currentUsageBytes: currentUsageBytes,
        requiredBytes: requiredBytes,
        quotaBytes: quotaBytes,
        isPostExecutionWarning: isPostExecutionWarning,
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final currentUsageMb = (currentUsageBytes / (1024 * 1024)).toStringAsFixed(
      1,
    );
    final quotaMb = (quotaBytes / (1024 * 1024)).toStringAsFixed(0);
    final requiredFormatted = FileUtils.formatBytes(requiredBytes);
    final usagePercent = quotaBytes > 0
        ? ((currentUsageBytes / quotaBytes) * 100).clamp(0.0, 100.0)
        : 100.0;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: AppColors.surfaceColor(context),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.amber.shade100,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.warning_amber_rounded,
              color: Colors.amber.shade900,
              size: 26,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Local Storage Limit',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: JmEditorTheme.forestGreen,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isPostExecutionWarning
                ? 'Your local vault has reached $currentUsageMb MB of your $quotaMb MB allowance. All files are safely preserved.'
                : 'This operation requires ~$requiredFormatted, which would exceed your $quotaMb MB local device allowance.',
            style: const TextStyle(
              fontSize: 13,
              height: 1.4,
              color: JmEditorTheme.black,
            ),
          ),
          const SizedBox(height: 14),

          // Visual Storage Usage Bar
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: JmEditorTheme.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: JmEditorTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Used Local Storage',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: JmEditorTheme.textMuted,
                      ),
                    ),
                    Text(
                      '$currentUsageMb MB / $quotaMb MB (${usagePercent.toStringAsFixed(0)}%)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: usagePercent >= 90
                            ? AppColors.error
                            : AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: usagePercent / 100.0,
                    minHeight: 8,
                    backgroundColor: Colors.grey.shade200,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      usagePercent >= 90
                          ? AppColors.error
                          : (usagePercent >= 80
                                ? Colors.amber.shade700
                                : JmEditorTheme.emerald),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Preservation Reassurance Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: JmEditorTheme.emerald.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: JmEditorTheme.emerald.withValues(alpha: 0.3),
              ),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 16,
                  color: JmEditorTheme.emerald,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'No files deleted: Your original and existing files are completely safe.',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: JmEditorTheme.emerald,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Upgrade to Cloud Storage (5 GB)
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(context).pop(false);
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const CloudStorageUpgradeScreen(),
                  ),
                );
              },
              icon: const Icon(
                Icons.cloud_upload_rounded,
                size: 18,
                color: Colors.white,
              ),
              label: const Text(
                'Upgrade to 5 GB Cloud Vault',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: JmEditorTheme.forestGreen,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                elevation: 0,
              ),
            ),
            const SizedBox(height: 8),

            // 2. Manage / Clean Up Local Files
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).pop(false);
                Navigator.of(context).pushNamed('/documents');
              },
              icon: const Icon(
                Icons.delete_sweep_outlined,
                size: 18,
                color: JmEditorTheme.forestGreen,
              ),
              label: const Text(
                'Clean Up Local Documents',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: JmEditorTheme.forestGreen,
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: JmEditorTheme.border),
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 4),

            // 3. Cancel / Keep Safe
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text(
                'Cancel Operation',
                style: TextStyle(color: JmEditorTheme.textMuted, fontSize: 12),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
