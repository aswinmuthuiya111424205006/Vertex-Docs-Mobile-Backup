import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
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

/// Screen for splitting a large PDF file into multiple smaller PDFs
/// guaranteed to stay under a specified file size limit (e.g. 5 MB for email attachments).
class SplitBySizeScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const SplitBySizeScreen({
    super.key,
    this.initialFile,
    this.initialFileName,
  });

  @override
  State<SplitBySizeScreen> createState() => _SplitBySizeScreenState();
}

class _SplitBySizeScreenState extends State<SplitBySizeScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  double _targetSizeMb = 5.0;
  final TextEditingController _customSizeController = TextEditingController(text: '5.0');

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'Document.pdf', 'Local Vault');
    }
  }

  @override
  void dispose() {
    _customSizeController.dispose();
    super.dispose();
  }

  void _loadFile(File file, String name, String source) {
    int pCount = 0;
    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      pCount = doc.pages.count;
      doc.dispose();
    } catch (_) {}

    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _pageCount = pCount;
    });
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Split by Size',
      subtitle: 'Reduce large files to fit email, portal, or upload limits.',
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

  void _onPresetSelected(double mb) {
    setState(() {
      _targetSizeMb = mb;
      _customSizeController.text = mb.toStringAsFixed(mb.truncateToDouble() == mb ? 0 : 1);
    });
  }

  int get _targetSizeBytes => (_targetSizeMb * 1024 * 1024).round();

  int get _estimatedParts {
    if (_fileSize == 0 || _targetSizeBytes == 0) return 1;
    final raw = (_fileSize / _targetSizeBytes).ceil();
    return raw < 1 ? 1 : raw;
  }

  Future<void> _executeSplit() async {
    if (_selectedFile == null) return;

    if (_targetSizeBytes >= _fileSize) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Target size is larger than or equal to the entire file! Select a smaller limit.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Analyzing page weight profile...';
    });

    try {
      final result = await SplitBySizeEngine.splitBySize(
        file: _selectedFile!,
        targetSizeBytes: _targetSizeBytes,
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
        title: 'Size-Based Split Complete!',
        subtitle: '${result.documents.length} chunks generated (each < $_targetSizeMb MB).',
        documents: result.documents,
        executionTelemetry: 'Generated in ${result.telemetry.formattedDuration}',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Split by size failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: ToolAppBar(
        title: 'Split by Size',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: () => setState(() => _selectedFile = null),
              child: const Text('Reset', style: TextStyle(color: AppColors.error)),
            ),
        ],
      ),
      body: Stack(
        children: [
          if (_selectedFile == null)
            DocumentPickerHeroCard(
              icon: Icons.data_usage_rounded,
              title: 'Split PDF by File Size Limit',
              subtitle:
                  'Partition bulky documents into smaller PDF chunks strictly staying under a target MB threshold (e.g. 5 MB for email, 10 MB for portals).',
              highlightPills: const [
                'Guaranteed Size Bound',
                'Email Ready Chunks',
                'Strict Integrity',
                '100% On-Device',
              ],
              onSelectPressed: _pickFile,
              onVaultPressed: () async {
                final docs = await LocalVaultPdfPickerModal.show(context);
                if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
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
                  _buildSizeTargetCard(),
                  const SizedBox(height: 16),
                  _buildEstimationCard(),
                ],
              ),
            ),
          if (_selectedFile != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: 'Split into ~$_estimatedParts Chunks (< $_targetSizeMb MB)',
                icon: Icons.compress_rounded,
                isLoading: _isProcessing,
                onPressed: _executeSplit,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Splitting Document by Size',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildSizeTargetCard() {
    final presets = [1.0, 2.0, 5.0, 10.0, 25.0];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Maximum File Size per Chunk',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 6),
          const Text(
            'Select standard email/upload presets or specify a custom megabyte limit.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: presets.map((mb) {
              final isSel = (_targetSizeMb - mb).abs() < 0.05;
              return ChoiceChip(
                label: Text('${mb.toInt()} MB'),
                selected: isSel,
                selectedColor: AppColors.primary,
                labelStyle: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isSel ? Colors.white : AppColors.textPrimary,
                ),
                backgroundColor: AppColors.surface,
                side: BorderSide(
                  color: isSel ? AppColors.primary : AppColors.border,
                ),
                onSelected: (_) => _onPresetSelected(mb),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _customSizeController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Custom Target Size',
                    suffixText: 'MB',
                    filled: true,
                    fillColor: AppColors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                  onChanged: (val) {
                    final d = double.tryParse(val);
                    if (d != null && d > 0) {
                      setState(() => _targetSizeMb = d);
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEstimationCard() {
    final avgBytes = _pageCount > 0 ? (_fileSize / _pageCount).round() : 0;
    final isSmallerThanTotal = _targetSizeBytes < _fileSize;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Partition Projection',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (isSmallerThanTotal ? AppColors.primary : AppColors.warning).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isSmallerThanTotal ? '~$_estimatedParts Output Files' : 'Single File Only',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isSmallerThanTotal ? AppColors.primary : AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildInfoRow('Current File Size', FileUtils.formatBytes(_fileSize)),
          const Divider(height: 12),
          _buildInfoRow('Total Pages', '$_pageCount pages'),
          const Divider(height: 12),
          _buildInfoRow('Average Page Weight', FileUtils.formatBytes(avgBytes)),
          const Divider(height: 12),
          _buildInfoRow('Target Limit per Part', '$_targetSizeMb MB (${FileUtils.formatBytes(_targetSizeBytes)})'),
          if (!isSmallerThanTotal) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.amber.shade800, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Target size is greater than current file size. The document will not need splitting.',
                      style: TextStyle(fontSize: 12, color: Colors.amber.shade900),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
      ],
    );
  }
}
