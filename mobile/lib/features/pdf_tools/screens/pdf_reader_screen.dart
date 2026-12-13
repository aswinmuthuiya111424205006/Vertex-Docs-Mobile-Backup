import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../services/pdf_reader_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/tool_app_bar.dart';

/// Screen providing a comprehensive, user-friendly PDF reading experience.
class PdfReaderScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PdfReaderScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen>
    with SingleTickerProviderStateMixin {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 1;
  int _currentPage = 1;
  String _sourceLabel = 'Phone Storage';

  // Reading settings
  static const double _minZoomScale = 0.8;
  static const double _maxZoomScale = 2.5;
  bool _isContinuousMode = true;
  double _zoomLevel = 1.0; // 0.8x to 2.5x
  final TransformationController _transformController =
      TransformationController();
  final ValueNotifier<double> _zoomNotifier = ValueNotifier<double>(1.0);
  final Set<int> _activePointers = <int>{};
  int _pointerCount = 0;
  Offset? _doubleTapLocalPos;
  late final AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnimation;
  final GlobalKey _readerViewportKey = GlobalKey();

  // Search state
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  List<PdfSearchOccurrence> _searchResults = [];
  int _activeSearchIndex = 0;
  bool _isSearchInProgress = false;

  // Bookmarks / Outlines
  List<PdfBookmarkNode> _bookmarks = [];

  // Recents
  List<RecentDocumentRecord> _recents = [];

  // Current page text cache for reading/copying
  String _currentPageText = '';
  bool _isLoadingText = false;

  @override
  void initState() {
    super.initState();
    _zoomAnimController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 220),
        )..addListener(() {
          final anim = _zoomAnimation;
          if (anim != null) {
            _transformController.value = anim.value;
            _syncZoomFromController();
          }
        });
    _transformController.addListener(_onTransformChanged);
    _loadRecents();
    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Document.pdf',
        'Local Vault',
      );
    }
  }

  @override
  void deactivate() {
    _activePointers.clear();
    _pointerCount = 0;
    super.deactivate();
  }

  @override
  void dispose() {
    _transformController.removeListener(_onTransformChanged);
    _zoomAnimController.dispose();
    _zoomNotifier.dispose();
    _transformController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final scale = _transformController.value.getMaxScaleOnAxis().clamp(
      _minZoomScale,
      _maxZoomScale,
    );
    if ((scale - _zoomNotifier.value).abs() > 0.005) {
      _zoomNotifier.value = scale;
    }
  }

  void _syncZoomFromController({bool rebuildCanvas = false}) {
    final scale = _transformController.value.getMaxScaleOnAxis().clamp(
      _minZoomScale,
      _maxZoomScale,
    );
    _zoomLevel = scale;
    _zoomNotifier.value = scale;
    if (rebuildCanvas && mounted) {
      setState(() {});
    }
  }

  Size _getReaderViewportSize() {
    final box =
        _readerViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      return box.size;
    }
    return MediaQuery.of(context).size;
  }

  Matrix4 _buildFocalZoomMatrix(
    double targetScale,
    Offset focalPoint,
    Size viewportSize,
  ) {
    final clampedScale = targetScale.clamp(_minZoomScale, _maxZoomScale);
    if ((clampedScale - 1.0).abs() <= 0.005) {
      return Matrix4.identity();
    }
    if (clampedScale < 1.0) {
      final double dx = (viewportSize.width * (1.0 - clampedScale)) / 2.0;
      final double dy = (viewportSize.height * (1.0 - clampedScale)) / 2.0;
      return Matrix4.identity()
        ..translateByDouble(dx, dy, 0.0, 1.0)
        ..scaleByDouble(clampedScale, clampedScale, 1.0, 1.0);
    }
    final double maxTx = viewportSize.width * (clampedScale - 1.0);
    final double maxTy = viewportSize.height * (clampedScale - 1.0);
    final double tx = (-focalPoint.dx * (clampedScale - 1.0)).clamp(
      -maxTx,
      0.0,
    );
    final double ty = (-focalPoint.dy * (clampedScale - 1.0)).clamp(
      -maxTy,
      0.0,
    );
    return Matrix4.identity()
      ..translateByDouble(tx, ty, 0.0, 1.0)
      ..scaleByDouble(clampedScale, clampedScale, 1.0, 1.0);
  }

  void _setZoomLevelImmediate(double targetScale) {
    _zoomAnimController.stop();
    final clamped = targetScale.clamp(_minZoomScale, _maxZoomScale);
    final viewportSize = _getReaderViewportSize();
    final center = Offset(viewportSize.width / 2, viewportSize.height / 2);
    setState(() {
      _zoomLevel = clamped;
      _zoomNotifier.value = clamped;
      _transformController.value = _buildFocalZoomMatrix(
        clamped,
        center,
        viewportSize,
      );
    });
  }

  void _handleDoubleTapZoom() {
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    if (currentScale > 1.05) {
      _zoomAnimController.stop();
      _zoomAnimation =
          Matrix4Tween(
            begin: _transformController.value.clone(),
            end: Matrix4.identity(),
          ).animate(
            CurvedAnimation(
              parent: _zoomAnimController,
              curve: Curves.easeOutCubic,
            ),
          );
      _zoomLevel = 1.0;
      _zoomNotifier.value = 1.0;
      _zoomAnimController.forward(from: 0.0).whenComplete(() {
        if (mounted) _syncZoomFromController(rebuildCanvas: true);
      });
      return;
    }
    const double targetScale = 2.0;
    final viewportSize = _getReaderViewportSize();
    final focal =
        _doubleTapLocalPos ??
        Offset(viewportSize.width / 2, viewportSize.height / 2);
    final targetMatrix = _buildFocalZoomMatrix(
      targetScale,
      focal,
      viewportSize,
    );
    _zoomAnimController.stop();
    _zoomAnimation =
        Matrix4Tween(
          begin: _transformController.value.clone(),
          end: targetMatrix,
        ).animate(
          CurvedAnimation(
            parent: _zoomAnimController,
            curve: Curves.easeOutCubic,
          ),
        );
    _zoomLevel = targetScale;
    _zoomNotifier.value = targetScale;
    _zoomAnimController.forward(from: 0.0).whenComplete(() {
      if (mounted) _syncZoomFromController(rebuildCanvas: true);
    });
  }

  Future<void> _loadRecents() async {
    final list = await PdfReaderService.getRecentDocuments();
    if (mounted) setState(() => _recents = list);
  }

  Future<void> _loadFile(
    File file,
    String name,
    String source, {
    String? password,
  }) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _searchResults.clear();
      _isSearching = false;
    });

    try {
      final doc = await PdfReaderService.loadDocument(file, password: password);
      final count = doc.pages.count > 0 ? doc.pages.count : 1;
      doc.dispose();

      // Restore reading progress
      final savedPage = await PdfReaderService.getReadingProgress(file.path);
      final initialPage = savedPage.clamp(1, count);

      // Extract bookmarks
      final bm = await PdfReaderService.extractBookmarks(
        file,
        password: password,
      );

      // Record in recent docs
      await PdfReaderService.recordRecentDocument(
        filePath: file.path,
        title: name,
        pageCount: count,
        lastPageRead: initialPage,
      );

      if (mounted) {
        setState(() {
          _pageCount = count;
          _currentPage = initialPage;
          _bookmarks = bm;
        });
        _fetchPageText(initialPage);
        _loadRecents();
      }
    } on PasswordProtectedException {
      if (mounted) _promptPassword(file, name, source);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error loading document: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _promptPassword(File file, String name, String source) async {
    final passwordCtrl = TextEditingController();
    final pass = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: const [
            Icon(Icons.lock_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Text('Password Protected'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('This document is encrypted. Enter password to view:'),
            const SizedBox(height: 12),
            TextField(
              controller: passwordCtrl,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () => Navigator.pop(ctx, passwordCtrl.text),
            child: const Text('Unlock', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (pass != null && pass.isNotEmpty) {
      _loadFile(file, name, source, password: pass);
    }
  }

  Future<void> _fetchPageText(int page) async {
    if (_selectedFile == null) return;
    setState(() => _isLoadingText = true);
    final text = await PdfReaderService.extractPageText(_selectedFile!, page);
    if (mounted) {
      setState(() {
        _currentPageText = text;
        _isLoadingText = false;
      });
    }
  }

  void _onPageChanged(int page) {
    if (page < 1 || page > _pageCount) return;
    setState(() => _currentPage = page);
    if (_selectedFile != null) {
      PdfReaderService.saveReadingProgress(_selectedFile!.path, page);
      _fetchPageText(page);
    }
  }

  Future<void> _performSearch(String query) async {
    if (_selectedFile == null || query.trim().isEmpty) return;
    setState(() {
      _isSearchInProgress = true;
      _searchResults.clear();
      _activeSearchIndex = 0;
    });

    final results = await PdfReaderService.searchText(
      file: _selectedFile!,
      query: query,
    );

    if (mounted) {
      setState(() {
        _searchResults = results;
        _isSearchInProgress = false;
      });

      if (results.isNotEmpty) {
        _onPageChanged(results.first.pageNumber);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No occurrences found for query.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _nextSearchResult() {
    if (_searchResults.isEmpty) return;
    setState(() {
      _activeSearchIndex = (_activeSearchIndex + 1) % _searchResults.length;
      _onPageChanged(_searchResults[_activeSearchIndex].pageNumber);
    });
  }

  void _previousSearchResult() {
    if (_searchResults.isEmpty) return;
    setState(() {
      _activeSearchIndex =
          (_activeSearchIndex - 1 + _searchResults.length) %
          _searchResults.length;
      _onPageChanged(_searchResults[_activeSearchIndex].pageNumber);
    });
  }

  void _showBookmarksModal() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: const [
                Icon(Icons.bookmarks_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Text(
                  'Table of Contents',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _bookmarks.isEmpty
                  ? Center(
                      child: Text(
                        'No embedded outlines or bookmarks found in this document.',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _bookmarks.length,
                      itemBuilder: (context, index) {
                        final node = _bookmarks[index];
                        return ListTile(
                          title: Text(node.title),
                          trailing: Text('Page ${node.destinationPage}'),
                          onTap: () {
                            Navigator.pop(ctx);
                            _onPageChanged(node.destinationPage);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _showJumpToPageDialog() {
    final ctrl = TextEditingController(text: '$_currentPage');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Jump to Page'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Page Number (1 - $_pageCount)',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () {
              final target = int.tryParse(ctrl.text);
              if (target != null && target >= 1 && target <= _pageCount) {
                _onPageChanged(target);
                Navigator.pop(ctx);
              }
            },
            child: const Text('Go', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showPageTextModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        minChildSize: 0.4,
        expand: false,
        builder: (context, scrollCtrl) => Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Page $_currentPage Text',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.copy_rounded,
                      color: AppColors.primary,
                    ),
                    tooltip: 'Copy all page text',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _currentPageText));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Page text copied to clipboard.'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                ],
              ),
              const Divider(),
              Expanded(
                child: _isLoadingText
                    ? const Center(child: CircularProgressIndicator())
                    : _currentPageText.trim().isEmpty
                    ? const Center(
                        child: Text('No selectable text found on this page.'),
                      )
                    : SingleChildScrollView(
                        controller: scrollCtrl,
                        child: SelectableText(
                          _currentPageText,
                          style: const TextStyle(fontSize: 14, height: 1.5),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _chooseFileSource() async {
    final choice = await PdfSourceSelectionSheet.show(context);
    if (!mounted || choice == null) return;

    if (choice == PdfSourceChoice.localVault) {
      final doc = await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const LocalVaultPdfPickerModal(),
      );
      if (doc != null && doc.storagePath != null) {
        _loadFile(File(doc.storagePath!), doc.title, 'Local Vault');
      }
    } else if (choice == PdfSourceChoice.deviceStorage) {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (res.isNotEmpty && res.first.path != null) {
        final f = File(res.first.path!);
        _loadFile(f, res.first.name, 'Phone Storage');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: ToolAppBar(
        title: 'PDF Reader',
        subtitle: _selectedFile != null
            ? 'Page $_currentPage of $_pageCount'
            : 'Smooth viewing, search & outline navigation',
        actions: [
          IconButton(
            icon: const Icon(Icons.folder_open_rounded),
            tooltip: 'Select Source File',
            onPressed: _chooseFileSource,
          ),
        ],
      ),
      body: _selectedFile == null
          ? _buildEmptyState()
          : Column(
              children: [
                PdfFilePickerHeader(
                  file: _selectedFile!,
                  fileName: _fileName ?? '',
                  fileSize: _fileSize,
                  pageCount: _pageCount,
                  sourceLabel: _sourceLabel,
                  onChangeFile: _chooseFileSource,
                ),
                _buildReaderToolbar(),
                if (_isSearching) _buildSearchBar(),
                Expanded(child: _buildReaderCanvas()),
                _buildReaderFooter(),
              ],
            ),
    );
  }

  Widget _buildEmptyState() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        DocumentPickerHeroCard(
          icon: Icons.chrome_reader_mode_rounded,
          title: 'Open PDF Document',
          subtitle: 'Experience smooth page scrolling, continuous viewing, full-text search, and outline navigation.',
          onSelectPressed: _chooseFileSource,
        ),
        if (_recents.isNotEmpty) ...[
          const SizedBox(height: 24),
          const Text(
            'Recently Read Documents',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          ..._recents.map(
            (doc) => Card(
              elevation: 0,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: AppColors.border),
              ),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFEDE9FE),
                  child: Icon(
                    Icons.picture_as_pdf_rounded,
                    color: AppColors.primary,
                  ),
                ),
                title: Text(
                  doc.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  'Last page read: ${doc.lastPageRead} of ${doc.pageCount}',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                onTap: () =>
                    _loadFile(File(doc.path), doc.title, 'Recent Vault'),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildReaderToolbar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      color: Colors.white,
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              Icons.search_rounded,
              color: _isSearching ? AppColors.primary : Colors.grey.shade700,
            ),
            tooltip: 'Search Document',
            onPressed: () => setState(() => _isSearching = !_isSearching),
          ),
          IconButton(
            icon: Icon(
              Icons.bookmarks_rounded,
              color: _bookmarks.isNotEmpty
                  ? AppColors.primary
                  : Colors.grey.shade700,
            ),
            tooltip: 'Table of Contents',
            onPressed: _showBookmarksModal,
          ),
          IconButton(
            icon: Icon(
              _isContinuousMode
                  ? Icons.view_stream_rounded
                  : Icons.view_carousel_rounded,
              color: Colors.grey.shade700,
            ),
            tooltip: _isContinuousMode ? 'Continuous View' : 'Single Page View',
            onPressed: () =>
                setState(() => _isContinuousMode = !_isContinuousMode),
          ),
          IconButton(
            icon: const Icon(Icons.text_fields_rounded),
            tooltip: 'View & Copy Text',
            onPressed: _showPageTextModal,
          ),
          const Spacer(),
          // Zoom level badge / actions
          ValueListenableBuilder<double>(
            valueListenable: _zoomNotifier,
            builder: (_, zoom, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.zoom_out_rounded, size: 20),
                  onPressed: zoom > _minZoomScale
                      ? () => _setZoomLevelImmediate(zoom - 0.2)
                      : null,
                ),
                Text(
                  '${(zoom * 100).toInt()}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.zoom_in_rounded, size: 20),
                  onPressed: zoom < _maxZoomScale
                      ? () => _setZoomLevelImmediate(zoom + 0.2)
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Colors.grey.shade100,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchController,
              autofocus: true,
              style: const TextStyle(color: Colors.black),
              decoration: InputDecoration(
                hintText: 'Search words in PDF...',
                hintStyle: TextStyle(color: Colors.grey.shade500),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onSubmitted: _performSearch,
            ),
          ),
          const SizedBox(width: 8),
          if (_isSearchInProgress)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (_searchResults.isNotEmpty) ...[
            Text(
              '${_activeSearchIndex + 1}/${_searchResults.length}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
            IconButton(
              icon: const Icon(Icons.arrow_upward_rounded, size: 18),
              onPressed: _previousSearchResult,
            ),
            IconButton(
              icon: const Icon(Icons.arrow_downward_rounded, size: 18),
              onPressed: _nextSearchResult,
            ),
          ] else
            IconButton(
              icon: const Icon(Icons.search_rounded),
              onPressed: () => _performSearch(_searchController.text),
            ),
        ],
      ),
    );
  }

  Widget _buildReaderCanvas() {
    final bool isMultiTouch = _pointerCount >= 2;
    final bool isZoomed = _zoomLevel > 1.02;
    final bool enableViewerPan = isMultiTouch || isZoomed;
    final bool enableScrollPhysics = !isMultiTouch && !isZoomed;

    return Listener(
      onPointerDown: (event) {
        final int prevCount = _activePointers.length;
        _activePointers.add(event.pointer);
        final int nextCount = _activePointers.length;
        if ((prevCount < 2) != (nextCount < 2)) {
          setState(() => _pointerCount = nextCount);
        } else {
          _pointerCount = nextCount;
        }
      },
      onPointerUp: (event) {
        final int prevCount = _activePointers.length;
        _activePointers.remove(event.pointer);
        final int nextCount = _activePointers.length;
        if ((prevCount < 2) != (nextCount < 2)) {
          setState(() => _pointerCount = nextCount);
        } else {
          _pointerCount = nextCount;
        }
      },
      onPointerCancel: (event) {
        final int prevCount = _activePointers.length;
        _activePointers.remove(event.pointer);
        final int nextCount = _activePointers.length;
        if ((prevCount < 2) != (nextCount < 2)) {
          setState(() => _pointerCount = nextCount);
        } else {
          _pointerCount = nextCount;
        }
      },
      child: Container(
        key: _readerViewportKey,
        color: const Color(0xFFF3F4F6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const pageAspect = 595.0 / 842.0;
            final canvasW = constraints.maxWidth - 32;
            final canvasH = canvasW / pageAspect;

            final Widget innerContent = _isContinuousMode
                ? ListView.builder(
                    physics: enableScrollPhysics
                        ? const BouncingScrollPhysics()
                        : const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    itemCount: _pageCount,
                    itemBuilder: (context, index) {
                      final pageNum = index + 1;
                      return Center(
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          width: canvasW,
                          height: canvasH,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.1),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                            border: Border.all(
                              color: _currentPage == pageNum
                                  ? AppColors.primary
                                  : AppColors.border,
                              width: _currentPage == pageNum ? 2 : 1,
                            ),
                          ),
                          child: Stack(
                            children: [
                              Positioned(
                                top: 12,
                                right: 12,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'Page $pageNum',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.black54,
                                    ),
                                  ),
                                ),
                              ),
                              // Reader text representation
                              Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.menu_book_rounded,
                                        size: 40,
                                        color: AppColors.primary.withValues(
                                          alpha: 0.4,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        _fileName ?? 'PDF Document',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: Colors.black87,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Tap View & Copy Text on top bar for selectable full-text inspection.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey.shade600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  )
                : GestureDetector(
                    onHorizontalDragEnd: isZoomed
                        ? null
                        : (details) {
                            if (details.primaryVelocity != null) {
                              if (details.primaryVelocity! < -200 &&
                                  _currentPage < _pageCount) {
                                _onPageChanged(_currentPage + 1);
                              } else if (details.primaryVelocity! > 200 &&
                                  _currentPage > 1) {
                                _onPageChanged(_currentPage - 1);
                              }
                            }
                          },
                    child: Center(
                      child: Container(
                        width: canvasW,
                        height: canvasH,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.1),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                          border: Border.all(
                            color: AppColors.primary,
                            width: 2,
                          ),
                        ),
                        child: Stack(
                          children: [
                            Positioned(
                              top: 12,
                              right: 12,
                              child: Text(
                                'Page $_currentPage / $_pageCount',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black54,
                                ),
                              ),
                            ),
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.auto_stories_rounded,
                                      size: 48,
                                      color: AppColors.primary.withValues(
                                        alpha: 0.5,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      _fileName ?? 'Document',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color: Colors.black87,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Swipe left/right or use navigation bar below to turn pages.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );

            return GestureDetector(
              onDoubleTapDown: (details) {
                final box =
                    _readerViewportKey.currentContext?.findRenderObject()
                        as RenderBox?;
                _doubleTapLocalPos = box != null
                    ? box.globalToLocal(details.globalPosition)
                    : details.localPosition;
              },
              onDoubleTap: _handleDoubleTapZoom,
              child: InteractiveViewer(
                transformationController: _transformController,
                minScale: _minZoomScale,
                maxScale: _maxZoomScale,
                panEnabled: enableViewerPan,
                scaleEnabled: true,
                onInteractionStart: (_) => _zoomAnimController.stop(),
                onInteractionEnd: (_) =>
                    _syncZoomFromController(rebuildCanvas: true),
                child: innerContent,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildReaderFooter() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Colors.white,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_rounded, size: 18),
            onPressed: _currentPage > 1
                ? () => _onPageChanged(_currentPage - 1)
                : null,
          ),
          InkWell(
            onTap: _showJumpToPageDialog,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Text(
                    'Page $_currentPage of $_pageCount',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.unfold_more_rounded, size: 16),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.arrow_forward_ios_rounded, size: 18),
            onPressed: _currentPage < _pageCount
                ? () => _onPageChanged(_currentPage + 1)
                : null,
          ),
        ],
      ),
    );
  }
}
