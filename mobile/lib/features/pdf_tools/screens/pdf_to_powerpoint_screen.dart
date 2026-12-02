import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../services/pdf_conversion_api_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

class PdfToPowerpointScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PdfToPowerpointScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<PdfToPowerpointScreen> createState() => _PdfToPowerpointScreenState();
}

class _PdfToPowerpointScreenState extends State<PdfToPowerpointScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  // Target format & conversion mode
  String _selectedFormat = 'pptx'; // 'pptx', 'docx', 'xlsx'
  ConversionMode _selectedMode = ConversionMode.layoutPreserving;

  bool _isProcessing = false;
  String _processingStep = 'Uploading PDF...';
  double _processingProgress = 0.0;
  String? _errorMessage;
  PdfConversionResult? _conversionResult;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      if (widget.initialFile!.existsSync()) {
        final size = widget.initialFile!.lengthSync();
        int count = 1;
        try {
          final doc = sf.PdfDocument(
            inputBytes: widget.initialFile!.readAsBytesSync(),
          );
          count = doc.pages.count;
          doc.dispose();
        } catch (_) {}
        _selectedFile = widget.initialFile;
        _fileName = widget.initialFileName ?? 'Document.pdf';
        _sourceLabel = 'Local Vault';
        _fileSize = size;
        _pageCount = count;
      } else {
        _loadFile(
          widget.initialFile!,
          widget.initialFileName ?? 'Document.pdf',
          'Local Vault',
        );
      }
    }
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _conversionResult = null;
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
      title: 'Select PDF for PowerPoint Slides',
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

  Future<void> _executeConversion() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Preparing conversion...';
      _processingProgress = 0.05;
      _errorMessage = null;
    });

    try {
      final title = _fileName?.replaceAll('.pdf', '') ?? 'Document';
      PdfConversionResult result;

      void onProgress(String stage, double progress) {
        if (mounted) {
          setState(() {
            _processingStep = stage;
            _processingProgress = progress;
          });
        }
      }

      if (_selectedFormat == 'docx') {
        result = await PdfConversionApiService.convertPdfToWord(
          file: _selectedFile!,
          outputTitle: title,
          mode: _selectedMode,
          onProgress: onProgress,
        );
      } else if (_selectedFormat == 'xlsx') {
        result = await PdfConversionApiService.convertPdfToExcel(
          file: _selectedFile!,
          outputTitle: title,
          mode: _selectedMode,
          onProgress: onProgress,
        );
      } else {
        result = await PdfConversionApiService.convertPdfToPowerpoint(
          file: _selectedFile!,
          outputTitle: title,
          mode: _selectedMode,
          onProgress: onProgress,
        );
      }

      if (mounted) {
        await context.read<DocumentProvider>().addDocument(result.document);
        if (!mounted) return;

        setState(() {
          _conversionResult = result;
          _isProcessing = false;
        });

        final targetLabel = _selectedFormat == 'docx'
            ? 'Word DOCX'
            : _selectedFormat == 'xlsx'
            ? 'Excel XLSX'
            : 'PowerPoint PPTX';

        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: _pageCount,
          toolTitle: 'Converted to $targetLabel',
          customNote:
              'Rendered ${result.metricCount} slides with ${_selectedMode.label} mode',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isProcessing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final formatExt = _selectedFormat.toUpperCase();
    final actionLabel = _selectedFormat == 'docx'
        ? 'Convert to Word DOCX'
        : _selectedFormat == 'xlsx'
        ? 'Convert to Excel XLSX'
        : 'Convert to PowerPoint PPTX';

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(title: 'PDF to PowerPoint & Office'),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: actionLabel,
              icon: _selectedFormat == 'docx'
                  ? Icons.description_rounded
                  : _selectedFormat == 'xlsx'
                  ? Icons.table_chart_rounded
                  : Icons.slideshow_rounded,
              onPressed: !_isProcessing ? _executeConversion : null,
              isLoading: _isProcessing,
              summaryText:
                  '$_pageCount pages • $formatExt (${_selectedMode.label})',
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
                    icon: Icons.slideshow_rounded,
                    title: 'PDF to PowerPoint Converter',
                    subtitle: 'Transform fixed PDF documents into dynamic, editable presentation slides with layout preservation.',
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

                  // Target Output Format Selector
                  Container(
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
                          'Target Output Format',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _buildFormatChip(
                              format: 'pptx',
                              label: 'Slides (.pptx)',
                              icon: Icons.slideshow_rounded,
                              color: AppColors.pptOrange,
                            ),
                            const SizedBox(width: 8),
                            _buildFormatChip(
                              format: 'docx',
                              label: 'Word (.docx)',
                              icon: Icons.description_rounded,
                              color: AppColors.wordBlue,
                            ),
                            const SizedBox(width: 8),
                            _buildFormatChip(
                              format: 'xlsx',
                              label: 'Excel (.xlsx)',
                              icon: Icons.table_chart_rounded,
                              color: AppColors.excelGreen,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Conversion Mode Selector
                  Container(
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
                          'Conversion Mode',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildModeOption(
                          mode: ConversionMode.layoutPreserving,
                          title: 'Layout-Preserving Slides',
                          description: 'Preserves exact slide geometry, margins, and geometric text frame placements.',
                          icon: Icons.aspect_ratio_rounded,
                        ),
                        const SizedBox(height: 10),
                        _buildModeOption(
                          mode: ConversionMode.editableContent,
                          title: 'Flowable Content Mode',
                          description: 'Groups paragraphs into simplified content blocks for flexible slide reflowing.',
                          icon: Icons.view_headline_rounded,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  OperationInsightCard(
                    title: 'Conversion Specifications',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Total Pages',
                        value: '$_pageCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.data_usage_rounded,
                        label: 'Source Size',
                        value: FileUtils.formatBytes(_fileSize),
                      ),
                      InsightMetricItem(
                        icon: Icons.slideshow_rounded,
                        label: 'Target',
                        value: formatExt,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Warnings card if present
                  if (_conversionResult != null &&
                      _conversionResult!.warnings.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.amber.shade700),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                color: Colors.amber.shade900,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Slide Notes (${_conversionResult!.warnings.length})',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Colors.amber.shade900,
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ..._conversionResult!.warnings.map(
                            (w) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '• ',
                                    style: TextStyle(
                                      color: Colors.amber.shade900,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      w,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textColor(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  if (_conversionResult != null) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCardColor(context),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.success.withValues(alpha: 0.4),
                        ),
                        boxShadow: AppColors.subtleShadow,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.success,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '$formatExt Ready (${FileUtils.formatBytes(_conversionResult!.document.fileSizeBytes)})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.success,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.1,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  _conversionResult!.mode.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primary,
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
                                  onPressed: () => OpenFilex.open(
                                    _conversionResult!.outputFile.path,
                                  ),
                                  icon: const Icon(
                                    Icons.open_in_new_rounded,
                                    size: 16,
                                  ),
                                  label: Text('Open $formatExt Deck'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.primary,
                                    side: const BorderSide(
                                      color: AppColors.primary,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                onPressed: () {
                                  SharePlus.instance.share(
                                    ShareParams(
                                      files: [
                                        XFile(
                                          _conversionResult!.outputFile.path,
                                        ),
                                      ],
                                      text: _conversionResult!.document.title,
                                    ),
                                  );
                                },
                                icon: const Icon(
                                  Icons.share_outlined,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  if (_errorMessage != null) ...[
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
              ],
            ),
          ),

          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Generating $formatExt Deck',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildFormatChip({
    required String format,
    required String label,
    required IconData icon,
    required Color color,
  }) {
    final isSelected = _selectedFormat == format;
    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            _selectedFormat = format;
            _conversionResult = null;
          });
        },
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? color.withValues(alpha: 0.12)
                : AppColors.surfaceMutedColor(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? color : AppColors.borderColor(context),
              width: isSelected ? 1.8 : 1.0,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                color: isSelected
                    ? color
                    : AppColors.textSecondaryColor(context),
                size: 22,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected
                      ? color
                      : AppColors.textSecondaryColor(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeOption({
    required ConversionMode mode,
    required String title,
    required String description,
    required IconData icon,
  }) {
    final isSelected = _selectedMode == mode;
    return InkWell(
      onTap: () {
        setState(() {
          _selectedMode = mode;
          _conversionResult = null;
        });
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primary.withValues(alpha: 0.06)
              : AppColors.surfaceMutedColor(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? AppColors.primary
                : AppColors.borderColor(context),
            width: isSelected ? 1.8 : 1.0,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: isSelected
                  ? AppColors.primary
                  : AppColors.textSecondaryColor(context),
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        icon,
                        size: 16,
                        color: isSelected
                            ? AppColors.primary
                            : AppColors.textSecondaryColor(context),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        title,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.textColor(context),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondaryColor(context),
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
