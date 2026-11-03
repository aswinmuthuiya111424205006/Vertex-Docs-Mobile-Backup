import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';

class VertexLogo extends StatelessWidget {
  final double size;
  final bool showText;
  final bool isDark;

  const VertexLogo({
    super.key,
    this.size = 64,
    this.showText = false,
    this.isDark = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.navyPrimary, AppColors.royalBlue],
            ),
            borderRadius: BorderRadius.circular(size * 0.28),
            boxShadow: [
              BoxShadow(
                color: AppColors.royalBlue.withValues(alpha: 0.3),
                blurRadius: size * 0.25,
                offset: Offset(0, size * 0.1),
              ),
            ],
          ),
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  Icons.description_rounded,
                  color: Colors.white.withValues(alpha: 0.9),
                  size: size * 0.52,
                ),
                Positioned(
                  bottom: size * 0.22,
                  right: size * 0.22,
                  child: Container(
                    padding: EdgeInsets.all(size * 0.04),
                    decoration: const BoxDecoration(
                      color: AppColors.royalBlue,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.shield_rounded,
                      color: Colors.white,
                      size: size * 0.24,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (showText) ...[
          SizedBox(height: size * 0.2),
          Text(
            'VERTEX DOCS',
            style: TextStyle(
              fontSize: size * 0.36,
              fontWeight: FontWeight.w800,
              letterSpacing: 2.0,
              color: isDark ? Colors.white : AppColors.navyPrimary,
            ),
          ),
          SizedBox(height: size * 0.06),
          Text(
            'Your Documents. One Secure Place.',
            style: TextStyle(
              fontSize: size * 0.18,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white70 : AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}
