import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

/// Reusable Sticky Bottom Action Bar with accessible contrast,
/// loading spinner, disabled state, and optional secondary action / summary text.
class FixedBottomActionBar extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final IconData? icon;
  final String? summaryText;
  final Widget? secondaryAction;
  final Color? buttonColor;

  const FixedBottomActionBar({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.icon,
    this.summaryText,
    this.secondaryAction,
    this.buttonColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEnabled = onPressed != null && !isLoading;

    final disabledBg = isDark
        ? AppColors.darkDisabledBackground
        : AppColors.disabledBackground;
    final disabledFg = isDark
        ? AppColors.darkDisabledForeground
        : AppColors.disabledForeground;
    final enabledFg = (isDark && buttonColor == null)
        ? AppColors.darkBackground
        : Colors.white;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        border: Border(
          top: BorderSide(color: AppColors.borderColor(context), width: 1),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  offset: const Offset(0, -4),
                  blurRadius: 16,
                ),
              ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (summaryText != null) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    summaryText!,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                ),
              ],
              Row(
                children: [
                  if (secondaryAction != null) ...[
                    secondaryAction!,
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        onPressed: isEnabled ? onPressed : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isEnabled
                              ? (buttonColor ??
                                    (isDark
                                        ? AppColors.darkPrimary
                                        : AppColors.primary))
                              : disabledBg,
                          foregroundColor: isEnabled ? enabledFg : disabledFg,
                          disabledBackgroundColor: disabledBg,
                          disabledForegroundColor: disabledFg,
                          elevation: isEnabled ? 2 : 0,
                          shadowColor: (buttonColor ?? AppColors.primary)
                              .withValues(alpha: 0.35),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: isLoading
                            ? SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    enabledFg,
                                  ),
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (icon != null) ...[
                                    Icon(icon, size: 20),
                                    const SizedBox(width: 8),
                                  ],
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
