import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../services/organize_pdf_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_page_thumbnail_grid.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

class OrganizePdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const OrganizePdfScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<OrganizePdfScreen> createState() => _OrganizePdfScreenState();
}

class _OrganizePdfScreenState extends State<OrganizePdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  List<OrganizePageItem> _items = [];
  List<OrganizePageItem> _historySnapshot = [];
  final TextEditingController _titleController = TextEditingController();

  bool _isLoadingPages = false;
  bool _isProcessing = false;
  String _processingStep = 'Organizing pages...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      if (widget.initialFile!.existsSync()) {
        final size = widget.initialFile!.lengthSync();
        int count = 1;
        try {
          final doc = sf.PdfDocument(inputBytes: widget.initialFile!.readAsBytesSync());
          count = doc.pages.count;
          doc.dispose();
        } catch (_) {}
        _selectedFile = widget.initialFile;
        _fileName = widget.initialFileName ?? 'Document.pdf';
        _sourceLabel = 'Local Vault';
        _fileSize = size;
        _pageCount = count;
        _items = List.generate(
          count,
          (i) => OrganizePageItem(originalPageIndex: i),
        );
        _historySnapshot = _items.map((e) => e.copy()).toList();
        _titleController.text = '${_fileName!.replaceAll('.pdf', '')}_organized';
      } else {
        _loadFile(widget.initialFile!, widget.initialFileName ?? 'Document.pdf', 'Local Vault');
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _isLoadingPages = true;
      _errorMessage = null;
      _titleController.text = '${name.replaceAll('.pdf', '')}_organized';
    });

    try {
      final size = await file.length();
      final count = await LocalPdfService.getPageCount(file);

      final items = List.generate(
        count,
        (i) => OrganizePageItem(originalPageIndex: i),
      );

      setState(() {
        _fileSize = size;
        _pageCount = count;
        _items = items;
        _historySnapshot = items.map((e) => e.copy()).toList();
        _isLoadingPages = false;
      });
    } catch (e) {
      setState(() {
        _isLoadingPages = false;
        _errorMessage = 'Could not load PDF: $e';
      });
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Organize',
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

  void _rotatePage(int index) {
    setState(() {
      final item = _items[index];
      item.rotation = (item.rotation + 90) % 360;
    });
  }

  void _duplicatePage(int index) {
    setState(() {
      final item = _items[index];
      final duplicate = item.copy()..isDuplicate = true;
      _items.insert(index + 1, duplicate);
    });
  }

  void _deletePage(int index) {
    setState(() {
      final item = _items[index];
      item.isDeleted = !item.isDeleted;
    });
  }

  void _rotateAllPages() {
    setState(() {
      for (final item in _items) {
        item.rotation = (item.rotation + 90) % 360;
      }
    });
  }

  void _resetToOriginal() {
    setState(() {
      _items = _historySnapshot.map((e) => e.copy()).toList();
    });
  }

  Future<void> _saveOrganizedPdf() async {
    if (_selectedFile == null) return;

    final activeCount = _items.where((i) => !i.isDeleted).length;
    if (activeCount == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot save document with 0 pages. Unmark at least 1 page.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _processingStep = 'Preparing reorganized structure...';
      _processingProgress = 0.2;
      _errorMessage = null;
    });

    try {
      final title = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : '${_fileName?.replaceAll('.pdf', '')}_organized';

      final result = await OrganizePdfEngine.process(
        file: _selectedFile!,
        pages: _items,
        outputTitle: title,
        onProgress: (p, s) {
          if (mounted) {
            setState(() {
              _processingProgress = p;
              _processingStep = s;
            });
          }
        },
      );

      if (mounted) {
        final docProvider = context.read<DocumentProvider>();
        await docProvider.addDocument(result.document);
      }

      setState(() => _isProcessing = false);

      if (mounted) {
        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: result.pageCount,
          toolTitle: 'Organize PDF',
          customNote: 'Document reorganized with ${result.pageCount} active pages.',
        );
      }
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _items.where((i) => !i.isDeleted).length;
    final deletedCount = _items.where((i) => i.isDeleted).length;

    final cards = List.generate(_items.length, (i) {
      final it = _items[i];
      return PageCardItem(
        pageNumber: it.originalPageIndex + 1,
        rotation: it.rotation,
        isDeleted: it.isDeleted,
        isDuplicate: it.isDuplicate,
        badgeType: it.isDeleted ? PageBadgeType.remove : PageBadgeType.none,
      );
    });

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: ToolAppBar(
        title: 'Organize PDF',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: _resetToOriginal,
              child: const Text('Reset', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            ),
        ],
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Save $activeCount Pages as PDF',
              icon: Icons.save_rounded,
              onPressed: activeCount > 0 && !_isProcessing ? _saveOrganizedPdf : null,
              isLoading: _isProcessing,
              summaryText: '$activeCount active of ${_items.length} total pages',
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
                    icon: Icons.auto_awesome_mosaic_rounded,
                    title: 'Select PDF to Organize',
                    subtitle: 'Reorder, rotate, duplicate, and remove pages with instant lossless preview and export.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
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
                  const SizedBox(height: 16),

                  OperationInsightCard(
                    title: 'Document Insights',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Active Pages',
                        value: '$activeCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.layers_rounded,
                        label: 'Total Pages',
                        value: '${_items.length}',
                      ),
                      const InsightMetricItem(
                        icon: Icons.picture_as_pdf_rounded,
                        label: 'Format',
                        value: 'PDF',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  _buildToolbar(activeCount, deletedCount),
                  const SizedBox(height: 16),

                  if (_isLoadingPages)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else
                    PdfPageThumbnailGrid(
                      pages: cards,
                      showActions: true,
                      onRotatePage: _rotatePage,
                      onDuplicatePage: _duplicatePage,
                      onDeletePage: _deletePage,
                    ),

                  const SizedBox(height: 20),
                  _buildReorderHint(),
                  const SizedBox(height: 16),
                  _buildOutputTitleCard(),
                ],

                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.error),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ),
                ],
              ],
            ),
          ),

          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Organizing PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildToolbar(int activeCount, int deletedCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$activeCount active pages',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                if (deletedCount > 0)
                  Text(
                    '$deletedCount pages deleted',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: _rotateAllPages,
            icon: const Icon(Icons.rotate_90_degrees_cw_rounded, size: 16),
            label: const Text('Rotate All'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              textStyle: const TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.undo_rounded, size: 20),
            tooltip: 'Reset',
            onPressed: _resetToOriginal,
          ),
        ],
      ),
    );
  }

  Widget _buildReorderHint() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: AppColors.textSecondary),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Use the mini buttons on each card to rotate individual pages, duplicate pages, or mark them for deletion.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOutputTitleCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Organized Document Title',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _titleController,
            decoration: InputDecoration(
              hintText: 'Enter title for organized PDF',
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              filled: true,
              fillColor: AppColors.surfaceMuted,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              suffixText: '.pdf',
            ),
          ),
        ],
      ),
    );
  }
}
