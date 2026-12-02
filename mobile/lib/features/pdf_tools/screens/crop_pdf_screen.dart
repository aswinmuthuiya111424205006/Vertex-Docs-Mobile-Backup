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

class CropPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const CropPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<CropPdfScreen> createState() => _CropPdfScreenState();
}

class _CropPdfScreenState extends State<CropPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  double _top = 36;
  double _bottom = 36;
  double _left = 36;
  double _right = 36;

  bool _applyToAll = true;
  final TextEditingController _rangeController = TextEditingController();

  bool _isProcessing = false;
  String _processingStep = 'Calculating crop boundaries...';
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

  void _applyPreset(double pt) {
    setState(() {
      _top = pt;
      _bottom = pt;
      _left = pt;
      _right = pt;
    });
  }

  Future<void> _executeCrop() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Validating page dimensions...';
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

      final config = CropBoxConfig(
        top: _top,
        bottom: _bottom,
        left: _left,
        right: _right,
      );

      setState(() {
        _processingStep = 'Cropping and reprojecting page graphics...';
        _processingProgress = 0.70;
      });

      final result = await LocalPdfService.cropPdf(
        file: _selectedFile!,
        cropConfig: config,
        pages: targetPages,
        outputTitle: '${_fileName?.replaceAll('.pdf', '')}_Cropped',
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
        toolTitle: 'Document Cropped',
        customNote: 'PDF boundaries cropped with pure-vector precision.',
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
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'Crop PDF',
        subtitle: 'Trim margins and crop document boundaries',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Crop and Save PDF',
              icon: Icons.crop_rounded,
              onPressed: !_isProcessing ? _executeCrop : null,
              isLoading: _isProcessing,
              summaryText:
                  '$_pageCount pages • Margins: L:${_left.toInt()} R:${_right.toInt()} T:${_top.toInt()} B:${_bottom.toInt()} pt',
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
                    icon: Icons.crop_rounded,
                    title: 'Crop PDF Boundaries',
                    subtitle: 'Trim unwanted white space, margins, headers, or footers cleanly using vector re-projection.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
                    highlightPills: const [
                      'Pure Vector Reprojection',
                      'Precise Margins',
                      'Page Range Control',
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
                    title: 'Crop Configuration',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Total Pages',
                        value: '$_pageCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.border_all_rounded,
                        label: 'Trim (L/R)',
                        value: '${_left.toInt()}/${_right.toInt()} pt',
                      ),
                      InsightMetricItem(
                        icon: Icons.border_vertical_rounded,
                        label: 'Trim (T/B)',
                        value: '${_top.toInt()}/${_bottom.toInt()} pt',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildVisualCropPreview(),
                  const SizedBox(height: 16),
                  _buildPresetToolbar(),
                  const SizedBox(height: 16),
                  _buildMarginSlidersCard(),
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
              title: 'Cropping PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildVisualCropPreview() {
    return Container(
      height: 180,
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Center(
        child: Container(
          width: 124,
          height: 154,
          decoration: BoxDecoration(
            color: AppColors.surfaceMutedColor(context),
            border: Border.all(color: AppColors.borderColor(context)),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Stack(
            children: [
              // Inner active crop region
              Positioned(
                top: (_top / 120) * 32,
                bottom: (_bottom / 120) * 32,
                left: (_left / 120) * 32,
                right: (_right / 120) * 32,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.15),
                    border: Border.all(color: AppColors.primary, width: 1.5),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Center(
                    child: Text(
                      'Crop Area',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPresetToolbar() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => _applyPreset(0),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: AppColors.borderColor(context)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
            child: Text(
              'None (0pt)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.textColor(context),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: OutlinedButton(
            onPressed: () => _applyPreset(18),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: AppColors.borderColor(context)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
            child: Text(
              'Light (18pt)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.textColor(context),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: OutlinedButton(
            onPressed: () => _applyPreset(36),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: AppColors.borderColor(context)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
            child: Text(
              'Medium (36pt)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.textColor(context),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: OutlinedButton(
            onPressed: () => _applyPreset(72),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: AppColors.borderColor(context)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
            child: Text(
              'Large (72pt)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.textColor(context),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMarginSlidersCard() {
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
              Icon(Icons.tune_rounded, size: 18, color: AppColors.primary),
              SizedBox(width: 8),
              Text(
                'Crop Margins (Points)',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildSliderRow('Top Margin', _top, (v) => setState(() => _top = v)),
          _buildSliderRow(
            'Bottom Margin',
            _bottom,
            (v) => setState(() => _bottom = v),
          ),
          _buildSliderRow(
            'Left Margin',
            _left,
            (v) => setState(() => _left = v),
          ),
          _buildSliderRow(
            'Right Margin',
            _right,
            (v) => setState(() => _right = v),
          ),
        ],
      ),
    );
  }

  Widget _buildSliderRow(
    String label,
    double value,
    ValueChanged<double> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 95,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: value,
            min: 0,
            max: 120,
            divisions: 24,
            activeColor: AppColors.primary,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 45,
          child: Text(
            '${value.toInt()} pt',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
        ),
      ],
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
                labelText: 'Page Ranges (e.g. 1-2, 5)',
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
