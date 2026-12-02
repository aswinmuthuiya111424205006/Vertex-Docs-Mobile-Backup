import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../models/pdf_annotation_model.dart';
import '../services/pdf_annotator_engine.dart';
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
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 1;
  String _sourceLabel = 'Phone Storage';

  // Navigation
  int _currentPage = 1;

  // Annotation Tool state
  PdfAnnotationType _selectedTool = PdfAnnotationType.highlight;
  Color _selectedColor = const Color(0xFFFFD54F); // Amber highlight
  double _strokeWidth = 3.0;

  // Annotations list & undo/redo stacks
  final List<PdfAnnotationItem> _annotations = [];
  final List<PdfAnnotationItem> _redoStack = [];

  // Active gesture drawing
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

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Document.pdf',
        'Local Vault',
      );
    }
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _currentPage = 1;
      _annotations.clear();
      _redoStack.clear();
    });

    try {
      final bytes = await file.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      setState(() {
        _pageCount = doc.pages.count > 0 ? doc.pages.count : 1;
      });
      doc.dispose();
    } catch (_) {
      setState(() {
        _pageCount = 1;
      });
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
    });
  }

  void _undo() {
    if (_annotations.isNotEmpty) {
      setState(() {
        final removed = _annotations.removeLast();
        _redoStack.add(removed);
      });
    }
  }

  void _redo() {
    if (_redoStack.isNotEmpty) {
      setState(() {
        final restored = _redoStack.removeLast();
        _annotations.add(restored);
      });
    }
  }

  void _deleteAnnotation(String id) {
    setState(() {
      _annotations.removeWhere((a) => a.id == id);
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
      // Map canvas coordinates to standard PDF points (~595 x 842 for A4)
      final pdfX = (localPosition.dx / canvasSize.width) * 595.0;
      final pdfY = (localPosition.dy / canvasSize.height) * 842.0;

      final item = PdfAnnotationItem(
        id: 'note_${DateTime.now().millisecondsSinceEpoch}',
        type: PdfAnnotationType.stickyNote,
        pageNumber: _currentPage,
        rect: Rect.fromLTWH(pdfX, pdfY, 32, 32),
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
          setState(() {
            _processingProgress = p;
            _processingStep = s;
          });
        },
      );

      setState(() {
        _isProcessing = false;
      });

      if (!mounted) return;

      PdfSuccessResultSheet.show(
        context,
        document: res.document,
        pageCount: res.pageCount,
        toolTitle: 'PDF Annotator',
        customNote:
            '${res.totalAnnotationsApplied} annotations embedded cleanly into new Vault copy.',
      );
    } catch (e) {
      setState(() {
        _isProcessing = false;
      });
      if (!mounted) return;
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
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // Standard page aspect ratio: 595 x 842 (~0.707)
                      const pageAspect = 595.0 / 842.0;
                      double canvasW = constraints.maxWidth - 32;
                      double canvasH = canvasW / pageAspect;
                      if (canvasH > constraints.maxHeight - 20) {
                        canvasH = constraints.maxHeight - 20;
                        canvasW = canvasH * pageAspect;
                      }

                      final canvasSize = Size(canvasW, canvasH);

                      return Center(
                        child: Container(
                          width: canvasW,
                          height: canvasH,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                            border: Border.all(color: AppColors.border),
                          ),
                          child: GestureDetector(
                            onTapUp: (details) {
                              if (_selectedTool ==
                                  PdfAnnotationType.stickyNote) {
                                _promptStickyNote(
                                  details.localPosition,
                                  canvasSize,
                                );
                              } else if (_selectedTool ==
                                      PdfAnnotationType.rectangle ||
                                  _selectedTool == PdfAnnotationType.circle) {
                                _addShapeAt(details.localPosition, canvasSize);
                              } else if (_selectedTool ==
                                      PdfAnnotationType.highlight ||
                                  _selectedTool ==
                                      PdfAnnotationType.underline ||
                                  _selectedTool ==
                                      PdfAnnotationType.strikeOut) {
                                _addMarkupAt(details.localPosition, canvasSize);
                              }
                            },
                            onPanStart: (details) {
                              if (_selectedTool == PdfAnnotationType.pen ||
                                  _selectedTool == PdfAnnotationType.arrow ||
                                  _selectedTool == PdfAnnotationType.line) {
                                setState(() {
                                  _currentDrawingPoints = [
                                    details.localPosition,
                                  ];
                                });
                              }
                            },
                            onPanUpdate: (details) {
                              if (_selectedTool == PdfAnnotationType.pen) {
                                setState(() {
                                  _currentDrawingPoints.add(
                                    details.localPosition,
                                  );
                                });
                              } else if (_selectedTool ==
                                      PdfAnnotationType.arrow ||
                                  _selectedTool == PdfAnnotationType.line) {
                                setState(() {
                                  if (_currentDrawingPoints.length > 1) {
                                    _currentDrawingPoints.last =
                                        details.localPosition;
                                  } else {
                                    _currentDrawingPoints.add(
                                      details.localPosition,
                                    );
                                  }
                                });
                              }
                            },
                            onPanEnd: (_) {
                              if (_currentDrawingPoints.length >= 2) {
                                _finalizeDrawing(canvasSize);
                              }
                              setState(() {
                                _currentDrawingPoints = [];
                              });
                            },
                            child: CustomPaint(
                              painter: _AnnotationCanvasPainter(
                                annotations: pageAnnotations,
                                activeDrawing: _currentDrawingPoints,
                                activeTool: _selectedTool,
                                activeColor: _selectedColor,
                                activeStroke: _strokeWidth,
                                canvasSize: canvasSize,
                              ),
                              child: Container(),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                _buildAnnotationSummaryFooter(pageAnnotations),
                FixedBottomActionBar(
                  label: 'Save Annotated Copy (${_annotations.length})',
                  icon: Icons.save_rounded,
                  onPressed: _annotations.isNotEmpty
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

  void _addShapeAt(Offset pos, Size canvasSize) {
    final pdfX = (pos.dx / canvasSize.width) * 595.0;
    final pdfY = (pos.dy / canvasSize.height) * 842.0;

    final item = PdfAnnotationItem(
      id: 'shape_${DateTime.now().millisecondsSinceEpoch}',
      type: _selectedTool,
      pageNumber: _currentPage,
      rect: Rect.fromCenter(center: Offset(pdfX, pdfY), width: 120, height: 60),
      color: _selectedColor,
      strokeWidth: _strokeWidth,
      createdAt: DateTime.now(),
    );
    _addAnnotation(item);
  }

  void _addMarkupAt(Offset pos, Size canvasSize) {
    final pdfX = (pos.dx / canvasSize.width) * 595.0;
    final pdfY = (pos.dy / canvasSize.height) * 842.0;

    final item = PdfAnnotationItem(
      id: 'markup_${DateTime.now().millisecondsSinceEpoch}',
      type: _selectedTool,
      pageNumber: _currentPage,
      rect: Rect.fromCenter(center: Offset(pdfX, pdfY), width: 160, height: 20),
      color: _selectedColor,
      strokeWidth: _strokeWidth,
      createdAt: DateTime.now(),
    );
    _addAnnotation(item);
  }

  void _finalizeDrawing(Size canvasSize) {
    final pdfPoints = _currentDrawingPoints.map((pt) {
      final px = (pt.dx / canvasSize.width) * 595.0;
      final py = (pt.dy / canvasSize.height) * 842.0;
      return Offset(px, py);
    }).toList();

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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: AppColors.surfaceColor(context),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: _currentPage > 1
                ? () => setState(() => _currentPage--)
                : null,
          ),
          Text(
            'Page $_currentPage of $_pageCount',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: _currentPage < _pageCount
                ? () => setState(() => _currentPage++)
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: Colors.grey.shade50,
      child: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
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
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.undo_rounded, size: 20),
                  onPressed: _annotations.isNotEmpty ? _undo : null,
                  tooltip: 'Undo',
                ),
                IconButton(
                  icon: const Icon(Icons.redo_rounded, size: 20),
                  onPressed: _redoStack.isNotEmpty ? _redo : null,
                  tooltip: 'Redo',
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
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
              const Text('Stroke: ', style: TextStyle(fontSize: 12)),
              DropdownButton<double>(
                value: _strokeWidth,
                isDense: true,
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

  Widget _buildToolButton(PdfAnnotationType type, IconData icon, String label) {
    final isSelected = _selectedTool == type;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: () => setState(() => _selectedTool = type),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary.withValues(alpha: 0.15)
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: AppColors.surfaceColor(context),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '${pageItems.length} markups on page $_currentPage (${_annotations.length} total)',
            style: TextStyle(
              color: AppColors.textSecondaryColor(context),
              fontSize: 12,
            ),
          ),
          if (pageItems.isNotEmpty)
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.list_alt_rounded, size: 20),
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

/// Custom painter rendering in-flight and saved annotations onto the canvas.
class _AnnotationCanvasPainter extends CustomPainter {
  final List<PdfAnnotationItem> annotations;
  final List<Offset> activeDrawing;
  final PdfAnnotationType activeTool;
  final Color activeColor;
  final double activeStroke;
  final Size canvasSize;

  _AnnotationCanvasPainter({
    required this.annotations,
    required this.activeDrawing,
    required this.activeTool,
    required this.activeColor,
    required this.activeStroke,
    required this.canvasSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Draw page background watermark/grid guides
    final bgPaint = Paint()
      ..color = Colors.grey.shade100
      ..style = PaintingStyle.fill;
    canvas.drawRect(Offset.zero & size, bgPaint);

    // 2. Render each saved annotation for this page
    for (final ann in annotations) {
      _drawAnnotation(canvas, ann);
    }

    // 3. Render active drawing in-flight
    if (activeDrawing.isNotEmpty) {
      final activePaint = Paint()
        ..color = activeColor
        ..strokeWidth = activeStroke
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;

      if (activeTool == PdfAnnotationType.pen) {
        for (var i = 0; i < activeDrawing.length - 1; i++) {
          canvas.drawLine(activeDrawing[i], activeDrawing[i + 1], activePaint);
        }
      } else if (activeTool == PdfAnnotationType.arrow ||
          activeTool == PdfAnnotationType.line) {
        if (activeDrawing.length >= 2) {
          canvas.drawLine(activeDrawing.first, activeDrawing.last, activePaint);
        }
      }
    }
  }

  void _drawAnnotation(Canvas canvas, PdfAnnotationItem ann) {
    // Map PDF coordinates (595 x 842) back to screen canvasSize
    final scaleX = canvasSize.width / 595.0;
    final scaleY = canvasSize.height / 842.0;

    final screenRect = Rect.fromLTWH(
      ann.rect.left * scaleX,
      ann.rect.top * scaleY,
      ann.rect.width * scaleX,
      ann.rect.height * scaleY,
    );

    final paint = Paint()
      ..color = ann.color
      ..strokeWidth = ann.strokeWidth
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
        if (ann.points.length >= 2) {
          final p1 = Offset(
            ann.points.first.dx * scaleX,
            ann.points.first.dy * scaleY,
          );
          final p2 = Offset(
            ann.points.last.dx * scaleX,
            ann.points.last.dy * scaleY,
          );
          canvas.drawLine(p1, p2, paint);
        } else {
          canvas.drawLine(screenRect.topLeft, screenRect.bottomRight, paint);
        }
        break;

      case PdfAnnotationType.stickyNote:
        // Draw note icon badge
        final notePaint = Paint()
          ..color = const Color(0xFFFBBF24)
          ..style = PaintingStyle.fill;
        canvas.drawRRect(
          RRect.fromRectAndRadius(screenRect, const Radius.circular(6)),
          notePaint,
        );
        final borderPaint = Paint()
          ..color = Colors.amber.shade800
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
            final p1 = Offset(
              ann.points[i].dx * scaleX,
              ann.points[i].dy * scaleY,
            );
            final p2 = Offset(
              ann.points[i + 1].dx * scaleX,
              ann.points[i + 1].dy * scaleY,
            );
            canvas.drawLine(p1, p2, paint);
          }
        }
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _AnnotationCanvasPainter oldDelegate) => true;
}
