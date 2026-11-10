import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/compress_pdf_engine.dart';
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

class CompressPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const CompressPdfScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<CompressPdfScreen> createState() => _CompressPdfScreenState();
}

class _CompressPdfScreenState extends State<CompressPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  String _compressionLevel = 'medium'; // low, medium, high
  bool _isProcessing = false;
  String _processingStep = 'Analyzing PDF objects...';
  double _processingProgress = 0.0;
  String? _errorMessage;
  CompressPdfResult? _compressionResult;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      if (widget.initialFile!.existsSync()) {
        final size = widget.initialFile!.lengthSync();
        int count = 1;
        try {
          final doc = sf.PdfDocument(inputBytes: widget.initialFile!.readAsBytesSync());
          count = doc.pages.count;
          doc.dispose();
        } catch (_) {}
        _selectedFile = widget.initialFile;
        _fileName = widget.initialFileName ?? 'Document.pdf';
        _sourceLabel = 'Local Vault';
        _fileSize = size;
        _pageCount = count;
      } else {
        _loadFile(widget.initialFile!, widget.initialFileName ?? 'Document.pdf', 'Local Vault');
      }
    }
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _compressionResult = null;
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
      title: 'Select PDF to Compress',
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

  Future<void> _executeCompression() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Optimizing streams and graphics...';
      _processingProgress = 0.3;
      _errorMessage = null;
    });

    try {
      final result = await CompressPdfEngine.process(
        file: _selectedFile!,
        level: _compressionLevel,
        outputTitle: '${_fileName?.replaceAll('.pdf', '')}_compressed',
        onProgress: (p, s) {
          if (mounted) {
            setState(() {
              _processingProgress = p;
              _processingStep = s;
            });
          }
        },
      );

      if (mounted) {
        context.read<DocumentProvider>().addDocument(result.document);
        setState(() {
          _compressionResult = result;
          _isProcessing = false;
        });

        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: _pageCount,
          toolTitle: 'PDF Compressed',
          customNote: result.isReduced
              ? '${result.reductionPercentage}% reduction (${FileUtils.formatBytes(result.originalSizeBytes)} -> ${FileUtils.formatBytes(result.compressedSizeBytes)})'
              : 'File is already maximally optimized',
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
      backgroundColor: AppColors.background,
      appBar: const ToolAppBar(
        title: 'Compress PDF',
      ),
      bottomNavigationBar: _selectedFile != null
          ? FixedBottomActionBar(
              label: 'Compress PDF',
              icon: Icons.compress_rounded,
              onPressed: !_isProcessing ? _executeCompression : null,
              isLoading: _isProcessing,
              summaryText: 'Level: ${_compressionLevel.toUpperCase()} • Original: ${FileUtils.formatBytes(_fileSize)}',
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
                    icon: Icons.compress_rounded,
                    title: 'Compress PDF Document',
                    subtitle: 'Reduce file size intelligently while preserving layout clarity, fonts, and vector quality.',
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

                  OperationInsightCard(
                    title: 'Document Compression Profile',
                    metrics: [
                      InsightMetricItem(
                        icon: Icons.pages_rounded,
                        label: 'Total Pages',
                        value: '$_pageCount',
                      ),
                      InsightMetricItem(
                        icon: Icons.data_usage_rounded,
                        label: 'Current Size',
                        value: FileUtils.formatBytes(_fileSize),
                      ),
                      const InsightMetricItem(
                        icon: Icons.speed_rounded,
                        label: 'Engine',
                        value: 'Lossless',
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  const Text(
                    'Select Compression Level',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
                  ),
                  const SizedBox(height: 12),
                  _buildCompressionOption(
                    id: 'low',
                    title: 'Low Compression',
                    subtitle: 'Highest quality, slight file reduction',
                    tag: 'Top Quality',
                  ),
                  const SizedBox(height: 10),
                  _buildCompressionOption(
                    id: 'medium',
                    title: 'Medium Compression',
                    subtitle: 'Recommended balance of size and fidelity',
                    tag: 'Recommended',
                    isRecommended: true,
                  ),
                  const SizedBox(height: 10),
                  _buildCompressionOption(
                    id: 'high',
                    title: 'High Compression',
                    subtitle: 'Maximum size reduction, smaller text/images',
                    tag: 'Max Space Saved',
                  ),
                  const SizedBox(height: 24),

                  if (_compressionResult != null) _buildResultCard(),

                  if (_errorMessage != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                      ),
                      child: Text(_errorMessage!, style: const TextStyle(color: AppColors.error)),
                    ),
                ],
              ],
            ),
          ),

          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Compressing PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildCompressionOption({
    required String id,
    required String title,
    required String subtitle,
    required String tag,
    bool isRecommended = false,
  }) {
    final isSelected = _compressionLevel == id;

    return InkWell(
      onTap: () => setState(() => _compressionLevel = id),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.lightPurple : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.border,
            width: isSelected ? 2 : 1,
          ),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              color: isSelected ? AppColors.primary : AppColors.textSecondary,
              size: 22,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: isSelected ? AppColors.primary : AppColors.text,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: isRecommended ? AppColors.primary.withValues(alpha: 0.12) : AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          tag,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isRecommended ? AppColors.primary : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard() {
    final res = _compressionResult!;
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 22),
              const SizedBox(width: 8),
              Text(
                res.isReduced ? 'Compression Successful!' : 'File Maximally Optimized',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.success),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildStatCol('Original', FileUtils.formatBytes(res.originalSizeBytes)),
              const Icon(Icons.arrow_forward_rounded, color: AppColors.textSecondary, size: 16),
              _buildStatCol('Compressed', FileUtils.formatBytes(res.compressedSizeBytes)),
              const Icon(Icons.arrow_forward_rounded, color: AppColors.textSecondary, size: 16),
              _buildStatCol('Saved', '${res.reductionPercentage}%'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatCol(String label, String value) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.text)),
      ],
    );
  }
}
