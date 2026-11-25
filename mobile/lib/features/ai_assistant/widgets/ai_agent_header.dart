import 'package:flutter/material.dart';

import 'package:vertexdoxs/core/theme/ai_agent_theme.dart';
import 'package:vertexdoxs/features/notifications/widgets/notifications_sheet.dart';

/// Clean header for JM Vertex Docs AI Agent Home Screen matching Phone 1.
class AiAgentHeader extends StatelessWidget {
  final VoidCallback? onBack;
  final VoidCallback? onHelp;
  final VoidCallback? onMenu;

  const AiAgentHeader({
    super.key,
    this.onBack,
    this.onHelp,
    this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(
        children: [
          // Hamburger Menu on the Left
          IconButton(
            tooltip: 'Menu',
            onPressed: onMenu ?? onHelp ?? onBack,
            icon: Icon(
              Icons.menu_rounded,
              size: 24,
              color: AiAgentTheme.primaryText(context),
            ),
          ),

          const SizedBox(width: 4),

          // JM Vertex Docs Logo Emblem
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              gradient: AiAgentTheme.glowGradient,
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: AiAgentTheme.primaryGreen.withValues(alpha: 0.35),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const Icon(
              Icons.auto_awesome,
              size: 16,
              color: Colors.white,
            ),
          ),

          const SizedBox(width: 10),

          // Title: "Vertex Docs AI" with JM badge
          Expanded(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'Vertex Docs AI',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AiAgentTheme.primaryText(context),
                      letterSpacing: -0.4,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: AiAgentTheme.lightGreen,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: AiAgentTheme.primaryGreen.withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Text(
                    'AI AGENT',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: AiAgentTheme.deepGreen,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Notification Icon on the Right
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => NotificationsSheet.show(context),
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  Icons.notifications_outlined,
                  size: 24,
                  color: AiAgentTheme.primaryText(context),
                ),
                Positioned(
                  top: -1,
                  right: -1,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AiAgentTheme.neonGreen,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
