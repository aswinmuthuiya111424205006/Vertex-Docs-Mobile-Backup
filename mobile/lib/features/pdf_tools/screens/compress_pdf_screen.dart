import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../preview/screens/pdf_preview_screen.dart';
import '../models/compress_pdf_config.dart';
import '../services/compress_pdf_engine.dart';
import '../services/local_pdf_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Smart File Compressor screen providing real adaptive PDF size reduction,
/// target size enforcement, presets, and advanced optimization controls.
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
  PdfValidationInfo? _validationInfo;

  CompressionPreset _preset = CompressionPreset.medium;
  final TextEditingController _targetSizeController = TextEditingController();
  TargetSizeUnit _targetUnit = TargetSizeUnit.kb;
  int? _targetSizeBytes;

  late AdvancedCompressionSettings _advanced;
  bool _isAdvancedExpanded = false;

  bool _isProcessing = false;
  String _processingStep = 'Analyzing PDF objects...';
  double _processingProgress = 0.0;
  String? _errorMessage;
  CompressPdfExecutionResult? _compressionResult;

  @override
  void initState() {
    super.initState();
    _advanced = AdvancedCompressionSettings.fromPreset(_preset);
    _targetSizeController.addListener(_onTargetSizeChanged);

    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'Document.pdf', 'Local Vault');
    }
  }

  @override
  void dispose() {
    _targetSizeController.removeListener(_onTargetSizeChanged);
    _targetSizeController.dispose();
    super.dispose();
  }

  void _onTargetSizeChanged() {
    final text = _targetSizeController.text.trim();
    if (text.isEmpty) {
      if (_targetSizeBytes != null) {
        setState(() => _targetSizeBytes = null);
      }
      return;
    }

    final val = double.tryParse(text);
    if (val != null && val > 0) {
      final bytes = (val * _targetUnit.byteMultiplier).round();
      if (_targetSizeBytes != bytes) {
        setState(() => _targetSizeBytes = bytes);
      }
    } else {
      if (_targetSizeBytes != null) {
        setState(() => _targetSizeBytes = null);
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
      _isProcessing = true;
      _processingStep = 'Validating document structure...';
      _processingProgress = 0.1;
    });

    final val = await CompressPdfEngine.validatePdf(file);

    if (!mounted) return;
    setState(() {
      _isProcessing = false;
      _validationInfo = val;
      _fileSize = val.fileSizeBytes;
      _pageCount = val.pageCount;
      if (!val.isValid) {
        _errorMessage = val.errorMessage ?? 'Invalid document selected.';
      }
    });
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

  void _onPresetChanged(CompressionPreset newPreset) {
    setState(() {
      _preset = newPreset;
      _advanced = AdvancedCompressionSettings.fromPreset(newPreset);
    });
  }

  void _applyQuickOption(double value, TargetSizeUnit unit) {
    setState(() {
      _targetUnit = unit;
      _targetSizeController.text = value == value.roundToDouble()
          ? value.toInt().toString()
          : value.toString();
    });
  }

  bool get _isTargetAlreadyBelow {
    if (_selectedFile == null || _targetSizeBytes == null) return false;
    return _fileSize <= _targetSizeBytes!;
  }

  Future<void> _executeCompression() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Initializing adaptive compression...';
      _processingProgress = 0.15;
      _errorMessage = null;
    });

    try {
      final config = CompressPdfConfig(
        preset: _preset,
        targetSizeBytes: _targetSizeBytes,
        advanced: _advanced,
      );

      final result = await CompressPdfEngine.executeSmartCompression(
        file: _selectedFile!,
        config: config,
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

      if (!mounted) return;

      context.read<DocumentProvider>().addDocument(result.document);

      setState(() {
        _compressionResult = result;
        _isProcessing = false;
      });

      _showResultModal(result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '').replaceFirst('FormatException: ', '');
          _isProcessing = false;
        });
      }
    }
  }

  void _showResultModal(CompressPdfExecutionResult res) {
    showModalBottomSheet(
      context: context,
      isDismissible: true,
      enableDrag: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _buildResultBottomSheet(ctx, res),
    );
  }

  Widget _buildResultBottomSheet(BuildContext ctx, CompressPdfExecutionResult res) {
    final bool isSuccess = res.isReduced;
    final String title = isSuccess ? 'Compression Successful!' : 'File Maximally Optimized';
    final Color headerColor = isSuccess ? AppColors.success : const Color(0xFFF59E0B);
    final IconData headerIcon = isSuccess ? Icons.check_circle_rounded : Icons.info_outline_rounded;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: headerColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(headerIcon, color: headerColor, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: headerColor,
                        ),
                      ),
                      Text(
                        res.summaryMessage,
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Statistics Matrix
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildMetricColumn('Original', FileUtils.formatBytes(res.originalSizeBytes)),
                      const Icon(Icons.arrow_forward_rounded, color: AppColors.textSecondary, size: 18),
                      _buildMetricColumn('Compressed', FileUtils.formatBytes(res.compressedSizeBytes)),
                      const Icon(Icons.arrow_forward_rounded, color: AppColors.textSecondary, size: 18),
                      _buildMetricColumn('Space Saved', '${res.reductionPercentage}%'),
                    ],
                  ),
                  if (res.spaceSavedBytes > 0) ...[
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Actual Space Saved:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        Text(
                          FileUtils.formatBytes(res.spaceSavedBytes),
                          style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.success, fontSize: 13),
                        ),
                      ],
                    ),
                  ],
                  if (res.targetSizeBytes != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Target Output Goal:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        Text(
                          '${FileUtils.formatBytes(res.targetSizeBytes!)} (${res.targetMet ? "Met ✓" : "Diff: +${FileUtils.formatBytes(res.compressedSizeBytes - res.targetSizeBytes!)}"})',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: res.targetMet ? AppColors.success : const Color(0xFFD97706),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Processing Duration:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      Text(
                        '${(res.duration.inMilliseconds / 1000).toStringAsFixed(2)}s (${res.detectedType.displayName})',
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Actions Grid
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.visibility_rounded, size: 18),
                    label: const Text('Open PDF'),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PdfPreviewScreen(document: res.document),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.text,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('Share PDF'),
                    onPressed: () {
                      SharePlus.instance.share(
                        ShareParams(
                          files: [XFile(res.outputFile.path, mimeType: 'application/pdf', name: res.document.fileName)],
                          subject: res.document.title,
                          text: 'Compressed via Vertex Docs Mobile (${res.reductionPercentage}% saved)',
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    icon: const Icon(Icons.edit_note_rounded, size: 18),
                    label: const Text('Rename File'),
                    onPressed: () => _promptRename(ctx, res),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Compress Another'),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _pickFile();
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _promptRename(BuildContext ctx, CompressPdfExecutionResult res) {
    final controller = TextEditingController(text: res.document.title);
    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Rename Compressed PDF'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'File Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dCtx).pop(), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                final vaultDir = await LocalPdfService.getLocalVaultDirectory();
                final newFile = File('${vaultDir.path}/$newName.pdf');
                await res.outputFile.rename(newFile.path);
                if (dCtx.mounted) {
                  Navigator.of(dCtx).pop();
                }
                if (ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Renamed to $newName.pdf')),
                  );
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricColumn(String label, String value) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.text),
        ),
      ],
    );
  }

  void _previewSelectedDocument() {
    if (_selectedFile == null) return;
    final tempDoc = DocumentModel(
      id: 'preview-${DateTime.now().millisecondsSinceEpoch}',
      title: _fileName ?? 'Document',
      fileName: _fileName ?? 'Document.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: _fileSize,
      storagePath: _selectedFile!.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(document: tempDoc),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: ToolAppBar(
        title: 'Smart PDF Compressor',
        subtitle: 'Adaptive compression, target sizing & stream tuning',
        actions: [
          if (_selectedFile != null)
            IconButton(
              icon: const Icon(Icons.preview_rounded),
              tooltip: 'Preview Selected Document',
              onPressed: _previewSelectedDocument,
            ),
        ],
      ),
      bottomNavigationBar: _selectedFile != null && (_validationInfo?.isValid ?? true)
          ? FixedBottomActionBar(
              label: 'Compress PDF',
              icon: Icons.compress_rounded,
              onPressed: !_isProcessing ? _executeCompression : null,
              isLoading: _isProcessing,
              summaryText: 'Preset: ${_preset.title} • Target: ${_targetSizeBytes != null ? FileUtils.formatBytes(_targetSizeBytes!) : "Auto"}',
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
                    title: 'Smart PDF Compressor',
                    subtitle: 'Intelligently compress PDF documents to exact target sizes while preserving readable vector text, forms, and layout fidelity.',
                    primaryButtonLabel: 'Select PDF Document',
                    onSelectPressed: _pickFile,
                  ),

                if (_selectedFile != null) ...[
                  // File Picker Header Card
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Document.pdf',
                    fileSize: _fileSize,
                    pageCount: _pageCount,
                    sourceLabel: _sourceLabel,
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 14),

                  // Validation / Content Insight Card
                  if (_validationInfo != null)
                    OperationInsightCard(
                      title: 'Document Analysis & Profile',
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
                        InsightMetricItem(
                          icon: Icons.category_rounded,
                          label: 'Detected Profile',
                          value: _validationInfo!.contentType.displayName.replaceAll(' Document', ''),
                        ),
                      ],
                    ),
                  const SizedBox(height: 18),

                  // Target Output Size Controller
                  _buildTargetSizeCard(),
                  const SizedBox(height: 18),

                  // Target Size Warning Banner
                  if (_isTargetAlreadyBelow) _buildTargetAlreadyBelowWarning(),

                  // Preset Selectors
                  const Text(
                    'Compression Level Preset',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
                  ),
                  const SizedBox(height: 10),
                  ...CompressionPreset.values.map((p) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildPresetTile(p),
                      )),
                  const SizedBox(height: 18),

                  // Expandable Advanced Optimization Controls
                  _buildAdvancedControlsSection(),
                  const SizedBox(height: 18),

                  // Inline Result Card if completed
                  if (_compressionResult != null) _buildInlineResultCard(),

                  // Error Message Banner
                  if (_errorMessage != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded, color: AppColors.error, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(color: AppColors.error, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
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

  Widget _buildTargetSizeCard() {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.tune_rounded, size: 20, color: AppColors.primary),
                    SizedBox(width: 8),
                    Text(
                      'Target Output Size',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text),
                    ),
                  ],
                ),
                if (_targetSizeController.text.isNotEmpty)
                  GestureDetector(
                    onTap: () => _targetSizeController.clear(),
                    child: const Text('Clear', style: TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Set an optional size threshold. The engine will adaptively configure image resolution and quality to meet it.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),

            // Input Row with Unit Switcher
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _targetSizeController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                    decoration: InputDecoration(
                      hintText: 'e.g. 500 or 2',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SegmentedButton<TargetSizeUnit>(
                  segments: const [
                    ButtonSegment(value: TargetSizeUnit.kb, label: Text('KB')),
                    ButtonSegment(value: TargetSizeUnit.mb, label: Text('MB')),
                  ],
                  selected: {_targetUnit},
                  onSelectionChanged: (newSet) {
                    setState(() {
                      _targetUnit = newSet.first;
                      _onTargetSizeChanged();
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Quick Option Chips
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _buildQuickChip('200 KB', 200, TargetSizeUnit.kb),
                _buildQuickChip('500 KB', 500, TargetSizeUnit.kb),
                _buildQuickChip('1 MB', 1, TargetSizeUnit.mb),
                _buildQuickChip('2 MB', 2, TargetSizeUnit.mb),
                _buildQuickChip('3 MB', 3, TargetSizeUnit.mb),
                _buildQuickChip('5 MB', 5, TargetSizeUnit.mb),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickChip(String label, double val, TargetSizeUnit unit) {
    final isSelected = _targetUnit == unit && _targetSizeController.text == (val == val.roundToDouble() ? val.toInt().toString() : val.toString());
    return ActionChip(
      label: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: isSelected ? Colors.white : AppColors.text)),
      backgroundColor: isSelected ? AppColors.primary : const Color(0xFFF1F5F9),
      side: BorderSide.none,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
      onPressed: () => _applyQuickOption(val, unit),
    );
  }

  Widget _buildTargetAlreadyBelowWarning() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFCD34D)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Document is Already Below Target Size',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF92400E)),
                ),
                const SizedBox(height: 4),
                Text(
                  'The current file size (${FileUtils.formatBytes(_fileSize)}) is already smaller than or equal to your requested target (${FileUtils.formatBytes(_targetSizeBytes!)}). Compression will optimize internal structures without altering visual fidelity.',
                  style: const TextStyle(fontSize: 12, color: Color(0xFFB45309)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPresetTile(CompressionPreset p) {
    final isSelected = _preset == p;
    return InkWell(
      onTap: () => _onPresetChanged(p),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.lightPurple : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? AppColors.primary : const Color(0xFFE2E8F0),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              color: isSelected ? AppColors.primary : AppColors.textSecondary,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        p.title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isSelected ? AppColors.primary : AppColors.text,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: isSelected ? AppColors.primary.withValues(alpha: 0.12) : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          p.tag,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isSelected ? AppColors.primary : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    p.description,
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

  Widget _buildAdvancedControlsSection() {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: _isAdvancedExpanded,
          onExpansionChanged: (expanded) => setState(() => _isAdvancedExpanded = expanded),
          leading: const Icon(Icons.settings_suggest_rounded, color: AppColors.primary),
          title: const Text(
            'Advanced Optimization Controls',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          subtitle: const Text(
            'Fine-tune DPI, image re-encoding, and preservation parameters',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Image Downsampling', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: const Text('Scale high-resolution photos proportionally to target DPI', style: TextStyle(fontSize: 11)),
                    value: _advanced.enableDownsampling,
                    onChanged: (v) => setState(() => _advanced = _advanced.copyWith(enableDownsampling: v)),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Target DPI Resolution:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      DropdownButton<int>(
                        value: _advanced.targetDpi,
                        items: const [
                          DropdownMenuItem(value: 72, child: Text('72 DPI (Web)')),
                          DropdownMenuItem(value: 96, child: Text('96 DPI (Screen)')),
                          DropdownMenuItem(value: 120, child: Text('120 DPI (Compact)')),
                          DropdownMenuItem(value: 150, child: Text('150 DPI (Balanced)')),
                          DropdownMenuItem(value: 200, child: Text('200 DPI (Crisp)')),
                          DropdownMenuItem(value: 300, child: Text('300 DPI (Print)')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _advanced = _advanced.copyWith(targetDpi: v));
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('JPEG Quality:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      Text('${_advanced.jpegQuality}%', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary)),
                    ],
                  ),
                  Slider(
                    value: _advanced.jpegQuality.toDouble(),
                    min: 30,
                    max: 95,
                    divisions: 13,
                    label: '${_advanced.jpegQuality}%',
                    onChanged: (v) => setState(() => _advanced = _advanced.copyWith(jpegQuality: v.round())),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Optimize Embedded Images', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: const Text('Scan and re-encode XObject raster streams', style: TextStyle(fontSize: 11)),
                    value: _advanced.optimizeImages,
                    onChanged: (v) => setState(() => _advanced = _advanced.copyWith(optimizeImages: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Strip Non-Essential Metadata', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: const Text('Remove author, keywords, and creation histories', style: TextStyle(fontSize: 11)),
                    value: _advanced.removeMetadata,
                    onChanged: (v) => setState(() => _advanced = _advanced.copyWith(removeMetadata: v)),
                  ),
                  const SizedBox(height: 10),
                  const Text('Preservation Guarantees', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.primary)),
                  const SizedBox(height: 4),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Preserve Selectable Text Layer', style: TextStyle(fontSize: 12)),
                    value: _advanced.preserveText,
                    onChanged: (v) => setState(() => _advanced = _advanced.copyWith(preserveText: v ?? true)),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Preserve Hyperlinks & Bookmarks', style: TextStyle(fontSize: 12)),
                    value: _advanced.preserveLinks && _advanced.preserveBookmarks,
                    onChanged: (v) => setState(() => _advanced = _advanced.copyWith(preserveLinks: v ?? true, preserveBookmarks: v ?? true)),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Preserve Annotations & Form Fields', style: TextStyle(fontSize: 12)),
                    value: _advanced.preserveAnnotations && _advanced.preserveForms,
                    onChanged: (v) => setState(() => _advanced = _advanced.copyWith(preserveAnnotations: v ?? true, preserveForms: v ?? true)),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Preserve Exact Page Dimensions', style: TextStyle(fontSize: 12)),
                    value: _advanced.preservePageDimensions,
                    onChanged: (v) => setState(() => _advanced = _advanced.copyWith(preservePageDimensions: v ?? true)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInlineResultCard() {
    final res = _compressionResult!;
    final bool isSuccess = res.isReduced;
    final Color color = isSuccess ? AppColors.success : const Color(0xFFF59E0B);

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(isSuccess ? Icons.check_circle_rounded : Icons.info_outline_rounded, color: color, size: 22),
              const SizedBox(width: 8),
              Text(
                isSuccess ? 'Compression Successful!' : 'File Maximally Optimized',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: color),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(res.summaryMessage, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildMetricColumn('Original', FileUtils.formatBytes(res.originalSizeBytes)),
              const Icon(Icons.arrow_forward_rounded, color: AppColors.textSecondary, size: 16),
              _buildMetricColumn('Compressed', FileUtils.formatBytes(res.compressedSizeBytes)),
              const Icon(Icons.arrow_forward_rounded, color: AppColors.textSecondary, size: 16),
              _buildMetricColumn('Saved', '${res.reductionPercentage}%'),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('View Full Results & Actions'),
              onPressed: () => _showResultModal(res),
            ),
          ),
        ],
      ),
    );
  }
}
