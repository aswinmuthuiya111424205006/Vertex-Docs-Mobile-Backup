import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/page_range_parser.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

class PageNumbersScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PageNumbersScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<PageNumbersScreen> createState() => _PageNumbersScreenState();
}

class _PageNumbersScreenState extends State<PageNumbersScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  PageNumberPosition _position = PageNumberPosition.bottomCenter;
  String _format = 'Page {n} of {total}';
  int _startNumber = 1;
  double _fontSize = 10;
  final Color _color = const Color(0xFF17152D);
  final double _margin = 24;
  bool _applyToAll = true;
  final TextEditingController _rangeController = TextEditingController();

  bool _isProcessing = false;
  String _processingStep = 'Preparing page matrices...';
  double _processingProgress = 0.0;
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
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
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

  Future<void> _executePageNumbering() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Calculating page geometry...';
      _processingProgress = 0.25;
      _errorMessage = null;
    });

    try {
      List<int>? targetPages;
      if (!_applyToAll && _rangeController.text.trim().isNotEmpty) {
        targetPages = PageRangeParser.parse(
          _rangeController.text.trim(),
          _pageCount,
        );
      }

      final config = PageNumberConfig(
        position: _position,
        format: _format,
        startNumber: _startNumber,
        fontSize: _fontSize,
        color: _color,
        margin: _margin,
        pages: targetPages,
      );

      setState(() {
        _processingStep = 'Stamping vector pagination strings...';
        _processingProgress = 0.70;
      });

      final result = await LocalPdfService.addPageNumbersAdvanced(
        file: _selectedFile!,
        config: config,
        outputTitle: '${_fileName?.replaceAll('.pdf', '')}_Numbered',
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
        toolTitle: 'Document Numbered',
        customNote: 'Custom pagination formatted and stamped cleanly.',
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

  String _positionLabel(PageNumberPosition pos) {
    switch (pos) {
      case PageNumberPosition.topLeft:
        return 'Top Left';
      case PageNumberPosition.topCenter:
        return 'Top Center';
      case PageNumberPosition.topRight:
        return 'Top Right';
      case PageNumberPosition.bottomLeft:
        return 'Bottom Left';
      case PageNumberPosition.bottomCenter:
        return 'Bottom Center';
      case PageNumberPosition.bottomRight:
        return 'Bottom Right';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'Add Page Numbers',
        subtitle: 'Insert customizable pagination stamps',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Apply Page Numbers',
              icon: Icons.format_list_numbered_rounded,
              onPressed: !_isProcessing ? _executePageNumbering : null,
              isLoading: _isProcessing,
              summaryText:
                  '$_pageCount pages • ${_positionLabel(_position)} • ${_fontSize.toInt()}pt',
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
                    icon: Icons.format_list_numbered_rounded,
                    title: 'Add Page Numbers',
                    subtitle: 'Stamp professional header/footer page numbers with custom formats, fonts, positions, and page ranges.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
                    highlightPills: const [
                      '6 Layout Quadrants',
                      'Custom Formats',
                      'Range Filtering',
                    ],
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
                    title: 'Pagination Profile',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Total Pages',
                        value: '$_pageCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.place_rounded,
                        label: 'Placement',
                        value: _positionLabel(_position),
                      ),
                      InsightMetricItem(
                        icon: Icons.format_size_rounded,
                        label: 'Font Size',
                        value: '${_fontSize.toInt()} pt',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildPositionSelectorCard(),
                  const SizedBox(height: 16),
                  _buildFormatAndStylingCard(),
                  const SizedBox(height: 16),
                  _buildPageRangeCard(),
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
                        style: const TextStyle(
                          color: AppColors.error,
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Stamping Page Numbers',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildPositionSelectorCard() {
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
              Icon(
                Icons.dashboard_customize_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              SizedBox(width: 8),
              Text(
                'Position on Page',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 140,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildPosButton(PageNumberPosition.topLeft, 'Top Left'),
                    _buildPosButton(PageNumberPosition.topCenter, 'Top Center'),
                    _buildPosButton(PageNumberPosition.topRight, 'Top Right'),
                  ],
                ),
                Text(
                  _format
                      .replaceAll('{n}', _startNumber.toString())
                      .replaceAll(
                        '{total}',
                        (_pageCount > 0 ? _pageCount : 10).toString(),
                      ),
                  style: TextStyle(
                    fontSize: _fontSize,
                    color: _color,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildPosButton(
                      PageNumberPosition.bottomLeft,
                      'Bottom Left',
                    ),
                    _buildPosButton(
                      PageNumberPosition.bottomCenter,
                      'Bottom Center',
                    ),
                    _buildPosButton(
                      PageNumberPosition.bottomRight,
                      'Bottom Right',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPosButton(PageNumberPosition pos, String label) {
    final isSelected = _position == pos;
    return GestureDetector(
      onTap: () => setState(() => _position = pos),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? AppColors.primary
                : AppColors.borderColor(context),
          ),
          boxShadow: isSelected ? AppColors.subtleShadow : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : AppColors.textColor(context),
          ),
        ),
      ),
    );
  }

  Widget _buildFormatAndStylingCard() {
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
              Icon(
                Icons.text_fields_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              SizedBox(width: 8),
              Text(
                'Numbering Format & Font',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _format,
            decoration: InputDecoration(
              labelText: 'Format Pattern',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
            items: const [
              DropdownMenuItem(
                value: 'Page {n} of {total}',
                child: Text('Page 1 of 10'),
              ),
              DropdownMenuItem(value: '{n} / {total}', child: Text('1 / 10')),
              DropdownMenuItem(value: 'Page {n}', child: Text('Page 1')),
              DropdownMenuItem(value: '{n}', child: Text('1 (Simple Number)')),
            ],
            onChanged: (val) {
              if (val != null) setState(() => _format = val);
            },
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Start Page: $_startNumber',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    Slider(
                      value: _startNumber.toDouble(),
                      min: 1,
                      max: 20,
                      divisions: 19,
                      activeColor: AppColors.primary,
                      onChanged: (v) =>
                          setState(() => _startNumber = v.toInt()),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Font Size: ${_fontSize.toInt()} pt',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    Slider(
                      value: _fontSize,
                      min: 8,
                      max: 20,
                      divisions: 12,
                      activeColor: AppColors.primary,
                      onChanged: (v) => setState(() => _fontSize = v),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPageRangeCard() {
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
              Icon(
                Icons.filter_list_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              SizedBox(width: 8),
              Text(
                'Page Application',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Material(
            color: Colors.transparent,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Apply to All Pages',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textColor(context),
                ),
              ),
              value: _applyToAll,
              activeThumbColor: AppColors.primary,
              onChanged: (val) => setState(() => _applyToAll = val),
            ),
          ),
          if (!_applyToAll) ...[
            const SizedBox(height: 8),
            TextField(
              style: TextStyle(color: AppColors.textColor(context)),
              controller: _rangeController,
              decoration: InputDecoration(
                labelText: 'Page Ranges (e.g., 1-3, 5, 7-9)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                hintText: '1-3, 5',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
