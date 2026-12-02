import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_page_thumbnail_grid.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/tool_app_bar.dart';

class RemovePagesScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const RemovePagesScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<RemovePagesScreen> createState() => _RemovePagesScreenState();
}

class _RemovePagesScreenState extends State<RemovePagesScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final Set<int> _pagesToRemove = {};
  List<PageCardItem> _pageCards = [];
  bool _isLoadingPages = false;
  bool _isProcessing = false;
  String? _errorMessage;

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
      _isLoadingPages = true;
      _errorMessage = null;
      _pagesToRemove.clear();
    });

    try {
      final size = file.existsSync() ? file.lengthSync() : await file.length();
      final count = await LocalPdfService.getPageCount(file);

      final cards = List.generate(
        count,
        (i) => PageCardItem(
          pageNumber: i + 1,
          badgeType: PageBadgeType.none,
          isDeleted: false,
        ),
      );

      if (mounted) {
        setState(() {
          _fileSize = size;
          _pageCount = count;
          _pageCards = cards;
          _isLoadingPages = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingPages = false;
          _errorMessage = 'Could not load PDF: $e';
        });
      }
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Remove Pages',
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

  void _togglePage(int index) {
    final pageNum = _pageCards[index].pageNumber;
    setState(() {
      if (_pagesToRemove.contains(pageNum)) {
        _pagesToRemove.remove(pageNum);
      } else {
        _pagesToRemove.add(pageNum);
      }
      _syncCards();
    });
  }

  void _selectAllPages() {
    setState(() {
      _pagesToRemove.clear();
      for (int i = 1; i <= _pageCount; i++) {
        _pagesToRemove.add(i);
      }
      _syncCards();
    });
  }

  void _deselectAllPages() {
    setState(() {
      _pagesToRemove.clear();
      _syncCards();
    });
  }

  void _invertSelection() {
    setState(() {
      final current = Set<int>.from(_pagesToRemove);
      _pagesToRemove.clear();
      for (int i = 1; i <= _pageCount; i++) {
        if (!current.contains(i)) {
          _pagesToRemove.add(i);
        }
      }
      _syncCards();
    });
  }

  void _selectOddPages() {
    setState(() {
      _pagesToRemove.clear();
      for (int i = 1; i <= _pageCount; i++) {
        if (i.isOdd) _pagesToRemove.add(i);
      }
      _syncCards();
    });
  }

  void _selectEvenPages() {
    setState(() {
      _pagesToRemove.clear();
      for (int i = 1; i <= _pageCount; i++) {
        if (i.isEven) _pagesToRemove.add(i);
      }
      _syncCards();
    });
  }

  void _syncCards() {
    _pageCards = List.generate(_pageCount, (i) {
      final pageNum = i + 1;
      final isMarked = _pagesToRemove.contains(pageNum);
      return PageCardItem(
        pageNumber: pageNum,
        badgeType: isMarked ? PageBadgeType.remove : PageBadgeType.none,
        isDeleted: isMarked,
      );
    });
  }

  Future<void> _confirmAndExecute() async {
    if (_selectedFile == null) return;

    if (_pagesToRemove.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least 1 page to remove.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (_pagesToRemove.length >= _pageCount) {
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

    final remainingCount = _pageCount - _pagesToRemove.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.delete_forever_rounded,
                color: AppColors.error,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Confirm Page Deletion',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textColor(context),
              ),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to permanently remove ${_pagesToRemove.length} page(s) from "$_fileName"?\n\nThe resulting document will retain $remainingCount page(s) in their original sequence.',
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondaryColor(context),
            ),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('Remove Pages'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      final sortedList = _pagesToRemove.toList()..sort();
      final result = await LocalPdfService.removePages(
        file: _selectedFile!,
        pagesToRemove: sortedList,
      );

      if (mounted) {
        final docProvider = context.read<DocumentProvider>();
        await docProvider.addDocument(result.document);
      }

      if (mounted) {
        setState(() => _isProcessing = false);
        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: result.pageCount,
          toolTitle: 'Remove Pages',
          customNote:
              'Permanently removed ${sortedList.length} page(s). Retained ${result.pageCount} page(s).',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final remainingCount = _pageCount - _pagesToRemove.length;
    final canRemove =
        _selectedFile != null &&
        _pagesToRemove.isNotEmpty &&
        _pagesToRemove.length < _pageCount;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Remove Pages',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: () {
                setState(() {
                  _selectedFile = null;
                  _fileName = null;
                  _pagesToRemove.clear();
                  _pageCards.clear();
                  _errorMessage = null;
                });
              },
              child: const Text(
                'Reset',
                style: TextStyle(
                  color: AppColors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selectedFile == null) ...[
                  _buildEmptyStateHero(),
                  const SizedBox(height: 16),
                  _buildVaultQuickPickerSection(),
                ] else ...[
                  // PDF Information Card
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Document.pdf',
                    fileSize: _fileSize,
                    pageCount: _pageCount,
                    sourceLabel: _sourceLabel,
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 16),

                  // Selection Controls Toolbar
                  _buildActionBar(remainingCount),
                  const SizedBox(height: 16),

                  // Grid Section Header
                  Row(
                    children: [
                      const Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: AppColors.error,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Select Pages to Delete',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textColor(context),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Tap to toggle deletion',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  if (_isLoadingPages)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else
                    PdfPageThumbnailGrid(
                      pages: _pageCards,
                      onPageTap: _togglePage,
                    ),

                  const SizedBox(height: 24),
                ],

                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.08),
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
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(
                              color: AppColors.error,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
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

          // Pinned Bottom Action Button
          if (_selectedFile != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildFixedBottomBar(canRemove, remainingCount),
            ),

          if (_isProcessing)
            Container(
              color: Colors.black.withValues(alpha: 0.5),
              child: Center(
                child: Card(
                  elevation: 8,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  margin: const EdgeInsets.all(32),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: AppColors.error),
                        const SizedBox(height: 18),
                        Text(
                          'Removing Pages and Optimizing...',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Deleting ${_pagesToRemove.length} page(s) on-device',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyStateHero() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: AppColors.error.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.delete_sweep_rounded,
              size: 34,
              color: AppColors.error,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Remove Pages from PDF',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Permanently delete unwanted, blank, or duplicate pages while retaining the exact original page order.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textSecondaryColor(context),
              fontSize: 14,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),

          // Benefit Chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _buildFeaturePill(
                Icons.delete_forever_rounded,
                'Individual & Batch Deletion',
              ),
              _buildFeaturePill(
                Icons.sort_rounded,
                'Original Sequence Preserved',
              ),
              _buildFeaturePill(
                Icons.lock_outline_rounded,
                '100% Private Offline',
              ),
            ],
          ),
          const SizedBox(height: 22),

          ElevatedButton.icon(
            onPressed: _pickFile,
            icon: const Icon(Icons.file_upload_outlined, size: 20),
            label: const Text('Choose PDF Document'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeaturePill(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceMutedColor(context),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.error),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVaultQuickPickerSection() {
    final docProvider = context.watch<DocumentProvider>();
    final localPdfs = docProvider.documents
        .where((d) => d.isPdf && d.isLocallyAvailable && d.storagePath != null)
        .toList();

    if (localPdfs.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderColor(context)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.info_outline_rounded,
              color: AppColors.accentViolet,
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'No PDFs in Local Vault yet. Tap "Choose PDF Document" to browse device files.',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondaryColor(context),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }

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
                Icons.folder_shared_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'Or Pick from Local Vault',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              Text(
                '${localPdfs.length} available',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: localPdfs.length > 3 ? 3 : localPdfs.length,
            separatorBuilder: (_, _) => const Divider(height: 12),
            itemBuilder: (context, idx) {
              final doc = localPdfs[idx];
              return InkWell(
                onTap: () {
                  final f = File(doc.storagePath!);
                  _loadFile(f, doc.fileName, 'Local Vault');
                },
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 4,
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.lightPurple,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.picture_as_pdf_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              doc.fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textColor(context),
                              ),
                            ),
                            Text(
                              FileUtils.formatBytes(doc.fileSizeBytes),
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildActionBar(int remainingCount) {
    final isAllSelected = _pagesToRemove.length >= _pageCount;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Status line
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isAllSelected
                  ? AppColors.error.withValues(alpha: 0.1)
                  : (_pagesToRemove.isNotEmpty
                        ? AppColors.error.withValues(alpha: 0.08)
                        : AppColors.surfaceMutedColor(context)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isAllSelected
                    ? AppColors.error
                    : (_pagesToRemove.isNotEmpty
                          ? AppColors.error.withValues(alpha: 0.3)
                          : AppColors.borderColor(context)),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isAllSelected
                      ? Icons.warning_amber_rounded
                      : (_pagesToRemove.isNotEmpty
                            ? Icons.delete_sweep_rounded
                            : Icons.info_outline_rounded),
                  size: 18,
                  color: isAllSelected || _pagesToRemove.isNotEmpty
                      ? AppColors.error
                      : AppColors.textSecondaryColor(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isAllSelected
                        ? 'Cannot delete all pages (0 will remain).'
                        : (_pagesToRemove.isNotEmpty
                              ? '${_pagesToRemove.length} marked for removal • $remainingCount will remain'
                              : 'Tap pages below to select which to permanently delete'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: isAllSelected || _pagesToRemove.isNotEmpty
                          ? AppColors.error
                          : AppColors.textSecondaryColor(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Preset Buttons
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildPresetChip('All', _selectAllPages),
                const SizedBox(width: 8),
                _buildPresetChip('None', _deselectAllPages),
                const SizedBox(width: 8),
                _buildPresetChip('Invert', _invertSelection),
                const SizedBox(width: 8),
                _buildPresetChip('Odd Pages', _selectOddPages),
                const SizedBox(width: 8),
                _buildPresetChip('Even Pages', _selectEvenPages),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPresetChip(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: AppColors.surfaceMutedColor(context),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.borderColor(context)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.textColor(context),
          ),
        ),
      ),
    );
  }

  Widget _buildFixedBottomBar(bool canRemove, int remainingCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        border: Border(top: BorderSide(color: AppColors.borderColor(context))),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 8,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: ElevatedButton.icon(
          onPressed: canRemove ? _confirmAndExecute : null,
          icon: Icon(
            Icons.delete_forever_rounded,
            color: canRemove ? Colors.white : AppColors.disabledForeground,
          ),
          label: Text(
            canRemove
                ? 'Remove ${_pagesToRemove.length} Page(s) & Save ($remainingCount Remain)'
                : (_pagesToRemove.length >= _pageCount
                      ? 'Cannot remove all pages'
                      : 'Select pages to remove'),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: canRemove ? Colors.white : AppColors.disabledForeground,
            ),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.error,
            disabledBackgroundColor: AppColors.disabledBackground,
            foregroundColor: Colors.white,
            disabledForegroundColor: AppColors.disabledForeground,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            elevation: canRemove ? 2 : 0,
          ),
        ),
      ),
    );
  }
}
