import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/file_type_registry.dart';
import '../../../core/models/external_pdf_file.dart';
import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/services/external_document_import_service.dart';
import '../../../core/services/external_pdf_intent_service.dart';
import '../../documents/models/document_model.dart';
import '../../editor/models/docx_document_model.dart';
import '../../editor/screens/word_editor_screen.dart';
import '../../office/screens/office_editor_screen.dart';
import '../../presentation/screens/presentation_editor_screen.dart';
import '../../spreadsheet/screens/spreadsheet_editor_screen.dart';
import 'full_screen_pdf_viewer_screen.dart';

/// Multi-document workspace host supporting up to
/// [ExternalPdfIntentService.maxOpenTabs] (10) independent document tabs.
///
/// Uses lazy tab materialization inside an [IndexedStack] so inactive tabs
/// that have not been visited yet do not allocate raster caches or controllers,
/// while visited tabs preserve independent page, zoom, scroll, and edit state.
/// Limits simultaneously active WebView Office editors to
/// [maxActiveWebViewEditors] to prevent Android WebView memory exhaustion.
class MultiPdfViewerScreen extends StatefulWidget {
  static const int maxActiveWebViewEditors = 2;

  const MultiPdfViewerScreen({super.key});

  @override
  State<MultiPdfViewerScreen> createState() => _MultiPdfViewerScreenState();
}

class _MultiPdfViewerScreenState extends State<MultiPdfViewerScreen> {
  final ExternalPdfIntentService _intentService =
      ExternalPdfIntentService.instance;
  final ScrollController _tabScrollController = ScrollController();
  final Set<String> _materializedTabIds = <String>{};
  final List<String> _activeWebViewTabIds = <String>[];
  final Set<String> _suspendedWebViewTabIds = <String>{};
  final Set<String> _unsavedOfficeTabIds = <String>{};

  @override
  void dispose() {
    _tabScrollController.dispose();
    _materializedTabIds.clear();
    _activeWebViewTabIds.clear();
    _suspendedWebViewTabIds.clear();
    _unsavedOfficeTabIds.clear();
    _intentService.markViewerClosed();
    super.dispose();
  }

  void _onWebViewSessionStarted(String tabId) {
    if (!mounted) return;
    _suspendedWebViewTabIds.remove(tabId);
    _activeWebViewTabIds.remove(tabId);
    _activeWebViewTabIds.add(tabId);

    String? suspendedNoticeId;
    while (_activeWebViewTabIds.length >
        MultiPdfViewerScreen.maxActiveWebViewEditors) {
      final evicted = _activeWebViewTabIds.removeAt(0);
      if (evicted != tabId) {
        _suspendedWebViewTabIds.add(evicted);
        suspendedNoticeId = evicted;
      }
    }

    setState(() {});

    if (suspendedNoticeId != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'Paused an inactive Office WebView editor to keep device memory safe (max 2 live editors across 10 tabs).',
          ),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  void _resumeOfficeTab(String tabId) {
    if (!mounted) return;
    setState(() {
      _suspendedWebViewTabIds.remove(tabId);
    });
  }

  Future<void> _closeTabWithGuard(
    int index,
    ExternalPdfFile tab,
    int total,
  ) async {
    if (_unsavedOfficeTabIds.contains(tab.eventId)) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text('Close Unsaved Office Tab?'),
          content: Text(
            'Close "${tab.fileName}"? Any unsaved Collabora edits in this tab will be discarded.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Close Tab'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }

    _materializedTabIds.remove(tab.eventId);
    _activeWebViewTabIds.remove(tab.eventId);
    _suspendedWebViewTabIds.remove(tab.eventId);
    _unsavedOfficeTabIds.remove(tab.eventId);
    if (total <= 1) {
      _intentService.closeTab(index);
      if (mounted) Navigator.of(context).maybePop();
    } else {
      _intentService.closeTab(index);
    }
  }

  Future<void> _confirmCloseAll(BuildContext context, int count) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Close All Tabs?'),
        content: Text(
          'Close all $count open document tab(s)? Any unsaved edits in open tabs will be discarded.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Close All'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      _materializedTabIds.clear();
      _activeWebViewTabIds.clear();
      _suspendedWebViewTabIds.clear();
      _unsavedOfficeTabIds.clear();
      _intentService.closeAllTabs();
      Navigator.of(this.context).maybePop();
    }
  }

  IconData _iconForTab(ExternalPdfFile tab) {
    if (tab.isPdf) return Icons.picture_as_pdf_rounded;
    if (FileTypeRegistry.isWord(tab.file.path)) {
      return Icons.description_rounded;
    }
    if (FileTypeRegistry.isExcel(tab.file.path)) {
      return Icons.table_chart_rounded;
    }
    if (FileTypeRegistry.isPowerPoint(tab.file.path)) {
      return Icons.slideshow_rounded;
    }
    if (FileTypeRegistry.isImage(tab.file.path)) {
      return Icons.image_rounded;
    }
    return Icons.insert_drive_file_rounded;
  }

  bool _isExternalIntent(ExternalPdfFile tab) {
    final action = tab.sourceAction ?? '';
    return action.startsWith('android.intent.action.');
  }

  Widget _buildTabContent(ExternalPdfFile tab) {
    if (tab.isPdf) {
      return FullScreenPdfViewerScreen(
        key: ValueKey(tab.eventId),
        initialFile: tab.file,
        title: tab.displayTitle,
      );
    }

    if (FileTypeRegistry.isWord(tab.file.path)) {
      final isExternal = _isExternalIntent(tab);
      final doc = isExternal
          ? null
          : DocumentModel(
              id: tab.eventId,
              title: tab.displayTitle,
              fileName: tab.fileName,
              fileExtension: FileTypeRegistry.extractExtension(tab.file.path),
              mimeType: tab.mimeType,
              fileSizeBytes: tab.fileSizeBytes,
              storagePath: tab.file.path,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            );
      return Column(
        key: ValueKey(tab.eventId),
        children: [
          if (isExternal) _ExternalNonPdfSaveBar(externalFile: tab),
          Expanded(
            child: WordEditorScreen(
              key: ValueKey('word_viewer_${tab.eventId}'),
              initialDocument: doc,
              initialFile: tab.file,
              originalFileName: tab.fileName,
              initialMode: WordEditorMode.reading,
            ),
          ),
        ],
      );
    }

    if (FileTypeRegistry.isSpreadsheetOrPresentation(tab.file.path)) {
      final isExternal = _isExternalIntent(tab);
      final doc = DocumentModel(
        id: tab.eventId,
        title: tab.displayTitle,
        fileName: tab.fileName,
        fileExtension: FileTypeRegistry.extractExtension(tab.file.path),
        mimeType: tab.mimeType.isNotEmpty
            ? tab.mimeType
            : FileTypeRegistry.getMimeType(tab.file.path),
        fileSizeBytes: tab.fileSizeBytes,
        storagePath: tab.file.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      return Column(
        key: ValueKey(tab.eventId),
        children: [
          if (isExternal) _ExternalNonPdfSaveBar(externalFile: tab),
          Expanded(
            child: FileTypeRegistry.isExcel(tab.file.path)
                ? SpreadsheetEditorScreen(
                    key: ValueKey('sheet_tab_${tab.eventId}'),
                    document: doc,
                    file: tab.file,
                    title: tab.fileName,
                    embeddedInTab: true,
                    isExternalFile: isExternal,
                    onUnsavedChanged: (unsaved) {
                      if (unsaved) {
                        _unsavedOfficeTabIds.add(tab.eventId);
                      } else {
                        _unsavedOfficeTabIds.remove(tab.eventId);
                      }
                    },
                  )
                : (FileTypeRegistry.extractExtension(tab.file.path) == 'ppt' ||
                      FileTypeRegistry.extractExtension(tab.file.path) ==
                          'pptx')
                ? PresentationEditorScreen(
                    key: ValueKey('ppt_tab_${tab.eventId}'),
                    document: doc,
                    file: tab.file,
                    title: tab.fileName,
                    embeddedInTab: true,
                    isExternalFile: isExternal,
                    onUnsavedChanged: (unsaved) {
                      if (unsaved) {
                        _unsavedOfficeTabIds.add(tab.eventId);
                      } else {
                        _unsavedOfficeTabIds.remove(tab.eventId);
                      }
                    },
                  )
                : OfficeEditorScreen(
                    key: ValueKey('office_tab_${tab.eventId}'),
                    document: doc,
                    file: tab.file,
                    embeddedInTab: true,
                    suspendedByMemoryLimit: _suspendedWebViewTabIds.contains(
                      tab.eventId,
                    ),
                    onWebViewSessionStarted: () =>
                        _onWebViewSessionStarted(tab.eventId),
                    onResumeFromMemorySuspension: () =>
                        _resumeOfficeTab(tab.eventId),
                    onUnsavedChanged: (unsaved) {
                      if (unsaved) {
                        _unsavedOfficeTabIds.add(tab.eventId);
                      } else {
                        _unsavedOfficeTabIds.remove(tab.eventId);
                      }
                    },
                  ),
          ),
        ],
      );
    }

    if (FileTypeRegistry.isImage(tab.file.path)) {
      return Column(
        key: ValueKey(tab.eventId),
        children: [
          if (_isExternalIntent(tab)) _ExternalNonPdfSaveBar(externalFile: tab),
          Expanded(
            child: InAppImageViewerScreen(
              imageFile: tab.file,
              title: tab.displayTitle,
            ),
          ),
        ],
      );
    }

    return Center(
      key: ValueKey(tab.eventId),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Unsupported preview format: ${tab.fileName}',
          style: TextStyle(color: AppColors.textSecondaryColor(context)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _intentService,
      builder: (context, _) {
        final tabs = _intentService.openTabs;
        if (tabs.isEmpty) {
          return const SizedBox.shrink();
        }

        final activeIndex = _intentService.activeTabIndex.clamp(
          0,
          tabs.length - 1,
        );
        final activeTab = tabs[activeIndex];
        _materializedTabIds.add(activeTab.eventId);
        final currentIds = tabs.map((t) => t.eventId).toSet();
        _materializedTabIds.removeWhere((id) => !currentIds.contains(id));
        _activeWebViewTabIds.removeWhere((id) => !currentIds.contains(id));
        _suspendedWebViewTabIds.removeWhere((id) => !currentIds.contains(id));
        _unsavedOfficeTabIds.removeWhere((id) => !currentIds.contains(id));

        return Column(
          children: [
            Material(
              color: AppColors.surfaceColor(context),
              child: SafeArea(
                bottom: false,
                child: Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceColor(context),
                    border: Border(
                      bottom: BorderSide(color: AppColors.borderColor(context)),
                    ),
                  ),
                  child: Row(
                    children: [
                      // Tab count indicator (e.g. 2/10)
                      Padding(
                        padding: const EdgeInsets.only(left: 10, right: 4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primaryColor(context)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${tabs.length}/${ExternalPdfIntentService.maxOpenTabs}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryColor(context),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: ListView.separated(
                          controller: _tabScrollController,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          itemCount: tabs.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 6),
                          itemBuilder: (ctx, i) {
                            final tab = tabs[i];
                            final selected = i == activeIndex;
                            final primary = AppColors.primaryColor(ctx);
                            return InkWell(
                              onTap: () => _intentService.selectTab(i),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                constraints: const BoxConstraints(
                                  maxWidth: 180,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? primary.withValues(alpha: 0.14)
                                      : AppColors.surfaceCardColor(ctx),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: selected
                                        ? primary
                                        : AppColors.borderColor(ctx),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _iconForTab(tab),
                                      size: 14,
                                      color: selected
                                          ? primary
                                          : AppColors.textSecondaryColor(ctx),
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        tab.fileName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: selected
                                              ? primary
                                              : AppColors.textColor(ctx),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    GestureDetector(
                                      onTap: () => _closeTabWithGuard(
                                        i,
                                        tab,
                                        tabs.length,
                                      ),
                                      child: Tooltip(
                                        message: 'Close Tab',
                                        child: Icon(
                                          Icons.close_rounded,
                                          size: 14,
                                          color: AppColors.textSecondaryColor(
                                            ctx,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      if (tabs.length > 1)
                        IconButton(
                          tooltip: 'Close All Tabs',
                          icon: Icon(
                            Icons.clear_all_rounded,
                            size: 18,
                            color: AppColors.textSecondaryColor(context),
                          ),
                          onPressed: () =>
                              _confirmCloseAll(context, tabs.length),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: activeIndex,
                children: tabs
                    .map(
                      (tab) => _materializedTabIds.contains(tab.eventId)
                          ? _buildTabContent(tab)
                          : const SizedBox.shrink(),
                    )
                    .toList(),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ExternalNonPdfSaveBar extends StatelessWidget {
  final ExternalPdfFile externalFile;

  const _ExternalNonPdfSaveBar({required this.externalFile});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: AppColors.surfaceCardColor(context),
      child: Row(
        children: [
          Icon(
            Icons.download_for_offline_outlined,
            size: 16,
            color: AppColors.primaryColor(context),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Opened from external app',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textColor(context),
              ),
            ),
          ),
          TextButton(
            onPressed: () =>
                ExternalDocumentImportService.saveExternalDocumentWithUi(
                  context,
                  externalFile,
                ),
            child: const Text('Save to Vertex Docs'),
          ),
        ],
      ),
    );
  }
}
