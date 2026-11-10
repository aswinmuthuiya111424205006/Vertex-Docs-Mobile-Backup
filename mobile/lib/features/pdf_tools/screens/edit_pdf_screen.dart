import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

class EditPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const EditPdfScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<EditPdfScreen> createState() => _EditPdfScreenState();
}

class _EditPdfScreenState extends State<EditPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  int _currentPage = 1;
  double _zoomLevel = 1.0;

  // Overlays state
  final List<PdfEditElement> _elements = [];
  final List<List<PdfEditElement>> _undoStack = [];
  final List<List<PdfEditElement>> _redoStack = [];

  // Active Tool Selection
  PdfEditElementType _activeTool = PdfEditElementType.text;
  final Color _selectedColor = const Color(0xFF7138F0);
  final double _strokeWidth = 2.0;
  final double _fontSize = 14.0;
  final TextEditingController _textInputController = TextEditingController(text: 'Sample Text');

  // Freehand drawing points buffer
  final List<Offset> _currentDrawingPoints = [];

  bool _isProcessing = false;
  String _processingStep = 'Preparing vector graphics canvas...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'Document.pdf', 'Local Vault');
    }
  }

  @override
  void dispose() {
    _textInputController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _elements.clear();
      _undoStack.clear();
      _redoStack.clear();
      _currentPage = 1;
    });

    final size = await file.length();
    final pages = await LocalPdfService.getPageCount(file);

    if (mounted) {
      setState(() {
        _fileSize = size;
        _pageCount = pages;
      });
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF Document',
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

  void _recordHistory() {
    _undoStack.add(List.from(_elements));
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _redoStack.add(List.from(_elements));
      _elements.clear();
      _elements.addAll(_undoStack.removeLast());
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    setState(() {
      _undoStack.add(List.from(_elements));
      _elements.clear();
      _elements.addAll(_redoStack.removeLast());
    });
  }

  void _addTextOverlay() {
    final text = _textInputController.text.trim();
    if (text.isEmpty) return;

    _recordHistory();
    setState(() {
      _elements.add(
        PdfEditElement(
          type: PdfEditElementType.text,
          pageNumber: _currentPage,
          x: 50,
          y: 80,
          text: text,
          fontSize: _fontSize,
          color: _selectedColor,
        ),
      );
    });
  }

  void _addShape(PdfEditElementType shapeType) {
    _recordHistory();
    setState(() {
      _elements.add(
        PdfEditElement(
          type: shapeType,
          pageNumber: _currentPage,
          x: 40,
          y: 100,
          width: shapeType == PdfEditElementType.rectangle ? 140 : 160,
          height: shapeType == PdfEditElementType.rectangle ? 70 : 0,
          strokeWidth: _strokeWidth,
          color: _selectedColor,
        ),
      );
    });
  }

  void _addHighlight() {
    _recordHistory();
    setState(() {
      _elements.add(
        PdfEditElement(
          type: PdfEditElementType.highlight,
          pageNumber: _currentPage,
          x: 30,
          y: 120,
          width: 200,
          height: 18,
          color: const Color(0xFFFFEB3B),
          opacity: 0.4,
        ),
      );
    });
  }

  Future<void> _addImageOverlay() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked != null) {
      _recordHistory();
      setState(() {
        _elements.add(
          PdfEditElement(
            type: PdfEditElementType.image,
            pageNumber: _currentPage,
            x: 60,
            y: 140,
            width: 100,
            height: 100,
            imageFile: File(picked.path),
          ),
        );
      });
    }
  }

  void _removeElement(int index) {
    _recordHistory();
    setState(() {
      _elements.removeAt(index);
    });
  }

  Future<void> _saveEditedPdf() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Preparing ${_elements.length} vector overlay elements...';
      _processingProgress = 0.25;
      _errorMessage = null;
    });

    try {
      setState(() {
        _processingStep = 'Rendering graphics primitives onto PDF page streams...';
        _processingProgress = 0.70;
      });

      final result = await LocalPdfService.editPdf(
        file: _selectedFile!,
        elements: _elements,
        outputTitle: '${_fileName?.replaceAll('.pdf', '')}_Edited',
      );

      setState(() {
        _processingStep = 'Saving to Local Vault...';
        _processingProgress = 0.95;
      });

      if (!mounted) return;
      context.read<DocumentProvider>().addDocument(result.document);

      await PdfSuccessResultSheet.show(
        context,
        document: result.document,
        pageCount: result.pageCount,
        toolTitle: 'Document Edited',
        customNote: 'High-fidelity vector annotations and overlays successfully merged.',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: ToolAppBar(
        title: 'Edit PDF',
        subtitle: 'Add vector overlays, annotations, and shapes',
        actions: [
          IconButton(
            icon: const Icon(Icons.undo_rounded, color: Colors.white),
            onPressed: _undoStack.isNotEmpty ? _undo : null,
            tooltip: 'Undo',
          ),
          IconButton(
            icon: const Icon(Icons.redo_rounded, color: Colors.white),
            onPressed: _redoStack.isNotEmpty ? _redo : null,
            tooltip: 'Redo',
          ),
        ],
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Save Edited PDF',
              icon: Icons.save_rounded,
              onPressed: !_isProcessing ? _saveEditedPdf : null,
              isLoading: _isProcessing,
              summaryText: '$_pageCount pages • ${_elements.length} overlay${_elements.length == 1 ? '' : 's'} placed',
            )
          : null,
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selectedFile == null)
                  DocumentPickerHeroCard(
                    icon: Icons.edit_note_rounded,
                    title: 'Annotate & Edit PDF',
                    subtitle: 'Add text boxes, geometric shapes, highlighter bars, freehand pencil drawings, and image stamps on any page.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
                    highlightPills: const ['Vector Text & Shapes', 'Interactive Canvas', 'Freehand Annotations'],
                  ),
                if (_selectedFile != null) ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Document.pdf',
                    fileSize: _fileSize,
                    pageCount: _pageCount,
                    sourceLabel: _sourceLabel,
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 14),
                  _buildDisclaimerBanner(),
                  const SizedBox(height: 14),
                  _buildPageAndZoomBar(),
                  const SizedBox(height: 14),
                  _buildToolSelectorToolbar(),
                  const SizedBox(height: 14),
                  _buildInteractiveCanvasCard(),
                  const SizedBox(height: 14),
                  if (_elements.isNotEmpty) _buildAddedElementsCard(),
                  const SizedBox(height: 16),
                  if (_errorMessage != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.error),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(color: AppColors.error, fontSize: 13),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Merging Annotations',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildDisclaimerBanner() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF93C5FD)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: Color(0xFF1D4ED8), size: 20),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Edits are rendered as high-fidelity vector overlays, text boxes, and annotations. Underlying compressed font outlines are preserved non-destructively.',
              style: TextStyle(fontSize: 12, color: Color(0xFF1E3A8A), height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPageAndZoomBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left_rounded, color: AppColors.primary),
                onPressed: _currentPage > 1 ? () => setState(() => _currentPage--) : null,
                visualDensity: VisualDensity.compact,
              ),
              Text(
                'Page $_currentPage of $_pageCount',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.text),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right_rounded, color: AppColors.primary),
                onPressed: _currentPage < _pageCount ? () => setState(() => _currentPage++) : null,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.zoom_out_rounded, size: 20, color: AppColors.textSecondary),
                onPressed: _zoomLevel > 0.8 ? () => setState(() => _zoomLevel -= 0.1) : null,
                visualDensity: VisualDensity.compact,
              ),
              Text(
                '${(_zoomLevel * 100).toInt()}%',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text),
              ),
              IconButton(
                icon: const Icon(Icons.zoom_in_rounded, size: 20, color: AppColors.textSecondary),
                onPressed: _zoomLevel < 1.4 ? () => setState(() => _zoomLevel += 0.1) : null,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildToolSelectorToolbar() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildToolChip(PdfEditElementType.text, 'Text Overlay', Icons.text_fields_rounded),
              _buildToolChip(PdfEditElementType.rectangle, 'Rectangle', Icons.crop_square_rounded),
              _buildToolChip(PdfEditElementType.line, 'Line', Icons.show_chart_rounded),
              _buildToolChip(PdfEditElementType.highlight, 'Highlight', Icons.brush_rounded),
              _buildToolChip(PdfEditElementType.drawing, 'Freehand', Icons.gesture_rounded),
              _buildToolChip(PdfEditElementType.image, 'Image Stamp', Icons.image_rounded),
            ],
          ),
          const SizedBox(height: 12),
          if (_activeTool == PdfEditElementType.text) ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _textInputController,
                    decoration: InputDecoration(
                      labelText: 'Text Content',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _addTextOverlay,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                  child: const Text('Add Text', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ] else if (_activeTool == PdfEditElementType.rectangle || _activeTool == PdfEditElementType.line) ...[
            ElevatedButton.icon(
              onPressed: () => _addShape(_activeTool),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text('Insert ${_activeTool == PdfEditElementType.rectangle ? 'Rectangle' : 'Line'}'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ] else if (_activeTool == PdfEditElementType.highlight) ...[
            ElevatedButton.icon(
              onPressed: _addHighlight,
              icon: const Icon(Icons.brush_rounded, size: 18),
              label: const Text('Insert Highlight Bar'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ] else if (_activeTool == PdfEditElementType.image) ...[
            ElevatedButton.icon(
              onPressed: _addImageOverlay,
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: const Text('Pick Image from Gallery'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildToolChip(PdfEditElementType type, String label, IconData icon) {
    final isSelected = _activeTool == type;
    return ChoiceChip(
      avatar: Icon(icon, size: 16, color: isSelected ? Colors.white : AppColors.text),
      label: Text(label, style: TextStyle(fontSize: 12, fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500, color: isSelected ? Colors.white : AppColors.text)),
      selected: isSelected,
      selectedColor: AppColors.primary,
      backgroundColor: AppColors.surfaceMuted,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: isSelected ? AppColors.primary : AppColors.border)),
      onSelected: (val) {
        if (val) setState(() => _activeTool = type);
      },
    );
  }

  Widget _buildInteractiveCanvasCard() {
    final pageElements = _elements.where((e) => e.pageNumber == _currentPage).toList();

    return Container(
      height: 280,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            // Watermark/Page placeholder background
            Center(
              child: Opacity(
                opacity: 0.15,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.picture_as_pdf_rounded, size: 80, color: AppColors.primary),
                    const SizedBox(height: 8),
                    Text('Page $_currentPage Canvas', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
            // Render added elements on this page
            ...pageElements.map((elem) {
              return Positioned(
                left: elem.x,
                top: elem.y,
                child: _buildElementWidget(elem),
              );
            }),
            // Freehand drawing detector
            if (_activeTool == PdfEditElementType.drawing)
              GestureDetector(
                onPanStart: (details) {
                  _recordHistory();
                  setState(() {
                    _currentDrawingPoints.clear();
                    _currentDrawingPoints.add(details.localPosition);
                  });
                },
                onPanUpdate: (details) {
                  setState(() {
                    _currentDrawingPoints.add(details.localPosition);
                  });
                },
                onPanEnd: (_) {
                  setState(() {
                    if (_currentDrawingPoints.length > 1) {
                      _elements.add(
                        PdfEditElement(
                          type: PdfEditElementType.drawing,
                          pageNumber: _currentPage,
                          points: List.from(_currentDrawingPoints),
                          color: _selectedColor,
                          strokeWidth: _strokeWidth,
                        ),
                      );
                    }
                    _currentDrawingPoints.clear();
                  });
                },
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _FreehandPainter(_currentDrawingPoints, _selectedColor, _strokeWidth),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildElementWidget(PdfEditElement elem) {
    switch (elem.type) {
      case PdfEditElementType.text:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
          ),
          child: Text(
            elem.text ?? '',
            style: TextStyle(
              fontSize: elem.fontSize ?? 14,
              color: elem.color,
              fontWeight: FontWeight.bold,
            ),
          ),
        );
      case PdfEditElementType.rectangle:
        return Container(
          width: elem.width ?? 100,
          height: elem.height ?? 50,
          decoration: BoxDecoration(
            border: Border.all(color: elem.color, width: elem.strokeWidth),
          ),
        );
      case PdfEditElementType.highlight:
        return Container(
          width: elem.width ?? 120,
          height: elem.height ?? 18,
          color: elem.color.withValues(alpha: elem.opacity),
        );
      case PdfEditElementType.line:
        return Container(
          width: elem.width ?? 100,
          height: elem.strokeWidth,
          color: elem.color,
        );
      case PdfEditElementType.image:
        return elem.imageFile != null
            ? Image.file(elem.imageFile!, width: elem.width ?? 80, height: elem.height ?? 80, fit: BoxFit.contain)
            : const Icon(Icons.image, size: 40);
      case PdfEditElementType.drawing:
        return const SizedBox();
    }
  }

  Widget _buildAddedElementsCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Active Overlays on Page', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.text)),
              Text('${_elements.length} total', style: const TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 8),
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _elements.length,
            itemBuilder: (ctx, idx) {
              final e = _elements[idx];
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(_getIconForType(e.type), size: 18, color: AppColors.primary),
                title: Text('${e.type.name.toUpperCase()} (Page ${e.pageNumber})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text)),
                subtitle: e.text != null ? Text(e.text!, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)) : null,
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.error),
                  onPressed: () => _removeElement(idx),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  IconData _getIconForType(PdfEditElementType type) {
    switch (type) {
      case PdfEditElementType.text:
        return Icons.text_fields_rounded;
      case PdfEditElementType.rectangle:
        return Icons.crop_square_rounded;
      case PdfEditElementType.line:
        return Icons.show_chart_rounded;
      case PdfEditElementType.highlight:
        return Icons.brush_rounded;
      case PdfEditElementType.drawing:
        return Icons.gesture_rounded;
      case PdfEditElementType.image:
        return Icons.image_rounded;
    }
  }
}

class _FreehandPainter extends CustomPainter {
  final List<Offset> points;
  final Color color;
  final double strokeWidth;

  _FreehandPainter(this.points, this.color, this.strokeWidth);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < points.length - 1; i++) {
      canvas.drawLine(points[i], points[i + 1], paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FreehandPainter oldDelegate) => true;
}
