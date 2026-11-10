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
              colors: [AppColors.primary, AppColors.secondary],
            ),
            borderRadius: BorderRadius.circular(size * 0.28),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.35),
                blurRadius: size * 0.3,
                offset: Offset(0, size * 0.12),
              ),
            ],
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.2),
              width: 1.5,
            ),
          ),
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  Icons.description_rounded,
                  color: Colors.white.withValues(alpha: 0.95),
                  size: size * 0.52,
                ),
                Positioned(
                  bottom: size * 0.2,
                  right: size * 0.2,
                  child: Container(
                    padding: EdgeInsets.all(size * 0.04),
                    decoration: BoxDecoration(
                      color: AppColors.text,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white,
                        width: 1.5,
                      ),
                    ),
                    child: Icon(
                      Icons.shield_rounded,
                      color: Colors.white,
                      size: size * 0.22,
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
              letterSpacing: 2.2,
              color: isDark ? Colors.white : AppColors.text,
            ),
          ),
          SizedBox(height: size * 0.06),
          Text(
            'Your Documents. One Secure Place.',
            style: TextStyle(
              fontSize: size * 0.18,
              fontWeight: FontWeight.w500,
              color: isDark ? const Color(0xFFC7CDDE) : AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}
