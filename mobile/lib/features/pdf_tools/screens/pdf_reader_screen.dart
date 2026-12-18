import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../services/pdf_page_render_cache.dart';
import '../services/pdf_reader_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/tool_app_bar.dart';
import 'edit_pdf_screen.dart';

/// Screen providing a comprehensive, user-friendly PDF reading experience.
class PdfReaderScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;
  final String? initialSourceLabel;

  @visibleForTesting
  static Future<Uint8List?> Function(
    Uint8List pdfBytes,
    int pageNumber,
    int totalPages,
  )?
  pageRendererOverride;

  const PdfReaderScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
    this.initialSourceLabel,
  });

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen>
    with SingleTickerProviderStateMixin {
  File? _selectedFile;
  Uint8List? _pdfBytes;
  String? _pdfPassword;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 1;
  int _currentPage = 1;
  String _sourceLabel = 'Phone Storage';
  List<Size> _pageSizes = const [];
  final PdfPageRenderCache _renderCache = PdfPageRenderCache(
    maxCachedFullPages: 8,
    maxCachedThumbnails: 24,
  );
  final ScrollController _scrollController = ScrollController();
  double _lastViewportWidth = 0;
  double _lastViewportHeight = 0;
  bool _isProgrammaticScroll = false;

  bool _isLoadingDocument = false;
  String? _loadErrorMessage;

  // Reading settings
  static const double _minZoomScale = 0.8;
  static const double _maxZoomScale = 2.5;
  bool _isContinuousMode = true;
  bool _fitToPage = false;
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
    _scrollController.addListener(_onContinuousScroll);
    _loadRecents();
    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Document.pdf',
        widget.initialSourceLabel ?? 'Local Vault',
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
    _scrollController.removeListener(_onContinuousScroll);
    _scrollController.dispose();
    _renderCache.clear();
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
    _renderCache.clear();
    setState(() {
      _selectedFile = file;
      _pdfBytes = null;
      _pdfPassword = password;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _pageSizes = const [];
      _searchResults.clear();
      _isSearching = false;
      _isLoadingDocument = true;
      _loadErrorMessage = null;
    });

    try {
      if (!file.existsSync()) {
        throw FileSystemException('PDF file not found on device.', file.path);
      }
      final bytes = await file.readAsBytes();
      final doc = await PdfReaderService.loadDocument(file, password: password);
      final count = doc.pages.count > 0 ? doc.pages.count : 1;
      final sizes = <Size>[];
      for (int i = 0; i < count; i++) {
        final sz = doc.pages[i].size;
        sizes.add(
          Size(
            sz.width > 0 ? sz.width : 595.0,
            sz.height > 0 ? sz.height : 842.0,
          ),
        );
      }
      doc.dispose();

      // Restore reading progress only when valid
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

      if (!mounted) return;
      setState(() {
        _pdfBytes = bytes;
        _fileSize = bytes.length;
        _pageCount = count;
        _pageSizes = sizes;
        _currentPage = initialPage;
        _bookmarks = bm;
        _isLoadingDocument = false;
        _loadErrorMessage = null;
      });
      _ensurePageRendered(initialPage);
      if (initialPage + 1 <= count) _ensurePageRendered(initialPage + 1);
      if (initialPage - 1 >= 1) _ensurePageRendered(initialPage - 1);
      if (initialPage > 1 && _isContinuousMode) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _scrollToPage(initialPage, animate: false);
        });
      }
      _fetchPageText(initialPage);
      _loadRecents();
    } on PasswordProtectedException {
      if (!mounted) return;
      setState(() {
        _isLoadingDocument = false;
        _loadErrorMessage =
            'This PDF is password-protected. Unlock it with the document password to view.';
      });
      _promptPassword(file, name, source);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingDocument = false;
        _loadErrorMessage = _formatPdfLoadError(e);
      });
    }
  }

  String _formatPdfLoadError(Object error) {
    final msg = error.toString().replaceFirst('Exception: ', '');
    final lower = msg.toLowerCase();
    if (lower.contains('does not exist') || lower.contains('not found')) {
      return 'File not found. The PDF may have been moved or deleted.';
    }
    if (lower.contains('permission')) {
      return 'Permission denied while reading this PDF file.';
    }
    if (lower.contains('empty')) {
      return 'The selected PDF file is empty (0 bytes).';
    }
    if (lower.contains('format') || lower.contains('corrupt') || lower.contains('failed to open')) {
      return 'Corrupted or invalid PDF data: $msg';
    }
    return msg;
  }

  double _pageHeightFor(int index, double maxWidth, double maxHeight) {
    final sz = (index >= 0 && index < _pageSizes.length)
        ? _pageSizes[index]
        : const Size(595.0, 842.0);
    final aspect = sz.width > 0 && sz.height > 0 ? sz.width / sz.height : (595.0 / 842.0);
    if (_fitToPage && maxHeight > 120) {
      final byHeight = maxHeight - 32;
      final byWidth = (maxWidth - 32) / aspect;
      return byHeight < byWidth ? byHeight : byWidth;
    }
    return (maxWidth - 32) / aspect;
  }

  double _pageWidthFor(int index, double maxWidth, double maxHeight) {
    final sz = (index >= 0 && index < _pageSizes.length)
        ? _pageSizes[index]
        : const Size(595.0, 842.0);
    final aspect = sz.width > 0 && sz.height > 0 ? sz.width / sz.height : (595.0 / 842.0);
    final h = _pageHeightFor(index, maxWidth, maxHeight);
    return h * aspect;
  }

  void _onContinuousScroll() {
    if (!_isContinuousMode || _isProgrammaticScroll || !_scrollController.hasClients) {
      return;
    }
    if (_lastViewportWidth <= 0 || _pageCount <= 1) return;

    final offset = _scrollController.offset + 48;
    double acc = 16.0; // top padding
    int visiblePage = 1;
    for (int i = 0; i < _pageCount; i++) {
      final h = _pageHeightFor(i, _lastViewportWidth, _lastViewportHeight) + 16.0;
      if (offset < acc + h) {
        visiblePage = i + 1;
        break;
      }
      acc += h;
      visiblePage = i + 1;
    }

    if (visiblePage != _currentPage) {
      setState(() => _currentPage = visiblePage);
      _renderCache.evictOutsideWindow(visiblePage, keepRadius: 5);
      _ensurePageRendered(visiblePage);
      if (visiblePage + 1 <= _pageCount) _ensurePageRendered(visiblePage + 1);
      if (_selectedFile != null) {
        PdfReaderService.saveReadingProgress(_selectedFile!.path, visiblePage);
      }
    }
  }

  Future<void> _scrollToPage(int page, {bool animate = true}) async {
    if (!_scrollController.hasClients || _lastViewportWidth <= 0) return;
    double targetOffset = 16.0;
    for (int i = 0; i < page - 1 && i < _pageCount; i++) {
      targetOffset += _pageHeightFor(i, _lastViewportWidth, _lastViewportHeight) + 16.0;
    }
    final maxScroll = _scrollController.position.maxScrollExtent;
    final clamped = targetOffset.clamp(0.0, maxScroll);
    _isProgrammaticScroll = true;
    try {
      if (animate) {
        await _scrollController.animateTo(
          clamped,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(clamped);
      }
    } finally {
      _isProgrammaticScroll = false;
    }
  }

  Future<void> _ensurePageRendered(int pageNumber) async {
    final bytes = _pdfBytes;
    if (bytes == null || pageNumber < 1 || pageNumber > _pageCount) return;
    if (_renderCache.isPageCached(pageNumber) ||
        _renderCache.isPageRendering(pageNumber)) {
      return;
    }

    if (PdfReaderScreen.pageRendererOverride != null) {
      final png = await PdfReaderScreen.pageRendererOverride!(
        bytes,
        pageNumber,
        _pageCount,
      );
      if (png != null && png.isNotEmpty) {
        _renderCache.seedPage(pageNumber, png);
        if (mounted) setState(() {});
      }
      return;
    }

    try {
      await _renderCache.renderPage(
        pdfBytes: bytes,
        pageNumber: pageNumber,
        totalPages: _pageCount,
        zoomScale: _zoomLevel,
        title: _fileName,
        password: _pdfPassword,
      );
      if (mounted) setState(() {});
    } catch (_) {
      // MissingPluginException or transient raster failure handled cleanly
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

  void _onPageChanged(int page, {bool scrollToTarget = true}) {
    if (page < 1 || page > _pageCount) return;
    setState(() => _currentPage = page);
    _renderCache.evictOutsideWindow(page, keepRadius: 5);
    _ensurePageRendered(page);
    if (page + 1 <= _pageCount) _ensurePageRendered(page + 1);
    if (page - 1 >= 1) _ensurePageRendered(page - 1);
    if (scrollToTarget && _isContinuousMode) {
      _scrollToPage(page);
    }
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
          if (_selectedFile != null && _pdfBytes != null) ...[
            IconButton(
              icon: const Icon(Icons.edit_document),
              tooltip: 'Edit PDF',
              onPressed: _openInEditor,
            ),
            IconButton(
              icon: const Icon(Icons.share_rounded),
              tooltip: 'Share PDF',
              onPressed: _shareCurrentPdf,
            ),
          ],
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
            onPressed: () {
              final targetPage = _currentPage;
              setState(() => _isContinuousMode = !_isContinuousMode);
              if (_isContinuousMode) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _scrollToPage(targetPage, animate: false);
                });
              }
            },
          ),
          IconButton(
            icon: Icon(
              Icons.grid_view_rounded,
              color: Colors.grey.shade700,
            ),
            tooltip: 'Page Thumbnails',
            onPressed: _showThumbnailsModal,
          ),
          IconButton(
            icon: Icon(
              _fitToPage
                  ? Icons.fit_screen_rounded
                  : Icons.width_normal_rounded,
              color: _fitToPage ? AppColors.primary : Colors.grey.shade700,
            ),
            tooltip: _fitToPage ? 'Fit to Page' : 'Fit to Width',
            onPressed: () => setState(() => _fitToPage = !_fitToPage),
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

  Future<void> _shareCurrentPdf() async {
    if (_selectedFile == null || !_selectedFile!.existsSync()) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(_selectedFile!.path)],
        subject: _fileName ?? 'PDF Document',
      ),
    );
  }

  void _openInEditor() {
    if (_selectedFile == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditPdfScreen(
          initialFile: _selectedFile,
          initialFileName: _fileName,
          initialPage: _currentPage,
          initialPassword: _pdfPassword,
        ),
      ),
    );
  }

  void _showThumbnailsModal() {
    if (_pdfBytes == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.65,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  const Icon(Icons.grid_view_rounded, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Text(
                    'Pages ($_pageCount)',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.7,
                ),
                itemCount: _pageCount,
                itemBuilder: (context, index) {
                  final pageNum = index + 1;
                  final isCurrent = pageNum == _currentPage;
                  return InkWell(
                    onTap: () {
                      Navigator.pop(ctx);
                      _onPageChanged(pageNum);
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isCurrent
                              ? AppColors.primary
                              : const Color(0xFFCBD5E1),
                          width: isCurrent ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(9),
                              ),
                              child: FutureBuilder<Uint8List?>(
                                future: _renderCache.renderThumbnail(
                                  pdfBytes: _pdfBytes!,
                                  pageNumber: pageNum,
                                  totalPages: _pageCount,
                                  password: _pdfPassword,
                                ),
                                builder: (context, snap) {
                                  final bytes = snap.data;
                                  if (bytes != null && bytes.isNotEmpty) {
                                    return Image.memory(
                                      bytes,
                                      fit: BoxFit.contain,
                                    );
                                  }
                                  return const Center(
                                    child: Icon(
                                      Icons.picture_as_pdf_rounded,
                                      color: Colors.black26,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              'Page $pageNum',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: isCurrent
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isCurrent
                                    ? AppColors.primary
                                    : Colors.black87,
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
          ],
        ),
      ),
    );
  }

  Widget _buildRenderedPageContent(int pageNum) {
    final cached = _renderCache.getCachedPage(pageNum);
    if (cached != null && cached.isNotEmpty) {
      return Positioned.fill(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: Image.memory(
            cached,
            fit: BoxFit.contain,
            gaplessPlayback: true,
          ),
        ),
      );
    }

    if (_pdfBytes != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensurePageRendered(pageNum);
      });
    }

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Rendering page $pageNum...',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }

  Widget _buildReaderCanvas() {
    if (_isLoadingDocument) {
      return Container(
        color: const Color(0xFFF3F4F6),
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: AppColors.primary),
              SizedBox(height: 14),
              Text(
                'Opening PDF document...',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1E293B),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_loadErrorMessage != null) {
      return Container(
        color: const Color(0xFFF3F4F6),
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: AppColors.error,
                  size: 40,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Unable to Open PDF',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _loadErrorMessage!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _selectedFile == null
                          ? null
                          : () => _loadFile(
                              _selectedFile!,
                              _fileName ?? 'Document.pdf',
                              _sourceLabel,
                              password: _pdfPassword,
                            ),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Retry'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _chooseFileSource,
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text('Choose Another PDF'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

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
            _lastViewportWidth = constraints.maxWidth;
            _lastViewportHeight = constraints.maxHeight;

            final Widget innerContent = _isContinuousMode
                ? ListView.builder(
                    controller: _scrollController,
                    physics: enableScrollPhysics
                        ? const BouncingScrollPhysics()
                        : const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    itemCount: _pageCount,
                    itemBuilder: (context, index) {
                      final pageNum = index + 1;
                      final pageW = _pageWidthFor(
                        index,
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      final pageH = _pageHeightFor(
                        index,
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      return Center(
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          width: pageW,
                          height: pageH,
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
                              _buildRenderedPageContent(pageNum),
                              Positioned(
                                top: 8,
                                right: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'Page $pageNum',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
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
                      child: Builder(
                        builder: (context) {
                          final idx = (_currentPage - 1).clamp(0, _pageCount - 1);
                          final pageW = _pageWidthFor(
                            idx,
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          final pageH = _pageHeightFor(
                            idx,
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          return Container(
                            width: pageW,
                            height: pageH,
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
                                _buildRenderedPageContent(_currentPage),
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.55),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'Page $_currentPage / $_pageCount',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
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
