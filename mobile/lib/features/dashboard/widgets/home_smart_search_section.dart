import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/search/unified_search_service.dart';
import '../../../core/theme/app_radius.dart';
import '../../../shared/widgets/smart_share_export_sheet.dart';
import '../../documents/models/document_model.dart';
import '../../documents/models/document_search_models.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/providers/document_search_provider.dart';
import '../../documents/widgets/document_detail_sheet.dart';
import '../../documents/widgets/document_filter_sheet.dart';

/// Unified Smart Search section displayed on the Home Dashboard (`DashboardScreen`)
/// powered by [DocumentSearchProvider] + [UnifiedSearchService].
class HomeSmartSearchSection extends StatefulWidget {
  final DocumentSearchProvider searchProvider;
  final VoidCallback? onOpenAllDocuments;

  const HomeSmartSearchSection({
    super.key,
    required this.searchProvider,
    this.onOpenAllDocuments,
  });

  @override
  State<HomeSmartSearchSection> createState() => _HomeSmartSearchSectionState();
}

class _HomeSmartSearchSectionState extends State<HomeSmartSearchSection> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _hasFocus = false;

  static const _nlExamples = [
    'Show all PDFs',
    'Find Word documents',
    'Recently opened files',
    'Show my cloud documents',
    'Find files modified today',
    'Find large files',
  ];

  @override
  void initState() {
    super.initState();
    _hasFocus = _focusNode.hasFocus;
    _focusNode.addListener(_onFocusChange);
    _controller.text = widget.searchProvider.query;
  }

  @override
  void didUpdateWidget(covariant HomeSmartSearchSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchProvider != widget.searchProvider &&
        _controller.text != widget.searchProvider.query) {
      _controller.text = widget.searchProvider.query;
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!mounted) return;
    setState(() => _hasFocus = _focusNode.hasFocus);
    widget.searchProvider.setSearchFocused(_focusNode.hasFocus);
  }

  void _applyQuickQuery(String value) {
    _controller.text = value;
    _controller.selection = TextSelection.collapsed(offset: value.length);
    widget.searchProvider.submitQuery(value);
  }

  void _clearAll({bool clearFilters = true}) {
    _controller.clear();
    _focusNode.unfocus();
    widget.searchProvider.clearSearch(clearFilters: clearFilters);
  }

  Future<void> _openFilterSheet(bool showCloudFilter) async {
    _focusNode.unfocus();
    final updated = await DocumentFilterSheet.show(
      context,
      initialState: widget.searchProvider.filterState,
      showCloudFilter: showCloudFilter,
    );
    if (updated != null && mounted) {
      widget.searchProvider.applyFilterState(updated);
    }
  }

  Future<void> _handleAction(
    String action,
    DocumentModel doc,
    DocumentProvider docProvider,
  ) async {
    switch (action) {
      case 'open':
        await UniversalDocumentOpener.openDocument(context, doc);
        break;
      case 'rename':
        await _showRenameDialog(doc, docProvider);
        break;
      case 'share':
        await SmartShareExportSheet.show(
          context,
          file: doc.storagePath != null ? File(doc.storagePath!) : null,
          document: doc,
          title: doc.title,
        );
        break;
      case 'move':
        await _showMoveFolderDialog(doc, docProvider);
        break;
      case 'delete':
        await _showDeleteDialog(doc, docProvider);
        break;
      case 'details':
        if (!mounted) return;
        await showModalBottomSheet(
          context: context,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppRadius.bottomSheet),
            ),
          ),
          builder: (_) => DocumentDetailSheet(document: doc),
        );
        break;
    }
  }

  Future<void> _showRenameDialog(
    DocumentModel doc,
    DocumentProvider docProvider,
  ) async {
    final ctrl = TextEditingController(text: doc.title);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Rename Document'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'New Document Title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != null && saved.isNotEmpty) {
      final ok = await docProvider.renameDocument(doc.id, saved);
      if (ok) {
        final updated = docProvider.documents.firstWhere(
          (d) => d.id == doc.id,
          orElse: () => doc.copyWith(title: saved, updatedAt: DateTime.now()),
        );
        widget.searchProvider.onDocumentRenamed(updated);
      }
    }
  }

  Future<void> _showMoveFolderDialog(
    DocumentModel doc,
    DocumentProvider docProvider,
  ) async {
    const folders = ['General', 'Invoices', 'Contracts', 'Personal', 'Work'];
    var selected = doc.folder ?? 'General';
    final confirmed = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Move to Folder'),
        content: StatefulBuilder(
          builder: (context, setDlg) => RadioGroup<String>(
            groupValue: selected,
            onChanged: (v) {
              if (v != null) setDlg(() => selected = v);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: folders
                  .map((f) => RadioListTile<String>(title: Text(f), value: f))
                  .toList(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(selected),
            child: const Text('Move'),
          ),
        ],
      ),
    );
    if (confirmed != null) {
      await docProvider.updateDocumentFolder(doc.id, confirmed);
      final updated = docProvider.documents.firstWhere(
        (d) => d.id == doc.id,
        orElse: () => doc.copyWith(folder: confirmed),
      );
      widget.searchProvider.upsertDocument(updated);
    }
  }

  Future<void> _showDeleteDialog(
    DocumentModel doc,
    DocumentProvider docProvider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Document?'),
        content: Text(
          'Delete "${doc.title}" from storage? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await docProvider.deleteEverywhere(doc.id);
      widget.searchProvider.onDocumentDeleted(doc.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.primaryColor(context);
    final isDark = AppColors.isDarkMode(context);
    final docProvider = context.watch<DocumentProvider>();
    final search = widget.searchProvider;

    return ListenableBuilder(
      listenable: search,
      builder: (context, _) {
        final isActive = search.isSearchActive;
        final showSuggestions = _hasFocus && !isActive;
        final execution = isActive ? search.executeSearch() : null;
        final filterCount = search.activeFilterCount;
        final hasText = _controller.text.isNotEmpty;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Upgraded Material 3 Animated Search Bar
            AnimatedContainer(
              key: const ValueKey('home_smart_search_bar'),
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _hasFocus ? primary : AppColors.borderColor(context),
                  width: _hasFocus ? 1.8 : 1.0,
                ),
                boxShadow: isDark
                    ? null
                    : (_hasFocus
                          ? [
                              BoxShadow(
                                color: primary.withValues(alpha: 0.14),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : AppColors.subtleShadow),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Icon(
                    Icons.search_rounded,
                    color: _hasFocus
                        ? primary
                        : AppColors.textSecondaryColor(context),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('home_smart_search_input'),
                      controller: _controller,
                      focusNode: _focusNode,
                      textInputAction: TextInputAction.search,
                      onChanged: (val) {
                        setState(() {});
                        search.setQueryDebounced(val);
                      },
                      onSubmitted: (val) => search.submitQuery(val),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textColor(context),
                      ),
                      decoration: InputDecoration(
                        hintText: context.l10n.searchPlaceholder,
                        hintStyle: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                          color: AppColors.textSecondaryColor(context),
                        ),
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                      ),
                    ),
                  ),
                  if (hasText || isActive)
                    IconButton(
                      key: const ValueKey('home_smart_search_clear_btn'),
                      tooltip: 'Clear search',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppColors.textSecondaryColor(context),
                      ),
                      onPressed: () => _clearAll(clearFilters: true),
                    ),
                  const SizedBox(width: 4),
                  Container(
                    height: 24,
                    width: 1,
                    color: AppColors.borderColor(context),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    key: const ValueKey('home_smart_search_filter_btn'),
                    onTap: () => _openFilterSheet(docProvider.hasCloudAccess),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: filterCount > 0
                            ? primary
                            : (isDark
                                  ? AppColors.darkElevatedSurface
                                  : AppColors.lightPurple),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 17,
                            color: filterCount > 0 ? Colors.white : primary,
                          ),
                          if (filterCount > 0) ...[
                            const SizedBox(width: 4),
                            Text(
                              '$filterCount',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 2. Smooth Suggestions Panel when focused with empty query
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: showSuggestions
                  ? _buildSuggestionsPanel(context, search, docProvider)
                  : const SizedBox.shrink(),
            ),

            // 3. Active Search Results & NLP Filter Summary
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: isActive && execution != null
                  ? _buildSearchResultsSection(
                      context,
                      search,
                      docProvider,
                      execution,
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSuggestionsPanel(
    BuildContext context,
    DocumentSearchProvider search,
    DocumentProvider docProvider,
  ) {
    final primary = AppColors.primaryColor(context);

    return Container(
      key: const ValueKey('home_search_suggestions_panel'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.history_rounded, size: 16, color: primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Recent Searches',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
              if (search.recentSearches.isNotEmpty)
                TextButton(
                  onPressed: search.clearRecentSearches,
                  style: TextButton.styleFrom(
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Clear', style: TextStyle(fontSize: 11)),
                ),
              InkWell(
                onTap: () => search.setHistoryEnabled(!search.isHistoryEnabled),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        search.isHistoryEnabled
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 13,
                        color: AppColors.textSecondaryColor(context),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        search.isHistoryEnabled
                            ? 'History On'
                            : 'History Paused',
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
          if (!search.isHistoryEnabled)
            Text(
              'Document search history is paused for privacy.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            )
          else if (search.recentSearches.isEmpty)
            Text(
              'Try natural search like "Show all PDFs" or "Find files modified today".',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: search.recentSearches.map((q) {
                return InputChip(
                  label: Text(q, style: const TextStyle(fontSize: 12)),
                  avatar: Icon(Icons.search_rounded, size: 14, color: primary),
                  onPressed: () => _applyQuickQuery(q),
                  onDeleted: () => search.removeRecentSearch(q),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                );
              }).toList(),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.auto_awesome_outlined, size: 16, color: primary),
              const SizedBox(width: 6),
              Text(
                'Smart Suggestions',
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
            children: _nlExamples.map((q) {
              return ActionChip(
                label: Text(
                  q,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: () => _applyQuickQuery(q),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children:
                [
                  DocumentSearchFilter.pdf,
                  DocumentSearchFilter.word,
                  DocumentSearchFilter.drafts,
                  DocumentSearchFilter.localVault,
                  if (docProvider.hasCloudAccess)
                    DocumentSearchFilter.cloudVault,
                  DocumentSearchFilter.favorites,
                ].map((f) {
                  return ActionChip(
                    avatar: Icon(
                      Icons.filter_alt_outlined,
                      size: 14,
                      color: primary,
                    ),
                    label: Text(
                      f.label,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () {
                      _focusNode.unfocus();
                      search.toggleQuickFilter(f);
                    },
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  );
                }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResultsSection(
    BuildContext context,
    DocumentSearchProvider search,
    DocumentProvider docProvider,
    DocumentSearchExecution execution,
  ) {
    final primary = AppColors.primaryColor(context);
    final interpreted = execution.parsedQuery.interpretedLabels;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Filter / NL Interpretation Strip
          if (search.activeFilterCount > 0 || interpreted.isNotEmpty) ...[
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final f in search.filterState.activeCategoryFilters)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InputChip(
                        label: Text(
                          f.label,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        onDeleted: () => search.toggleQuickFilter(f),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  for (final tag in interpreted)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Chip(
                        avatar: Icon(
                          Icons.psychology_alt_rounded,
                          size: 14,
                          color: primary,
                        ),
                        label: Text(
                          'Smart: $tag',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: primary,
                          ),
                        ),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  TextButton(
                    onPressed: () => search.resetFilters(),
                    child: const Text(
                      'Reset',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],

          // Header + Cloud Search Metadata Trigger
          Row(
            children: [
              Expanded(
                child: Text(
                  '${execution.totalCount} document${execution.totalCount == 1 ? '' : 's'} (${execution.elapsedMs} ms)',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
              if (docProvider.hasCloudAccess)
                TextButton.icon(
                  onPressed: search.isCloudSearching
                      ? null
                      : () => search.searchCloudMetadata(hasCloudAccess: true),
                  icon: search.isCloudSearching
                      ? const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.cloud_sync_rounded,
                          size: 15,
                          color: primary,
                        ),
                  label: Text(
                    'Sync Cloud Search',
                    style: TextStyle(fontSize: 11.5, color: primary),
                  ),
                ),
            ],
          ),
          if (search.cloudSearchError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                search.cloudSearchError!,
                style: const TextStyle(fontSize: 11.5, color: AppColors.error),
              ),
            ),

          const SizedBox(height: 6),
          if (execution.pagedResults.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.search_off_rounded,
                    size: 36,
                    color: AppColors.textSecondaryColor(context),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No matching documents found.',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  if (execution.didYouMean != null) ...[
                    const SizedBox(height: 8),
                    ActionChip(
                      avatar: Icon(
                        Icons.spellcheck_rounded,
                        size: 16,
                        color: primary,
                      ),
                      label: Text('Did you mean "${execution.didYouMean}"?'),
                      onPressed: () => _applyQuickQuery(execution.didYouMean!),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (search.activeFilterCount > 0)
                        OutlinedButton(
                          onPressed: search.resetFilters,
                          child: const Text('Reset Filters'),
                        ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _clearAll(clearFilters: true),
                        child: const Text('Clear Search'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else ...[
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: execution.pagedResults.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final res = execution.pagedResults[i];
                final doc = res.item;
                final isFav = docProvider.isFavorite(doc.id);
                return DocumentSearchResultCard(
                  document: doc,
                  matchReason: res.matchReason,
                  matchedTerms: res.matchedTerms,
                  isFavorite: isFav,
                  isContentIndexed: search.isDocumentContentIndexed(doc),
                  onTap: () => UniversalDocumentOpener.openDocument(ctx, doc),
                  onToggleFavorite: () async {
                    await docProvider.toggleFavorite(doc.id);
                    search.syncDocuments(
                      docProvider.documents,
                      userId: docProvider.currentUserId,
                      favoriteIds: docProvider.favoriteDocumentIds,
                      recentlyOpenedIds: docProvider.recentlyOpenedDocumentIds,
                    );
                  },
                  onActionSelected: (action) =>
                      _handleAction(action, doc, docProvider),
                );
              },
            ),
            if (execution.hasMore)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton.icon(
                  key: const ValueKey('home_search_load_more_btn'),
                  onPressed: search.loadMore,
                  icon: const Icon(Icons.expand_more_rounded),
                  label: Text(
                    'Load More (${execution.totalCount - execution.pagedResults.length} remaining)',
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Compact mobile result card displaying file type, highlighted filename/title,
/// size, modified date, storage location, sync status, favorite toggle, and
/// complete document actions (`Open`, `Rename`, `Share`, `Move`, `Delete`, `Details`).
class DocumentSearchResultCard extends StatelessWidget {
  final DocumentModel document;
  final UnifiedMatchReason matchReason;
  final List<String> matchedTerms;
  final bool isFavorite;
  final bool isContentIndexed;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final ValueChanged<String> onActionSelected;

  const DocumentSearchResultCard({
    super.key,
    required this.document,
    required this.matchReason,
    required this.matchedTerms,
    required this.isFavorite,
    required this.isContentIndexed,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onActionSelected,
  });

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.primaryColor(context);
    final isDark = AppColors.isDarkMode(context);

    final (IconData icon, Color color, String extLabel) = _styleForDoc(
      document,
    );
    final locationLabel =
        document.isCloudAvailable && document.isLocallyAvailable
        ? 'Local & Cloud'
        : (document.isCloudAvailable ? 'Cloud Vault' : 'Local Vault');

    final baseTitleStyle = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      color: AppColors.textColor(context),
    );
    final highlightTitleStyle = baseTitleStyle.copyWith(
      color: primary,
      backgroundColor: primary.withValues(alpha: 0.14),
      fontWeight: FontWeight.w800,
    );

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.borderColor(context)),
          boxShadow: isDark ? null : AppColors.subtleShadow,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: color, size: 20),
                  Text(
                    extLabel,
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w900,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children: UnifiedSearchService.buildHighlightedTextSpans(
                        text: document.title,
                        terms: matchedTerms,
                        baseStyle: baseTitleStyle,
                        highlightStyle: highlightTitleStyle,
                      ),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (document.fileName != document.title) ...[
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children:
                            UnifiedSearchService.buildHighlightedTextSpans(
                              text: document.fileName,
                              terms: matchedTerms,
                              baseStyle: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textSecondaryColor(context),
                              ),
                              highlightStyle: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: primary,
                              ),
                            ),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${document.formattedSize} • ${document.formattedDate}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: document.syncStatus.backgroundColor,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          '$locationLabel • ${document.syncStatus.label}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: document.syncStatus.color,
                          ),
                        ),
                      ),
                      if (matchReason == UnifiedMatchReason.indexedContent ||
                          matchReason == UnifiedMatchReason.fuzzy)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            matchReason.label,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: primary,
                            ),
                          ),
                        ),
                      if (document.isLocalDraft)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.lightPurple,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            'Draft',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(
                isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
                size: 20,
                color: isFavorite
                    ? AppColors.warning
                    : AppColors.textSecondaryColor(context),
              ),
              tooltip: isFavorite ? 'Remove favorite' : 'Favorite',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              onPressed: onToggleFavorite,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              tooltip: 'More actions',
              onSelected: onActionSelected,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'open', child: Text('Open')),
                PopupMenuItem(value: 'rename', child: Text('Rename')),
                PopupMenuItem(value: 'share', child: Text('Share')),
                PopupMenuItem(value: 'move', child: Text('Move')),
                PopupMenuItem(value: 'details', child: Text('View details')),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    'Delete',
                    style: TextStyle(color: AppColors.error),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static (IconData, Color, String) _styleForDoc(DocumentModel doc) {
    if (doc.isPdf)
      return (Icons.picture_as_pdf_rounded, AppColors.pdfRed, 'PDF');
    if (doc.isWord)
      return (Icons.description_rounded, AppColors.wordBlue, 'DOCX');
    if (doc.isExcel)
      return (Icons.table_chart_rounded, AppColors.success, 'XLSX');
    if (doc.isPowerPoint)
      return (Icons.slideshow_rounded, Colors.deepOrange, 'PPTX');
    if (doc.isImage) return (Icons.image_rounded, Colors.teal, 'IMG');
    if (doc.isText) return (Icons.text_snippet_rounded, Colors.blueGrey, 'TXT');
    return (Icons.insert_drive_file_rounded, AppColors.primary, 'DOC');
  }
}
