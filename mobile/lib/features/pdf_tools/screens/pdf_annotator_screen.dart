import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../models/pdf_annotation_model.dart';
import '../services/pdf_annotator_engine.dart';
import '../services/pdf_page_render_cache.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for creating, previewing, and saving rich PDF annotations.
class PdfAnnotatorScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PdfAnnotatorScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<PdfAnnotatorScreen> createState() => _PdfAnnotatorScreenState();
}

class _PdfAnnotatorScreenState extends State<PdfAnnotatorScreen> {
  final PdfPageRenderCache _renderCache = PdfPageRenderCache(
    maxCachedFullPages: 8,
    maxCachedThumbnails: 16,
  );
  final TransformationController _transformController =
      TransformationController();

  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 1;
  String _sourceLabel = 'Phone Storage';

  // Document bytes & per-page PDF dimensions (points, 72 DPI)
  Uint8List? _pdfBytes;
  List<Size> _pageSizes = const [];
  bool _isDocumentLoading = false;
  String? _loadError;

  // Page rasterization state
  int _documentGeneration = 0;
  int _currentPage = 1;
  Uint8List? _currentPageImage;
  bool _isPageRendering = false;
  String? _pageRenderError;
  double _zoomScale = 1.0;

  // Annotation Tool state
  PdfAnnotationType _selectedTool = PdfAnnotationType.highlight;
  bool _isSelectMode = false;
  String? _selectedAnnotationId;
  Offset? _lastDragCanvasPos;
  Color _selectedColor = const Color(0xFFFFD54F); // Amber highlight
  double _strokeWidth = 3.0;

  // Annotations list & undo/redo stacks
  final List<PdfAnnotationItem> _annotations = [];
  final List<PdfAnnotationItem> _redoStack = [];
  bool _hasUnsavedChanges = false;

  // Active gesture drawing (canvas coordinates)
  List<Offset> _currentDrawingPoints = [];

  // Saving state
  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  final List<Color> _paletteColors = const [
    Color(0xFFFFD54F), // Amber
    Color(0xFF7C3AED), // Purple
    Color(0xFF06B6D4), // Cyan
    Color(0xFF10B981), // Green
    Color(0xFFEF4444), // Red
    Color(0xFF1F2937), // Dark Gray
  ];

  Size get _currentPageSize {
    if (_pageSizes.isNotEmpty &&
        _currentPage >= 1 &&
        _currentPage <= _pageSizes.length) {
      return _pageSizes[_currentPage - 1];
    }
    return PdfCoordinateTransform.defaultA4PageSize;
  }

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_onTransformChanged);
    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Document.pdf',
        'Local Vault',
      );
    }
  }

  @override
  void dispose() {
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    _renderCache.clear();
    super.dispose();
  }

  void _onTransformChanged() {
    final scale = _transformController.value.getMaxScaleOnAxis();
    if ((scale - _zoomScale).abs() > 0.02 && mounted) {
      setState(() {
        _zoomScale = scale.clamp(1.0, 4.0);
      });
    }
  }

  Future<void> _loadFile(File file, String name, String source) async {
    final gen = ++_documentGeneration;
    _renderCache.clear();
    _transformController.value = Matrix4.identity();

    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _pdfBytes = null;
      _pageSizes = const [];
      _pageCount = 1;
      _currentPage = 1;
      _currentPageImage = null;
      _isDocumentLoading = true;
      _isPageRendering = false;
      _loadError = null;
      _pageRenderError = null;
      _zoomScale = 1.0;
      _selectedAnnotationId = null;
      _annotations.clear();
      _redoStack.clear();
      _hasUnsavedChanges = false;
    });

    if (!file.existsSync()) {
      if (!mounted || gen != _documentGeneration) return;
      setState(() {
        _isDocumentLoading = false;
        _loadError = 'PDF file could not be found at ${file.path}.';
      });
      return;
    }

    sf.PdfDocument? doc;
    try {
      final bytes = await file.readAsBytes();
      if (!mounted || gen != _documentGeneration) return;

      doc = sf.PdfDocument(inputBytes: bytes);
      final count = doc.pages.count;
      if (count <= 0) {
        throw const FormatException('This PDF contains zero pages.');
      }

      final sizes = List<Size>.generate(
        count,
        (i) => PdfCoordinateTransform.safePageSize(doc!.pages[i].size),
      );

      if (!mounted || gen != _documentGeneration) return;
      setState(() {
        _pdfBytes = bytes;
        _pageCount = count;
        _pageSizes = sizes;
        _isDocumentLoading = false;
      });

      await _renderCurrentPage(force: true);
    } catch (e) {
      if (!mounted || gen != _documentGeneration) return;
      setState(() {
        _isDocumentLoading = false;
        _loadError = 'Failed to load PDF document: $e';
      });
    } finally {
      doc?.dispose();
    }
  }

  Future<void> _renderCurrentPage({bool force = false}) async {
    final bytes = _pdfBytes;
    if (bytes == null || !mounted) return;

    final gen = _documentGeneration;
    final targetPage = _currentPage;

    if (!force) {
      final cached = _renderCache.getCachedPage(targetPage);
      if (cached != null) {
        setState(() {
          _currentPageImage = cached;
          _isPageRendering = false;
          _pageRenderError = null;
        });
        _prefetchAdjacentPages(targetPage, gen);
        return;
      }
    }

    setState(() {
      _isPageRendering = true;
      _pageRenderError = null;
      if (force && _currentPageImage == null) {
        _currentPageImage = null;
      }
    });

    try {
      final rendered = await _renderCache.renderPage(
        pdfBytes: bytes,
        pageNumber: targetPage,
        totalPages: _pageCount,
        zoomScale: _zoomScale,
        title: _fileName,
        force: force,
      );

      if (!mounted ||
          gen != _documentGeneration ||
          targetPage != _currentPage) {
        return;
      }

      if (rendered == null || rendered.isEmpty) {
        setState(() {
          _isPageRendering = false;
          _pageRenderError =
              'Could not render page $targetPage. Tap Retry to try again.';
        });
        return;
      }

      setState(() {
        _currentPageImage = rendered;
        _isPageRendering = false;
        _pageRenderError = null;
      });

      _renderCache.evictOutsideWindow(targetPage, keepRadius: 4);
      _prefetchAdjacentPages(targetPage, gen);
    } catch (e) {
      if (!mounted ||
          gen != _documentGeneration ||
          targetPage != _currentPage) {
        return;
      }
      setState(() {
        _isPageRendering = false;
        _pageRenderError = 'Error rendering page $targetPage: $e';
      });
    }
  }

  void _prefetchAdjacentPages(int centerPage, int gen) {
    final bytes = _pdfBytes;
    if (bytes == null || !mounted || gen != _documentGeneration) return;
    for (final p in [centerPage + 1, centerPage - 1]) {
      if (p >= 1 &&
          p <= _pageCount &&
          !_renderCache.isPageCached(p) &&
          !_renderCache.isPageRendering(p)) {
        _renderCache.renderPage(
          pdfBytes: bytes,
          pageNumber: p,
          totalPages: _pageCount,
          zoomScale: 1.0,
          title: _fileName,
        );
      }
    }
  }

  void _goToPage(int newPage) {
    if (newPage < 1 || newPage > _pageCount || newPage == _currentPage) return;
    _transformController.value = Matrix4.identity();
    setState(() {
      _currentPage = newPage;
      _zoomScale = 1.0;
      _selectedAnnotationId = null;
      _currentDrawingPoints = [];
      _currentPageImage = _renderCache.getCachedPage(newPage);
      _pageRenderError = null;
    });
    _renderCurrentPage();
  }

  void _setZoom(double targetScale) {
    final clamped = targetScale.clamp(1.0, 4.0);
    if ((clamped - _zoomScale).abs() < 0.01) return;
    _transformController.value = Matrix4.identity()
      ..scaleByDouble(clamped, clamped, 1.0, 1.0);
    setState(() {
      _zoomScale = clamped;
    });
    if (clamped >= 1.5) {
      _renderCurrentPage(force: true);
    }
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

  void _addAnnotation(PdfAnnotationItem item) {
    setState(() {
      _annotations.add(item);
      _redoStack.clear();
      _selectedAnnotationId = item.id;
      _hasUnsavedChanges = true;
    });
  }

  void _undo() {
    if (_annotations.isNotEmpty) {
      setState(() {
        final removed = _annotations.removeLast();
        _redoStack.add(removed);
        if (_selectedAnnotationId == removed.id) {
          _selectedAnnotationId = null;
        }
        _hasUnsavedChanges = _annotations.isNotEmpty;
      });
    }
  }

  void _redo() {
    if (_redoStack.isNotEmpty) {
      setState(() {
        final restored = _redoStack.removeLast();
        _annotations.add(restored);
        _selectedAnnotationId = restored.id;
        _hasUnsavedChanges = true;
      });
    }
  }

  void _deleteAnnotation(String id) {
    setState(() {
      _annotations.removeWhere((a) => a.id == id);
      if (_selectedAnnotationId == id) {
        _selectedAnnotationId = null;
      }
      _hasUnsavedChanges = _annotations.isNotEmpty;
    });
  }

  PdfAnnotationItem? _findAnnotationAt(
    Offset canvasPos,
    Size canvasSize,
    List<PdfAnnotationItem> pageAnnotations,
  ) {
    final pdfPos = PdfCoordinateTransform.canvasToPdf(
      canvasPos,
      canvasSize,
      _currentPageSize,
    );
    const double hitPadding = 16.0;

    for (var i = pageAnnotations.length - 1; i >= 0; i--) {
      final ann = pageAnnotations[i];
      if (ann.points.isNotEmpty) {
        for (final pt in ann.points) {
          if ((pt - pdfPos).distance <= hitPadding) {
            return ann;
          }
        }
        if (ann.points.length >= 2) {
          final minX =
              ann.points.map((p) => p.dx).reduce(math.min) - hitPadding;
          final maxX =
              ann.points.map((p) => p.dx).reduce(math.max) + hitPadding;
          final minY =
              ann.points.map((p) => p.dy).reduce(math.min) - hitPadding;
          final maxY =
              ann.points.map((p) => p.dy).reduce(math.max) + hitPadding;
          if (Rect.fromLTRB(minX, minY, maxX, maxY).contains(pdfPos)) {
            return ann;
          }
        }
      } else if (ann.rect.inflate(hitPadding).contains(pdfPos)) {
        return ann;
      }
    }
    return null;
  }

  void _moveSelectedAnnotation(Offset canvasDelta, Size canvasSize) {
    final selectedId = _selectedAnnotationId;
    if (selectedId == null) return;
    final index = _annotations.indexWhere((a) => a.id == selectedId);
    if (index < 0) return;

    final pageSize = _currentPageSize;
    final dxPdf = (canvasDelta.dx / canvasSize.width) * pageSize.width;
    final dyPdf = (canvasDelta.dy / canvasSize.height) * pageSize.height;

    final item = _annotations[index];
    final movedRect = item.rect == Rect.zero
        ? Rect.zero
        : Rect.fromLTWH(
            (item.rect.left + dxPdf).clamp(
              0.0,
              math.max(0.0, pageSize.width - item.rect.width),
            ),
            (item.rect.top + dyPdf).clamp(
              0.0,
              math.max(0.0, pageSize.height - item.rect.height),
            ),
            item.rect.width,
            item.rect.height,
          );
    final movedPoints = item.points
        .map(
          (p) => Offset(
            (p.dx + dxPdf).clamp(0.0, pageSize.width),
            (p.dy + dyPdf).clamp(0.0, pageSize.height),
          ),
        )
        .toList();

    setState(() {
      _annotations[index] = item.copyWith(rect: movedRect, points: movedPoints);
      _hasUnsavedChanges = true;
    });
  }

  Future<void> _promptStickyNote(Offset localPosition, Size canvasSize) async {
    final textController = TextEditingController();
    final authorController = TextEditingController(text: 'Vertex Reviewer');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: const [
            Icon(Icons.sticky_note_2_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Text('Add Sticky Note'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: textController,
              autofocus: true,
              maxLines: 3,
              style: TextStyle(color: AppColors.textColor(ctx)),
              decoration: const InputDecoration(
                labelText: 'Note Content',
                hintText: 'Enter comment or revision feedback...',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: authorController,
              style: TextStyle(color: AppColors.textColor(ctx)),
              decoration: const InputDecoration(
                labelText: 'Reviewer Name',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Add Note',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && textController.text.trim().isNotEmpty) {
      final pageSize = _currentPageSize;
      final pdfPos = PdfCoordinateTransform.canvasToPdf(
        localPosition,
        canvasSize,
        pageSize,
      );

      final item = PdfAnnotationItem(
        id: 'note_${DateTime.now().millisecondsSinceEpoch}',
        type: PdfAnnotationType.stickyNote,
        pageNumber: _currentPage,
        rect: Rect.fromLTWH(
          pdfPos.dx.clamp(0.0, math.max(0.0, pageSize.width - 32)),
          pdfPos.dy.clamp(0.0, math.max(0.0, pageSize.height - 32)),
          32,
          32,
        ),
        text: textController.text.trim(),
        author: authorController.text.trim(),
        color: _selectedColor,
        createdAt: DateTime.now(),
      );
      _addAnnotation(item);
    }
  }

  Future<void> _saveAnnotatedDocument() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.0;
      _processingStep = 'Preparing annotations...';
    });

    try {
      final res = await PdfAnnotatorEngine.applyAnnotations(
        file: _selectedFile!,
        annotations: _annotations,
        onProgress: (p, s) {
          if (!mounted) return;
          setState(() {
            _processingProgress = p;
            _processingStep = s;
          });
        },
      );

      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _hasUnsavedChanges = false;
      });

      PdfSuccessResultSheet.show(
        context,
        document: res.document,
        pageCount: res.pageCount,
        toolTitle: 'PDF Annotator',
        customNote:
            '${res.totalAnnotationsApplied} annotations embedded cleanly into new Vault copy.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Annotation error: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pageAnnotations = _annotations
        .where((a) => a.pageNumber == _currentPage)
        .toList();

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'PDF Annotator',
        subtitle: 'Markup, draw, highlight & add sticky notes',
        actions: [
          IconButton(
            icon: const Icon(Icons.folder_open_rounded),
            tooltip: 'Select Source File',
            onPressed: _chooseFileSource,
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_selectedFile == null)
            Padding(
              padding: const EdgeInsets.all(20),
              child: DocumentPickerHeroCard(
                icon: Icons.edit_note_rounded,
                title: 'Select PDF to Annotate',
                subtitle: 'Add highlights, strikethroughs, freehand sketches, geometric shapes, and sticky notes permanently to your PDF.',
                onSelectPressed: _chooseFileSource,
              ),
            )
          else
            Column(
              children: [
                PdfFilePickerHeader(
                  file: _selectedFile!,
                  fileName: _fileName ?? '',
                  fileSize: _fileSize,
                  pageCount: _pageCount,
                  sourceLabel: _sourceLabel,
                  onChangeFile: _chooseFileSource,
                ),
                _buildPageNavigator(),
                _buildToolbar(),
                Expanded(
                  child: Container(
                    color: const Color(0xFFF1F5F9),
                    child: _buildDocumentWorkspace(pageAnnotations),
                  ),
                ),
                _buildAnnotationSummaryFooter(pageAnnotations),
                FixedBottomActionBar(
                  label: _hasUnsavedChanges
                      ? 'Save Annotated Copy (${_annotations.length})'
                      : 'Save Annotated Copy (${_annotations.length})',
                  icon: Icons.save_rounded,
                  onPressed: _annotations.isNotEmpty && !_isDocumentLoading
                      ? _saveAnnotatedDocument
                      : null,
                ),
              ],
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Applying Annotations',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildDocumentWorkspace(List<PdfAnnotationItem> pageAnnotations) {
    if (_isDocumentLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.primary),
            SizedBox(height: 12),
            Text(
              'Loading PDF document...',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      );
    }

    if (_loadError != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 36,
                color: AppColors.error,
              ),
              const SizedBox(height: 8),
              Text(
                _loadError!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: Colors.black87),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: _chooseFileSource,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: const Text('Choose Another PDF'),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final pageSize = _currentPageSize;
        final pageAspect = pageSize.width / pageSize.height;
        double canvasW = math.max(120.0, constraints.maxWidth - 24);
        double canvasH = canvasW / pageAspect;
        if (canvasH > constraints.maxHeight - 20) {
          canvasH = math.max(120.0, constraints.maxHeight - 20);
          canvasW = canvasH * pageAspect;
        }
        final canvasSize = Size(canvasW, canvasH);

        return InteractiveViewer(
          transformationController: _transformController,
          minScale: 1.0,
          maxScale: 4.0,
          panEnabled: _isSelectMode && _selectedAnnotationId == null,
          scaleEnabled: true,
          onInteractionEnd: (_) {
            if (_zoomScale >= 1.5 && !_isPageRendering) {
              _renderCurrentPage(force: true);
            }
          },
          child: Center(
            child: Container(
              width: canvasW,
              height: canvasH,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Layer 1: Original PDF page renderer
                    if (_currentPageImage != null)
                      Image.memory(
                        _currentPageImage!,
                        fit: BoxFit.fill,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                      ),
                    if (_isPageRendering && _currentPageImage == null)
                      const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(
                              color: AppColors.primary,
                              strokeWidth: 2.5,
                            ),
                            SizedBox(height: 10),
                            Text(
                              'Rendering PDF page...',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_pageRenderError != null && _currentPageImage == null)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.broken_image_outlined,
                                size: 36,
                                color: AppColors.error,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _pageRenderError!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.black87,
                                ),
                              ),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _renderCurrentPage(force: true),
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  size: 16,
                                ),
                                label: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Layer 2: Annotation overlay
                    CustomPaint(
                      painter: _AnnotationCanvasPainter(
                        annotations: pageAnnotations,
                        selectedAnnotationId: _selectedAnnotationId,
                        activeDrawing: _currentDrawingPoints,
                        activeTool: _selectedTool,
                        activeColor: _selectedColor,
                        activeStroke: _strokeWidth,
                        canvasSize: canvasSize,
                        pageSize: pageSize,
                      ),
                    ),

                    // Layer 3: Annotation selection and interaction layer
                    GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTapUp: (details) {
                        if (_isSelectMode) {
                          final hit = _findAnnotationAt(
                            details.localPosition,
                            canvasSize,
                            pageAnnotations,
                          );
                          setState(() {
                            _selectedAnnotationId = hit?.id;
                          });
                          return;
                        }

                        if (_selectedTool == PdfAnnotationType.stickyNote) {
                          _promptStickyNote(details.localPosition, canvasSize);
                        } else if (_selectedTool ==
                                PdfAnnotationType.rectangle ||
                            _selectedTool == PdfAnnotationType.circle) {
                          _addShapeAt(details.localPosition, canvasSize);
                        } else if (_selectedTool ==
                                PdfAnnotationType.highlight ||
                            _selectedTool == PdfAnnotationType.underline ||
                            _selectedTool == PdfAnnotationType.strikeOut) {
                          _addMarkupAt(details.localPosition, canvasSize);
                        }
                      },
                      onPanStart: (details) {
                        if (_isSelectMode) {
                          final hit = _findAnnotationAt(
                            details.localPosition,
                            canvasSize,
                            pageAnnotations,
                          );
                          setState(() {
                            _selectedAnnotationId = hit?.id;
                            _lastDragCanvasPos = details.localPosition;
                          });
                          return;
                        }

                        if (_selectedTool == PdfAnnotationType.pen ||
                            _selectedTool == PdfAnnotationType.arrow ||
                            _selectedTool == PdfAnnotationType.line) {
                          setState(() {
                            _currentDrawingPoints = [details.localPosition];
                          });
                        }
                      },
                      onPanUpdate: (details) {
                        if (_isSelectMode && _selectedAnnotationId != null) {
                          final prev =
                              _lastDragCanvasPos ?? details.localPosition;
                          final delta = details.localPosition - prev;
                          _lastDragCanvasPos = details.localPosition;
                          _moveSelectedAnnotation(delta, canvasSize);
                          return;
                        }

                        if (_selectedTool == PdfAnnotationType.pen) {
                          setState(() {
                            _currentDrawingPoints.add(details.localPosition);
                          });
                        } else if (_selectedTool == PdfAnnotationType.arrow ||
                            _selectedTool == PdfAnnotationType.line) {
                          setState(() {
                            if (_currentDrawingPoints.length > 1) {
                              _currentDrawingPoints.last =
                                  details.localPosition;
                            } else {
                              _currentDrawingPoints.add(details.localPosition);
                            }
                          });
                        }
                      },
                      onPanEnd: (_) {
                        if (_isSelectMode) {
                          _lastDragCanvasPos = null;
                          return;
                        }
                        if (_currentDrawingPoints.length >= 2) {
                          _finalizeDrawing(canvasSize);
                        }
                        setState(() {
                          _currentDrawingPoints = [];
                        });
                      },
                    ),

                    if (_isPageRendering && _currentPageImage != null)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(width: 6),
                              Text(
                                'HD',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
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
          ),
        );
      },
    );
  }

  void _addShapeAt(Offset pos, Size canvasSize) {
    final pageSize = _currentPageSize;
    final pdfCenter = PdfCoordinateTransform.canvasToPdf(
      pos,
      canvasSize,
      pageSize,
    );
    const width = 120.0;
    const height = 60.0;
    final left = (pdfCenter.dx - width / 2)
        .clamp(0.0, math.max(0.0, pageSize.width - width))
        .toDouble();
    final top = (pdfCenter.dy - height / 2)
        .clamp(0.0, math.max(0.0, pageSize.height - height))
        .toDouble();

    final item = PdfAnnotationItem(
      id: 'shape_${DateTime.now().millisecondsSinceEpoch}',
      type: _selectedTool,
      pageNumber: _currentPage,
      rect: Rect.fromLTWH(left, top, width, height),
      color: _selectedColor,
      strokeWidth: _strokeWidth,
      createdAt: DateTime.now(),
    );
    _addAnnotation(item);
  }

  void _addMarkupAt(Offset pos, Size canvasSize) {
    final pageSize = _currentPageSize;
    final pdfCenter = PdfCoordinateTransform.canvasToPdf(
      pos,
      canvasSize,
      pageSize,
    );
    const width = 160.0;
    const height = 20.0;
    final left = (pdfCenter.dx - width / 2)
        .clamp(0.0, math.max(0.0, pageSize.width - width))
        .toDouble();
    final top = (pdfCenter.dy - height / 2)
        .clamp(0.0, math.max(0.0, pageSize.height - height))
        .toDouble();

    final item = PdfAnnotationItem(
      id: 'markup_${DateTime.now().millisecondsSinceEpoch}',
      type: _selectedTool,
      pageNumber: _currentPage,
      rect: Rect.fromLTWH(left, top, width, height),
      color: _selectedColor,
      strokeWidth: _strokeWidth,
      createdAt: DateTime.now(),
    );
    _addAnnotation(item);
  }

  void _finalizeDrawing(Size canvasSize) {
    final pageSize = _currentPageSize;
    final pdfPoints = _currentDrawingPoints
        .map(
          (pt) => PdfCoordinateTransform.canvasToPdf(pt, canvasSize, pageSize),
        )
        .toList();

    final item = PdfAnnotationItem(
      id: 'draw_${DateTime.now().millisecondsSinceEpoch}',
      type: _selectedTool,
      pageNumber: _currentPage,
      rect: Rect.zero,
      points: pdfPoints,
      color: _selectedColor,
      strokeWidth: _strokeWidth,
      createdAt: DateTime.now(),
    );
    _addAnnotation(item);
  }

  Widget _buildPageNavigator() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            visualDensity: VisualDensity.compact,
            tooltip: 'Previous Page',
            onPressed: _currentPage > 1
                ? () => _goToPage(_currentPage - 1)
                : null,
          ),
          Text(
            'Page $_currentPage of $_pageCount',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            visualDensity: VisualDensity.compact,
            tooltip: 'Next Page',
            onPressed: _currentPage < _pageCount
                ? () => _goToPage(_currentPage + 1)
                : null,
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.zoom_out_rounded, size: 19),
            visualDensity: VisualDensity.compact,
            tooltip: 'Zoom Out',
            onPressed: _zoomScale > 1.01
                ? () => _setZoom(_zoomScale - 0.5)
                : null,
          ),
          InkWell(
            onTap: () => _setZoom(1.0),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${(_zoomScale * 100).round()}%',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.zoom_in_rounded, size: 19),
            visualDensity: VisualDensity.compact,
            tooltip: 'Zoom In',
            onPressed: _zoomScale < 3.99
                ? () => _setZoom(_zoomScale + 0.5)
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildSelectButton(),
                _buildToolButton(
                  PdfAnnotationType.highlight,
                  Icons.highlight_rounded,
                  'Highlight',
                ),
                _buildToolButton(
                  PdfAnnotationType.underline,
                  Icons.format_underlined_rounded,
                  'Underline',
                ),
                _buildToolButton(
                  PdfAnnotationType.strikeOut,
                  Icons.format_strikethrough_rounded,
                  'Strikeout',
                ),
                _buildToolButton(
                  PdfAnnotationType.pen,
                  Icons.edit_rounded,
                  'Pen',
                ),
                _buildToolButton(
                  PdfAnnotationType.stickyNote,
                  Icons.sticky_note_2_rounded,
                  'Note',
                ),
                _buildToolButton(
                  PdfAnnotationType.rectangle,
                  Icons.crop_square_rounded,
                  'Rect',
                ),
                _buildToolButton(
                  PdfAnnotationType.circle,
                  Icons.radio_button_unchecked_rounded,
                  'Circle',
                ),
                _buildToolButton(
                  PdfAnnotationType.arrow,
                  Icons.arrow_right_alt_rounded,
                  'Arrow',
                ),
                const SizedBox(width: 6),
                IconButton(
                  icon: const Icon(Icons.undo_rounded, size: 20),
                  visualDensity: VisualDensity.compact,
                  onPressed: _annotations.isNotEmpty ? _undo : null,
                  tooltip: 'Undo',
                ),
                IconButton(
                  icon: const Icon(Icons.redo_rounded, size: 20),
                  visualDensity: VisualDensity.compact,
                  onPressed: _redoStack.isNotEmpty ? _redo : null,
                  tooltip: 'Redo',
                ),
                if (_selectedAnnotationId != null)
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 20,
                      color: AppColors.error,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _deleteAnnotation(_selectedAnnotationId!),
                    tooltip: 'Delete Selected',
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              ..._paletteColors.map((c) {
                final isSelected = _selectedColor == c;
                return GestureDetector(
                  onTap: () => setState(() => _selectedColor = c),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primary
                            : Colors.grey.shade400,
                        width: isSelected ? 2.5 : 1,
                      ),
                    ),
                  ),
                );
              }),
              const Spacer(),
              const Text(
                'Stroke: ',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
              DropdownButton<double>(
                value: _strokeWidth,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(value: 1.5, child: Text('Fine (1.5pt)')),
                  DropdownMenuItem(value: 3.0, child: Text('Medium (3pt)')),
                  DropdownMenuItem(value: 5.0, child: Text('Bold (5pt)')),
                  DropdownMenuItem(value: 8.0, child: Text('Marker (8pt)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _strokeWidth = v);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSelectButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: 'Select / Move',
        child: InkWell(
          onTap: () => setState(() => _isSelectMode = true),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _isSelectMode
                  ? AppColors.primary.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _isSelectMode ? AppColors.primary : Colors.transparent,
              ),
            ),
            child: Icon(
              Icons.pan_tool_alt_rounded,
              size: 20,
              color: _isSelectMode ? AppColors.primary : Colors.grey.shade700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToolButton(PdfAnnotationType type, IconData icon, String label) {
    final isSelected = !_isSelectMode && _selectedTool == type;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: () => setState(() {
            _isSelectMode = false;
            _selectedTool = type;
          }),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected ? AppColors.primary : Colors.transparent,
              ),
            ),
            child: Icon(
              icon,
              size: 20,
              color: isSelected ? AppColors.primary : Colors.grey.shade700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAnnotationSummaryFooter(List<PdfAnnotationItem> pageItems) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              '${pageItems.length} markups on page $_currentPage (${_annotations.length} total)',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textSecondaryColor(context),
                fontSize: 12,
              ),
            ),
          ),
          if (pageItems.isNotEmpty)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.list_alt_rounded, size: 20),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Review annotations',
                  onPressed: () => _showAnnotationList(pageItems),
                ),
                TextButton.icon(
                  icon: const Icon(
                    Icons.delete_sweep_rounded,
                    size: 16,
                    color: AppColors.error,
                  ),
                  label: const Text(
                    'Clear Page',
                    style: TextStyle(fontSize: 12, color: AppColors.error),
                  ),
                  onPressed: () {
                    setState(() {
                      _annotations.removeWhere(
                        (a) => a.pageNumber == _currentPage,
                      );
                      _selectedAnnotationId = null;
                      _hasUnsavedChanges = _annotations.isNotEmpty;
                    });
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }

  void _showAnnotationList(List<PdfAnnotationItem> items) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Page Annotations',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: item.color.withValues(alpha: 0.2),
                      child: Icon(Icons.edit_note_rounded, color: item.color),
                    ),
                    title: Text(item.type.name.toUpperCase()),
                    subtitle: Text(
                      item.text ??
                          'Position: (${item.rect.left.toInt()}, ${item.rect.top.toInt()})',
                    ),
                    trailing: IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.error,
                      ),
                      onPressed: () {
                        _deleteAnnotation(item.id);
                        Navigator.pop(ctx);
                      },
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
}

/// Custom painter rendering in-flight and saved annotations over the PDF page.
class _AnnotationCanvasPainter extends CustomPainter {
  final List<PdfAnnotationItem> annotations;
  final String? selectedAnnotationId;
  final List<Offset> activeDrawing;
  final PdfAnnotationType activeTool;
  final Color activeColor;
  final double activeStroke;
  final Size canvasSize;
  final Size pageSize;

  _AnnotationCanvasPainter({
    required this.annotations,
    required this.selectedAnnotationId,
    required this.activeDrawing,
    required this.activeTool,
    required this.activeColor,
    required this.activeStroke,
    required this.canvasSize,
    required this.pageSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final safePage = PdfCoordinateTransform.safePageSize(pageSize);
    final avgScale =
        ((canvasSize.width / safePage.width) +
            (canvasSize.height / safePage.height)) /
        2.0;

    // 1. Render each saved annotation for this page on a transparent overlay
    for (final ann in annotations) {
      _drawAnnotation(canvas, ann, safePage, avgScale);
    }

    // 2. Render active drawing in-flight
    if (activeDrawing.isNotEmpty) {
      final activePaint = Paint()
        ..color = activeColor
        ..strokeWidth = (activeStroke * avgScale).clamp(1.0, 24.0)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (activeTool == PdfAnnotationType.pen) {
        for (var i = 0; i < activeDrawing.length - 1; i++) {
          canvas.drawLine(activeDrawing[i], activeDrawing[i + 1], activePaint);
        }
      } else if (activeTool == PdfAnnotationType.line &&
          activeDrawing.length >= 2) {
        canvas.drawLine(activeDrawing.first, activeDrawing.last, activePaint);
      } else if (activeTool == PdfAnnotationType.arrow &&
          activeDrawing.length >= 2) {
        _drawArrow(
          canvas,
          activeDrawing.first,
          activeDrawing.last,
          activePaint,
        );
      }
    }
  }

  void _drawAnnotation(
    Canvas canvas,
    PdfAnnotationItem ann,
    Size safePage,
    double avgScale,
  ) {
    final screenRect = PdfCoordinateTransform.rectPdfToCanvas(
      ann.rect,
      canvasSize,
      safePage,
    );

    final scaledStroke = (ann.strokeWidth * avgScale).clamp(1.0, 24.0);
    final paint = Paint()
      ..color = ann.color
      ..strokeWidth = scaledStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    switch (ann.type) {
      case PdfAnnotationType.highlight:
        final hPaint = Paint()
          ..color = ann.color.withValues(alpha: 0.35)
          ..style = PaintingStyle.fill;
        canvas.drawRect(screenRect, hPaint);
        break;

      case PdfAnnotationType.underline:
        final lineY = screenRect.bottom;
        canvas.drawLine(
          Offset(screenRect.left, lineY),
          Offset(screenRect.right, lineY),
          paint,
        );
        break;

      case PdfAnnotationType.strikeOut:
        final midY = screenRect.center.dy;
        canvas.drawLine(
          Offset(screenRect.left, midY),
          Offset(screenRect.right, midY),
          paint,
        );
        break;

      case PdfAnnotationType.rectangle:
        canvas.drawRect(screenRect, paint);
        break;

      case PdfAnnotationType.circle:
        canvas.drawOval(screenRect, paint);
        break;

      case PdfAnnotationType.line:
      case PdfAnnotationType.arrow:
        final Offset p1;
        final Offset p2;
        if (ann.points.length >= 2) {
          p1 = PdfCoordinateTransform.pdfToCanvas(
            ann.points.first,
            canvasSize,
            safePage,
          );
          p2 = PdfCoordinateTransform.pdfToCanvas(
            ann.points.last,
            canvasSize,
            safePage,
          );
        } else {
          p1 = screenRect.topLeft;
          p2 = screenRect.bottomRight;
        }
        if (ann.type == PdfAnnotationType.arrow) {
          _drawArrow(canvas, p1, p2, paint);
        } else {
          canvas.drawLine(p1, p2, paint);
        }
        break;

      case PdfAnnotationType.stickyNote:
        final notePaint = Paint()
          ..color = ann.color.withValues(alpha: 0.9)
          ..style = PaintingStyle.fill;
        canvas.drawRRect(
          RRect.fromRectAndRadius(screenRect, const Radius.circular(6)),
          notePaint,
        );
        final borderPaint = Paint()
          ..color = Colors.black87.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5;
        canvas.drawRRect(
          RRect.fromRectAndRadius(screenRect, const Radius.circular(6)),
          borderPaint,
        );
        break;

      case PdfAnnotationType.pen:
        if (ann.points.length >= 2) {
          for (var i = 0; i < ann.points.length - 1; i++) {
            final p1 = PdfCoordinateTransform.pdfToCanvas(
              ann.points[i],
              canvasSize,
              safePage,
            );
            final p2 = PdfCoordinateTransform.pdfToCanvas(
              ann.points[i + 1],
              canvasSize,
              safePage,
            );
            canvas.drawLine(p1, p2, paint);
          }
        }
        break;
    }

    if (ann.id == selectedAnnotationId) {
      final bounds = _computeSelectionBounds(ann, screenRect, safePage);
      if (bounds != null) {
        final selPaint = Paint()
          ..color = AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5;
        canvas.drawRect(bounds.inflate(4), selPaint);
      }
    }
  }

  Rect? _computeSelectionBounds(
    PdfAnnotationItem ann,
    Rect screenRect,
    Size safePage,
  ) {
    if (ann.points.isEmpty) return screenRect;
    final canvasPts = ann.points
        .map((p) => PdfCoordinateTransform.pdfToCanvas(p, canvasSize, safePage))
        .toList();
    final minX = canvasPts.map((p) => p.dx).reduce(math.min);
    final maxX = canvasPts.map((p) => p.dx).reduce(math.max);
    final minY = canvasPts.map((p) => p.dy).reduce(math.min);
    final maxY = canvasPts.map((p) => p.dy).reduce(math.max);
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  void _drawArrow(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    canvas.drawLine(p1, p2, paint);
    final angle = math.atan2(p2.dy - p1.dy, p2.dx - p1.dx);
    const arrowLength = 12.0;
    const arrowAngle = math.pi / 6;
    final wing1 = Offset(
      p2.dx - arrowLength * math.cos(angle - arrowAngle),
      p2.dy - arrowLength * math.sin(angle - arrowAngle),
    );
    final wing2 = Offset(
      p2.dx - arrowLength * math.cos(angle + arrowAngle),
      p2.dy - arrowLength * math.sin(angle + arrowAngle),
    );
    canvas.drawLine(p2, wing1, paint);
    canvas.drawLine(p2, wing2, paint);
  }

  @override
  bool shouldRepaint(covariant _AnnotationCanvasPainter oldDelegate) => true;
}
