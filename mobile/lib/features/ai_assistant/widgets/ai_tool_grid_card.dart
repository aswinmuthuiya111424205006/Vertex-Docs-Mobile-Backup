import 'package:flutter/material.dart';

import '../../../../core/theme/ai_agent_theme.dart';

/// Compact, consistent tool card for the 3-column AI Document Tools grid.
class AiToolGridCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final Color? accentColor;

  const AiToolGridCard({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = accentColor ?? AiAgentTheme.primaryGreenColor(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            color: AiAgentTheme.cardSurface(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AiAgentTheme.border(context),
              width: 1.0,
            ),
            boxShadow: AiAgentTheme.softShadow(context),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Circular or Rounded-Square Green Icon Container
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: effectiveColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: effectiveColor.withValues(alpha: 0.25),
                    width: 1.0,
                  ),
                ),
                child: Center(
                  child: Icon(
                    icon,
                    color: effectiveColor,
                    size: 20,
                  ),
                ),
              ),

              const SizedBox(height: 6),

              // Clear Title
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AiAgentTheme.primaryText(context),
                  letterSpacing: -0.2,
                  height: 1.15,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
