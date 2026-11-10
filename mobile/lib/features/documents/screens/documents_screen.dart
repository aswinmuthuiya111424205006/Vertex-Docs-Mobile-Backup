import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_search_bar.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/document_provider.dart';
import '../widgets/document_card.dart';
import '../widgets/document_filter_chips.dart';

class DocumentsScreen extends StatefulWidget {
  final DocumentFilter? initialFilter;

  const DocumentsScreen({super.key, this.initialFilter});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  final _searchController = TextEditingController();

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
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();
    final docs = docProvider.filteredDocuments;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('My Documents Library'),
        actions: [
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
                value: DocumentSort.nameAsc,
                child: Text('Name (A to Z)'),
              ),
              const PopupMenuItem(
                value: DocumentSort.nameDesc,
                child: Text('Name (Z to A)'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // Search Input Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: AppSearchBar(
              controller: _searchController,
              hintText: 'Search documents by title or filename...',
              onChanged: (val) => docProvider.setSearchQuery(val),
              onClear: () => docProvider.setSearchQuery(''),
            ),
          ),

          // Filter Chips
          DocumentFilterChips(
            activeFilter: docProvider.activeFilter,
            totalCount: docProvider.totalDocumentCount,
            pdfCount: docProvider.pdfDocumentCount,
            wordCount: docProvider.wordDocumentCount,
            cloudCount: docProvider.cloudDocumentCount,
            localCount: docProvider.localDocumentCount,
            showCloudFilter: docProvider.hasCloudAccess ||
                (context.watch<AuthProvider>().currentUser?.hasCloudAccess ??
                    false),
            onFilterChanged: (f) => docProvider.setFilter(f),
          ),
          const SizedBox(height: 12),

          // Documents List / Grid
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
                          itemBuilder: (ctx, i) =>
                              DocumentCard(document: docs[i], isGrid: true),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          itemCount: docs.length,
                          separatorBuilder: (ctx, i) =>
                              const SizedBox(height: 10),
                          itemBuilder: (ctx, i) =>
                              DocumentCard(document: docs[i], isGrid: false),
                        ),
            ),
          ),
        ],
      ),
    );
  }
}
