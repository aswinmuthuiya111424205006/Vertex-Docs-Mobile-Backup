import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';

/// Single metric badge inside an [OperationInsightCard].
class InsightMetricItem {
  final IconData icon;
  final String label;
  final String value;
  final Color? color;

  const InsightMetricItem({
    required this.icon,
    required this.label,
    required this.value,
    this.color,
  });
}

/// Reusable Operation Insights Card summarizing document characteristics,
/// page dimensions, encryption status, and processing estimates.
class OperationInsightCard extends StatelessWidget {
  final String title;
  final List<InsightMetricItem> metrics;
  final Widget? trailing;
  final Widget? bottomContent;

  const OperationInsightCard({
    super.key,
    required this.title,
    required this.metrics,
    this.trailing,
    this.bottomContent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.lightPurple,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.analytics_outlined,
                      size: 16,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                ],
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: metrics.map((m) {
              return Expanded(
                child: Container(
                  margin: EdgeInsets.only(
                    right: m == metrics.last ? 0 : 8,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.border.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            m.icon,
                            size: 14,
                            color: m.color ?? AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              m.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        m.value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: m.color ?? AppColors.text,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          if (bottomContent != null) ...[
            const SizedBox(height: 12),
            bottomContent!,
          ],
        ],
      ),
    );
  }
}
