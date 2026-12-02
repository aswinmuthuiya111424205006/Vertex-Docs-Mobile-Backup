import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/theme/app_radius.dart';

/// Reusable subtle pulsing skeleton container.
class AppSkeletonBone extends StatefulWidget {
  final double? width;
  final double height;
  final double borderRadius;
  final EdgeInsetsGeometry? margin;

  const AppSkeletonBone({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = 8,
    this.margin,
  });

  @override
  State<AppSkeletonBone> createState() => _AppSkeletonBoneState();
}

class _AppSkeletonBoneState extends State<AppSkeletonBone>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);

    _animation = Tween<double>(
      begin: 0.35,
      end: 0.75,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        return Container(
          width: widget.width,
          height: widget.height,
          margin: widget.margin,
          decoration: BoxDecoration(
            color: AppColors.borderColor(context)
                .withValues(alpha: _animation.value),
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
        );
      },
    );
  }
}

/// Storage summary card loading skeleton.
class AppSkeletonStorageCard extends StatelessWidget {
  const AppSkeletonStorageCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppSkeletonBone(width: 36, height: 36, borderRadius: 10),
              SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSkeletonBone(width: 140, height: 16, borderRadius: 4),
                  SizedBox(height: 6),
                  AppSkeletonBone(width: 90, height: 12, borderRadius: 4),
                ],
              ),
            ],
          ),
          SizedBox(height: 20),
          AppSkeletonBone(width: 120, height: 24, borderRadius: 6),
          SizedBox(height: 12),
          AppSkeletonBone(height: 8, borderRadius: 4),
          SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AppSkeletonBone(width: 90, height: 12, borderRadius: 4),
              AppSkeletonBone(width: 110, height: 12, borderRadius: 4),
            ],
          ),
        ],
      ),
    );
  }
}

/// Document list skeleton loader for fast UX feedback.
class AppSkeletonDocumentList extends StatelessWidget {
  final int itemCount;

  const AppSkeletonDocumentList({super.key, this.itemCount = 3});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(
        itemCount,
        (index) => Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(AppRadius.cardSmall),
            border: Border.all(color: AppColors.borderColor(context)),
          ),
          child: const Row(
            children: [
              AppSkeletonBone(width: 44, height: 44, borderRadius: 10),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSkeletonBone(width: 160, height: 14, borderRadius: 4),
                    SizedBox(height: 6),
                    AppSkeletonBone(width: 100, height: 10, borderRadius: 4),
                  ],
                ),
              ),
              AppSkeletonBone(width: 28, height: 28, borderRadius: 6),
            ],
          ),
        ),
      ),
    );
  }
}

/// Entire dashboard skeleton layout.
class AppSkeletonDashboard extends StatelessWidget {
  const AppSkeletonDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      physics: const NeverScrollableScrollPhysics(),
      children: const [
        // Search bar skeleton
        AppSkeletonBone(height: 48, borderRadius: 14),
        SizedBox(height: 18),
        // Storage Card
        AppSkeletonStorageCard(),
        SizedBox(height: 18),
        // Quick Action Row
        Row(
          children: [
            Expanded(child: AppSkeletonBone(height: 80, borderRadius: 16)),
            SizedBox(width: 12),
            Expanded(child: AppSkeletonBone(height: 80, borderRadius: 16)),
          ],
        ),
        SizedBox(height: 24),
        // Section Header
        AppSkeletonBone(width: 130, height: 18, borderRadius: 4),
        SizedBox(height: 14),
        // Recent Documents
        AppSkeletonDocumentList(itemCount: 4),
      ],
    );
  }
}

/// Cloud Connection and Offline Status Indicator.
class AppCloudConnectionIndicator extends StatelessWidget {
  final bool isOffline;
  final bool isSyncing;
  final VoidCallback? onRetry;

  const AppCloudConnectionIndicator({
    super.key,
    required this.isOffline,
    this.isSyncing = false,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    if (!isOffline && !isSyncing) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isOffline
            ? AppColors.warning.withValues(alpha: 0.12)
            : AppColors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isOffline
              ? AppColors.warning.withValues(alpha: 0.3)
              : AppColors.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isOffline ? Icons.cloud_off_rounded : Icons.sync_rounded,
            size: 16,
            color: isOffline ? AppColors.warning : AppColors.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isOffline
                  ? 'Offline Mode — Local Vault is active and fully functional.'
                  : 'Syncing documents with Cloud Vault...',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isOffline ? AppColors.text : AppColors.primary,
              ),
            ),
          ),
          if (isOffline && onRetry != null)
            GestureDetector(
              onTap: onRetry,
              child: const Text(
                'Retry',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// AI Provider Availability Indicator Status.
enum AiAvailabilityStatus { ready, connecting, offline, unavailable }

class AppAiAvailabilityIndicator extends StatelessWidget {
  final AiAvailabilityStatus status;
  final String? providerName;
  final bool isDark;

  const AppAiAvailabilityIndicator({
    super.key,
    required this.status,
    this.providerName,
    this.isDark = false,
  });

  @override
  Widget build(BuildContext context) {
    Color badgeColor;
    String statusText;
    IconData icon;

    switch (status) {
      case AiAvailabilityStatus.ready:
        badgeColor = isDark ? const Color(0xFF86EFAC) : AppColors.success;
        statusText = providerName != null ? 'Ready ($providerName)' : 'Ready';
        icon = Icons.check_circle_rounded;
        break;
      case AiAvailabilityStatus.connecting:
        badgeColor = isDark ? const Color(0xFFFDE68A) : AppColors.warning;
        statusText = 'Connecting...';
        icon = Icons.sync_rounded;
        break;
      case AiAvailabilityStatus.offline:
        badgeColor = isDark ? const Color(0xFFCBD5E1) : AppColors.textSecondary;
        statusText = 'Offline';
        icon = Icons.cloud_off_rounded;
        break;
      case AiAvailabilityStatus.unavailable:
        badgeColor = isDark ? const Color(0xFFFCA5A5) : AppColors.error;
        statusText = 'Temporarily Unavailable';
        icon = Icons.info_outline_rounded;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.18)
            : badgeColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.3)
              : badgeColor.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: badgeColor),
          const SizedBox(width: 5),
          Text(
            statusText,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: badgeColor,
            ),
          ),
        ],
      ),
    );
  }
}
