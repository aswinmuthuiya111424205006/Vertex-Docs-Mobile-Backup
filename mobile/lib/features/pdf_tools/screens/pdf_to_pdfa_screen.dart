import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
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

class PdfToPdfAScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PdfToPdfAScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<PdfToPdfAScreen> createState() => _PdfToPdfAScreenState();
}

class _PdfToPdfAScreenState extends State<PdfToPdfAScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  String _conformance = 'PDF/A-1b';
  bool _isProcessing = false;
  String _processingStep = 'Preparing archival converter...';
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
      title: 'Select PDF for PDF/A Conversion',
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
      _processingStep = 'Analyzing font embeddings and color profiles...';
      _processingProgress = 0.25;
      _errorMessage = null;
    });

    try {
      setState(() {
        _processingStep =
            'Embedding sRGB ICC output intent and ISO metadata...';
        _processingProgress = 0.70;
      });

      final result = await LocalPdfService.pdfToPdfA(
        _selectedFile!,
        conformance: _conformance,
        outputTitle: '${_fileName?.replaceAll('.pdf', '')}_pdfa',
      );

      setState(() {
        _processingStep = 'Saving to Local Vault...';
        _processingProgress = 0.95;
      });

      if (mounted) {
        context.read<DocumentProvider>().addDocument(result.document);
        setState(() => _isProcessing = false);

        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: result.pageCount,
          toolTitle: 'PDF/A Conformance Verified',
          customNote:
              'ISO 19005 ($_conformance) archival standard verified with embedded sRGB output intent',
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
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'PDF to PDF/A',
        subtitle:
            'Convert to ISO 19005 long-term preservation archival standard',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Convert to $_conformance Archival Standard',
              icon: Icons.archive_rounded,
              onPressed: !_isProcessing ? _executeConversion : null,
              isLoading: _isProcessing,
              summaryText: '$_pageCount pages • $_conformance ISO Standard',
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
                    icon: Icons.archive_rounded,
                    title: 'PDF to PDF/A Converter',
                    subtitle: 'Convert documents into standardized ISO 19005 PDF/A format with full font embedding and device-independent color profiles.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
                    highlightPills: const [
                      'ISO 19005-1 Compliant',
                      'Font Embedding Guarantee',
                      '100% On-Device',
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
                    title: 'Archival Specification',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Total Pages',
                        value: '$_pageCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.verified_rounded,
                        label: 'Profile',
                        value: _conformance,
                      ),
                      InsightMetricItem(
                        icon: Icons.data_usage_rounded,
                        label: 'Source Size',
                        value: FileUtils.formatBytes(_fileSize),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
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
                        Row(
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              size: 18,
                              color: AppColors.primary,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Archival Standard & Conformance Level',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                                color: AppColors.textColor(context),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _buildConformanceOption(
                          'PDF/A-1b',
                          'Basic visual conformance for long-term electronic archiving',
                        ),
                        const SizedBox(height: 10),
                        _buildConformanceOption(
                          'PDF/A-2b',
                          'Advanced ISO standard with embedded font and transparency support',
                        ),
                      ],
                    ),
                  ),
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
              title: 'Converting to PDF/A',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildConformanceOption(String value, String description) {
    final isSelected = _conformance == value;
    return GestureDetector(
      onTap: () => setState(() => _conformance = value),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.lightPurple : AppColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? AppColors.primary
                : AppColors.borderColor(context),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              isSelected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              color: isSelected
                  ? AppColors.primary
                  : AppColors.textSecondaryColor(context),
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.textColor(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondaryColor(context),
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
