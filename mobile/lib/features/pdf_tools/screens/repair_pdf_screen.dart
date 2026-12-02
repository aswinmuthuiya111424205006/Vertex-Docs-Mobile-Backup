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

class RepairPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const RepairPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<RepairPdfScreen> createState() => _RepairPdfScreenState();
}

class _RepairPdfScreenState extends State<RepairPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  bool _isProcessing = false;
  String _processingStep = 'Diagnosing byte headers...';
  double _processingProgress = 0.0;
  String? _errorMessage;
  RepairPdfResult? _repairResult;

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
      _repairResult = null;
    });

    final size = await file.length();
    int pages = 0;
    try {
      pages = await LocalPdfService.getPageCount(file);
    } catch (_) {}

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
      title: 'Select PDF to Repair',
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

  Future<void> _executeRepair() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep =
          'Diagnosing structural integrity and byte boundaries...';
      _processingProgress = 0.25;
      _errorMessage = null;
    });

    try {
      setState(() {
        _processingStep =
            'Reconstructing XREF tables, trailers and font streams...';
        _processingProgress = 0.70;
      });

      final result = await LocalPdfService.repairPdf(
        _selectedFile!,
        outputTitle: '${_fileName?.replaceAll('.pdf', '')}_repaired',
      );

      setState(() {
        _processingStep = 'Saving to Local Vault...';
        _processingProgress = 0.95;
      });

      if (mounted) {
        setState(() {
          _repairResult = result;
          _isProcessing = false;
        });

        if (result.isRepaired && result.document != null) {
          context.read<DocumentProvider>().addDocument(result.document!);

          PdfSuccessResultSheet.show(
            context,
            document: result.document!,
            pageCount: result.recoveredPages,
            toolTitle: 'PDF Repaired',
            customNote:
                'Recovered ${result.recoveredPages} page(s). ${result.repairsApplied.join('; ')}',
          );
        } else {
          setState(() {
            _errorMessage =
                result.error ??
                'PDF is corrupted beyond repair. No recoverable pages found.';
          });
        }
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
        title: 'Repair PDF',
        subtitle: 'Fix corrupted PDF documents and recover pages',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Attempt PDF Repair',
              icon: Icons.build_circle_rounded,
              onPressed: !_isProcessing ? _executeRepair : null,
              isLoading: _isProcessing,
              summaryText:
                  'File Size: ${FileUtils.formatBytes(_fileSize)} • Deep Binary Diagnostic',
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
                    icon: Icons.build_circle_rounded,
                    title: 'Repair Corrupted PDF',
                    subtitle: 'Salvage unreadable, broken, or truncated PDF files by reconstructing damaged xref tables, trailers, and catalog structures.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
                    highlightPills: const [
                      'Binary XREF Reconstruction',
                      'Trailer & EOF Restoration',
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
                    title: 'Diagnostic Profile',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.data_usage_rounded,
                        label: 'File Size',
                        value: FileUtils.formatBytes(_fileSize),
                      ),
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Readable Pages',
                        value: _pageCount > 0 ? '$_pageCount' : 'Damaged',
                      ),
                      const InsightMetricItem(
                        icon: Icons.healing_rounded,
                        label: 'Recovery Mode',
                        value: 'Deep Binary',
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
                              Icons.build_circle_outlined,
                              color: AppColors.primary,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Structural Integrity Diagnostic',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                                color: AppColors.textColor(context),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _buildDiagnosticItem(
                          title: 'PDF Header (%PDF-)',
                          status: 'Verified / Fixable',
                          icon: Icons.check_circle_rounded,
                          color: AppColors.success,
                        ),
                        const SizedBox(height: 10),
                        _buildDiagnosticItem(
                          title: 'EOF Trailer Marker (%%EOF)',
                          status: 'Reconstruction Supported',
                          icon: Icons.check_circle_rounded,
                          color: AppColors.success,
                        ),
                        const SizedBox(height: 10),
                        _buildDiagnosticItem(
                          title: 'XREF Cross-Reference Table',
                          status: 'Salvageable Objects',
                          icon: Icons.auto_fix_high_rounded,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_repairResult != null) _buildRepairOutcomeCard(),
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
              title: 'Repairing PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildDiagnosticItem({
    required String title,
    required String status,
    required IconData icon,
    required Color color,
  }) {
    return Row(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            status,
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRepairOutcomeCard() {
    final res = _repairResult!;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: res.isRepaired ? AppColors.success : AppColors.error,
        ),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                res.isRepaired
                    ? Icons.check_circle_rounded
                    : Icons.error_rounded,
                color: res.isRepaired ? AppColors.success : AppColors.error,
              ),
              const SizedBox(width: 8),
              Text(
                res.isRepaired ? 'Repaired Successfully' : 'Recovery Failed',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: res.isRepaired ? AppColors.success : AppColors.error,
                ),
              ),
            ],
          ),
          if (res.repairsApplied.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final repair in res.repairsApplied)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• $repair',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
