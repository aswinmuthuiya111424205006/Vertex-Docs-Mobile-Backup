import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/theme/app_radius.dart';

/// Standardized Premium App Card for Vertex Docs Mobile.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? borderColor;
  final double? borderRadius;
  final List<BoxShadow>? boxShadow;
  final Gradient? gradient;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16.0),
    this.onTap,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius,
    this.boxShadow,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveRadius = borderRadius ?? AppRadius.card;
    final primary = AppColors.primaryColor(context);
    final decoration = BoxDecoration(
      color: gradient == null
          ? (backgroundColor ?? AppColors.surfaceCardColor(context))
          : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(effectiveRadius),
      border: Border.all(
        color: borderColor ?? AppColors.borderColor(context),
        width: 1.0,
      ),
      boxShadow: boxShadow ?? AppColors.subtleShadow,
    );

    if (onTap != null) {
      return Container(
        decoration: decoration,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(effectiveRadius),
            splashColor: primary.withValues(alpha: 0.08),
            highlightColor: primary.withValues(alpha: 0.04),
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
    }

    return Container(decoration: decoration, padding: padding, child: child);
  }
}
