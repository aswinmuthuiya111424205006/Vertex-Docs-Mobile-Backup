import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/search/unified_search_service.dart';
import '../models/pdf_tool_registry.dart';
import '../services/smart_tool_search_engine.dart';

/// Builds highlighted [TextSpan] list marking all case-insensitive occurrences of [terms].
List<TextSpan> buildHighlightedTextSpans({
  required String text,
  required List<String> terms,
  required TextStyle baseStyle,
  required TextStyle highlightStyle,
}) {
  return UnifiedSearchService.buildHighlightedTextSpans(
    text: text,
    terms: terms,
    baseStyle: baseStyle,
    highlightStyle: highlightStyle,
  );
}

/// Suggestions panel shown when the search bar is focused with an empty query.
class SmartSearchSuggestionsPanel extends StatelessWidget {
  final List<String> recentSearches;
  final bool historyEnabled;
  final ValueChanged<String> onSelectSearch;
  final ValueChanged<String> onRemoveSearch;
  final VoidCallback onClearHistory;
  final ValueChanged<bool> onToggleHistoryPrivacy;
  final List<({String title, IconData icon, Color color, VoidCallback onTap})>
  recentTools;
  final List<({String title, IconData icon, Color color, VoidCallback onTap})>
  popularTools;
  final ValueChanged<PdfToolCategory> onSelectCategory;

  const SmartSearchSuggestionsPanel({
    super.key,
    required this.recentSearches,
    required this.historyEnabled,
    required this.onSelectSearch,
    required this.onRemoveSearch,
    required this.onClearHistory,
    required this.onToggleHistoryPrivacy,
    required this.recentTools,
    required this.popularTools,
    required this.onSelectCategory,
  });

  static const _suggestedCategories = [
    (
      label: 'Organize PDF',
      cat: PdfToolCategory.organize,
      icon: Icons.folder_open_rounded,
    ),
    (
      label: 'Optimize PDF',
      cat: PdfToolCategory.optimize,
      icon: Icons.speed_rounded,
    ),
    (
      label: 'Convert',
      cat: PdfToolCategory.convert,
      icon: Icons.transform_rounded,
    ),
    (
      label: 'Edit PDF',
      cat: PdfToolCategory.edit,
      icon: Icons.edit_note_rounded,
    ),
    (
      label: 'Security',
      cat: PdfToolCategory.security,
      icon: Icons.security_rounded,
    ),
    (label: 'AI Tools', cat: PdfToolCategory.aiTools, icon: Icons.auto_awesome),
  ];

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.primaryColor(context);

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.isDarkMode(context)
            ? null
            : AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.history_rounded, size: 16, color: primary),
              const SizedBox(width: 6),
              Text(
                'Recent Searches',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              if (recentSearches.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onClearHistory,
                  child: const Text(
                    'Clear History',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
              const SizedBox(width: 4),
              InkWell(
                onTap: () => onToggleHistoryPrivacy(!historyEnabled),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        historyEnabled
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 13,
                        color: AppColors.textSecondaryColor(context),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        historyEnabled ? 'History On' : 'History Paused',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (!historyEnabled)
            Text(
              'Search history is paused for privacy.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            )
          else if (recentSearches.isEmpty)
            Text(
              'Try "combine pdf", "reduce size", "pdf to word", or "sign".',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: recentSearches.map((q) {
                return InputChip(
                  label: Text(q, style: const TextStyle(fontSize: 12)),
                  avatar: Icon(Icons.search_rounded, size: 14, color: primary),
                  onPressed: () => onSelectSearch(q),
                  onDeleted: () => onRemoveSearch(q),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                );
              }).toList(),
            ),

          if (popularTools.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Icons.trending_up_rounded, size: 16, color: primary),
                const SizedBox(width: 6),
                Text(
                  'Popular Tools',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textColor(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: popularTools.map((t) {
                return ActionChip(
                  avatar: Icon(t.icon, size: 15, color: t.color),
                  label: Text(
                    t.title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: t.onTap,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                );
              }).toList(),
            ),
          ],

          if (recentTools.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Icons.access_time_rounded, size: 16, color: primary),
                const SizedBox(width: 6),
                Text(
                  'Recently Used',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textColor(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: recentTools.take(5).map((t) {
                return ActionChip(
                  avatar: Icon(t.icon, size: 15, color: t.color),
                  label: Text(t.title, style: const TextStyle(fontSize: 12)),
                  onPressed: t.onTap,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                );
              }).toList(),
            ),
          ],

          const SizedBox(height: 14),
          Row(
            children: [
              Icon(Icons.category_outlined, size: 16, color: primary),
              const SizedBox(width: 6),
              Text(
                'Suggested Categories',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _suggestedCategories.map((c) {
              return ActionChip(
                avatar: Icon(c.icon, size: 14, color: primary),
                label: Text(c.label, style: const TextStyle(fontSize: 11.5)),
                onPressed: () => onSelectCategory(c.cat),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

/// Compact mobile-optimized search result card showing icon, highlighted title/description,
/// category, LOCAL/ONLINE badge, match badge, favorite toggle, and Open Tool action.
class SmartSearchResultCard extends StatelessWidget {
  final String title;
  final String description;
  final String categoryName;
  final IconData icon;
  final Color accentColor;
  final bool isOnline;
  final bool isFavorite;
  final ToolMatchReason matchReason;
  final List<String> highlightTerms;
  final VoidCallback onOpenTool;
  final VoidCallback onToggleFavorite;

  const SmartSearchResultCard({
    super.key,
    required this.title,
    required this.description,
    required this.categoryName,
    required this.icon,
    required this.accentColor,
    required this.isOnline,
    required this.isFavorite,
    required this.matchReason,
    required this.highlightTerms,
    required this.onOpenTool,
    required this.onToggleFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.primaryColor(context);
    final isDark = AppColors.isDarkMode(context);

    final titleStyle = TextStyle(
      fontSize: 14.5,
      fontWeight: FontWeight.w800,
      color: AppColors.textColor(context),
    );
    final descStyle = TextStyle(
      fontSize: 12,
      color: AppColors.textSecondaryColor(context),
      height: 1.3,
    );
    final highlightTitleStyle = titleStyle.copyWith(
      color: primary,
      backgroundColor: primary.withValues(alpha: isDark ? 0.22 : 0.14),
    );
    final highlightDescStyle = descStyle.copyWith(
      fontWeight: FontWeight.w700,
      color: primary,
      backgroundColor: primary.withValues(alpha: isDark ? 0.18 : 0.11),
    );

    final badgeColor = isOnline ? const Color(0xFF0284C7) : primary;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: AppColors.surfaceCardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      child: InkWell(
        onTap: onOpenTool,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accentColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: buildHighlightedTextSpans(
                                text: title,
                                terms: highlightTerms,
                                baseStyle: titleStyle,
                                highlightStyle: highlightTitleStyle,
                              ),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isOnline ? 'ONLINE' : 'LOCAL',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: badgeColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Text(
                          categoryName,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: primary,
                          ),
                        ),
                        if (matchReason == ToolMatchReason.synonym ||
                            matchReason == ToolMatchReason.fuzzy) ...[
                          const SizedBox(width: 6),
                          Text(
                            '• ${matchReason.label}',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        children: buildHighlightedTextSpans(
                          text: description,
                          terms: highlightTerms,
                          baseStyle: descStyle,
                          highlightStyle: highlightDescStyle,
                        ),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          'Open Tool',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: accentColor,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 13,
                          color: accentColor,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: isFavorite
                    ? 'Remove from favorites'
                    : 'Add to favorites',
                icon: Icon(
                  isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 20,
                  color: isFavorite
                      ? AppColors.warning
                      : AppColors.textMutedColor(context),
                ),
                onPressed: onToggleFavorite,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
