import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../../core/utils/page_range_parser.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/page_range_selector_widget.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_page_thumbnail_grid.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/tool_app_bar.dart';

class ExtractPagesScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const ExtractPagesScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<ExtractPagesScreen> createState() => _ExtractPagesScreenState();
}

class _ExtractPagesScreenState extends State<ExtractPagesScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final Set<int> _selectedPages = {};
  final TextEditingController _rangeController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();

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

  @override
  void dispose() {
    _rangeController.dispose();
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
      _selectedPages.clear();
      _rangeController.clear();
      _titleController.text = '${name.replaceAll('.pdf', '')}_extracted';
    });

    try {
      final size = file.existsSync() ? file.lengthSync() : await file.length();
      final count = await LocalPdfService.getPageCount(file);

      final cards = List.generate(
        count,
        (i) => PageCardItem(
          pageNumber: i + 1,
          badgeType: PageBadgeType.none,
          isSelected: false,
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
      title: 'Select PDF to Extract Pages',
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

  void _onPageTapped(int index) {
    final pageNum = _pageCards[index].pageNumber;
    setState(() {
      if (_selectedPages.contains(pageNum)) {
        _selectedPages.remove(pageNum);
      } else {
        _selectedPages.add(pageNum);
      }
      _syncCards();
      _rangeController.text = PageRangeParser.format(_selectedPages.toList());
    });
  }

  void _onRangeSelectionChanged(List<int> pages) {
    setState(() {
      _selectedPages.clear();
      _selectedPages.addAll(pages);
      _syncCards();
    });
  }

  void _selectAllPages() {
    setState(() {
      _selectedPages.clear();
      for (int i = 1; i <= _pageCount; i++) {
        _selectedPages.add(i);
      }
      _syncCards();
      _rangeController.text = PageRangeParser.format(_selectedPages.toList());
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedPages.clear();
      _syncCards();
      _rangeController.clear();
    });
  }

  void _syncCards() {
    _pageCards = List.generate(_pageCount, (i) {
      final pageNum = i + 1;
      final isSelected = _selectedPages.contains(pageNum);
      return PageCardItem(
        pageNumber: pageNum,
        badgeType: isSelected ? PageBadgeType.extract : PageBadgeType.none,
        isSelected: isSelected,
      );
    });
  }

  Future<void> _executeExtract() async {
    if (_selectedFile == null) return;

    if (_selectedPages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least 1 page or enter page ranges.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      final sortedPages = _selectedPages.toList()..sort();
      final title = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : '${_fileName?.replaceAll('.pdf', '')}_extracted';

      final result = await LocalPdfService.extractPages(
        file: _selectedFile!,
        pagesToExtract: sortedPages,
        outputTitle: title,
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
          toolTitle: 'Extract Pages',
          customNote:
              'Extracted ${sortedPages.length} pages into a new document.',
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
    final canExtract = _selectedFile != null && _selectedPages.isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Extract Pages',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: () {
                setState(() {
                  _selectedFile = null;
                  _fileName = null;
                  _selectedPages.clear();
                  _pageCards.clear();
                  _errorMessage = null;
                  _rangeController.clear();
                });
              },
              child: Text(
                'Reset',
                style: TextStyle(
                  color: AppColors.errorColor(context),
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

                  // Range Input Widget with Presets
                  PageRangeSelectorWidget(
                    totalPages: _pageCount,
                    controller: _rangeController,
                    onSelectionChanged: _onRangeSelectionChanged,
                  ),
                  const SizedBox(height: 16),

                  // Selection Counter Banner
                  _buildSelectionBanner(),
                  const SizedBox(height: 14),

                  // Thumbnails Section Header
                  Row(
                    children: [
                      Icon(
                        Icons.grid_view_rounded,
                        size: 18,
                        color: AppColors.primaryColor(context),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Document Pages Grid',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textColor(context),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Tap to toggle',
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
                      onPageTap: _onPageTapped,
                    ),

                  const SizedBox(height: 20),
                  _buildOutputTitleCard(),
                ],

                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.errorColor(context)
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.errorColor(context)),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: AppColors.errorColor(context),
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: TextStyle(
                              color: AppColors.errorColor(context),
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
              child: _buildFixedBottomBar(canExtract),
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
                        CircularProgressIndicator(
                          color: AppColors.primaryColor(context),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Extracting Pages to New PDF...',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Processing ${_selectedPages.length} pages on-device',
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
    final isDark = AppColors.isDarkMode(context);
    final primary = AppColors.primaryColor(context);

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: isDark ? null : AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.unfold_more_rounded,
              size: 34,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Extract Pages from PDF',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Select specific pages, odd/even sequences, or custom page ranges to generate a clean new document.',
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
              _buildFeaturePill(Icons.bolt_rounded, '100% On-Device'),
              _buildFeaturePill(Icons.security_rounded, 'Zero Cloud Impact'),
              _buildFeaturePill(Icons.tune_rounded, 'Custom Ranges'),
            ],
          ),
          const SizedBox(height: 22),

          ElevatedButton.icon(
            onPressed: _pickFile,
            icon: const Icon(Icons.file_upload_outlined, size: 20),
            label: const Text('Choose PDF Document'),
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: isDark ? AppColors.darkBackground : Colors.white,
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
    final isDark = AppColors.isDarkMode(context);
    final primary = AppColors.primaryColor(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSecondaryCard : AppColors.lightPurple,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: primary),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: primary,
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
    final isDark = AppColors.isDarkMode(context);
    final primary = AppColors.primaryColor(context);
    final textColor = AppColors.textColor(context);
    final secondaryText = AppColors.textSecondaryColor(context);
    final borderColor = AppColors.borderColor(context);

    if (localPdfs.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, color: primary, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'No PDFs in Local Vault yet. Tap "Choose PDF Document" to browse your device.',
                style: TextStyle(
                  fontSize: 13,
                  color: secondaryText,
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
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.folder_shared_rounded, size: 18, color: primary),
              const SizedBox(width: 8),
              Text(
                'Or Pick from Local Vault',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
              const Spacer(),
              Text(
                '${localPdfs.length} available',
                style: TextStyle(fontSize: 12, color: secondaryText),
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
                          color: isDark
                              ? AppColors.darkSecondaryCard
                              : AppColors.lightPurple,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.picture_as_pdf_rounded,
                          size: 18,
                          color: primary,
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
                                color: textColor,
                              ),
                            ),
                            Text(
                              FileUtils.formatBytes(doc.fileSizeBytes),
                              style: TextStyle(
                                fontSize: 11,
                                color: secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: secondaryText,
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

  Widget _buildSelectionBanner() {
    final isDark = AppColors.isDarkMode(context);
    final primary = AppColors.primaryColor(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSecondaryCard : AppColors.lightPurple,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: primary, shape: BoxShape.circle),
            child: Icon(
              Icons.check_rounded,
              color: isDark ? AppColors.darkBackground : Colors.white,
              size: 14,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${_selectedPages.length} of $_pageCount pages selected',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: primary,
              ),
            ),
          ),
          TextButton(
            onPressed: _selectedPages.length == _pageCount
                ? _clearSelection
                : _selectAllPages,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              _selectedPages.length == _pageCount ? 'Clear All' : 'Select All',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: primary,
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
            'Extracted Document Filename',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _titleController,
            cursorColor: AppColors.primaryColor(context),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
            decoration: InputDecoration(
              hintText: 'Enter title for extracted PDF',
              hintStyle: TextStyle(
                color: AppColors.textSecondaryColor(context),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              filled: true,
              fillColor: AppColors.inputFillColor(context),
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
                borderSide: BorderSide(
                  color: AppColors.primaryColor(context),
                  width: 1.5,
                ),
              ),
              suffixText: '.pdf',
              suffixStyle: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.primaryColor(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFixedBottomBar(bool canExtract) {
    final isDark = AppColors.isDarkMode(context);
    final enabledBg = AppColors.primaryColor(context);
    final enabledFg = isDark ? AppColors.darkBackground : Colors.white;
    final disabledBg = AppColors.disabledBackgroundColor(context);
    final disabledFg = AppColors.disabledForegroundColor(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        border: Border(top: BorderSide(color: AppColors.borderColor(context))),
        boxShadow: isDark ? null : [BoxInsets.subtleBoxShadow],
      ),
      child: SafeArea(
        top: false,
        child: ElevatedButton.icon(
          onPressed: canExtract ? _executeExtract : null,
          icon: Icon(
            Icons.unfold_more_rounded,
            color: canExtract ? enabledFg : disabledFg,
          ),
          label: Text(
            canExtract
                ? 'Extract ${_selectedPages.length} ${_selectedPages.length == 1 ? "Page" : "Pages"} as New PDF'
                : 'Select at least 1 page to extract',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: canExtract ? enabledFg : disabledFg,
            ),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: enabledBg,
            disabledBackgroundColor: disabledBg,
            foregroundColor: enabledFg,
            disabledForegroundColor: disabledFg,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            elevation: canExtract ? 2 : 0,
          ),
        ),
      ),
    );
  }
}

class BoxInsets {
  static const BoxShadow subtleBoxShadow = BoxShadow(
    color: Color(0x0F000000),
    blurRadius: 8,
    offset: Offset(0, -2),
  );
}
