import 'package:flutter/material.dart';

import '../../../../core/theme/ai_agent_theme.dart';

/// Horizontally scrollable quick prompt suggestions for Vertex AI Agent.
class AiQuickSuggestions extends StatelessWidget {
  final VoidCallback onSummarize;
  final VoidCallback onTranslateTamil;
  final VoidCallback onExplainTopic;

  const AiQuickSuggestions({
    super.key,
    required this.onSummarize,
    required this.onTranslateTamil,
    required this.onExplainTopic,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          _SuggestionChip(
            icon: Icons.summarize_rounded,
            label: 'Summarize this PDF',
            onTap: onSummarize,
          ),
          const SizedBox(width: 8),
          _SuggestionChip(
            icon: Icons.translate_rounded,
            label: 'Translate to Tamil',
            onTap: onTranslateTamil,
          ),
          const SizedBox(width: 8),
          _SuggestionChip(
            icon: Icons.psychology_rounded,
            label: 'Explain this topic',
            onTap: onExplainTopic,
          ),
        ],
      ),
    );
  }
}

class _SuggestionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SuggestionChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: AiAgentTheme.cardSurface(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AiAgentTheme.border(context)),
          boxShadow: AiAgentTheme.softShadow(context),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: AiAgentTheme.primaryGreen),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AiAgentTheme.primaryText(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
