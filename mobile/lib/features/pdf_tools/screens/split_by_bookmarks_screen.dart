import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../services/advanced_split_mix_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/multi_document_result_sheet.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for splitting a PDF document by its internal bookmarks/outlines.
class SplitByBookmarksScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const SplitByBookmarksScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<SplitByBookmarksScreen> createState() => _SplitByBookmarksScreenState();
}

class _SplitByBookmarksScreenState extends State<SplitByBookmarksScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  List<BookmarkNode> _allBookmarks = [];
  bool _isLoadingBookmarks = false;
  int _targetLevel = 1; // 1 = Top level, -1 = All levels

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

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _isLoadingBookmarks = true;
      _allBookmarks = [];
    });

    int pCount = 0;
    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      pCount = doc.pages.count;
      doc.dispose();
    } catch (_) {}

    final bookmarks = await SplitByBookmarkEngine.extractBookmarks(file);

    if (mounted) {
      setState(() {
        _pageCount = pCount;
        _allBookmarks = bookmarks;
        _isLoadingBookmarks = false;
      });
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Split by Bookmarks',
      subtitle: 'Choose a book, report, or manual with structured chapters.',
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

  Future<void> _executeSplit() async {
    if (_selectedFile == null || _activeBookmarks.isEmpty) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Preparing bookmark partition...';
    });

    try {
      final result = await SplitByBookmarkEngine.splitByBookmarks(
        file: _selectedFile!,
        targetLevel: _targetLevel,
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
        title: 'Bookmark Split Complete!',
        subtitle:
            '${result.documents.length} chapter files saved to Local Vault.',
        documents: result.documents,
        executionTelemetry:
            'Generated in ${result.telemetry.formattedDuration}',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Split failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  List<BookmarkNode> get _activeBookmarks {
    if (_targetLevel == -1) return _allBookmarks;
    return _allBookmarks.where((b) => b.level == _targetLevel).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Split by Bookmarks',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: () {
                setState(() {
                  _selectedFile = null;
                  _allBookmarks = [];
                });
              },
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
              icon: Icons.bookmarks_rounded,
              title: 'Split PDF by Chapters & Bookmarks',
              subtitle: 'Automatically break large books, annual reports, and technical manuals into individual chapters based on their embedded outline.',
              highlightPills: const [
                'Chapter Separation',
                'Title-Based Filenames',
                'Outline Preserved',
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
                  if (_isLoadingBookmarks)
                    Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Column(
                          children: [
                            CircularProgressIndicator(color: AppColors.primary),
                            SizedBox(height: 12),
                            Text(
                              'Scanning document outlines...',
                              style: TextStyle(
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (_allBookmarks.isEmpty)
                    _buildNoBookmarksWarning()
                  else ...[
                    _buildLevelSelectorCard(),
                    const SizedBox(height: 16),
                    _buildBookmarkTreeCard(),
                  ],
                ],
              ),
            ),
          if (_selectedFile != null && _activeBookmarks.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: 'Split into ${_activeBookmarks.length} Chapters',
                icon: Icons.call_split_rounded,
                isLoading: _isProcessing,
                onPressed: _executeSplit,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Splitting Document by Bookmarks',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildNoBookmarksWarning() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.amber.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: Colors.amber.shade800,
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'No Bookmarks Found in Document',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.amber.shade900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'This PDF file does not include an embedded Table of Contents or outline bookmarks.\n\n'
            'To split this document, try:\n'
            '• Split by Page Range or Fixed Interval\n'
            '• Split in Half (Part 1 / Part 2)\n'
            '• Split by Size (MB chunking)\n'
            '• Split by Text pattern detection',
            style: TextStyle(
              fontSize: 13,
              color: Colors.amber.shade900,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLevelSelectorCard() {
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
            'Outline Depth Selection',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Choose whether to split only at major chapter headers or down into sub-sections.',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          const SizedBox(height: 14),
          SegmentedButton<int>(
            segments: [
              ButtonSegment<int>(
                value: 1,
                label: Text(
                  'Top Chapters (${_allBookmarks.where((b) => b.level == 1).length})',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              ButtonSegment<int>(
                value: -1,
                label: Text(
                  'All Sections (${_allBookmarks.length})',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
            selected: {_targetLevel},
            onSelectionChanged: (set) =>
                setState(() => _targetLevel = set.first),
          ),
        ],
      ),
    );
  }

  Widget _buildBookmarkTreeCard() {
    final items = _activeBookmarks;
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
                'Detected Sections',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              Text(
                '${items.length} Files will be created',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            separatorBuilder: (_, _) => const Divider(height: 12),
            itemBuilder: (ctx, idx) {
              final bm = items[idx];
              final startP = bm.pageNumber;
              final endP = (idx + 1 < items.length)
                  ? items[idx + 1].pageNumber - 1
                  : _pageCount;
              final pCount = (endP >= startP) ? (endP - startP + 1) : 1;

              return Padding(
                padding: EdgeInsets.only(left: (bm.level - 1) * 16.0),
                child: Row(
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'Starts at page $startP • $pCount ${pCount == 1 ? "page" : "pages"}',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
