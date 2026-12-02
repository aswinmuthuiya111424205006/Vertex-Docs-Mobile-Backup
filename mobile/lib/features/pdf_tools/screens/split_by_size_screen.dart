import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../preview/screens/pdf_preview_screen.dart';
import '../services/split_by_size_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for splitting a large PDF file into multiple smaller PDFs
/// strictly staying under a specified file size limit (e.g. 5 MB for email attachments).
///
/// Fully separated from PDF Compressor. Never downsamples or compresses pages.
class SplitBySizeScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const SplitBySizeScreen({super.key, this.initialFile, this.initialFileName});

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
  final TextEditingController _customSizeController = TextEditingController(
    text: '5.0',
  );

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  // Live page distribution plan
  bool _isCalculatingPlan = false;
  SplitBySizePlan? _currentPlan;

  // Finalized result after execution
  SplitBySizeResult? _completedResult;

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
      _completedResult = null;
    });

    _recalculatePlan();
  }

  Future<void> _recalculatePlan() async {
    if (_selectedFile == null || _pageCount == 0) {
      setState(() => _currentPlan = null);
      return;
    }

    setState(() => _isCalculatingPlan = true);

    try {
      final plan = await SplitBySizeEngine.calculatePlan(
        file: _selectedFile!,
        targetSizeBytes: _targetSizeBytes,
      );
      if (mounted) {
        setState(() {
          _currentPlan = plan;
          _isCalculatingPlan = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isCalculatingPlan = false);
      }
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Split by Size',
      subtitle:
          'Divide large documents at page boundaries without compression.',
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
      _customSizeController.text = mb.toStringAsFixed(
        mb.truncateToDouble() == mb ? 0 : 1,
      );
    });
    _recalculatePlan();
  }

  int get _targetSizeBytes => (_targetSizeMb * 1024 * 1024).round();

  int get _estimatedPartsCount {
    if (_currentPlan != null && _currentPlan!.projectedParts.isNotEmpty) {
      return _currentPlan!.projectedParts.length;
    }
    if (_fileSize == 0 || _targetSizeBytes == 0) return 1;
    final raw = (_fileSize / _targetSizeBytes).ceil();
    return raw < 1 ? 1 : raw;
  }

  Future<void> _executeSplit() async {
    if (_selectedFile == null) return;

    if (_targetSizeBytes >= _fileSize) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Target size is larger than or equal to the entire file! Select a smaller limit to split.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Analyzing document structure & page sizes...';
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

      setState(() {
        _isProcessing = false;
        _completedResult = result;
      });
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

  void _previewDocument(DocumentModel doc) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => PdfPreviewScreen(document: doc)));
  }

  Future<void> _openFile(File file) async {
    if (!file.existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('File not found'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    await OpenFilex.open(file.path);
  }

  Future<void> _shareFile(File file, String label) async {
    if (!file.existsSync()) return;
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: label),
    );
  }

  Future<void> _shareAllZip() async {
    final zip = _completedResult?.zipFile;
    if (zip != null && zip.existsSync()) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(zip.path)],
          text: 'JM Doxs Size-Based Split Archive',
        ),
      );
    }
  }

  void _resetScreen() {
    setState(() {
      _selectedFile = null;
      _fileName = null;
      _fileSize = 0;
      _pageCount = 0;
      _currentPlan = null;
      _completedResult = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Split by Size',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: _resetScreen,
              child: Text(
                'Reset',
                style: TextStyle(color: AppColors.errorColor(context)),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          if (_selectedFile == null)
            DocumentPickerHeroCard(
              icon: Icons.call_split_rounded,
              title: 'Split PDF by File Size Limit',
              subtitle: 'Partition large documents into smaller standalone PDF chunks strictly staying under an email or upload megabyte limit.',
              highlightPills: const [
                'Zero Quality Loss',
                'Page Boundary Split',
                'Original Fidelity',
                '100% On-Device',
              ],
              onSelectPressed: _pickFile,
              onVaultPressed: () async {
                final docs = await LocalVaultPdfPickerModal.show(context);
                if (docs != null &&
                    docs.isNotEmpty &&
                    docs.first.storagePath != null) {
                  final f = File(docs.first.storagePath!);
                  if (f.existsSync()) {
                    _loadFile(f, docs.first.fileName, 'Local Vault');
                  }
                }
              },
            )
          else if (_completedResult != null)
            _buildResultsView()
          else
            _buildConfigurationView(),
          if (_selectedFile != null && _completedResult == null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label:
                    'Split into $_estimatedPartsCount Parts (< $_targetSizeMb MB)',
                icon: Icons.call_split_rounded,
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

  // ============================================================================
  // CONFIGURATION VIEW (PRE-SPLIT)
  // ============================================================================

  Widget _buildConfigurationView() {
    return SingleChildScrollView(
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
          _buildLiveDistributionCard(),
        ],
      ),
    );
  }

  Widget _buildSizeTargetCard() {
    final presets = [1.0, 2.0, 5.0, 10.0, 25.0];
    final isDark = AppColors.isDarkMode(context);
    final primary = AppColors.primaryColor(context);
    final textColor = AppColors.textColor(context);
    final secondaryText = AppColors.textSecondaryColor(context);
    final borderColor = AppColors.borderColor(context);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? null : AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Maximum File Size per Chunk',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Select standard email/upload presets or enter a custom MB limit.',
            style: TextStyle(fontSize: 12, color: secondaryText),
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
                selectedColor: primary,
                labelStyle: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isSel
                      ? (isDark ? AppColors.darkBackground : Colors.white)
                      : textColor,
                ),
                backgroundColor: AppColors.surfaceMutedColor(context),
                side: BorderSide(color: isSel ? primary : borderColor),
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
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: TextStyle(
                    color: textColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                  cursorColor: primary,
                  decoration: InputDecoration(
                    labelText: 'Custom Target Size',
                    labelStyle: TextStyle(color: secondaryText),
                    floatingLabelStyle: TextStyle(
                      color: primary,
                      fontWeight: FontWeight.w600,
                    ),
                    suffixText: 'MB',
                    suffixStyle: TextStyle(
                      color: primary,
                      fontWeight: FontWeight.w700,
                    ),
                    filled: true,
                    fillColor: AppColors.inputFillColor(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: primary, width: 1.8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  onChanged: (val) {
                    final d = double.tryParse(val);
                    if (d != null && d > 0) {
                      setState(() => _targetSizeMb = d);
                      _recalculatePlan();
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

  Widget _buildLiveDistributionCard() {
    final avgBytes = _pageCount > 0 ? (_fileSize / _pageCount).round() : 0;
    final isSmallerThanTotal = _targetSizeBytes < _fileSize;
    final plan = _currentPlan;
    final isDark = AppColors.isDarkMode(context);
    final primary = AppColors.primaryColor(context);
    final textColor = AppColors.textColor(context);
    final secondaryText = AppColors.textSecondaryColor(context);
    final borderColor = AppColors.borderColor(context);
    final warningBg = isDark
        ? AppColors.warning.withValues(alpha: 0.12)
        : Colors.amber.shade50;
    final warningBorder = isDark
        ? AppColors.warning.withValues(alpha: 0.4)
        : Colors.amber.shade200;
    final warningText = isDark
        ? const Color(0xFFFDE68A)
        : Colors.amber.shade900;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? null : AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Page Distribution Preview',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              const Spacer(),
              if (_isCalculatingPlan)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: primary,
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: (isSmallerThanTotal ? primary : AppColors.warning)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    isSmallerThanTotal
                        ? '$_estimatedPartsCount Parts Projected'
                        : 'Single Part Only',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: isSmallerThanTotal ? primary : AppColors.warning,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _buildInfoRow(
            'Current Document Size',
            FileUtils.formatBytes(_fileSize),
          ),
          const Divider(height: 12),
          _buildInfoRow('Total Pages', '$_pageCount pages'),
          const Divider(height: 12),
          _buildInfoRow('Average Page Weight', FileUtils.formatBytes(avgBytes)),
          const Divider(height: 12),
          _buildInfoRow(
            'Target Limit per Part',
            '$_targetSizeMb MB (${FileUtils.formatBytes(_targetSizeBytes)})',
          ),
          if (!isSmallerThanTotal) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: warningBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: warningBorder),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    color: isDark ? AppColors.warning : Colors.amber.shade800,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Target size ($_targetSizeMb MB) is larger than the file (${FileUtils.formatBytes(_fileSize)}). The entire document fits within a single part.',
                      style: TextStyle(fontSize: 12, color: warningText),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (plan != null && plan.hasOversizedPages) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: warningBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark ? warningBorder : Colors.amber.shade300,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: isDark ? AppColors.warning : Colors.amber.shade900,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Oversized Page Detected',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: warningText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Page(s) ${plan.singleOversizedPages.join(', ')} exceed(s) the $_targetSizeMb MB target limit individually. The engine never compresses or degrades quality; these pages will be isolated into their own standalone parts at 100% original fidelity.',
                          style: TextStyle(
                            fontSize: 11,
                            color: warningText,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (plan != null && plan.projectedParts.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'Projected Part Ranges:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: secondaryText,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: AppColors.secondaryCardColor(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: plan.projectedParts.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, indent: 12, endIndent: 12),
                itemBuilder: (ctx, index) {
                  final part = plan.projectedParts[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: part.isSingleOversizedPage
                                ? (isDark
                                      ? AppColors.warning.withValues(alpha: 0.2)
                                      : Colors.amber.shade100)
                                : primary.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${part.partNumber}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: part.isSingleOversizedPage
                                  ? warningText
                                  : primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Part ${part.partNumber}: ${part.pageRangeLabel}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: textColor,
                                ),
                              ),
                              if (part.isSingleOversizedPage)
                                Text(
                                  'Single oversized page (~${part.formattedSize})',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: warningText,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceCardColor(context),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: borderColor),
                          ),
                          child: Text(
                            '~${part.formattedSize}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: secondaryText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ============================================================================
  // COMPLETED RESULTS VIEW (POST-SPLIT)
  // ============================================================================

  Widget _buildResultsView() {
    final res = _completedResult!;
    final totalOutBytes = res.parts.fold(
      0,
      (sum, p) => sum + p.actualSizeBytes,
    );
    final isDark = AppColors.isDarkMode(context);
    final primary = AppColors.primaryColor(context);
    final textColor = AppColors.textColor(context);
    final secondaryText = AppColors.textSecondaryColor(context);
    final borderColor = AppColors.borderColor(context);
    final buttonFg = isDark ? AppColors.darkBackground : Colors.white;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Success Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: primary.withValues(alpha: 0.3)),
              boxShadow: isDark ? null : AppColors.subtleShadow,
            ),
            child: Column(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: primary,
                    size: 36,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Size-Based Partition Complete!',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  'Generated ${res.parts.length} independent PDF files strictly staying under $_targetSizeMb MB without compression.',
                  style: TextStyle(fontSize: 13, color: secondaryText),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.secondaryCardColor(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildMetricColumn('Parts', '${res.parts.length} files'),
                      Container(width: 1, height: 28, color: borderColor),
                      _buildMetricColumn(
                        'Total Output',
                        FileUtils.formatBytes(totalOutBytes),
                      ),
                      Container(width: 1, height: 28, color: borderColor),
                      _buildMetricColumn(
                        'Time',
                        '${(res.duration.inMilliseconds / 1000).toStringAsFixed(1)}s',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // ZIP Download Option Card
          if (res.zipFile != null && res.zipFile!.existsSync()) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: primary.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.folder_zip_rounded,
                      color: buttonFg,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'All Parts Packaged in ZIP',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${res.parts.length} files (${FileUtils.formatBytes(res.zipFile!.lengthSync())})',
                          style: TextStyle(fontSize: 12, color: secondaryText),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _shareAllZip,
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: const Text('Share ZIP'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: buttonFg,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Oversized Notice if applicable
          if (res.hasOversizedPages) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.warning.withValues(alpha: 0.12)
                    : Colors.amber.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark
                      ? AppColors.warning.withValues(alpha: 0.4)
                      : Colors.amber.shade300,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    color: isDark ? AppColors.warning : Colors.amber.shade900,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Page(s) ${res.singleOversizedPages.join(', ')} exceeded target size individually and were saved at 100% full original quality in their own parts.',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? const Color(0xFFFDE68A)
                            : Colors.amber.shade900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Section Title
          Text(
            'Generated PDF Parts',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 10),

          // List of Generated Parts
          ...res.parts.map((part) => _buildGeneratedPartCard(part)),

          const SizedBox(height: 20),

          // Bottom Action Row
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _resetScreen,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: textColor,
                    side: BorderSide(color: borderColor),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Split Another File',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: buttonFg,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Done',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGeneratedPartCard(SplitPartPartition part) {
    final file = part.file;
    final doc = part.document;
    final isDark = AppColors.isDarkMode(context);
    final primary = AppColors.primaryColor(context);
    final textColor = AppColors.textColor(context);
    final secondaryText = AppColors.textSecondaryColor(context);
    final borderColor = AppColors.borderColor(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? null : AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.picture_as_pdf_rounded,
                  color: primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Part ${part.partNumber} (${part.pageRangeLabel})',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      part.file?.path.split(RegExp(r'[\\/]')).last ??
                          'part_${part.partNumber}.pdf',
                      style: TextStyle(fontSize: 11, color: secondaryText),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  part.formattedSize,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.shield_rounded, size: 13, color: primary),
                  const SizedBox(width: 4),
                  Text(
                    'Local Vault',
                    style: TextStyle(fontSize: 11, color: secondaryText),
                  ),
                ],
              ),
              const Spacer(),
              if (doc != null)
                TextButton.icon(
                  onPressed: () => _previewDocument(doc),
                  icon: const Icon(Icons.visibility_outlined, size: 16),
                  label: const Text('Preview', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                ),
              if (file != null) ...[
                TextButton.icon(
                  onPressed: () => _openFile(file),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Open', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: textColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _shareFile(file, 'Part ${part.partNumber}'),
                  icon: const Icon(Icons.share_outlined, size: 16),
                  label: const Text('Share', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: textColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricColumn(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: AppColors.textColor(context),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textColor(context),
          ),
        ),
      ],
    );
  }
}
