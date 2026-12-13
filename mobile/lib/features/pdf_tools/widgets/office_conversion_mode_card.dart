import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';

/// Shared conversion mode selector for Word, Excel, and PowerPoint -> PDF tools.
/// Explicitly distinguishes consented server-side LibreOffice rendering from
/// offline text-only OpenXML extraction.
class OfficeConversionModeCard extends StatelessWidget {
  final bool useServerHighFidelity;
  final ValueChanged<bool> onChanged;
  final String serverDescription;
  final String offlineDescription;

  const OfficeConversionModeCard({
    super.key,
    required this.useServerHighFidelity,
    required this.onChanged,
    required this.serverDescription,
    required this.offlineDescription,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.cloud_done_outlined,
                size: 18,
                color: AppColors.primaryColor(context),
              ),
              const SizedBox(width: 8),
              Text(
                'Conversion Engine & Privacy',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _ModeOptionTile(
            selected: useServerHighFidelity,
            badgeText: 'Server Upload',
            title: 'High-Fidelity LibreOffice (Recommended)',
            subtitle: serverDescription,
            icon: Icons.high_quality_rounded,
            onTap: () => onChanged(true),
          ),
          const SizedBox(height: 10),
          _ModeOptionTile(
            selected: !useServerHighFidelity,
            badgeText: 'Offline',
            title: 'Offline Quick Text Export',
            subtitle: offlineDescription,
            icon: Icons.phonelink_lock_rounded,
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

class _ModeOptionTile extends StatelessWidget {
  final bool selected;
  final String badgeText;
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const _ModeOptionTile({
    required this.selected,
    required this.badgeText,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.primaryColor(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? primary.withValues(alpha: 0.1)
              : AppColors.inputFillColor(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? primary : AppColors.borderColor(context),
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 20,
              color: selected ? primary : AppColors.textSecondaryColor(context),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? primary
                                : AppColors.textColor(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Prompts the user for explicit upload consent before transmitting an Office
/// document to the Vertex Docs conversion server.
Future<bool> showOfficeUploadConsentDialog(
  BuildContext context, {
  required String fileName,
  required int fileSizeBytes,
  required String formatLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) {
      return AlertDialog(
        backgroundColor: AppColors.surfaceCardColor(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(
              Icons.privacy_tip_outlined,
              color: AppColors.primaryColor(ctx),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Upload for $formatLabel Conversion?',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textColor(ctx),
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'To render "$fileName" (${FileUtils.formatBytes(fileSizeBytes)}) with '
          'high-fidelity formatting using LibreOffice, Vertex Docs needs your '
          'permission to upload this file securely to the conversion server.\n\n'
          '• The converted PDF streams directly back to your Local Vault.\n'
          '• Temporary server files are deleted right after conversion.\n'
          '• Nothing is automatically saved to Cloud Vault.',
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: AppColors.textSecondaryColor(ctx),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: TextStyle(color: AppColors.textSecondaryColor(ctx)),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryColor(ctx),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('I Agree, Upload & Convert'),
          ),
        ],
      );
    },
  );
  return result == true;
}

/// Presents a source chooser modal allowing selection from either device storage
/// or the Vertex Docs Local Vault.
Future<void> showOfficeSourcePickerSheet(
  BuildContext context, {
  required String title,
  required VoidCallback onPickFromDevice,
  required VoidCallback onPickFromVault,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surfaceColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.textColor(ctx),
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: Icon(
                Icons.folder_open_rounded,
                color: AppColors.primaryColor(ctx),
              ),
              title: Text(
                'Browse Device Storage',
                style: TextStyle(color: AppColors.textColor(ctx)),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                onPickFromDevice();
              },
            ),
            ListTile(
              leading: Icon(
                Icons.folder_shared_rounded,
                color: AppColors.primaryColor(ctx),
              ),
              title: Text(
                'Browse Local Vault',
                style: TextStyle(color: AppColors.textColor(ctx)),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                onPickFromVault();
              },
            ),
          ],
        ),
      ),
    ),
  );
}
