import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

/// Reusable Hero onboarding card for document tools empty states.
/// Features clean icon banner, descriptive copy, benefit highlight pills,
/// and primary select action.
class DocumentPickerHeroCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String primaryButtonLabel;
  final VoidCallback onSelectPressed;
  final VoidCallback? onVaultPressed;
  final List<String> highlightPills;
  final EdgeInsetsGeometry? padding;

  const DocumentPickerHeroCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.primaryButtonLabel = 'Select PDF Document',
    required this.onSelectPressed,
    this.onVaultPressed,
    this.padding,
    this.highlightPills = const [
      '100% On-Device',
      'Zero Cloud Quota',
      'Lossless Quality',
      'Local Vault Sync',
    ],
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Center(
      child: SingleChildScrollView(
        padding:
            padding ?? const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Icon Badge
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.primary, AppColors.deepPurple],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.28),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Icon(icon, size: 42, color: Colors.white),
            ),
            const SizedBox(height: 22),

            // Title
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.textColor(context),
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),

            // Subtitle
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondaryColor(context),
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Feature Highlights Pills
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: highlightPills.map((pill) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkElevatedSurface
                        : AppColors.lightPurple,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark
                          ? AppColors.darkBorder
                          : AppColors.primary.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 13,
                        color: isDark
                            ? AppColors.darkPrimary
                            : AppColors.primary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        pill,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? const Color(0xFFD1FAE5)
                              : AppColors.deepPurple,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 28),

            // Primary Select Button
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: onSelectPressed,
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: Text(
                    primaryButtonLabel,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark
                        ? AppColors.darkPrimary
                        : AppColors.primary,
                    foregroundColor: isDark
                        ? AppColors.darkBackground
                        : Colors.white,
                    elevation: 2,
                    shadowColor: AppColors.primary.withValues(alpha: 0.35),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),

            if (onVaultPressed != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: onVaultPressed,
                icon: Icon(
                  Icons.folder_special_rounded,
                  size: 16,
                  color: isDark
                      ? AppColors.darkPrimary
                      : AppColors.accentViolet,
                ),
                label: Text(
                  'Browse Local Vault',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? AppColors.darkPrimary
                        : AppColors.deepPurple,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
