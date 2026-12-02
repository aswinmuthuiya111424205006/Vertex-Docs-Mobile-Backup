import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

/// Reusable Dark Navy App Bar matching the Vertex Docs design specification.
/// Features high-contrast title, custom back button, and optional actions.
class ToolAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final VoidCallback? onBackPressed;
  final Widget? leading;

  const ToolAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.onBackPressed,
    this.leading,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(subtitle != null ? 64 : kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDarkMode(context);
    return AppBar(
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.forestGreen,
      elevation: 0,
      iconTheme: const IconThemeData(color: Colors.white),
      leading:
          leading ??
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
            tooltip: 'Back',
            onPressed: onBackPressed ?? () => Navigator.of(context).maybePop(),
          ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              letterSpacing: -0.2,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: Colors.white.withValues(alpha: 0.75),
              ),
            ),
          ],
        ],
      ),
      actions: actions,
    );
  }
}
