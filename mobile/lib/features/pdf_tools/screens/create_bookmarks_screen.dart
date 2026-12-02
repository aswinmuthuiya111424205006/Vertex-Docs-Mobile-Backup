import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/metadata_structure_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/multi_document_result_sheet.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for creating, customizing, and embedding Table of Contents / Bookmark outlines.
class CreateBookmarksScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const CreateBookmarksScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<CreateBookmarksScreen> createState() => _CreateBookmarksScreenState();
}

class _CreateBookmarksScreenState extends State<CreateBookmarksScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final List<CustomBookmarkItem> _bookmarks = [];
  final TextEditingController _titleInputController = TextEditingController();
  int _targetPageNumber = 1;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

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

  @override
  void dispose() {
    _titleInputController.dispose();
    super.dispose();
  }

  void _loadFile(File file, String name, String source) {
    int pCount = 0;
    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      pCount = doc.pages.count;
      doc.dispose();
    } catch (_) {}

    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _pageCount = pCount;
      _targetPageNumber = 1;
      _bookmarks.clear();
      // Default initial bookmark
      if (pCount > 0) {
        _bookmarks.add(
          const CustomBookmarkItem(title: 'Introduction', pageNumber: 1),
        );
      }
    });
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF for Bookmarking',
      subtitle: 'Build a navigable Table of Contents for your PDF.',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.deviceStorage) {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (pickedFiles.isNotEmpty && pickedFiles.first.path != null) {
        final f = File(pickedFiles.first.path!);
        _loadFile(f, pickedFiles.first.name, 'Phone Storage');
      }
    } else {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final f = File(docs.first.storagePath!);
        if (f.existsSync()) {
          _loadFile(f, docs.first.fileName, 'Local Vault');
        }
      }
    }
  }

  void _addBookmark() {
    final title = _titleInputController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a chapter title.')),
      );
      return;
    }

    setState(() {
      _bookmarks.add(
        CustomBookmarkItem(title: title, pageNumber: _targetPageNumber),
      );
      _titleInputController.clear();
      _targetPageNumber = (_targetPageNumber + 1).clamp(1, _pageCount);
    });
  }

  void _removeBookmark(int index) {
    setState(() => _bookmarks.removeAt(index));
  }

  Future<void> _executeSaveBookmarks() async {
    if (_selectedFile == null || _bookmarks.isEmpty) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Embedding outline bookmarks...';
    });

    try {
      final result = await BookmarksEditorEngine.addBookmarks(
        file: _selectedFile!,
        bookmarks: _bookmarks,
        onProgress: (prog, step) {
          if (mounted) {
            setState(() {
              _processingProgress = prog;
              _processingStep = step;
            });
          }
        },
      );

      if (!mounted) return;
      final docProvider = Provider.of<DocumentProvider>(context, listen: false);
      await docProvider.loadDocuments();

      setState(() => _isProcessing = false);

      if (!mounted) return;
      MultiDocumentResultSheet.show(
        context,
        title: 'Bookmarks Created!',
        subtitle:
            '${_bookmarks.length} chapters embedded into the PDF outline.',
        documents: [result.document],
        executionTelemetry:
            'Generated in Local Vault (${FileUtils.formatBytes(result.sizeBytes)})',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save bookmarks: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Create Bookmarks',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: () => setState(() => _selectedFile = null),
              child: const Text(
                'Reset',
                style: TextStyle(color: AppColors.error),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          if (_selectedFile == null)
            DocumentPickerHeroCard(
              icon: Icons.bookmark_add_rounded,
              title: 'Create PDF Table of Contents',
              subtitle: 'Build an interactive outline tree for documents lacking bookmarks. Allows readers and PDF viewers to jump directly to chapters and sections with one click.',
              highlightPills: const [
                'Clickable Outlines',
                'Custom Chapter Titles',
                'Page Jump Links',
                '100% On-Device',
              ],
              onSelectPressed: _pickFile,
              onVaultPressed: () async {
                final docs = await LocalVaultPdfPickerModal.show(context);
                if (docs != null &&
                    docs.isNotEmpty &&
                    docs.first.storagePath != null) {
                  final f = File(docs.first.storagePath!);
                  if (f.existsSync()) {
                    _loadFile(f, docs.first.fileName, 'Local Vault');
                  }
                }
              },
            )
          else
            SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Document.pdf',
                    fileSize: _fileSize,
                    pageCount: _pageCount,
                    sourceLabel: _sourceLabel,
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 16),
                  _buildAddBookmarkForm(),
                  const SizedBox(height: 16),
                  _buildBookmarksList(),
                ],
              ),
            ),
          if (_selectedFile != null && _bookmarks.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: 'Embed ${_bookmarks.length} Bookmarks in PDF',
                icon: Icons.bookmark_added_rounded,
                isLoading: _isProcessing,
                onPressed: _executeSaveBookmarks,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Saving PDF Bookmarks',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildAddBookmarkForm() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Add New Chapter / Section',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  style: TextStyle(color: AppColors.textColor(context)),
                  controller: _titleInputController,
                  decoration: InputDecoration(
                    labelText: 'Chapter Title',
                    hintText: 'e.g. Chapter 2: Methods',
                    filled: true,
                    fillColor: AppColors.inputFillColor(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<int>(
                  initialValue: _targetPageNumber,
                  decoration: InputDecoration(
                    labelText: 'Page',
                    filled: true,
                    fillColor: AppColors.inputFillColor(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                  ),
                  items: List.generate(_pageCount, (i) => i + 1).map((p) {
                    return DropdownMenuItem(value: p, child: Text('Page $p'));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _targetPageNumber = val);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _addBookmark,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Bookmark Entry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookmarksList() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Table of Contents Entries',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              Text(
                '${_bookmarks.length} Chapters',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_bookmarks.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No bookmarks added yet. Use the form above to add chapters.',
                  style: TextStyle(
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _bookmarks.length,
              separatorBuilder: (_, _) => const Divider(height: 10),
              itemBuilder: (ctx, idx) {
                final bm = _bookmarks[idx];
                return Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Center(
                        child: Text(
                          '${idx + 1}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            bm.title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textColor(context),
                            ),
                          ),
                          Text(
                            'Jumps to Page ${bm.pageNumber}',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.error,
                        size: 20,
                      ),
                      onPressed: () => _removeBookmark(idx),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
