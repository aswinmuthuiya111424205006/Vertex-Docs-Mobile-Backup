import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/models/external_pdf_file.dart';
import '../../../core/services/document_share_service.dart';
import '../../../core/services/external_document_import_service.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../core/utils/file_utils.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_search_bar.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/smart_share_export_sheet.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/document_model.dart';
import '../providers/document_provider.dart';
import '../providers/document_search_provider.dart';
import '../widgets/cloud_migration_sheet.dart';
import '../widgets/document_card.dart';
import '../widgets/document_filter_chips.dart';
import '../widgets/document_filter_sheet.dart';
import '../../subscription/screens/cloud_storage_upgrade_screen.dart';

class DocumentsScreen extends StatefulWidget {
  final DocumentFilter? initialFilter;

  const DocumentsScreen({super.key, this.initialFilter});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  final _searchController = TextEditingController();
  DocumentSearchProvider? _fallbackSearchProvider;
  bool _isSelectionMode = false;
  final Set<String> _selectedDocIds = {};

  DocumentSearchProvider _resolveSearchProvider(BuildContext context) {
    try {
      return Provider.of<DocumentSearchProvider>(context, listen: false);
    } catch (_) {
      return _fallbackSearchProvider ??= DocumentSearchProvider();
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialFilter != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.read<DocumentProvider>().setFilter(widget.initialFilter!);
      });
    }
  }

  @override
  void dispose() {
    _fallbackSearchProvider?.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSelectionMode() {
    setState(() {
      _isSelectionMode = !_isSelectionMode;
      if (!_isSelectionMode) {
        _selectedDocIds.clear();
      }
    });
  }

  void _toggleSelectAll(List<DocumentModel> docs) {
    setState(() {
      if (_selectedDocIds.length == docs.length) {
        _selectedDocIds.clear();
      } else {
        _selectedDocIds.clear();
        for (final d in docs) {
          _selectedDocIds.add(d.id);
        }
      }
    });
  }

  Future<void> _handleBatchDelete(List<DocumentModel> selectedDocs) async {
    final totalBytes = selectedDocs.fold<int>(
      0,
      (sum, d) => sum + d.fileSizeBytes,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Delete ${selectedDocs.length} Document(s)?'),
        content: Text(
          'Are you sure you want to delete ${selectedDocs.length} document(s) (${FileUtils.formatBytes(totalBytes)})?\n\nThis will free device storage. This action cannot be undone.',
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
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      final docProvider = context.read<DocumentProvider>();
      final idsToDelete = _selectedDocIds.toList();
      await docProvider.deleteDocumentsBatch(idsToDelete);
      if (!mounted) return;
      setState(() {
        _selectedDocIds.clear();
        _isSelectionMode = false;
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${idsToDelete.length} document(s) deleted. Storage updated.',
          ),
          backgroundColor: JmEditorTheme.forestGreen,
        ),
      );
    }
  }

  Future<void> _handleImportDocument() async {
    final messenger = ScaffoldMessenger.of(context);
    final docProvider = context.read<DocumentProvider>();
    final authProvider = context.read<AuthProvider>();
    final userId = authProvider.currentUser?.id ?? 'local_user';

    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ExternalPdfFile.supportedExtensions.toList(),
      );
      if (picked.isEmpty) return;
      final path = picked.single.path;
      if (path == null || path.isEmpty) return;

      final res = await ExternalDocumentImportService.importLocalFile(
        file: File(path),
        userId: userId,
        docProvider: docProvider,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(res.message),
          backgroundColor:
              res.status == ExternalImportStatus.failed ||
                  res.status == ExternalImportStatus.insufficientStorage
              ? AppColors.error
              : JmEditorTheme.forestGreen,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to import document: $e'),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleBatchShare(List<DocumentModel> selectedDocs) async {
    if (selectedDocs.length == 1) {
      final doc = selectedDocs.first;
      await SmartShareExportSheet.show(
        context,
        file: doc.storagePath != null ? File(doc.storagePath!) : null,
        document: doc,
        title: doc.title,
      );
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final res = await DocumentShareService.shareDocuments(selectedDocs);
    if (!mounted) return;
    if (res.outcome == DocumentShareOutcome.noValidFiles ||
        res.outcome == DocumentShareOutcome.failed) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(res.message),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else if (res.outcome == DocumentShareOutcome.cancelled) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(res.message),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();
    final searchProvider = _resolveSearchProvider(context);
    searchProvider.syncDocuments(
      docProvider.documents,
      userId: docProvider.currentUserId,
      favoriteIds: docProvider.favoriteDocumentIds,
      recentlyOpenedIds: docProvider.recentlyOpenedDocumentIds,
      notify: false,
    );
    final docs =
        (_searchController.text.trim().isNotEmpty ||
            searchProvider.hasActiveFilters)
        ? searchProvider.executeSearch().allResults.map((r) => r.item).toList()
        : docProvider.filteredDocuments;
    final selectedDocs = docs
        .where((d) => _selectedDocIds.contains(d.id))
        .toList();

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        leading: _isSelectionMode
            ? IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: _toggleSelectionMode,
              )
            : null,
        title: Text(
          _isSelectionMode
              ? '${_selectedDocIds.length} Selected'
              : 'My Documents Library',
        ),
        actions: [
          if (_isSelectionMode) ...[
            TextButton(
              onPressed: () => _toggleSelectAll(docs),
              child: Text(
                _selectedDocIds.length == docs.length && docs.isNotEmpty
                    ? 'Deselect All'
                    : 'Select All',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ] else ...[
            // Import Document Button
            IconButton(
              tooltip: 'Import Document',
              icon: const Icon(Icons.add_circle_outline_rounded),
              onPressed: _handleImportDocument,
            ),
            // Select Mode Toggle Button
            IconButton(
              tooltip: 'Select Documents',
              icon: const Icon(Icons.checklist_rounded),
              onPressed: _toggleSelectionMode,
            ),
            // View Mode Toggle (Grid / List)
            IconButton(
              tooltip: docProvider.isGridView ? 'List View' : 'Grid View',
              icon: Icon(
                docProvider.isGridView
                    ? Icons.view_list_rounded
                    : Icons.grid_view_rounded,
              ),
              onPressed: () {
                docProvider.toggleViewMode();
              },
            ),
            // Sort Menu
            PopupMenuButton<DocumentSort>(
              icon: const Icon(Icons.sort_rounded),
              tooltip: 'Sort Documents',
              onSelected: (sort) => docProvider.setSort(sort),
              itemBuilder: (ctx) => [
                const PopupMenuItem(
                  value: DocumentSort.newest,
                  child: Text('Date Modified (Newest first)'),
                ),
                const PopupMenuItem(
                  value: DocumentSort.oldest,
                  child: Text('Date Modified (Oldest first)'),
                ),
                const PopupMenuItem(
                  value: DocumentSort.importDateDesc,
                  child: Text('Import Date (Newest first)'),
                ),
                const PopupMenuItem(
                  value: DocumentSort.nameAsc,
                  child: Text('Name (A to Z)'),
                ),
                const PopupMenuItem(
                  value: DocumentSort.nameDesc,
                  child: Text('Name (Z to A)'),
                ),
                const PopupMenuItem(
                  value: DocumentSort.sizeDesc,
                  child: Text('File Size (Largest first)'),
                ),
                const PopupMenuItem(
                  value: DocumentSort.sizeAsc,
                  child: Text('File Size (Smallest first)'),
                ),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: (_isSelectionMode && _selectedDocIds.isNotEmpty)
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                child: Row(
                  children: [
                    // Summary text
                    Expanded(
                      child: Text(
                        '${_selectedDocIds.length} file(s) • ${FileUtils.formatBytes(selectedDocs.fold<int>(0, (s, d) => s + d.fileSizeBytes))}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: JmEditorTheme.forestGreen,
                        ),
                      ),
                    ),
                    // Share Action
                    OutlinedButton.icon(
                      onPressed: () => _handleBatchShare(selectedDocs),
                      icon: const Icon(Icons.share_rounded, size: 16),
                      label: const Text(
                        'Share',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: JmEditorTheme.forestGreen,
                        side: const BorderSide(
                          color: JmEditorTheme.forestGreen,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Move to Cloud Action
                    OutlinedButton.icon(
                      onPressed: () {
                        CloudMigrationSheet.show(
                          context,
                          documents: selectedDocs,
                        );
                      },
                      icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                      label: const Text(
                        'Cloud',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: JmEditorTheme.forestGreen,
                        side: const BorderSide(
                          color: JmEditorTheme.forestGreen,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Delete Action
                    ElevatedButton.icon(
                      onPressed: () => _handleBatchDelete(selectedDocs),
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      label: const Text(
                        'Delete',
                        style: TextStyle(fontSize: 12, color: Colors.white),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.error,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: Column(
        children: [
          // 1. Persistent Local Storage Usage Bar (100 MB allowance)
          _buildLocalStorageBar(context, docProvider),

          // 2. Search Input Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: AppSearchBar(
              controller: _searchController,
              hintText: 'Search documents, PDFs, drafts...',
              showFilterButton: true,
              onFilterTap: () async {
                final updated = await DocumentFilterSheet.show(
                  context,
                  initialState: searchProvider.filterState,
                  showCloudFilter: docProvider.hasCloudAccess,
                );
                if (updated != null && mounted) {
                  searchProvider.applyFilterState(updated);
                  setState(() {});
                }
              },
              onChanged: (val) {
                docProvider.setSearchQuery(val);
                searchProvider.setQueryImmediate(val);
                setState(() {});
              },
              onClear: () {
                docProvider.setSearchQuery('');
                searchProvider.clearSearch(clearFilters: true);
                setState(() {});
              },
            ),
          ),

          // 3. Filter Chips
          DocumentFilterChips(
            activeFilter: docProvider.activeFilter,
            totalCount: docProvider.totalDocumentCount,
            favoriteCount: docProvider.favoriteDocumentIds.length,
            recentlyImportedCount: docProvider.recentlyImportedCount,
            pdfCount: docProvider.pdfDocumentCount,
            wordCount: docProvider.wordDocumentCount,
            excelCount: docProvider.excelDocumentCount,
            powerpointCount: docProvider.powerpointDocumentCount,
            textCount: docProvider.textDocumentCount,
            imageCount: docProvider.imageDocumentCount,
            cloudCount: docProvider.cloudDocumentCount,
            localCount: docProvider.localDocumentCount,
            showCloudFilter:
                docProvider.hasCloudAccess ||
                (context.watch<AuthProvider>().currentUser?.hasCloudAccess ??
                    false),
            onFilterChanged: (f) => docProvider.setFilter(f),
          ),
          const SizedBox(height: 12),

          // 4. Documents List / Grid
          Expanded(
            child: RefreshIndicator(
              color: AppColors.primary,
              onRefresh: () => docProvider.loadDocuments(),
              child: docProvider.isLoading && docs.isEmpty
                  ? const SingleChildScrollView(
                      physics: AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      child: AppSkeletonDocumentList(itemCount: 6),
                    )
                  : docProvider.errorMessage != null && docs.isEmpty
                  ? AppEmptyState(
                      icon: Icons.error_outline_rounded,
                      title: 'Unable to Load Documents',
                      message: docProvider.errorMessage!,
                      buttonLabel: 'Retry',
                      onButtonPressed: () => docProvider.loadDocuments(),
                    )
                  : docs.isEmpty
                  ? AppEmptyState(
                      icon: Icons.folder_open_rounded,
                      title: 'No Documents Found',
                      message: docProvider.searchQuery.isNotEmpty
                          ? 'No files matching "${docProvider.searchQuery}". Try a different keyword.'
                          : 'Your document library is empty. Start by creating or uploading a document.',
                      buttonLabel: 'Upload Document',
                      onButtonPressed: () {
                        Navigator.of(context).pushNamed('/upload');
                      },
                    )
                  : docProvider.isGridView
                  ? GridView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            childAspectRatio: 0.88,
                          ),
                      itemCount: docs.length,
                      itemBuilder: (ctx, i) => DocumentCard(
                        document: docs[i],
                        isGrid: true,
                        isSelectionMode: _isSelectionMode,
                        isSelected: _selectedDocIds.contains(docs[i].id),
                        onSelectChanged: (val) {
                          setState(() {
                            if (val == true) {
                              _selectedDocIds.add(docs[i].id);
                            } else {
                              _selectedDocIds.remove(docs[i].id);
                            }
                          });
                        },
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      itemCount: docs.length,
                      separatorBuilder: (ctx, i) => const SizedBox(height: 10),
                      itemBuilder: (ctx, i) => DocumentCard(
                        document: docs[i],
                        isGrid: false,
                        isSelectionMode: _isSelectionMode,
                        isSelected: _selectedDocIds.contains(docs[i].id),
                        onSelectChanged: (val) {
                          setState(() {
                            if (val == true) {
                              _selectedDocIds.add(docs[i].id);
                            } else {
                              _selectedDocIds.remove(docs[i].id);
                            }
                          });
                        },
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocalStorageBar(
    BuildContext context,
    DocumentProvider docProvider,
  ) {
    final usedBytes = docProvider.actualVaultUsageBytes;
    final quotaBytes = docProvider.localVaultQuotaBytes;
    final percent = docProvider.localVaultUsagePercent;
    final hasCloud = docProvider.hasCloudAccess;

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: JmEditorTheme.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: JmEditorTheme.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                hasCloud
                    ? Icons.cloud_done_rounded
                    : Icons.phone_android_rounded,
                size: 16,
                color: hasCloud
                    ? JmEditorTheme.emerald
                    : JmEditorTheme.forestGreen,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Local Vault: ${FileUtils.formatBytes(usedBytes)} / ${FileUtils.formatBytes(quotaBytes)} (${percent.toStringAsFixed(0)}%)',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: JmEditorTheme.black,
                  ),
                ),
              ),
              if (!hasCloud) ...[
                GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const CloudStorageUpgradeScreen(),
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: JmEditorTheme.forestGreen,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_upload_rounded,
                          color: Colors.white,
                          size: 12,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Cloud Upgrade',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: JmEditorTheme.emerald.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    '5 GB Cloud Active',
                    style: TextStyle(
                      color: JmEditorTheme.emerald,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: (percent / 100.0).clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: Colors.grey.shade300,
              valueColor: AlwaysStoppedAnimation<Color>(
                percent >= 90
                    ? AppColors.error
                    : (percent >= 80
                          ? Colors.amber.shade700
                          : JmEditorTheme.emerald),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
