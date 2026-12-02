import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../models/pdf_operation_models.dart';
import '../services/local_pdf_service.dart';
import '../widgets/interactive_pdf_overlay_preview.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';

class AddShapesPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const AddShapesPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<AddShapesPdfScreen> createState() => _AddShapesPdfScreenState();
}

class _AddShapesPdfScreenState extends State<AddShapesPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  // Shapes & History State
  final List<PdfShapeOverlayModel> _shapes = [];
  int _selectedShapeIndex = 0;
  final List<List<PdfShapeOverlayModel>> _undoStack = [];
  final List<List<PdfShapeOverlayModel>> _redoStack = [];

  // Active Tool Configuration
  ShapeType _currentShapeType = ShapeType.rectangle;
  Color _strokeColor = const Color(0xFF2563EB); // Default Blue
  double _strokeWidth = 2.0;
  ShapeFillMode _fillMode = ShapeFillMode.transparent;
  int _targetPage = 1;
  bool _applyToAllPages = false;

  bool _isProcessing = false;
  String? _errorMessage;

  static const List<Color> _availableColors = [
    Color(0xFFEC4899), // Pink
    Color(0xFF2563EB), // Blue
    Color(0xFF10B981), // Green
    Color(0xFFDC2626), // Red
    Color(0xFF111827), // Black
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

  void _recordHistory() {
    _undoStack.add(List.from(_shapes));
    _redoStack.clear();
    if (_undoStack.length > 20) {
      _undoStack.removeAt(0);
    }
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(List.from(_shapes));
    setState(() {
      _shapes.clear();
      _shapes.addAll(_undoStack.removeLast());
      if (_selectedShapeIndex >= _shapes.length) {
        _selectedShapeIndex = _shapes.isEmpty ? 0 : _shapes.length - 1;
      }
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(List.from(_shapes));
    setState(() {
      _shapes.clear();
      _shapes.addAll(_redoStack.removeLast());
      if (_selectedShapeIndex >= _shapes.length) {
        _selectedShapeIndex = _shapes.isEmpty ? 0 : _shapes.length - 1;
      }
    });
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _shapes.clear();
      _undoStack.clear();
      _redoStack.clear();
    });

    final size = await file.length();
    final pages = await LocalPdfService.getPageCount(file);
    if (mounted) {
      setState(() {
        _fileSize = size;
        _pageCount = pages;
        _targetPage = 1;
        // Seed default shape on first load
        _addNewShape(ShapeType.rectangle);
      });
    }
  }

  Future<void> _pickPdf() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Add Shapes',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final f = File(docs.first.storagePath!);
        if (await f.exists()) {
          await _loadFile(f, docs.first.fileName, 'Local Vault');
        }
      }
    } else {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        final f = File(files.first.path!);
        await _loadFile(f, files.first.name, 'Phone Storage');
      }
    }
  }

  void _addNewShape(ShapeType type) {
    _recordHistory();
    final newShape = PdfShapeOverlayModel(
      id: 'shape_${DateTime.now().millisecondsSinceEpoch}_${_shapes.length}',
      type: type,
      pageNumber: _targetPage,
      x: 100 + (_shapes.length * 15.0),
      y: 150 + (_shapes.length * 15.0),
      width: type == ShapeType.line || type == ShapeType.arrow ? 180 : 140,
      height: type == ShapeType.line || type == ShapeType.arrow ? 30 : 100,
      strokeColor: _strokeColor,
      strokeWidth: _strokeWidth,
      fillMode: _fillMode,
      applyToAllPages: _applyToAllPages,
    );

    setState(() {
      _shapes.add(newShape);
      _selectedShapeIndex = _shapes.length - 1;
      _currentShapeType = type;
    });
  }

  void _duplicateSelectedShape() {
    if (_shapes.isEmpty || _selectedShapeIndex >= _shapes.length) return;
    _recordHistory();
    final current = _shapes[_selectedShapeIndex];
    final duplicated = current.copyWith(
      id: 'shape_${DateTime.now().millisecondsSinceEpoch}',
      x: current.x + 20,
      y: current.y + 20,
    );
    setState(() {
      _shapes.add(duplicated);
      _selectedShapeIndex = _shapes.length - 1;
    });
  }

  void _deleteSelectedShape() {
    if (_shapes.isEmpty || _selectedShapeIndex >= _shapes.length) return;
    _recordHistory();
    setState(() {
      _shapes.removeAt(_selectedShapeIndex);
      if (_selectedShapeIndex >= _shapes.length) {
        _selectedShapeIndex = _shapes.isEmpty ? 0 : _shapes.length - 1;
      }
    });
  }

  void _updateSelectedShape(PdfShapeOverlayModel updated) {
    if (_selectedShapeIndex < _shapes.length) {
      setState(() {
        _shapes[_selectedShapeIndex] = updated;
      });
    }
  }

  Future<void> _handleApplyShapes() async {
    if (_selectedFile == null) {
      setState(() => _errorMessage = 'Please select a PDF document first.');
      return;
    }
    if (_shapes.isEmpty) {
      setState(
        () => _errorMessage = 'Please add at least one shape to the document.',
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      final outName =
          'Shapes_${_fileName?.replaceAll('.pdf', '') ?? 'document'}';
      final result = await LocalPdfService.addShapesToPdf(
        file: _selectedFile!,
        shapes: _shapes,
        outputTitle: outName,
      );

      if (!mounted) return;
      context.read<DocumentProvider>().loadDocuments();

      await PdfSuccessResultSheet.show(
        context,
        toolTitle: 'Add Shapes to PDF',
        document: result.document,
        pageCount: result.pageCount,
        customNote:
            'Rendered ${_shapes.length} vector shape(s) into document stream.',
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasActiveShape =
        _shapes.isNotEmpty && _selectedShapeIndex < _shapes.length;
    final activeShape = hasActiveShape ? _shapes[_selectedShapeIndex] : null;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text(
          'Add Shapes',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: Colors.white,
          ),
        ),
        backgroundColor: AppColors.darkNavy,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.undo_rounded, color: Colors.white, size: 20),
            tooltip: 'Undo',
            onPressed: _undoStack.isNotEmpty ? _undo : null,
          ),
          IconButton(
            icon: const Icon(Icons.redo_rounded, color: Colors.white, size: 20),
            tooltip: 'Redo',
            onPressed: _redoStack.isNotEmpty ? _redo : null,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selectedFile == null)
              _buildPickPdfCard()
            else
              PdfFilePickerHeader(
                file: _selectedFile!,
                fileName: _fileName ?? 'Document.pdf',
                fileSize: _fileSize,
                pageCount: _pageCount,
                sourceLabel: _sourceLabel,
                onChangeFile: _pickPdf,
              ),
            const SizedBox(height: 18),

            // Shape Selector Toolbar
            _buildShapeSelectionToolbar(),
            const SizedBox(height: 18),

            // Interactive PDF Overlay Preview
            if (_selectedFile != null && activeShape != null) ...[
              InteractivePdfOverlayPreview(
                pdfFile: _selectedFile,
                currentPage: activeShape.pageNumber,
                elementX: activeShape.x,
                elementY: activeShape.y,
                elementWidth: activeShape.width,
                elementHeight: activeShape.height,
                totalPages: _pageCount,
                label: activeShape.type.label,
                overlayChild: _buildShapeThumbnail(activeShape),
                onElementChanged: (rect) {
                  _updateSelectedShape(
                    activeShape.copyWith(
                      x: rect.left,
                      y: rect.top,
                      width: rect.width,
                      height: rect.height,
                    ),
                  );
                },
                onPageChanged: (page) {
                  _updateSelectedShape(activeShape.copyWith(pageNumber: page));
                  setState(() => _targetPage = page);
                },
              ),
              const SizedBox(height: 18),

              // Shape Properties (Thickness, Colors, Fill Mode)
              _buildShapePropertiesCard(activeShape),
              const SizedBox(height: 18),
            ],

            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.error),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AppColors.error,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Save Shapes Button
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _isProcessing ? null : _handleApplyShapes,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: _isProcessing
                    ? const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(width: 12),
                          Text(
                            'Rendering Vector Shapes...',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.check_circle_outline_rounded,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Save Shapes (${_shapes.length}) to PDF',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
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
  }

  Widget _buildPickPdfCard() {
    return GestureDetector(
      onTap: _pickPdf,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.borderColor(context), width: 1.5),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.category_rounded,
                size: 36,
                color: Color(0xFF10B981),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Select PDF Document',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Choose from Phone Storage or Local Vault',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShapeSelectionToolbar() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Shape Type',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textColor(context),
                ),
              ),
              if (_shapes.isNotEmpty)
                Text(
                  '${_shapes.length} active',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final type in ShapeType.values)
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _currentShapeType = type);
                      _addNewShape(type);
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: _currentShapeType == type
                            ? AppColors.primary.withValues(alpha: 0.1)
                            : AppColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _currentShapeType == type
                              ? AppColors.primary
                              : AppColors.borderColor(context),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            type.icon,
                            color: _currentShapeType == type
                                ? AppColors.primary
                                : AppColors.textSecondaryColor(context),
                            size: 22,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            type.label,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: _currentShapeType == type
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: _currentShapeType == type
                                  ? AppColors.primary
                                  : AppColors.textSecondaryColor(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (_shapes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: _duplicateSelectedShape,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text(
                    'Duplicate',
                    style: TextStyle(fontSize: 11),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _deleteSelectedShape,
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 16,
                    color: AppColors.error,
                  ),
                  label: const Text(
                    'Delete',
                    style: TextStyle(fontSize: 11, color: AppColors.error),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    visualDensity: VisualDensity.compact,
                    side: const BorderSide(color: AppColors.error),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildShapePropertiesCard(PdfShapeOverlayModel shape) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.palette_outlined,
                color: AppColors.primary,
                size: 18,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Shape Styling & Appearance',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
              Switch(
                value: shape.applyToAllPages,
                activeThumbColor: AppColors.primary,
                onChanged: (v) {
                  _recordHistory();
                  setState(() => _applyToAllPages = v);
                  _updateSelectedShape(shape.copyWith(applyToAllPages: v));
                },
              ),
              const Text(
                'All Pages',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Color Palette Row
          Text(
            'Stroke Color',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final color in _availableColors)
                GestureDetector(
                  onTap: () {
                    _recordHistory();
                    setState(() => _strokeColor = color);
                    _updateSelectedShape(shape.copyWith(strokeColor: color));
                  },
                  child: Container(
                    margin: const EdgeInsets.only(right: 12),
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: shape.strokeColor == color
                            ? AppColors.primary
                            : Colors.transparent,
                        width: 2.5,
                      ),
                      boxShadow: [
                        if (shape.strokeColor == color)
                          BoxShadow(
                            color: color.withValues(alpha: 0.4),
                            blurRadius: 6,
                            spreadRadius: 1,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),

          // Stroke Thickness Slider
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Stroke Thickness',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              Text(
                '${shape.strokeWidth.toStringAsFixed(1)} pt',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          Slider(
            value: shape.strokeWidth,
            min: 1.0,
            max: 10.0,
            divisions: 9,
            activeColor: AppColors.primary,
            onChanged: (v) {
              setState(() => _strokeWidth = v);
              _updateSelectedShape(shape.copyWith(strokeWidth: v));
            },
          ),
          const SizedBox(height: 8),

          // Fill Mode Choices (Outline, 25% tint, Solid)
          if (shape.type == ShapeType.rectangle ||
              shape.type == ShapeType.circle) ...[
            Text(
              'Fill Style',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final mode in ShapeFillMode.values)
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        _recordHistory();
                        setState(() => _fillMode = mode);
                        _updateSelectedShape(shape.copyWith(fillMode: mode));
                      },
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: shape.fillMode == mode
                              ? AppColors.primary.withValues(alpha: 0.1)
                              : AppColors.background,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: shape.fillMode == mode
                                ? AppColors.primary
                                : AppColors.borderColor(context),
                          ),
                        ),
                        child: Text(
                          mode == ShapeFillMode.transparent
                              ? 'Outline'
                              : mode == ShapeFillMode.lightTint
                              ? '25% Tint'
                              : 'Solid',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: shape.fillMode == mode
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: shape.fillMode == mode
                                ? AppColors.primary
                                : AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildShapeThumbnail(PdfShapeOverlayModel shape) {
    return CustomPaint(
      painter: _VectorShapeThumbnailPainter(shape),
      size: Size.infinite,
    );
  }
}

class _VectorShapeThumbnailPainter extends CustomPainter {
  final PdfShapeOverlayModel shape;

  _VectorShapeThumbnailPainter(this.shape);

  @override
  void paint(Canvas canvas, Size size) {
    final strokePaint = Paint()
      ..color = shape.strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = shape.strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..color = shape.fillMode == ShapeFillMode.lightTint
          ? shape.strokeColor.withValues(alpha: 0.25)
          : shape.strokeColor
      ..style = PaintingStyle.fill;

    final rect = Rect.fromLTWH(0, 0, size.width, size.height);

    switch (shape.type) {
      case ShapeType.rectangle:
        if (shape.fillMode != ShapeFillMode.transparent) {
          canvas.drawRect(rect, fillPaint);
        }
        canvas.drawRect(rect, strokePaint);
        break;

      case ShapeType.circle:
        if (shape.fillMode != ShapeFillMode.transparent) {
          canvas.drawOval(rect, fillPaint);
        }
        canvas.drawOval(rect, strokePaint);
        break;

      case ShapeType.line:
        canvas.drawLine(
          Offset(0, size.height / 2),
          Offset(size.width, size.height / 2),
          strokePaint,
        );
        break;

      case ShapeType.arrow:
        final start = Offset(0, size.height / 2);
        final end = Offset(size.width, size.height / 2);
        canvas.drawLine(start, end, strokePaint);

        // Arrow tip
        const arrowSize = 14.0;
        final path = Path()
          ..moveTo(end.dx, end.dy)
          ..lineTo(end.dx - arrowSize, end.dy - (arrowSize / 2))
          ..lineTo(end.dx - arrowSize, end.dy + (arrowSize / 2))
          ..close();
        canvas.drawPath(
          path,
          Paint()
            ..color = shape.strokeColor
            ..style = PaintingStyle.fill,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _VectorShapeThumbnailPainter oldDelegate) =>
      true;
}
