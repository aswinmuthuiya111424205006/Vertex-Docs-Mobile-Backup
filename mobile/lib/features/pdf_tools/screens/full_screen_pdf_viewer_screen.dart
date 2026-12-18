import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../shared/widgets/smart_share_export_sheet.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../editor/widgets/editor_tab_panel_bar.dart';
import '../services/pdf_page_render_cache.dart';
import '../services/pdf_reader_service.dart';
import '../services/pdf_sync_recovery_service.dart';
import '../widgets/pdf_search_bar.dart';
import 'edit_pdf_screen.dart';
import 'merge_pdf_screen.dart';
import 'ocr_pdf_screen.dart';
import 'request_signatures_screen.dart';
import 'split_pdf_screen.dart';

enum PdfFitMode { fitWidth, fitPage }

class FullScreenPdfViewerScreen extends StatefulWidget {
  final File? initialFile;
  final DocumentModel? document;
  final String? title;
  final int initialPage;

  const FullScreenPdfViewerScreen({
    super.key,
    this.initialFile,
    this.document,
    this.title,
    this.initialPage = 1,
  });

  @override
  State<FullScreenPdfViewerScreen> createState() =>
      _FullScreenPdfViewerScreenState();
}

class _FullScreenPdfViewerScreenState extends State<FullScreenPdfViewerScreen>
    with TickerProviderStateMixin {
  final PdfPageRenderCache _renderCache = PdfPageRenderCache(
    maxCachedFullPages: 8,
    maxCachedThumbnails: 24,
  );
  final ScrollController _scrollController = ScrollController();
  final TransformationController _transformController =
      TransformationController();
  final TextEditingController _searchController = TextEditingController();
  final GlobalKey _viewportKey = GlobalKey();
  late final AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnimation;

  File? _activeFile;
  DocumentModel? _activeDocument;
  String _displayTitle = 'Document';
  Uint8List? _pdfBytes;
  String? _unlockedPassword;
  bool _isPasswordProtected = false;

  bool _isLoading = true;
  String? _loadError;
  int _pageCount = 1;
  int _currentPage = 1;
  List<Size> _pageSizes = const [];
  List<PdfBookmarkNode> _outlineBookmarks = const [];
  Set<int> _pinnedPages = <int>{};
  bool _isScannedPdf = false;
  bool _dismissedOcrBanner = false;
  bool _isPendingSync = false;
  bool _isSyncingCloud = false;

  // View settings
  bool _isContinuousScroll = true;
  bool _isFullScreenChromeHidden = false;
  PdfFitMode _fitMode = PdfFitMode.fitWidth;
  double _zoomLevel = 1.0;
  final ValueNotifier<double> _zoomNotifier = ValueNotifier<double>(1.0);
  Offset? _doubleTapLocalPos;
  int _pointerCount = 0;
  final Set<int> _activePointers = <int>{};

  // Search state
  bool _isSearching = false;
  List<sf.MatchedItem> _searchMatches = const [];
  int _currentSearchMatchIndex = 0;

  @override
  void initState() {
    super.initState();
    _activeFile = widget.initialFile;
    _activeDocument = widget.document;
    _displayTitle =
        (widget.title ??
                widget.document?.title ??
                widget.initialFile?.uri.pathSegments.last ??
                'PDF Document')
            .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');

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
    _scrollController.addListener(_onVerticalScroll);

    _loadDocument();
  }

  @override
  void dispose() {
    _zoomAnimController.dispose();
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    _scrollController.removeListener(_onVerticalScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _zoomNotifier.dispose();
    _renderCache.clear();
    super.dispose();
  }

  Future<void> _loadDocument({String? password}) async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      File? file = _activeFile;
      if ((file == null || !await file.exists()) &&
          _activeDocument?.storagePath != null) {
        final candidate = File(_activeDocument!.storagePath!);
        if (await candidate.exists()) file = candidate;
      }

      if ((file == null || !await file.exists()) &&
          _activeDocument?.isCloudAvailable == true &&
          mounted) {
        final docProvider = context.read<DocumentProvider>();
        await docProvider.downloadDocumentToLocal(_activeDocument!);
        final updated = docProvider.documents
            .where((d) => d.id == _activeDocument!.id)
            .firstOrNull;
        if (updated?.storagePath != null &&
            File(updated!.storagePath!).existsSync()) {
          _activeDocument = updated;
          file = File(updated.storagePath!);
        }
      }

      if (file == null || !await file.exists()) {
        throw Exception('PDF file not found on device or offline.');
      }
      final length = await file.length();
      if (length == 0) {
        throw Exception('Cannot open PDF: file is empty (0 bytes).');
      }

      final bytes = await file.readAsBytes();
      if (bytes.length < 4 ||
          bytes[0] != 0x25 ||
          bytes[1] != 0x50 ||
          bytes[2] != 0x44 ||
          bytes[3] != 0x46) {
        throw Exception('Invalid PDF document: missing %PDF header signature.');
      }

      sf.PdfDocument sfDoc;
      try {
        sfDoc = await PdfReaderService.loadDocument(file, password: password);
        _unlockedPassword = password;
        _isPasswordProtected = password != null && password.isNotEmpty;
      } on PasswordProtectedException {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _isPasswordProtected = true;
        });
        final entered = await _promptPdfPassword();
        if (entered != null && entered.isNotEmpty) {
          await _loadDocument(password: entered);
        } else if (mounted) {
          setState(() {
            _loadError =
                'This PDF is password-protected. Enter password to view.';
          });
        }
        return;
      }

      final sizes = <Size>[];
      final count = sfDoc.pages.count.clamp(1, 50000);
      bool hasAnySearchableText = false;
      try {
        final extractor = sf.PdfTextExtractor(sfDoc);
        final sampleLimit = count < 3 ? count : 3;
        for (int i = 0; i < count; i++) {
          final p = sfDoc.pages[i];
          sizes.add(Size(p.size.width, p.size.height));
          if (!hasAnySearchableText && i < sampleLimit) {
            final txt = extractor.extractText(
              startPageIndex: i,
              endPageIndex: i,
            );
            if (txt.trim().length >= 15) {
              hasAnySearchableText = true;
            }
          }
        }
      } finally {
        sfDoc.dispose();
      }

      final outline = await PdfReaderService.extractBookmarks(
        file,
        password: _unlockedPassword,
      );
      final pinned = await PdfSyncRecoveryService.getPinnedPages(file.path);
      final savedProgress = widget.initialPage > 1
          ? widget.initialPage
          : await PdfReaderService.getReadingProgress(file.path);
      final pendingSync = await PdfSyncRecoveryService.isPendingSync(file.path);

      _activeFile = file;
      _pdfBytes = bytes;
      _renderCache.clear();

      final startPage = savedProgress.clamp(1, count);
      if (mounted) {
        setState(() {
          _pageCount = count;
          _pageSizes = sizes;
          _outlineBookmarks = outline;
          _pinnedPages = pinned;
          _currentPage = startPage;
          _isScannedPdf = !hasAnySearchableText;
          _isPendingSync = pendingSync;
          _isLoading = false;
        });
      }

      await _renderVisibleWindow(startPage);
      await PdfReaderService.recordRecentDocument(
        filePath: file.path,
        title: _displayTitle,
        pageCount: count,
        lastPageRead: startPage,
      );
      if (startPage > 1) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _jumpToPage(startPage);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  Future<String?> _promptPdfPassword() async {
    final ctrl = TextEditingController();
    bool obscure = true;
    final res = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                color: JmEditorTheme.forestGreen,
              ),
              SizedBox(width: 8),
              Text('Password Required', style: TextStyle(fontSize: 16)),
            ],
          ),
          content: TextField(
            key: const ValueKey('pdf_password_input'),
            controller: ctrl,
            obscureText: obscure,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Enter PDF Password',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setLocalState(() => obscure = !obscure),
              ),
            ),
            onSubmitted: (v) => Navigator.of(ctx).pop(v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: JmEditorTheme.forestGreen,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: const Text('Unlock'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    return res;
  }

  // ---------------------------------------------------------------------------
  // Lazy Page Cache, Zoom & Viewport Layout
  // ---------------------------------------------------------------------------

  Future<void> _renderPage(int pageNumber, {bool force = false}) async {
    if (_pdfBytes == null || pageNumber < 1 || pageNumber > _pageCount) return;
    if (!force &&
        (_renderCache.isPageCached(pageNumber) ||
            _renderCache.isPageRendering(pageNumber))) {
      return;
    }

    final rendered = await _renderCache.renderPage(
      pdfBytes: _pdfBytes!,
      pageNumber: pageNumber,
      totalPages: _pageCount,
      zoomScale: _zoomLevel,
      title: _displayTitle,
      password: _unlockedPassword,
      force: force,
    );
    if (rendered != null && mounted) {
      setState(() {});
    }
  }

  Future<void> _renderVisibleWindow(int centerPage) async {
    _renderCache.evictOutsideWindow(centerPage, keepRadius: 4);
    await _renderPage(centerPage);
    if (centerPage + 1 <= _pageCount) _renderPage(centerPage + 1);
    if (centerPage - 1 >= 1) _renderPage(centerPage - 1);
  }

  Size _displaySizeForPage(
    int pageNumber, {
    required double maxViewportWidth,
    required double maxViewportHeight,
  }) {
    final pdfSize = (_pageSizes.isNotEmpty && pageNumber <= _pageSizes.length)
        ? _pageSizes[pageNumber - 1]
        : const Size(595.28, 841.89);
    final aspect = pdfSize.height > 0
        ? pdfSize.width / pdfSize.height
        : (595.28 / 841.89);

    if (_fitMode == PdfFitMode.fitPage) {
      final availW = (maxViewportWidth - 20).clamp(220.0, 900.0);
      final availH = (maxViewportHeight - 24).clamp(240.0, 1200.0);
      double w = availW;
      double h = w / aspect;
      if (h > availH) {
        h = availH;
        w = h * aspect;
      }
      return Size(w, h);
    }

    // Fit-Width: fills available width nicely in both portrait and landscape
    final w = (maxViewportWidth - 16).clamp(240.0, 820.0);
    final h = (w / aspect).clamp(160.0, 2200.0);
    return Size(w, h);
  }

  void _onVerticalScroll() {
    if (!_isContinuousScroll ||
        !_scrollController.hasClients ||
        _pageCount <= 0) {
      return;
    }
    final viewport = _getViewportSize();
    final probeY = _scrollController.offset + (viewport.height * 0.35);

    double runningY = 12.0;
    int detected = 1;
    for (int p = 1; p <= _pageCount; p++) {
      final sz = _displaySizeForPage(
        p,
        maxViewportWidth: viewport.width,
        maxViewportHeight: viewport.height,
      );
      final itemH = sz.height + 16.0;
      if (probeY < runningY + itemH || p == _pageCount) {
        detected = p;
        break;
      }
      runningY += itemH;
    }

    if (detected != _currentPage) {
      setState(() => _currentPage = detected);
      if (_activeFile != null) {
        PdfReaderService.saveReadingProgress(_activeFile!.path, detected);
      }
      _renderVisibleWindow(detected);
    }
  }

  void _jumpToPage(int targetPage) {
    final clamped = targetPage.clamp(1, _pageCount);
    setState(() => _currentPage = clamped);
    if (_activeFile != null) {
      PdfReaderService.saveReadingProgress(_activeFile!.path, clamped);
    }
    _renderVisibleWindow(clamped);

    if (_isContinuousScroll && _scrollController.hasClients) {
      final viewport = _getViewportSize();
      double offset = 12.0;
      for (int p = 1; p < clamped; p++) {
        offset +=
            _displaySizeForPage(
              p,
              maxViewportWidth: viewport.width,
              maxViewportHeight: viewport.height,
            ).height +
            16.0;
      }
      _scrollController.animateTo(
        offset.clamp(0.0, _scrollController.position.maxScrollExtent),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Size _getViewportSize() {
    final box = _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) return box.size;
    return MediaQuery.of(context).size;
  }

  void _onTransformChanged() => _syncZoomFromController();

  void _syncZoomFromController({bool rebuild = false}) {
    final scale = _transformController.value.getMaxScaleOnAxis().clamp(
      1.0,
      4.0,
    );
    _zoomNotifier.value = scale;
    if ((scale - _zoomLevel).abs() > 0.02) {
      _zoomLevel = scale;
      if (rebuild && mounted) setState(() {});
    }
  }

  void _setZoomLevelImmediate(double newZoom) {
    final clamped = newZoom.clamp(1.0, 4.0);
    _zoomAnimController.stop();
    if (clamped <= 1.01) {
      _transformController.value = Matrix4.identity();
    } else {
      final viewport = _getViewportSize();
      final center = Offset(viewport.width / 2, viewport.height / 2);
      final oldScale = _transformController.value.getMaxScaleOnAxis();
      final factor = clamped / (oldScale > 0 ? oldScale : 1.0);
      final target = _transformController.value.clone()
        ..translateByDouble(center.dx, center.dy, 0, 1)
        ..scaleByDouble(factor, factor, 1, 1)
        ..translateByDouble(-center.dx, -center.dy, 0, 1);
      _transformController.value = target;
    }
    setState(() {
      _zoomLevel = clamped;
      _zoomNotifier.value = clamped;
    });
  }

  void _handleDoubleTapZoom() {
    final targetScale = _zoomLevel > 1.35 ? 1.0 : 2.0;
    final begin = _transformController.value;
    final Matrix4 end;
    if (targetScale <= 1.01) {
      end = Matrix4.identity();
    } else {
      final viewport = _getViewportSize();
      final focal =
          _doubleTapLocalPos ?? Offset(viewport.width / 2, viewport.height / 2);
      final maxTx = viewport.width * (targetScale - 1.0);
      final maxTy = viewport.height * (targetScale - 1.0);
      final tx = (-focal.dx * (targetScale - 1.0)).clamp(-maxTx, 0.0);
      final ty = (-focal.dy * (targetScale - 1.0)).clamp(-maxTy, 0.0);
      end = Matrix4.identity()
        ..translateByDouble(tx, ty, 0, 1)
        ..scaleByDouble(targetScale, targetScale, 1, 1);
    }
    _zoomAnimation = Matrix4Tween(begin: begin, end: end).animate(
      CurvedAnimation(parent: _zoomAnimController, curve: Curves.easeOutCubic),
    );
    _zoomAnimController.forward(from: 0);
  }

  void _setFitModePreservingPosition(PdfFitMode nextMode) {
    if (_fitMode == nextMode) return;
    final pageToPreserve = _currentPage;
    setState(() => _fitMode = nextMode);
    if (_isContinuousScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _jumpToPage(pageToPreserve);
      });
    }
  }

  void _toggleScrollModePreservingState() {
    final pageToPreserve = _currentPage;
    setState(() => _isContinuousScroll = !_isContinuousScroll);
    if (_isContinuousScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _jumpToPage(pageToPreserve);
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Search, Bookmarks, Thumbnails & Edit PDF Menu
  // ---------------------------------------------------------------------------

  void _performSearch(String query) {
    final q = query.trim();
    if (_pdfBytes == null || q.isEmpty) {
      setState(() {
        _searchMatches = const [];
        _currentSearchMatchIndex = 0;
      });
      return;
    }
    try {
      final doc = _unlockedPassword != null && _unlockedPassword!.isNotEmpty
          ? sf.PdfDocument(inputBytes: _pdfBytes!, password: _unlockedPassword)
          : sf.PdfDocument(inputBytes: _pdfBytes!);
      final matches = sf.PdfTextExtractor(doc).findText([q]);
      doc.dispose();
      setState(() {
        _searchMatches = matches;
        _currentSearchMatchIndex = 0;
      });
      if (matches.isNotEmpty) {
        _jumpToPage(matches.first.pageIndex + 1);
      }
    } catch (_) {
      setState(() {
        _searchMatches = const [];
        _currentSearchMatchIndex = 0;
      });
    }
  }

  Future<void> _toggleCurrentPageBookmark() async {
    if (_activeFile == null) return;
    final updated = await PdfSyncRecoveryService.togglePinnedPage(
      _activeFile!.path,
      _currentPage,
    );
    if (mounted) {
      setState(() => _pinnedPages = updated);
    }
  }

  void _showBookmarksAndOutlineSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.7,
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Bookmarks & Outline',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      await _toggleCurrentPageBookmark();
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    icon: Icon(
                      _pinnedPages.contains(_currentPage)
                          ? Icons.bookmark_remove_rounded
                          : Icons.bookmark_add_rounded,
                    ),
                    label: Text(
                      _pinnedPages.contains(_currentPage)
                          ? 'Remove Page $_currentPage'
                          : 'Bookmark Page $_currentPage',
                    ),
                  ),
                ],
              ),
              const Divider(),
              Expanded(
                child: ListView(
                  children: [
                    if (_pinnedPages.isNotEmpty) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          'Pinned Pages',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                      ...(_pinnedPages.toList()..sort()).map(
                        (p) => ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.bookmark_rounded,
                            color: JmEditorTheme.forestGreen,
                          ),
                          title: Text('Page $p'),
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _jumpToPage(p);
                          },
                        ),
                      ),
                      const Divider(),
                    ],
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        'Document Outline',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                    if (_outlineBookmarks.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          'No embedded outline/table of contents found in this PDF.',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      )
                    else
                      ..._buildOutlineTiles(ctx, _outlineBookmarks, 0),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildOutlineTiles(
    BuildContext sheetCtx,
    List<PdfBookmarkNode> nodes,
    int depth,
  ) {
    final widgets = <Widget>[];
    for (final node in nodes) {
      widgets.add(
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.only(left: 8.0 + depth * 16.0, right: 8),
          leading: const Icon(Icons.segment_rounded, size: 16),
          title: Text(node.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Text(
            'p.${node.destinationPage}',
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
          onTap: () {
            Navigator.of(sheetCtx).pop();
            _jumpToPage(node.destinationPage);
          },
        ),
      );
      if (node.children.isNotEmpty) {
        widgets.addAll(_buildOutlineTiles(sheetCtx, node.children, depth + 1));
      }
    }
    return widgets;
  }

  void _showThumbnailsDrawer() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.72,
          ),
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Pages ($_pageCount)',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _openInEditor(
                        tab: EditorTab.pages,
                        action: 'pageManager',
                      );
                    },
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Manage Pages'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.72,
                  ),
                  itemCount: _pageCount,
                  itemBuilder: (context, idx) {
                    final pageNum = idx + 1;
                    final isCurrent = pageNum == _currentPage;
                    final thumb =
                        _renderCache.getCachedThumbnail(pageNum) ??
                        _renderCache.getCachedPage(pageNum);
                    if (thumb == null && _pdfBytes != null) {
                      _renderCache
                          .renderThumbnail(
                            pdfBytes: _pdfBytes!,
                            pageNumber: pageNum,
                            totalPages: _pageCount,
                            password: _unlockedPassword,
                          )
                          .then((bytes) {
                            if (bytes != null && ctx.mounted) {
                              (ctx as Element).markNeedsBuild();
                            }
                          });
                    }
                    return InkWell(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _jumpToPage(pageNum);
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isCurrent
                                ? JmEditorTheme.forestGreen
                                : const Color(0xFFCBD5E1),
                            width: isCurrent ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(6),
                                ),
                                child: thumb != null
                                    ? Image.memory(
                                        thumb,
                                        fit: BoxFit.cover,
                                        width: double.infinity,
                                      )
                                    : const Center(
                                        child: Icon(
                                          Icons.picture_as_pdf_outlined,
                                          color: Colors.grey,
                                        ),
                                      ),
                              ),
                            ),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              color: isCurrent
                                  ? JmEditorTheme.forestGreen
                                  : const Color(0xFFF1F5F9),
                              child: Text(
                                '$pageNum',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: isCurrent
                                      ? Colors.white
                                      : const Color(0xFF334155),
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
      ),
    );
  }

  void _showEditPdfActionMenu() {
    final options = <_EditMenuOption>[
      _EditMenuOption(
        keyId: 'edit_opt_text_images',
        icon: Icons.edit_document,
        title: 'Edit Text & Images',
        subtitle: 'Cover-replace selectable text or add images',
        onTap: () =>
            _openInEditor(tab: EditorTab.format, action: 'editTextImages'),
      ),
      _EditMenuOption(
        keyId: 'edit_opt_add_text',
        icon: Icons.text_fields_rounded,
        title: 'Add Text',
        subtitle: 'Place styled text box on page $_currentPage',
        onTap: () => _openInEditor(tab: EditorTab.insert, action: 'addText'),
      ),
      _EditMenuOption(
        keyId: 'edit_opt_add_image',
        icon: Icons.add_photo_alternate_outlined,
        title: 'Add Image',
        subtitle: 'Insert logo or photo from gallery/files',
        onTap: () => _openInEditor(tab: EditorTab.insert, action: 'addImage'),
      ),
      _EditMenuOption(
        keyId: 'edit_opt_signature',
        icon: Icons.draw_rounded,
        title: 'Add Signature',
        subtitle: 'Draw and place signature on document',
        onTap: () => _openInEditor(tab: EditorTab.sign, action: 'addSignature'),
      ),
      _EditMenuOption(
        keyId: 'edit_opt_highlight',
        icon: Icons.highlight_rounded,
        title: 'Highlight',
        subtitle: 'Add transparent highlight annotation',
        onTap: () =>
            _openInEditor(tab: EditorTab.annotate, action: 'highlight'),
      ),
      _EditMenuOption(
        keyId: 'edit_opt_underline',
        icon: Icons.format_underlined_rounded,
        title: 'Underline',
        subtitle: 'Underline important clauses',
        onTap: () =>
            _openInEditor(tab: EditorTab.annotate, action: 'underline'),
      ),
      _EditMenuOption(
        keyId: 'edit_opt_strikethrough',
        icon: Icons.strikethrough_s_rounded,
        title: 'Strikethrough',
        subtitle: 'Strike out outdated lines',
        onTap: () =>
            _openInEditor(tab: EditorTab.annotate, action: 'strikethrough'),
      ),
      _EditMenuOption(
        keyId: 'edit_opt_draw',
        icon: Icons.brush_rounded,
        title: 'Draw / Annotate',
        subtitle: 'Freehand pen, shapes & arrows',
        onTap: () => _openInEditor(tab: EditorTab.annotate, action: 'draw'),
      ),
      _EditMenuOption(
        keyId: 'edit_opt_comments',
        icon: Icons.comment_outlined,
        title: 'Comments',
        subtitle: 'Add sticky note comments',
        onTap: () => _openInEditor(tab: EditorTab.annotate, action: 'comment'),
      ),
      _EditMenuOption(
        keyId: 'edit_opt_fill_sign',
        icon: Icons.dynamic_form_rounded,
        title: 'Fill & Sign',
        subtitle: 'AcroForm fields, checkboxes & dates',
        onTap: () => _openInEditor(tab: EditorTab.insert, action: 'fillSign'),
      ),
      _EditMenuOption(
        keyId: 'edit_opt_more_tools',
        icon: Icons.build_circle_outlined,
        title: 'More Tools',
        subtitle: 'Merge, Split, Rotate, Delete, Extract & OCR',
        onTap: _showMoreToolsSheet,
      ),
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.78,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.edit_note_rounded,
                    color: JmEditorTheme.forestGreen,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Edit PDF',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.98,
                  ),
                  itemCount: options.length,
                  itemBuilder: (_, i) {
                    final o = options[i];
                    return InkWell(
                      key: ValueKey(o.keyId),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        o.onTap();
                      },
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F8F5),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFDCE7DF)),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              o.icon,
                              size: 22,
                              color: JmEditorTheme.forestGreen,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              o.title,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1E293B),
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
      ),
    );
  }

  void _showMoreToolsSheet() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.auto_awesome_mosaic_rounded),
              title: const Text(
                'Page Manager (Rotate / Reorder / Delete / Extract)',
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _openInEditor(tab: EditorTab.pages, action: 'pageManager');
              },
            ),
            ListTile(
              leading: const Icon(Icons.merge_type_rounded),
              title: const Text('Merge PDFs'),
              onTap: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MergePdfScreen(
                      initialFiles: _activeFile != null
                          ? [_activeFile!]
                          : const [],
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.call_split_rounded),
              title: const Text('Split / Extract Pages'),
              onTap: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SplitPdfScreen(
                      initialFile: _activeFile,
                      initialFileName: _activeFile?.uri.pathSegments.last,
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.document_scanner_rounded),
              title: const Text('Run OCR (Make Searchable PDF)'),
              onTap: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => OcrPdfScreen(
                      initialFile: _activeFile,
                      initialFileName: _activeFile?.uri.pathSegments.last,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openInEditor({required EditorTab tab, String? action}) async {
    if (_activeFile == null) return;
    final updatedFile = await Navigator.of(context).push<File>(
      MaterialPageRoute(
        builder: (_) => EditPdfScreen(
          initialFile: _activeFile,
          initialFileName: _activeFile!.uri.pathSegments.last.isNotEmpty
              ? _activeFile!.uri.pathSegments.last
              : '$_displayTitle.pdf',
          initialDocument: _activeDocument,
          initialTab: tab,
          initialAction: action,
          initialPage: _currentPage,
          initialPassword: _unlockedPassword,
        ),
      ),
    );
    if (updatedFile != null && await updatedFile.exists() && mounted) {
      _activeFile = updatedFile;
      await _loadDocument(password: _unlockedPassword);
    }
  }

  // ---------------------------------------------------------------------------
  // Cloud Sync, Save As, Rename, Duplicate, Share, Print
  // ---------------------------------------------------------------------------

  Future<void> _syncToCloud() async {
    if (_activeDocument == null || !mounted) return;
    final provider = context.read<DocumentProvider>();
    setState(() => _isSyncingCloud = true);
    try {
      final synced = await PdfSyncRecoveryService.syncToCloud(
        document: _activeDocument!,
        provider: provider,
      );
      if (mounted && synced != null) {
        setState(() {
          _activeDocument = synced;
          _isPendingSync = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Synced PDF to Cloud Vault')),
        );
      }
    } catch (e) {
      if (_activeFile != null) {
        await PdfSyncRecoveryService.markPendingSync(_activeFile!.path);
      }
      if (mounted) {
        setState(() => _isPendingSync = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Offline / queued for sync ($e)')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncingCloud = false);
    }
  }

  Future<void> _saveAsOrDuplicate({bool duplicate = false}) async {
    if (_activeFile == null) return;
    final ctrl = TextEditingController(
      text: duplicate ? '$_displayTitle (Copy)' : _displayTitle,
    );
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(duplicate ? 'Duplicate PDF' : 'Save PDF As'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Filename',
            suffixText: '.pdf',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName == null || newName.isEmpty || !mounted) return;

    final userId = context.read<AuthProvider>().currentUser?.id;
    final copyDoc = await PdfSyncRecoveryService.saveAsCopy(
      sourceFile: _activeFile!,
      newTitle: newName,
      userId: userId,
    );
    if (!mounted) return;
    await context.read<DocumentProvider>().addDocument(copyDoc);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved "${copyDoc.fileName}" to Local Vault')),
    );
  }

  Future<void> _showSelectablePageTextSheet() async {
    if (_pdfBytes == null || !mounted) return;
    String extracted = '';
    try {
      final doc = sf.PdfDocument(inputBytes: _pdfBytes!);
      final idx = (_currentPage - 1).clamp(0, doc.pages.count - 1);
      extracted = sf.PdfTextExtractor(doc)
          .extractText(startPageIndex: idx, endPageIndex: idx)
          .trim();
      doc.dispose();
    } catch (_) {
      extracted = '';
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.65,
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Select & Copy Text — Page $_currentPage',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: JmEditorTheme.forestGreen,
                      ),
                    ),
                  ),
                  if (extracted.isNotEmpty)
                    TextButton.icon(
                      icon: const Icon(Icons.copy_all_rounded, size: 18),
                      label: const Text('Copy All'),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: extracted));
                        Navigator.of(ctx).pop();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Copied page $_currentPage text to clipboard',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (extracted.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'No selectable text found on this page (it may be scanned or image-based).',
                        style: TextStyle(fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: JmEditorTheme.forestGreen,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.document_scanner_rounded),
                        label: const Text('Run OCR to Extract Text'),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          if (_activeFile != null) {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => OcrPdfScreen(
                                  initialFile: _activeFile,
                                  initialFileName:
                                      _activeFile!.uri.pathSegments.last,
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                )
              else
                Expanded(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      extracted,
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

  void _showMoreMenu() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.text_fields_rounded),
              title: const Text('Select / Copy Page Text'),
              onTap: () {
                Navigator.of(ctx).pop();
                _showSelectablePageTextSheet();
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Save As / Duplicate'),
              onTap: () {
                Navigator.of(ctx).pop();
                _saveAsOrDuplicate(duplicate: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.cloud_sync_rounded),
              title: const Text('Sync to Cloud Vault'),
              onTap: () {
                Navigator.of(ctx).pop();
                _syncToCloud();
              },
            ),
            ListTile(
              leading: const Icon(Icons.document_scanner_rounded),
              title: const Text('Run OCR (Make Searchable)'),
              onTap: () {
                Navigator.of(ctx).pop();
                if (_activeFile != null) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => OcrPdfScreen(
                        initialFile: _activeFile,
                        initialFileName: _activeFile!.uri.pathSegments.last,
                      ),
                    ),
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_rounded),
              title: const Text('Share & Export'),
              onTap: () {
                Navigator.of(ctx).pop();
                if (_activeFile != null) {
                  SmartShareExportSheet.show(
                    context,
                    file: _activeFile!,
                    document: _activeDocument,
                    title: _displayTitle,
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.draw_rounded),
              title: const Text('Request Signature'),
              onTap: () {
                Navigator.of(ctx).pop();
                if (_activeFile != null) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RequestSignaturesScreen(
                        initialFile: _activeFile!,
                        initialFileName: _activeFile!.uri.pathSegments.last,
                        initialDocumentId:
                            _activeDocument?.isCloudAvailable == true
                            ? _activeDocument!.id
                            : null,
                      ),
                    ),
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.print_rounded),
              title: const Text('Print'),
              onTap: () async {
                Navigator.of(ctx).pop();
                if (_pdfBytes != null) {
                  await Printing.layoutPdf(onLayout: (_) async => _pdfBytes!);
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new_rounded),
              title: const Text('Open with Another App'),
              onTap: () {
                Navigator.of(ctx).pop();
                if (_activeFile != null) {
                  UniversalDocumentOpener.openWithAnotherApp(
                    context,
                    file: _activeFile!,
                    title: _displayTitle,
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showPageJumpDialog() {
    final ctrl = TextEditingController(text: '$_currentPage');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Jump to Page (1–$_pageCount)'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          onSubmitted: (v) {
            final p = int.tryParse(v);
            Navigator.of(ctx).pop();
            if (p != null) _jumpToPage(p);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final p = int.tryParse(ctrl.text);
              Navigator.of(ctx).pop();
              if (p != null) _jumpToPage(p);
            },
            child: const Text('Go'),
          ),
        ],
      ),
    ).then((_) => ctrl.dispose());
  }

  String _syncBadgeLabel() {
    if (_isSyncingCloud) return 'Syncing...';
    if (_isPendingSync) return 'Pending Sync';
    if (_isPasswordProtected) return 'Unlocked';
    if (_activeDocument?.syncStatus == SyncStatus.synced) return 'Cloud Synced';
    return 'Local Vault';
  }

  // ---------------------------------------------------------------------------
  // Build UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isFullScreenChromeHidden,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFullScreenChromeHidden) {
          setState(() => _isFullScreenChromeHidden = false);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFE5E7EB),
        appBar: _isFullScreenChromeHidden
            ? null
            : AppBar(
                backgroundColor: AppColors.surface,
                foregroundColor: AppColors.text,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                bottom: const PreferredSize(
                  preferredSize: Size.fromHeight(1),
                  child: Divider(height: 1, color: AppColors.border),
                ),
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).pop(),
                ),
                titleSpacing: 0,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'VERTEX',
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            _displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '${_syncBadgeLabel()} • Page $_currentPage / $_pageCount',
                      style: const TextStyle(
                        fontSize: 10,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    key: const ValueKey('pdf_viewer_search_btn'),
                    icon: const Icon(Icons.search_rounded),
                    tooltip: 'Search PDF',
                    onPressed: () =>
                        setState(() => _isSearching = !_isSearching),
                  ),
                  IconButton(
                    key: const ValueKey('pdf_viewer_save_btn'),
                    icon: const Icon(Icons.download_rounded),
                    tooltip: 'Save Copy',
                    onPressed: _activeFile == null
                        ? null
                        : () => _saveAsOrDuplicate(duplicate: false),
                  ),
                  IconButton(
                    key: const ValueKey('pdf_viewer_share_btn'),
                    icon: const Icon(Icons.share_rounded),
                    tooltip: 'Share & Export',
                    onPressed: _activeFile == null
                        ? null
                        : () => SmartShareExportSheet.show(
                            context,
                            file: _activeFile!,
                            document: _activeDocument,
                            title: _displayTitle,
                          ),
                  ),
                  IconButton(
                    key: const ValueKey('pdf_viewer_more_btn'),
                    icon: const Icon(Icons.more_vert_rounded),
                    tooltip: 'More Options',
                    onPressed: _showMoreMenu,
                  ),
                ],
              ),
        floatingActionButton: (_isLoading || _loadError != null)
            ? null
            : _isFullScreenChromeHidden
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF020B07).withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      '$_currentPage/$_pageCount • ${(_zoomLevel * 100).round()}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  FloatingActionButton.small(
                    key: const ValueKey('pdf_viewer_exit_fullscreen_btn'),
                    backgroundColor: const Color(0xFF020B07)
                        .withValues(alpha: 0.78),
                    foregroundColor: Colors.white,
                    tooltip: 'Exit Full Screen',
                    onPressed: () =>
                        setState(() => _isFullScreenChromeHidden = false),
                    child: const Icon(Icons.fullscreen_exit_rounded),
                  ),
                ],
              )
            : null,
        body: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: JmEditorTheme.emerald),
              )
            : _loadError != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 48,
                        color: Colors.redAccent,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _loadError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.text,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: () =>
                            _loadDocument(password: _unlockedPassword),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              )
            : Column(
                children: [
                  if (_isSearching && !_isFullScreenChromeHidden)
                    PdfSearchBar(
                      controller: _searchController,
                      totalMatches: _searchMatches.length,
                      currentMatchIndex: _currentSearchMatchIndex,
                      onQueryChanged: _performSearch,
                      onPreviousMatch: () {
                        if (_searchMatches.isEmpty) return;
                        setState(() {
                          _currentSearchMatchIndex =
                              (_currentSearchMatchIndex -
                                  1 +
                                  _searchMatches.length) %
                              _searchMatches.length;
                        });
                        _jumpToPage(
                          _searchMatches[_currentSearchMatchIndex].pageIndex +
                              1,
                        );
                      },
                      onNextMatch: () {
                        if (_searchMatches.isEmpty) return;
                        setState(() {
                          _currentSearchMatchIndex =
                              (_currentSearchMatchIndex + 1) %
                              _searchMatches.length;
                        });
                        _jumpToPage(
                          _searchMatches[_currentSearchMatchIndex].pageIndex +
                              1,
                        );
                      },
                      onClose: () => setState(() {
                        _isSearching = false;
                        _searchMatches = const [];
                        _searchController.clear();
                      }),
                    ),
                  if (_isScannedPdf &&
                      !_dismissedOcrBanner &&
                      !_isFullScreenChromeHidden)
                    Container(
                      key: const ValueKey('pdf_scanned_ocr_banner'),
                      width: double.infinity,
                      decoration: const BoxDecoration(
                        color: AppColors.primarySoft,
                        border: Border(
                          bottom: BorderSide(color: AppColors.border),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.document_scanner_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Scanned PDF without searchable text.',
                              style: TextStyle(
                                color: AppColors.text,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              if (_activeFile == null) return;
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => OcrPdfScreen(
                                    initialFile: _activeFile,
                                    initialFileName:
                                        _activeFile!.uri.pathSegments.last,
                                  ),
                                ),
                              );
                            },
                            child: const Text(
                              'Run OCR',
                              style: TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: AppColors.textSecondary,
                            ),
                            onPressed: () =>
                                setState(() => _dismissedOcrBanner = true),
                          ),
                        ],
                      ),
                    ),
                  Expanded(child: _buildPdfCanvas()),
                  if (!_isFullScreenChromeHidden) _buildBottomBar(),
                ],
              ),
      ),
    );
  }

  Widget _buildPdfCanvas() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;
        final allowPan = _pointerCount >= 2 || _zoomLevel > 1.02;

        return Listener(
          onPointerDown: (e) {
            _activePointers.add(e.pointer);
            if ((_activePointers.length >= 2) != (_pointerCount >= 2)) {
              setState(() => _pointerCount = _activePointers.length);
            } else {
              _pointerCount = _activePointers.length;
            }
          },
          onPointerUp: (e) {
            _activePointers.remove(e.pointer);
            if ((_activePointers.length >= 2) != (_pointerCount >= 2)) {
              setState(() => _pointerCount = _activePointers.length);
            } else {
              _pointerCount = _activePointers.length;
            }
          },
          onPointerCancel: (e) {
            _activePointers.remove(e.pointer);
            _pointerCount = _activePointers.length;
          },
          child: Container(
            key: _viewportKey,
            color: const Color(0xFFE5E7EB),
            child: InteractiveViewer(
              transformationController: _transformController,
              minScale: 1.0,
              maxScale: 4.0,
              panEnabled: allowPan,
              scaleEnabled: true,
              child: _isContinuousScroll
                  ? ListView.builder(
                      controller: _scrollController,
                      padding: EdgeInsets.only(
                        top: 10,
                        bottom: _isFullScreenChromeHidden ? 24 : 96,
                      ),
                      physics: allowPan
                          ? const NeverScrollableScrollPhysics()
                          : const BouncingScrollPhysics(),
                      itemCount: _pageCount,
                      itemBuilder: (_, idx) => _buildPageCard(
                        idx + 1,
                        maxViewportWidth: maxW,
                        maxViewportHeight: maxH,
                      ),
                    )
                  : Center(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.only(
                          top: 10,
                          bottom: _isFullScreenChromeHidden ? 24 : 84,
                        ),
                        child: _buildPageCard(
                          _currentPage,
                          maxViewportWidth: maxW,
                          maxViewportHeight: maxH,
                        ),
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPageCard(
    int pageNumber, {
    required double maxViewportWidth,
    required double maxViewportHeight,
  }) {
    if (!_renderCache.isPageCached(pageNumber) &&
        !_renderCache.isPageRendering(pageNumber)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _renderPage(pageNumber);
      });
    }

    final displaySize = _displaySizeForPage(
      pageNumber,
      maxViewportWidth: maxViewportWidth,
      maxViewportHeight: maxViewportHeight,
    );
    final rawPdfSize =
        (_pageSizes.isNotEmpty && pageNumber <= _pageSizes.length)
        ? _pageSizes[pageNumber - 1]
        : const Size(595.28, 841.89);
    final scaleX = rawPdfSize.width > 0
        ? displaySize.width / rawPdfSize.width
        : 1.0;
    final scaleY = rawPdfSize.height > 0
        ? displaySize.height / rawPdfSize.height
        : 1.0;

    final pageMatches = _searchMatches
        .where((m) => m.pageIndex == pageNumber - 1)
        .toList();
    final rasterBytes = _renderCache.getCachedPage(pageNumber);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        child: GestureDetector(
          onTap: () => setState(
            () => _isFullScreenChromeHidden = !_isFullScreenChromeHidden,
          ),
          onDoubleTapDown: (d) {
            final box =
                _viewportKey.currentContext?.findRenderObject() as RenderBox?;
            _doubleTapLocalPos = box != null
                ? box.globalToLocal(d.globalPosition)
                : d.localPosition;
          },
          onDoubleTap: _handleDoubleTapZoom,
          child: Container(
            width: displaySize.width,
            height: displaySize.height,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: const Color(0xFFD1D5DB), width: 0.6),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1E000000),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: rasterBytes != null
                      ? Image.memory(
                          rasterBytes,
                          fit: BoxFit.fill,
                          width: displaySize.width,
                          height: displaySize.height,
                          gaplessPlayback: true,
                        )
                      : const Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: JmEditorTheme.emerald,
                            ),
                          ),
                        ),
                ),
                // Search highlight boxes in genuine scaled PDF coordinates
                for (int i = 0; i < pageMatches.length; i++)
                  Positioned(
                    left: pageMatches[i].bounds.left * scaleX,
                    top: pageMatches[i].bounds.top * scaleY,
                    width: (pageMatches[i].bounds.width * scaleX).clamp(
                      8.0,
                      displaySize.width,
                    ),
                    height: (pageMatches[i].bounds.height * scaleY).clamp(
                      8.0,
                      displaySize.height,
                    ),
                    child: IgnorePointer(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.42),
                          border: Border.all(
                            color: Colors.deepOrange,
                            width: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildViewerActionItem({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: JmEditorTheme.forestGreen),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.border)),
          boxShadow: [
            BoxShadow(
              color: Color(0x12000000),
              blurRadius: 10,
              offset: Offset(0, -2),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Compact Page Navigation & Zoom Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: 'Previous Page',
                      icon: const Icon(
                        Icons.chevron_left_rounded,
                        color: AppColors.text,
                      ),
                      onPressed: _currentPage > 1
                          ? () => _jumpToPage(_currentPage - 1)
                          : null,
                    ),
                    InkWell(
                      key: const ValueKey('pdf_viewer_page_jump_btn'),
                      onTap: _showPageJumpDialog,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Text(
                          'Page $_currentPage / $_pageCount',
                          style: const TextStyle(
                            color: AppColors.text,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: 'Next Page',
                      icon: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.text,
                      ),
                      onPressed: _currentPage < _pageCount
                          ? () => _jumpToPage(_currentPage + 1)
                          : null,
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 34,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: 'Zoom Out',
                      icon: const Icon(
                        Icons.zoom_out_rounded,
                        size: 19,
                        color: AppColors.text,
                      ),
                      onPressed: () =>
                          _setZoomLevelImmediate(_zoomLevel - 0.25),
                    ),
                    InkWell(
                      key: const ValueKey('pdf_viewer_zoom_reset_btn'),
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => _setZoomLevelImmediate(1.0),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 4,
                        ),
                        child: ValueListenableBuilder<double>(
                          valueListenable: _zoomNotifier,
                          builder: (_, z, _) => Text(
                            '${(z * 100).round()}%',
                            style: const TextStyle(
                              color: AppColors.text,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 34,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: 'Zoom In',
                      icon: const Icon(
                        Icons.zoom_in_rounded,
                        size: 19,
                        color: AppColors.text,
                      ),
                      onPressed: () =>
                          _setZoomLevelImmediate(_zoomLevel + 0.25),
                    ),
                    const SizedBox(width: 4),
                    _FitModeButton(
                      key: const ValueKey('pdf_viewer_fit_width_btn'),
                      label: 'Width',
                      active: _fitMode == PdfFitMode.fitWidth,
                      onTap: () =>
                          _setFitModePreservingPosition(PdfFitMode.fitWidth),
                    ),
                    const SizedBox(width: 4),
                    _FitModeButton(
                      key: const ValueKey('pdf_viewer_fit_page_btn'),
                      label: 'Page',
                      active: _fitMode == PdfFitMode.fitPage,
                      onTap: () =>
                          _setFitModePreservingPosition(PdfFitMode.fitPage),
                    ),
                    IconButton(
                      key: const ValueKey('pdf_viewer_thumbnails_btn'),
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.grid_view_rounded,
                        size: 19,
                        color: AppColors.text,
                      ),
                      tooltip: 'Page Grid',
                      onPressed: _showThumbnailsDrawer,
                    ),
                    IconButton(
                      key: const ValueKey('pdf_viewer_scroll_mode_btn'),
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        _isContinuousScroll
                            ? Icons.view_day_rounded
                            : Icons.crop_portrait_rounded,
                        size: 19,
                        color: AppColors.text,
                      ),
                      tooltip: _isContinuousScroll
                          ? 'Single Page View'
                          : 'Continuous Scroll',
                      onPressed: _toggleScrollModePreservingState,
                    ),
                    IconButton(
                      key: const ValueKey('pdf_viewer_bookmarks_btn'),
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        _pinnedPages.contains(_currentPage)
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        size: 19,
                        color: _pinnedPages.contains(_currentPage)
                            ? JmEditorTheme.emerald
                            : AppColors.text,
                      ),
                      tooltip: 'Bookmarks & Outline',
                      onPressed: _showBookmarksAndOutlineSheet,
                    ),
                    IconButton(
                      key: const ValueKey('pdf_viewer_fullscreen_btn'),
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.fullscreen_rounded,
                        size: 20,
                        color: AppColors.text,
                      ),
                      tooltip: 'Full Screen',
                      onPressed: () =>
                          setState(() => _isFullScreenChromeHidden = true),
                    ),
                  ],
                ),
              ),
            ),
            // 5-Action Primary Bottom Toolbar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Row(
                children: [
                  _buildViewerActionItem(
                    key: const ValueKey('pdf_viewer_action_edit'),
                    icon: Icons.edit_outlined,
                    label: 'Edit',
                    onTap: () => _openInEditor(tab: EditorTab.format),
                  ),
                  _buildViewerActionItem(
                    key: const ValueKey('pdf_viewer_action_annotate'),
                    icon: Icons.brush_outlined,
                    label: 'Annotate',
                    onTap: () => _openInEditor(tab: EditorTab.annotate),
                  ),
                  _buildViewerActionItem(
                    key: const ValueKey('pdf_viewer_action_insert'),
                    icon: Icons.add_box_outlined,
                    label: 'Insert',
                    onTap: () => _openInEditor(tab: EditorTab.insert),
                  ),
                  _buildViewerActionItem(
                    key: const ValueKey('pdf_viewer_action_fill_sign'),
                    icon: Icons.draw_outlined,
                    label: 'Fill & Sign',
                    onTap: () => _openInEditor(tab: EditorTab.sign),
                  ),
                  _buildViewerActionItem(
                    key: const ValueKey('pdf_viewer_edit_pdf_fab'),
                    icon: Icons.more_horiz_rounded,
                    label: 'More',
                    onTap: _showEditPdfActionMenu,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FitModeButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _FitModeButton({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? JmEditorTheme.forestGreen : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? JmEditorTheme.emerald : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : AppColors.text,
          ),
        ),
      ),
    );
  }
}

class _EditMenuOption {
  final String keyId;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _EditMenuOption({
    required this.keyId,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
}
