import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../../core/utils/page_range_parser.dart';
import '../../documents/providers/document_provider.dart';
import '../../preview/screens/pdf_preview_screen.dart';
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

  const OrganizePdfScreen({super.key, this.initialFile, this.initialFileName});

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
  final List<List<OrganizePageItem>> _undoStack = [];
  final List<List<OrganizePageItem>> _redoStack = [];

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
      final file = widget.initialFile!;
      final name = widget.initialFileName ?? 'Document.pdf';
      bool initializedSync = false;
      if (file.existsSync()) {
        try {
          final size = file.lengthSync();
          final bytes = file.readAsBytesSync();
          final headerLength = bytes.length < 1024 ? bytes.length : 1024;
          final headerSnippet = String.fromCharCodes(
            bytes.sublist(0, headerLength),
          );
          if (headerSnippet.contains('%PDF-')) {
            final doc = sf.PdfDocument(inputBytes: bytes);
            final count = doc.pages.count;
            doc.dispose();
            if (count > 0) {
              _selectedFile = file;
              _fileName = name;
              _sourceLabel = 'Local Vault';
              _fileSize = size;
              _pageCount = count;
              _items = List.generate(
                count,
                (i) => OrganizePageItem(
                  originalPageIndex: i,
                  sourceFile: file,
                  sourceFileName: name,
                ),
              );
              _historySnapshot = _items.map((e) => e.copy()).toList();
              _titleController.text =
                  '${name.replaceAll('.pdf', '')}_organized';
              initializedSync = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _loadThumbnails(file);
              });
            }
          }
        } catch (_) {
          initializedSync = false;
        }
      }
      if (!initializedSync) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _loadFile(file, name, 'Local Vault');
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  void _recordUndo() {
    _undoStack.add(_items.map((e) => e.copy()).toList());
    if (_undoStack.length > 30) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_items.map((e) => e.copy()).toList());
    setState(() {
      _items = _undoStack.removeLast();
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_items.map((e) => e.copy()).toList());
    setState(() {
      _items = _redoStack.removeLast();
    });
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _isLoadingPages = true;
      _errorMessage = null;
    });

    try {
      final validation = await OrganizePdfEngine.validatePdf(file);
      if (!validation.isValid) {
        setState(() {
          _isLoadingPages = false;
          _errorMessage = validation.errorMessage ?? 'Invalid PDF file.';
        });
        return;
      }

      final count = validation.pageCount;
      final size = validation.sizeBytes;

      final items = List.generate(
        count,
        (i) => OrganizePageItem(
          originalPageIndex: i,
          sourceFile: file,
          sourceFileName: name,
        ),
      );

      setState(() {
        _selectedFile = file;
        _fileName = name;
        _sourceLabel = source;
        _fileSize = size;
        _pageCount = count;
        _items = items;
        _historySnapshot = items.map((e) => e.copy()).toList();
        _undoStack.clear();
        _redoStack.clear();
        _titleController.text = '${name.replaceAll('.pdf', '')}_organized';
        _isLoadingPages = false;
      });

      _loadThumbnails(file);
    } catch (e) {
      setState(() {
        _isLoadingPages = false;
        _errorMessage = 'Could not load PDF: $e';
      });
    }
  }

  void _loadThumbnails(File file) async {
    final currentFile = _selectedFile;
    if (currentFile == null) return;
    for (int i = 0; i < _items.length; i++) {
      if (!mounted || _selectedFile != currentFile) return;
      if (_items[i].thumbnailBytes != null) continue;
      final item = _items[i];
      final srcFile = item.sourceFile ?? currentFile;
      final thumb = await OrganizePdfEngine.renderPageThumbnail(
        srcFile,
        item.originalPageIndex,
      );
      if (thumb != null && mounted && _selectedFile == currentFile) {
        setState(() {
          item.thumbnailBytes = thumb;
        });
      }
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

  void _movePage(int fromIndex, int toIndex) {
    if (fromIndex == toIndex ||
        fromIndex < 0 ||
        toIndex < 0 ||
        fromIndex >= _items.length ||
        toIndex >= _items.length) {
      return;
    }
    _recordUndo();
    setState(() {
      final item = _items.removeAt(fromIndex);
      _items.insert(toIndex, item);
    });
  }

  void _movePageLeft(int index) {
    if (index <= 0) return;
    _movePage(index, index - 1);
  }

  void _movePageRight(int index) {
    if (index >= _items.length - 1) return;
    _movePage(index, index + 1);
  }

  void _rotatePage(int index) {
    _recordUndo();
    setState(() {
      final item = _items[index];
      item.rotation = (item.rotation + 90) % 360;
    });
  }

  void _rotateSelectedPages() {
    final selected = _items.where((p) => p.isSelected).toList();
    if (selected.isEmpty) return;
    _recordUndo();
    setState(() {
      for (final item in selected) {
        item.rotation = (item.rotation + 90) % 360;
      }
    });
  }

  void _rotateAllPages() {
    _recordUndo();
    setState(() {
      for (final item in _items) {
        item.rotation = (item.rotation + 90) % 360;
      }
    });
  }

  void _duplicatePage(int index) {
    _recordUndo();
    setState(() {
      final item = _items[index];
      final duplicate = item.copy()
        ..isDuplicate = true
        ..isSelected = false;
      _items.insert(index + 1, duplicate);
    });
  }

  void _duplicateSelectedPages() {
    final selectedIndices = <int>[];
    for (int i = 0; i < _items.length; i++) {
      if (_items[i].isSelected) selectedIndices.add(i);
    }
    if (selectedIndices.isEmpty) return;

    _recordUndo();
    setState(() {
      int offset = 1;
      for (final idx in selectedIndices) {
        final item = _items[idx + (offset - 1)];
        final duplicate = item.copy()
          ..isDuplicate = true
          ..isSelected = false;
        _items.insert(idx + offset, duplicate);
        offset++;
      }
    });
  }

  Future<void> _confirmDeletePages({int? singleIndex}) async {
    final count = singleIndex != null
        ? 1
        : _items.where((p) => p.isSelected).length;
    if (count == 0) return;

    if (_items.length - count <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cannot delete all pages. At least 1 page must remain in the document.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.delete_outline_rounded, color: AppColors.error),
            const SizedBox(width: 8),
            Text(singleIndex != null ? 'Delete Page?' : 'Delete $count Pages?'),
          ],
        ),
        content: Text(
          singleIndex != null
              ? 'Are you sure you want to remove this page from the output PDF? You can restore it using Undo.'
              : 'Are you sure you want to remove $count selected pages from the output PDF? You can restore them using Undo.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      _recordUndo();
      setState(() {
        if (singleIndex != null) {
          _items.removeAt(singleIndex);
        } else {
          _items.removeWhere((p) => p.isSelected);
        }
      });
    }
  }

  void _toggleSelectPage(int index) {
    setState(() {
      _items[index].isSelected = !_items[index].isSelected;
    });
  }

  void _selectAllPages() {
    setState(() {
      for (final item in _items) {
        item.isSelected = true;
      }
    });
  }

  void _deselectAllPages() {
    setState(() {
      for (final item in _items) {
        item.isSelected = false;
      }
    });
  }

  void _resetToOriginal() {
    _recordUndo();
    setState(() {
      _items = _historySnapshot.map((e) => e.copy()).toList();
    });
  }

  Future<void> _extractSelectedPages() async {
    if (_selectedFile == null) return;
    final selected = _items.where((p) => p.isSelected).toList();
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select at least 1 page to extract.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final titleCtrl = TextEditingController(
      text: '${_fileName?.replaceAll('.pdf', '')}_extracted',
    );

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.output_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Text('Extract Selected Pages'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Extract ${selected.length} pages into a separate PDF:'),
            const SizedBox(height: 12),
            TextField(
              style: TextStyle(color: AppColors.textColor(context)),
              controller: titleCtrl,
              decoration: InputDecoration(
                labelText: 'Document Title',
                suffixText: '.pdf',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Extract'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Extracting ${selected.length} pages...';
      _processingProgress = 0.3;
    });

    try {
      final result = await OrganizePdfEngine.extractPages(
        file: _selectedFile!,
        selectedPages: selected,
        outputTitle: titleCtrl.text.trim().isNotEmpty
            ? titleCtrl.text.trim()
            : null,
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
          toolTitle: 'Extract Pages',
          customNote:
              'Extracted ${result.pageCount} pages into a standalone PDF document.',
        );
      }
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMessage = 'Extraction failed: $e';
      });
    }
  }

  Future<void> _insertPagesFromOtherPdf() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Insert Pages From',
    );
    if (choice == null || !mounted) return;

    File? secondFile;
    String secondName = 'Inserted_Doc.pdf';

    if (choice == PdfSourceChoice.localVault) {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final f = File(docs.first.storagePath!);
        if (await f.exists()) {
          secondFile = f;
          secondName = docs.first.fileName;
        }
      }
    } else {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        secondFile = File(files.first.path!);
        secondName = files.first.name;
      }
    }

    if (secondFile == null || !mounted) return;

    final validation = await OrganizePdfEngine.validatePdf(secondFile);
    if (!mounted) return;
    if (!validation.isValid) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            validation.errorMessage ?? 'Cannot insert pages from invalid PDF.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final totalPages = validation.pageCount;
    final rangeCtrl = TextEditingController(text: '1-$totalPages');
    int insertPosition = 2; // 0 = Beginning, 1 = After Selection, 2 = At End

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.add_to_photos_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Insert Pages from $secondName',
                  style: const TextStyle(fontSize: 16),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Available pages in source: $totalPages'),
              const SizedBox(height: 12),
              TextField(
                style: TextStyle(color: AppColors.textColor(context)),
                controller: rangeCtrl,
                decoration: InputDecoration(
                  labelText: 'Page Selection (e.g. 1-$totalPages or 1, 3)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Insert Position:',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 8),
              _buildPositionOption(
                label: 'At the end of document',
                value: 2,
                selectedValue: insertPosition,
                onTap: () => setDialogState(() => insertPosition = 2),
              ),
              _buildPositionOption(
                label: 'At the beginning',
                value: 0,
                selectedValue: insertPosition,
                onTap: () => setDialogState(() => insertPosition = 0),
              ),
              if (_items.any((p) => p.isSelected))
                _buildPositionOption(
                  label: 'After current selection',
                  value: 1,
                  selectedValue: insertPosition,
                  onTap: () => setDialogState(() => insertPosition = 1),
                ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Insert Pages'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    final targetPageNumbers = PageRangeParser.parse(
      rangeCtrl.text.trim(),
      totalPages,
    );
    if (targetPageNumbers.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No valid pages found in the specified range.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final newItems = targetPageNumbers.map((p) {
      return OrganizePageItem(
        originalPageIndex: p - 1,
        sourceFile: secondFile,
        sourceFileName: secondName,
      );
    }).toList();

    _recordUndo();
    setState(() {
      int insertIndex = _items.length;
      if (insertPosition == 0) {
        insertIndex = 0;
      } else if (insertPosition == 1) {
        final lastSelected = _items.lastIndexWhere((p) => p.isSelected);
        insertIndex = lastSelected != -1 ? lastSelected + 1 : _items.length;
      }
      _items.insertAll(insertIndex, newItems);
    });

    // Start background thumbnail loading for newly inserted pages
    for (final item in newItems) {
      OrganizePdfEngine.renderPageThumbnail(
        secondFile,
        item.originalPageIndex,
      ).then((thumb) {
        if (thumb != null && mounted) {
          setState(() {
            item.thumbnailBytes = thumb;
          });
        }
      });
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Inserted ${newItems.length} pages from $secondName.'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  Widget _buildPositionOption({
    required String label,
    required int value,
    required int selectedValue,
    required VoidCallback onTap,
  }) {
    final isSelected = value == selectedValue;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 18,
              color: isSelected
                  ? AppColors.primary
                  : AppColors.textSecondaryColor(context),
            ),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }

  Future<void> _previewFinalPdf() async {
    if (_selectedFile == null || _items.isEmpty) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Generating preview...';
      _processingProgress = 0.5;
    });

    try {
      final title = 'preview_${DateTime.now().millisecondsSinceEpoch}';
      final result = await OrganizePdfEngine.process(
        file: _selectedFile!,
        pages: _items,
        outputTitle: title,
      );

      setState(() => _isProcessing = false);

      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PdfPreviewScreen(document: result.document),
          ),
        );
      }
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMessage = 'Preview generation failed: $e';
      });
    }
  }

  Future<void> _saveOrganizedPdf() async {
    if (_selectedFile == null) return;

    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cannot save document with 0 pages. Insert or keep at least 1 page.',
          ),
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
          customNote:
              'Document reorganized with ${result.pageCount} pages saved to Local Vault.',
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
    final activeCount = _items.length;
    final selectedCount = _items.where((p) => p.isSelected).length;

    final cards = List.generate(_items.length, (i) {
      final it = _items[i];
      final isFromOtherFile =
          it.sourceFileName != null && it.sourceFileName != _fileName;

      return PageCardItem(
        pageNumber: i + 1,
        label: '#${i + 1}',
        rotation: it.rotation,
        isSelected: it.isSelected,
        isDeleted: false,
        isDuplicate: it.isDuplicate,
        thumbnailBytes: it.thumbnailBytes,
        subLabel: isFromOtherFile
            ? it.sourceFileName
            : 'Orig P${it.originalPageIndex + 1}',
        badgeType: it.isSelected ? PageBadgeType.selected : PageBadgeType.none,
      );
    });

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Organize PDF',
        actions: [
          if (_selectedFile != null && !_isProcessing) ...[
            IconButton(
              icon: const Icon(Icons.undo_rounded, size: 20),
              tooltip: 'Undo',
              onPressed: _undoStack.isNotEmpty ? _undo : null,
            ),
            IconButton(
              icon: const Icon(Icons.redo_rounded, size: 20),
              tooltip: 'Redo',
              onPressed: _redoStack.isNotEmpty ? _redo : null,
            ),
            IconButton(
              icon: const Icon(Icons.visibility_outlined, size: 20),
              tooltip: 'Preview PDF',
              onPressed: _previewFinalPdf,
            ),
            TextButton(
              onPressed: _resetToOriginal,
              child: const Text(
                'Reset',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Save $activeCount Pages as PDF',
              icon: Icons.save_rounded,
              onPressed: activeCount > 0 && !_isProcessing
                  ? _saveOrganizedPdf
                  : null,
              isLoading: _isProcessing,
              summaryText:
                  '$activeCount active pages · ${FileUtils.formatBytes(_fileSize)}',
            )
          : null,
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selectedFile == null)
                  DocumentPickerHeroCard(
                    icon: Icons.auto_awesome_mosaic_rounded,
                    title: 'Select PDF to Organize',
                    subtitle: 'Reorder, rotate, duplicate, extract, and insert pages with drag-and-drop ease.',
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
                    title: 'Document Organization Metrics',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Active Pages',
                        value: '$activeCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.check_circle_outline_rounded,
                        label: 'Selected',
                        value: '$selectedCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.history_rounded,
                        label: 'Undo Steps',
                        value: '${_undoStack.length}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  _buildToolbar(selectedCount),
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
                      enableDragAndDrop: true,
                      onPageTap: _toggleSelectPage,
                      onReorder: _movePage,
                      onMoveLeft: _movePageLeft,
                      onMoveRight: _movePageRight,
                      onRotatePage: _rotatePage,
                      onDuplicatePage: _duplicatePage,
                      onDeletePage: (idx) =>
                          _confirmDeletePages(singleIndex: idx),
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
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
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
                              color: AppColors.error,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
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

  Widget _buildToolbar(int selectedCount) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  selectedCount > 0
                      ? '$selectedCount of ${_items.length} pages selected'
                      : '${_items.length} pages total',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _insertPagesFromOtherPdf,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Insert Pages'),
                style: OutlinedButton.styleFrom(
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  textStyle: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
              if (selectedCount == _items.length)
                TextButton(
                  onPressed: _deselectAllPages,
                  child: const Text(
                    'Deselect All',
                    style: TextStyle(fontSize: 12),
                  ),
                )
              else
                TextButton(
                  onPressed: _selectAllPages,
                  child: const Text(
                    'Select All',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),

          if (selectedCount > 0) ...[
            const Divider(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(
                    Icons.rotate_right_rounded,
                    size: 16,
                    color: AppColors.accentViolet,
                  ),
                  label: Text('Rotate ($selectedCount)'),
                  onPressed: _rotateSelectedPages,
                ),
                ActionChip(
                  avatar: const Icon(
                    Icons.copy_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  label: Text('Duplicate ($selectedCount)'),
                  onPressed: _duplicateSelectedPages,
                ),
                ActionChip(
                  avatar: const Icon(
                    Icons.output_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  label: Text('Extract ($selectedCount)'),
                  onPressed: _extractSelectedPages,
                ),
                ActionChip(
                  avatar: const Icon(
                    Icons.delete_outline_rounded,
                    size: 16,
                    color: AppColors.error,
                  ),
                  label: Text('Delete ($selectedCount)'),
                  backgroundColor: AppColors.error.withValues(alpha: 0.08),
                  onPressed: () => _confirmDeletePages(),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 6),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _rotateAllPages,
                  icon: const Icon(
                    Icons.rotate_90_degrees_cw_rounded,
                    size: 15,
                  ),
                  label: const Text('Rotate All'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    textStyle: const TextStyle(fontSize: 11),
                  ),
                ),
                const Spacer(),
                Text(
                  'Tap page to select · Long-press to drag',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReorderHint() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceMutedColor(context),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: AppColors.textSecondaryColor(context),
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Long-press any page thumbnail to drag and reorder. Tap to select multiple pages for batch rotate, duplicate, delete, or extract.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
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
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Organized Document Title',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _titleController,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
            decoration: InputDecoration(
              hintText: 'Enter title for organized PDF',
              hintStyle: TextStyle(
                color: AppColors.textSecondaryColor(context),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              filled: true,
              fillColor: AppColors.surfaceMutedColor(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(
                  color: AppColors.neonGreen,
                  width: 1.5,
                ),
              ),
              suffixText: '.pdf',
              suffixStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.neonGreen,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
