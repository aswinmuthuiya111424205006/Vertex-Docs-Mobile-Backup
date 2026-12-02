import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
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

class RotatePdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const RotatePdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<RotatePdfScreen> createState() => _RotatePdfScreenState();
}

class _RotatePdfScreenState extends State<RotatePdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final Map<int, int> _perPageRotation =
      {}; // 1-based page -> degrees (0, 90, 180, 270)
  final Set<int> _selectedPages = {};
  bool _isProcessing = false;
  String _processingStep = 'Analyzing pages...';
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

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _perPageRotation.clear();
      _selectedPages.clear();
    });

    final size = await file.length();
    final pages = await LocalPdfService.getPageCount(file);

    if (mounted) {
      setState(() {
        _fileSize = size;
        _pageCount = pages;
        for (int i = 1; i <= pages; i++) {
          _perPageRotation[i] = 0;
        }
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

  void _rotatePage(int pageNumber, int addDegrees) {
    setState(() {
      final current = _perPageRotation[pageNumber] ?? 0;
      _perPageRotation[pageNumber] = (current + addDegrees) % 360;
    });
  }

  void _rotateAllPages(int addDegrees) {
    setState(() {
      for (int i = 1; i <= _pageCount; i++) {
        final current = _perPageRotation[i] ?? 0;
        _perPageRotation[i] = (current + addDegrees) % 360;
      }
    });
  }

  void _rotateSelectedPages(int addDegrees) {
    if (_selectedPages.isEmpty) return;
    setState(() {
      for (final p in _selectedPages) {
        final current = _perPageRotation[p] ?? 0;
        _perPageRotation[p] = (current + addDegrees) % 360;
      }
    });
  }

  void _resetRotations() {
    setState(() {
      for (int i = 1; i <= _pageCount; i++) {
        _perPageRotation[i] = 0;
      }
      _selectedPages.clear();
    });
  }

  Future<void> _executeRotation() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Preparing rotation matrices...';
      _processingProgress = 0.25;
      _errorMessage = null;
    });

    try {
      final hasChanges = _perPageRotation.values.any((angle) => angle != 0);
      final defaultAngle = hasChanges ? 0 : 90;

      setState(() {
        _processingStep = 'Applying lossless orientation transforms...';
        _processingProgress = 0.65;
      });

      final result = await LocalPdfService.rotatePdfAdvanced(
        file: _selectedFile!,
        defaultRotation: defaultAngle,
        perPageRotation: _perPageRotation,
        outputTitle: '${_fileName?.replaceAll('.pdf', '')}_Rotated',
      );

      setState(() {
        _processingStep = 'Writing to Local Vault...';
        _processingProgress = 0.95;
      });

      if (!mounted) return;
      context.read<DocumentProvider>().addDocument(result.document);

      await PdfSuccessResultSheet.show(
        context,
        document: result.document,
        pageCount: result.pageCount,
        toolTitle: 'Document Reoriented',
        customNote: 'Pages permanently reoriented without affecting the original document.',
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

  int get _modifiedPagesCount =>
      _perPageRotation.values.where((deg) => deg != 0).length;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Rotate PDF',
        subtitle: 'Rotate individual pages or entire document',
        actions: [
          if (_selectedFile != null)
            TextButton.icon(
              onPressed: _resetRotations,
              icon: const Icon(
                Icons.restart_alt_rounded,
                size: 18,
                color: Colors.white70,
              ),
              label: const Text(
                'Reset',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Rotate and Save PDF',
              icon: Icons.rotate_right_rounded,
              onPressed: !_isProcessing ? _executeRotation : null,
              isLoading: _isProcessing,
              summaryText: '$_pageCount pages • $_modifiedPagesCount modified',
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
                    icon: Icons.rotate_right_rounded,
                    title: 'Rotate PDF Pages',
                    subtitle: 'Reorient individual pages or batch rotate all pages by 90°, 180°, or 270° without quality degradation.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
                    highlightPills: const [
                      'Batch Rotate',
                      'Individual Pages',
                      'Lossless Vector',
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
                    title: 'Rotation Summary',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Total Pages',
                        value: '$_pageCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.sync_rounded,
                        label: 'Rotated',
                        value: '$_modifiedPagesCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.check_circle_outline_rounded,
                        label: 'Selected',
                        value: '${_selectedPages.length}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildBatchToolbar(),
                  const SizedBox(height: 16),
                  _buildPagesGrid(),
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
              title: 'Applying Rotation',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildBatchToolbar() {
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.tune_rounded, size: 18, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text(
                    'Quick Batch Rotation',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ],
              ),
              if (_selectedPages.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.lightPurple,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${_selectedPages.length} selected',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _selectedPages.isEmpty
                      ? _rotateAllPages(90)
                      : _rotateSelectedPages(90),
                  icon: const Icon(
                    Icons.rotate_90_degrees_cw_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  label: const Text(
                    '+90° CW',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: AppColors.borderColor(context)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _selectedPages.isEmpty
                      ? _rotateAllPages(180)
                      : _rotateSelectedPages(180),
                  icon: const Icon(
                    Icons.screen_rotation_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  label: const Text(
                    '180° Flip',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: AppColors.borderColor(context)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _selectedPages.isEmpty
                      ? _rotateAllPages(270)
                      : _rotateSelectedPages(270),
                  icon: const Icon(
                    Icons.rotate_90_degrees_ccw_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  label: const Text(
                    '+270°',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: AppColors.borderColor(context)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPagesGrid() {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _pageCount,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.85,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemBuilder: (ctx, index) {
        final pageNum = index + 1;
        final rot = _perPageRotation[pageNum] ?? 0;
        final isSelected = _selectedPages.contains(pageNum);

        return GestureDetector(
          onTap: () {
            setState(() {
              if (isSelected) {
                _selectedPages.remove(pageNum);
              } else {
                _selectedPages.add(pageNum);
              }
            });
          },
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected
                    ? AppColors.primary
                    : (rot != 0
                          ? AppColors.accentViolet
                          : AppColors.borderColor(context)),
                width: isSelected ? 2.0 : 1.0,
              ),
              boxShadow: AppColors.subtleShadow,
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Page $pageNum',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: rot != 0
                            ? AppColors.lightPurple
                            : AppColors.surfaceMutedColor(context),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '$rot°',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: rot != 0
                              ? AppColors.primary
                              : AppColors.textSecondaryColor(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Transform.rotate(
                  angle: rot * (3.141592653589793 / 180),
                  child: Container(
                    width: 72,
                    height: 94,
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.borderColor(context)),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.article_rounded,
                            size: 28,
                            color: rot != 0
                                ? AppColors.primary
                                : AppColors.textSecondaryColor(context),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Page $pageNum',
                            style: TextStyle(
                              fontSize: 10,
                              color: AppColors.textSecondaryColor(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.rotate_right_rounded,
                        size: 22,
                        color: AppColors.primary,
                      ),
                      onPressed: () => _rotatePage(pageNum, 90),
                      tooltip: 'Rotate 90° Clockwise',
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
