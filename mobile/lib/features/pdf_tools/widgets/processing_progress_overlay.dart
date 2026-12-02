import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

/// Reusable modal progress overlay shown during intensive on-device operations.
/// Displays animated spinner, step description, linear progress, and cancel option.
class ProcessingProgressOverlay extends StatelessWidget {
  final String title;
  final String currentStep;
  final double progress; // 0.0 to 1.0
  final VoidCallback? onCancel;
  final String cancelLabel;

  const ProcessingProgressOverlay({
    super.key,
    required this.title,
    required this.currentStep,
    required this.progress,
    this.onCancel,
    this.cancelLabel = 'Cancel Operation',
  });

  @override
  Widget build(BuildContext context) {
    final clampedProgress = progress.clamp(0.0, 1.0);

    return Container(
      color: Colors.black.withValues(alpha: 0.55),
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 32),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.borderColor(context)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 44,
                height: 44,
                child: CircularProgressIndicator(
                  strokeWidth: 3.5,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    AppColors.primaryColor(context),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textColor(context),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                currentStep.isNotEmpty ? currentStep : 'Processing document...',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondaryColor(context),
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 18),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: clampedProgress,
                  minHeight: 6,
                  backgroundColor: AppColors.surfaceMutedColor(context),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    AppColors.primaryColor(context),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '${(clampedProgress * 100).toInt()}%',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryColor(context),
                  ),
                ),
              ),
              if (onCancel != null) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: onCancel,
                  icon: const Icon(
                    Icons.cancel_outlined,
                    size: 16,
                    color: AppColors.error,
                  ),
                  label: Text(
                    cancelLabel,
                    style: const TextStyle(
                      color: AppColors.error,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
