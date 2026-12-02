import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/file_utils.dart';
import '../../../core/widgets/universal_operation_success_screen.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/widgets/storage_limit_dialog.dart';
import '../../preview/screens/pdf_preview_screen.dart';
import '../models/compress_pdf_config.dart';
import '../services/compress_pdf_engine.dart';
import '../services/local_pdf_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Smart File Compressor screen providing real adaptive size reduction,
/// target size enforcement, presets, and advanced optimization controls.
class CompressPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const CompressPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<CompressPdfScreen> createState() => _CompressPdfScreenState();
}

class _CompressPdfScreenState extends State<CompressPdfScreen> {
  // Dedicated Official JM Vertex Green Palette for Smart Compressor
  static const Color _greenPrimary =
      AppColors.primary; // Vibrant Emerald (#00A844)
  static const Color _greenLight = Color(0xFF10B981); // Emerald 500
  static const Color _greenDark =
      AppColors.forestGreen; // Deep Forest Green (#003B20)
  static const Color _greenSoft =
      AppColors.primarySoft; // Soft Pastel Green (#E8F5EE)
  static const Color _greenBorder =
      AppColors.border; // Soft Green-Grey Border (#DCE8E0)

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

  bool _isValidating = false;
  bool _isProcessing = false;
  String _processingStep = 'Analyzing file structure...';
  double _processingProgress = 0.0;
  String? _errorMessage;
  CompressPdfExecutionResult? _compressionResult;

  bool get _isImageFile {
    if (_fileName == null) return false;
    return RegExp(
      r'\.(jpe?g|png|webp)$',
      caseSensitive: false,
    ).hasMatch(_fileName!);
  }

  String get _fileTypeLabel {
    if (_fileName == null) return 'Document';
    final lower = _fileName!.toLowerCase();
    if (lower.endsWith('.pdf')) return 'PDF Document';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'JPEG Image';
    if (lower.endsWith('.png')) return 'PNG Image';
    if (lower.endsWith('.webp')) return 'WEBP Image';
    return 'Document';
  }

  @override
  void initState() {
    super.initState();
    _advanced = AdvancedCompressionSettings.fromPreset(_preset);
    _targetSizeController.addListener(_onTargetSizeChanged);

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

  void _onUnitChanged(TargetSizeUnit newUnit) {
    if (_targetUnit == newUnit) return;
    final currentText = _targetSizeController.text.trim();
    if (currentText.isNotEmpty) {
      final val = double.tryParse(currentText);
      if (val != null && val > 0) {
        if (_targetUnit == TargetSizeUnit.kb && newUnit == TargetSizeUnit.mb) {
          final mbVal = val / 1024.0;
          _targetSizeController.text = mbVal >= 1.0
              ? mbVal.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')
              : mbVal.toStringAsFixed(3).replaceAll(RegExp(r'\.?0+$'), '');
        } else if (_targetUnit == TargetSizeUnit.mb &&
            newUnit == TargetSizeUnit.kb) {
          final kbVal = (val * 1024.0).round();
          _targetSizeController.text = kbVal.toString();
        }
      }
    }
    setState(() {
      _targetUnit = newUnit;
      _onTargetSizeChanged();
    });
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _compressionResult = null;
      _isValidating = true;
    });

    final val = await CompressPdfEngine.validateFile(file);

    if (!mounted) return;
    setState(() {
      _isValidating = false;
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
      title: 'Select File to Compress',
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
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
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
      final docProvider = context.read<DocumentProvider>();
      final estimatedBytes = LocalStorageService.estimateOutputSizeBytes(
        _selectedFile!,
        expansionFactor: 0.8,
      );
      if (!docProvider.hasLocalVaultSpaceFor(estimatedBytes)) {
        final proceed = await StorageLimitDialog.show(
          context,
          currentUsageBytes: docProvider.actualVaultUsageBytes,
          requiredBytes: estimatedBytes,
          quotaBytes: docProvider.localVaultQuotaBytes,
        );
        if (!proceed) {
          setState(() => _isProcessing = false);
          return;
        }
      }

      final config = CompressPdfConfig(
        preset: _preset,
        targetSizeBytes: _targetSizeBytes,
        advanced: _advanced,
      );

      final result = await CompressPdfEngine.executeSmartCompression(
        file: _selectedFile!,
        config: config,
        outputTitle:
            '${_fileName?.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '')}_compressed',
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
          _errorMessage = e
              .toString()
              .replaceFirst('Exception: ', '')
              .replaceFirst('FormatException: ', '');
          _isProcessing = false;
        });
      }
    }
  }

  void _showResultModal(CompressPdfExecutionResult res) {
    UniversalOperationSuccessScreen.show(
      context,
      document: res.document,
      operationName: 'Compress PDF',
      successTitle: res.isReduced
          ? 'Compression Successful!'
          : 'File Maximally Optimized',
      successDescription: res.summaryMessage,
      originalFileName: _selectedFile?.path.split(RegExp(r'[\\/]')).last,
      originalFileSizeBytes: res.originalSizeBytes,
      pageCount: res.pageCount,
      customMetrics: {
        'Optimized Ratio': '${res.reductionPercentage.toStringAsFixed(1)}%',
        if (res.imagesOptimizedCount > 0)
          'Images Compressed': '${res.imagesOptimizedCount}',
        'Processing Time': '${res.duration.inMilliseconds} ms',
      },
    );
  }

  // ignore: unused_element
  Widget _buildResultBottomSheet(
    BuildContext ctx,
    CompressPdfExecutionResult res,
  ) {
    final bool isSuccess = res.isReduced;
    final String title = isSuccess
        ? 'Compression Successful!'
        : 'File Maximally Optimized';
    final Color headerColor = isSuccess
        ? AppColors.success
        : const Color(0xFFF59E0B);
    final IconData headerIcon = isSuccess
        ? Icons.check_circle_rounded
        : Icons.info_outline_rounded;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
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
                      const SizedBox(height: 2),
                      Text(
                        res.summaryMessage,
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
            const SizedBox(height: 20),

            // Statistics Matrix
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildMetricColumn(
                        'Original',
                        FileUtils.formatBytes(res.originalSizeBytes),
                      ),
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: AppColors.textSecondaryColor(context),
                        size: 18,
                      ),
                      _buildMetricColumn(
                        'Compressed',
                        FileUtils.formatBytes(res.compressedSizeBytes),
                      ),
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: AppColors.textSecondaryColor(context),
                        size: 18,
                      ),
                      _buildMetricColumn(
                        'Space Saved',
                        '${res.reductionPercentage}%',
                      ),
                    ],
                  ),
                  if (res.spaceSavedBytes > 0) ...[
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Actual Space Saved:',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                        Text(
                          FileUtils.formatBytes(res.spaceSavedBytes),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.success,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (res.targetSizeBytes != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Target Output Goal:',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                        Text(
                          '${FileUtils.formatBytes(res.targetSizeBytes!)} (${res.targetMet ? "Met ✓" : "Diff: +${FileUtils.formatBytes(res.compressedSizeBytes - res.targetSizeBytes!)}"})',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: res.targetMet
                                ? AppColors.success
                                : const Color(0xFFD97706),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    if (res.targetExplanation != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        res.targetExplanation!,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Preset Used:',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                      Text(
                        res.preset.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: _greenPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Output File Name:',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          res.outputFileName,
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Duration & Profile:',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                      Text(
                        '${(res.duration.inMilliseconds / 1000).toStringAsFixed(2)}s • ${res.detectedType.displayName}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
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
                      backgroundColor: _greenPrimary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.visibility_rounded, size: 18),
                    label: const Text('Open in JM Doxs'),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              PdfPreviewScreen(document: res.document),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _greenPrimary,
                      side: const BorderSide(color: _greenPrimary),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Open with App'),
                    onPressed: () async {
                      try {
                        await OpenFilex.open(res.outputFile.path);
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Could not open external app: $e'),
                            ),
                          );
                        }
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textColor(context),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('Share File'),
                    onPressed: () {
                      SharePlus.instance.share(
                        ShareParams(
                          files: [
                            XFile(
                              res.outputFile.path,
                              name: res.document.fileName,
                            ),
                          ],
                          subject: res.document.title,
                          text:
                              'Compressed via JM Doxs (${res.reductionPercentage}% saved)',
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textColor(context),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.edit_note_rounded, size: 18),
                    label: const Text('Rename File'),
                    onPressed: () => _promptRename(ctx, res),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              icon: const Icon(
                Icons.refresh_rounded,
                size: 18,
                color: _greenPrimary,
              ),
              label: const Text(
                'Compress Another File',
                style: TextStyle(
                  color: _greenPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                _pickFile();
              },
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
        title: const Text('Rename Compressed File'),
        content: TextField(
          style: TextStyle(color: AppColors.textColor(context)),
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'File Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _greenPrimary,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                final vaultDir = await LocalPdfService.getLocalVaultDirectory();
                final ext = res.outputFile.path.split('.').last;
                final newFile = File('${vaultDir.path}/$newName.$ext');
                await res.outputFile.rename(newFile.path);
                if (dCtx.mounted) {
                  Navigator.of(dCtx).pop();
                }
                if (ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Renamed to $newName.$ext')),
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
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: AppColors.textColor(context),
          ),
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
      mimeType: _isImageFile ? 'image/jpeg' : 'application/pdf',
      fileSizeBytes: _fileSize,
      storagePath: _selectedFile!.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PdfPreviewScreen(document: tempDoc)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Smart File Compressor',
        subtitle: 'Intelligent size reduction, target sizing & stream tuning',
        actions: [
          if (_selectedFile != null)
            IconButton(
              icon: const Icon(Icons.preview_rounded, color: Colors.white),
              tooltip: 'Preview Selected File',
              onPressed: _previewSelectedDocument,
            ),
        ],
      ),
      bottomNavigationBar:
          _selectedFile != null && (_validationInfo?.isValid ?? true)
          ? FixedBottomActionBar(
              label: 'Compress Now',
              icon: Icons.compress_rounded,
              buttonColor: _greenPrimary,
              onPressed: (!_isProcessing && !_isValidating)
                  ? _executeCompression
                  : null,
              isLoading: _isProcessing,
              summaryText:
                  'Preset: ${_preset.title} • Target: ${_targetSizeBytes != null ? FileUtils.formatBytes(_targetSizeBytes!) : "Auto (Optimal)"}',
            )
          : null,
      body: Stack(
        children: [
          SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              _selectedFile != null ? 140 : 32,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selectedFile == null)
                  DocumentPickerHeroCard(
                    icon: Icons.compress_rounded,
                    title: 'Smart File Compressor',
                    subtitle: 'Intelligently compress PDFs and images to exact target sizes while preserving readable vector text, forms, and layout fidelity.',
                    primaryButtonLabel: 'Select Document or Image',
                    onSelectPressed: _pickFile,
                  ),

                if (_selectedFile != null) ...[
                  // A. Selected File Information Card
                  _buildSelectedFileInfoCard(),
                  const SizedBox(height: 14),

                  // Document / File Characteristics Insight Card
                  if (_validationInfo != null)
                    OperationInsightCard(
                      title: 'File Analysis & Profile',
                      metrics: [
                        InsightMetricItem(
                          icon: _isImageFile
                              ? Icons.photo_size_select_actual_rounded
                              : Icons.pages_rounded,
                          label: _isImageFile ? 'Media Type' : 'Total Pages',
                          value: _isImageFile ? '1 Image' : '$_pageCount',
                        ),
                        InsightMetricItem(
                          icon: Icons.data_usage_rounded,
                          label: 'Current File Size',
                          value: FileUtils.formatBytes(_fileSize),
                        ),
                        InsightMetricItem(
                          icon: Icons.category_rounded,
                          label: 'Detected File Type',
                          value: _validationInfo!.contentType.displayName
                              .replaceAll(' Document', ''),
                        ),
                      ],
                    ),
                  const SizedBox(height: 18),

                  // C & D. Target Output Size & Quick Size Options Card
                  _buildTargetSizeCard(),
                  const SizedBox(height: 14),

                  // Target Size Warning / Information Banner
                  if (_isTargetAlreadyBelow) _buildTargetAlreadyBelowWarning(),

                  // B. Compression Level Presets Card
                  _buildPresetsSection(),
                  const SizedBox(height: 18),

                  // E. Expandable Advanced Optimization Controls
                  _buildAdvancedControlsSection(),
                  const SizedBox(height: 18),

                  // Inline Result Summary if completed
                  if (_compressionResult != null) _buildInlineResultCard(),

                  // Error Message Banner
                  if (_errorMessage != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: AppColors.error,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(
                                color: AppColors.error,
                                fontSize: 13,
                              ),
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
              title: 'Compressing File',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  /// A. Selected File Information Card
  Widget _buildSelectedFileInfoCard() {
    String statusText;
    Color statusColor;
    IconData statusIcon;

    if (_errorMessage != null) {
      statusText = 'Validation Error';
      statusColor = AppColors.error;
      statusIcon = Icons.error_outline_rounded;
    } else if (_isValidating) {
      statusText = 'Validating file...';
      statusColor = _greenPrimary;
      statusIcon = Icons.hourglass_top_rounded;
    } else if (_compressionResult != null) {
      statusText = _compressionResult!.isReduced
          ? 'Optimized (${_compressionResult!.reductionPercentage}% saved)'
          : 'Maximally Optimized';
      statusColor = AppColors.success;
      statusIcon = Icons.check_circle_rounded;
    } else {
      statusText = 'Ready to Compress';
      statusColor = _greenPrimary;
      statusIcon = Icons.verified_rounded;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _greenBorder),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Distinctive File Icon Badge with Green Gradient Accent
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [_greenLight, _greenDark],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _isImageFile
                      ? Icons.image_rounded
                      : Icons.picture_as_pdf_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),

              // File Details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _fileName ?? 'Selected File',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    // Responsive Badges in Wrap layout - prevents horizontal clipping
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _greenSoft,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _fileTypeLabel,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: _greenPrimary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.secondaryCardColor(context),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _sourceLabel,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      !_isImageFile && _pageCount > 0
                          ? '${FileUtils.formatBytes(_fileSize)} • $_pageCount ${_pageCount == 1 ? "page" : "pages"}'
                          : FileUtils.formatBytes(_fileSize),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),

              // Change / Replace File Action
              IconButton(
                icon: const Icon(
                  Icons.swap_horiz_rounded,
                  color: _greenPrimary,
                ),
                tooltip: 'Change Selected File',
                onPressed: _pickFile,
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, size: 16, color: statusColor),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _pickFile,
                borderRadius: BorderRadius.circular(6),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Replace',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _greenPrimary,
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: _greenPrimary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// B. Compression Level Presets Card
  Widget _buildPresetsSection() {
    return Card(
      elevation: 0,
      color: AppColors.surfaceCardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.speed_rounded,
                  size: 20,
                  color: AppColors.primaryColor(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Compression Level Presets',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Select an optimization tier. Presets configure downsampling, DPI, and stream compaction.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            const SizedBox(height: 14),

            // Three Presets
            ...CompressionPreset.values.map(
              (p) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _buildPresetTile(p),
              ),
            ),

            // High Preset Notice / Quality Warning
            if (_preset == CompressionPreset.high)
              Container(
                margin: const EdgeInsets.only(top: 4, bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFCD34D)),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFD97706),
                      size: 18,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'High compression applies aggressive downsampling (96 DPI) and 52% quality. Photo sharpness may decrease.',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF92400E),
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Educational Reality Check Note
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: AppColors.textSecondaryColor(context),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Actual reduction percentage depends on file contents (images vs. text). Files already compressed cannot be reduced further.',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondaryColor(context),
                        height: 1.3,
                      ),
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

  Widget _buildPresetTile(CompressionPreset p) {
    final isSelected = _preset == p;
    return InkWell(
      onTap: () => _onPresetChanged(p),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primaryColor(context).withValues(alpha: 0.14)
              : AppColors.elevatedSurfaceColor(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected
                ? AppColors.primaryColor(context)
                : AppColors.borderColor(context),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: _greenPrimary.withValues(alpha: 0.12),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                isSelected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: isSelected
                    ? _greenPrimary
                    : AppColors.textSecondaryColor(context),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          p.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: isSelected
                                ? _greenPrimary
                                : AppColors.textColor(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? _greenPrimary.withValues(alpha: 0.14)
                              : AppColors.secondaryCardColor(context),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          p.tag,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isSelected
                                ? _greenPrimary
                                : AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    p.description,
                    style: TextStyle(
                      fontSize: 12,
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

  /// C & D. Target Output Size Card with KB/MB Conversion and Quick Buttons
  Widget _buildTargetSizeCard() {
    return Card(
      elevation: 0,
      color: AppColors.surfaceCardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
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
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.tune_rounded, size: 20, color: _greenPrimary),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Target Output Size',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textColor(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_targetSizeController.text.isNotEmpty)
                  GestureDetector(
                    onTap: () => _targetSizeController.clear(),
                    child: const Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: Text(
                        'Clear',
                        style: TextStyle(
                          fontSize: 12,
                          color: _greenPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Set an optional size threshold. The engine will adaptively adjust downsampling and quality to meet it.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            const SizedBox(height: 14),

            // Responsive Input Row: Side-by-side or stacked on narrow screens
            LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 270;

                final textField = TextField(
                  style: TextStyle(color: AppColors.textColor(context)),
                  controller: _targetSizeController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                  ],
                  decoration: InputDecoration(
                    hintText: _targetUnit == TargetSizeUnit.kb
                        ? 'e.g. 500'
                        : 'e.g. 1.5',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(
                        color: _greenPrimary,
                        width: 2,
                      ),
                    ),
                  ),
                );

                final unitSelector = SizedBox(
                  height: 44,
                  child: SegmentedButton<TargetSizeUnit>(
                    style: ButtonStyle(
                      backgroundColor: WidgetStateProperty.resolveWith<Color>((
                        states,
                      ) {
                        if (states.contains(WidgetState.selected)) {
                          return AppColors.isDarkMode(context)
                              ? AppColors.darkSecondaryCard
                              : _greenSoft;
                        }
                        return AppColors.surfaceCardColor(context);
                      }),
                      foregroundColor: WidgetStateProperty.resolveWith<Color>((
                        states,
                      ) {
                        if (states.contains(WidgetState.selected)) {
                          return AppColors.primaryColor(context);
                        }
                        return AppColors.textColor(context);
                      }),
                      side: WidgetStatePropertyAll(
                        BorderSide(color: AppColors.borderColor(context)),
                      ),
                    ),
                    segments: const [
                      ButtonSegment(
                        value: TargetSizeUnit.kb,
                        label: Text(
                          'KB',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      ButtonSegment(
                        value: TargetSizeUnit.mb,
                        label: Text(
                          'MB',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                    selected: {_targetUnit},
                    onSelectionChanged: (newSet) =>
                        _onUnitChanged(newSet.first),
                  ),
                );

                if (isNarrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      textField,
                      const SizedBox(height: 10),
                      unitSelector,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: textField),
                    const SizedBox(width: 10),
                    unitSelector,
                  ],
                );
              },
            ),
            const SizedBox(height: 12),

            // Quick Size Options in a responsive 3-column grid
            LayoutBuilder(
              builder: (context, constraints) {
                final double totalWidth = constraints.maxWidth;
                final int columns = totalWidth < 240 ? 2 : 3;
                const double spacing = 8.0;
                final double itemWidth =
                    (totalWidth - (columns - 1) * spacing) / columns;

                final quickPresets = [
                  (label: '200 KB', val: 200.0, unit: TargetSizeUnit.kb),
                  (label: '500 KB', val: 500.0, unit: TargetSizeUnit.kb),
                  (label: '1 MB', val: 1.0, unit: TargetSizeUnit.mb),
                  (label: '2 MB', val: 2.0, unit: TargetSizeUnit.mb),
                  (label: '3 MB', val: 3.0, unit: TargetSizeUnit.mb),
                  (label: '5 MB', val: 5.0, unit: TargetSizeUnit.mb),
                ];

                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: quickPresets.map((item) {
                    return SizedBox(
                      width: itemWidth,
                      child: _buildQuickChip(item.label, item.val, item.unit),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickChip(String label, double val, TargetSizeUnit unit) {
    final textVal = val == val.roundToDouble()
        ? val.toInt().toString()
        : val.toString();
    final isSelected =
        _targetUnit == unit && _targetSizeController.text.trim() == textVal;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _applyQuickOption(val, unit),
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected
                ? _greenPrimary
                : AppColors.secondaryCardColor(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? _greenPrimary
                  : AppColors.borderColor(context),
              width: isSelected ? 1.5 : 1.0,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: _greenPrimary.withValues(alpha: 0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: isSelected ? Colors.white : AppColors.textColor(context),
            ),
          ),
        ),
      ),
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
          const Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFFD97706),
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Current File Already Meets Target Size',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'The current file size (${FileUtils.formatBytes(_fileSize)}) is already smaller than or equal to your requested target (${FileUtils.formatBytes(_targetSizeBytes!)}). Compression will optimize internal structures without altering visual fidelity.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFB45309),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// E. Expandable Advanced Optimization Controls
  Widget _buildAdvancedControlsSection() {
    final bool isLossless = _advanced.losslessOptimization;

    return Card(
      elevation: 0,
      color: AppColors.surfaceCardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: _isAdvancedExpanded,
          onExpansionChanged: (expanded) =>
              setState(() => _isAdvancedExpanded = expanded),
          leading: const Icon(
            Icons.settings_suggest_rounded,
            color: _greenPrimary,
          ),
          title: const Text(
            'Advanced Optimization Controls',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          subtitle: Text(
            'Fine-tune DPI, image re-encoding, and preservation parameters',
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(),

                  // Lossless Optimization Option
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: _greenPrimary,
                    activeTrackColor: _greenPrimary.withValues(alpha: 0.5),
                    title: const Text(
                      'Lossless Optimization Only',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Only minifies syntax streams without altering original image pixels',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: isLossless,
                    onChanged: (v) => setState(
                      () => _advanced = _advanced.copyWith(
                        losslessOptimization: v,
                      ),
                    ),
                  ),

                  if (isLossless)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _greenSoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 14,
                            color: _greenPrimary,
                          ),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Lossy image downsampling and quality reduction are bypassed in lossless mode.',
                              style: TextStyle(
                                fontSize: 11,
                                color: _greenPrimary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Image Downsampling Toggle
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: _greenPrimary,
                    activeTrackColor: _greenPrimary.withValues(alpha: 0.5),
                    title: const Text(
                      'Image Downsampling',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Scale high-resolution photos proportionally to target DPI',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: !isLossless && _advanced.enableDownsampling,
                    onChanged: isLossless
                        ? null
                        : (v) => setState(
                            () => _advanced = _advanced.copyWith(
                              enableDownsampling: v,
                            ),
                          ),
                  ),
                  const SizedBox(height: 6),

                  // Target DPI Dropdown
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isNarrow = constraints.maxWidth < 360;
                      if (isNarrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Target DPI Resolution:',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            DropdownButton<int>(
                              isExpanded: true,
                              value: _advanced.targetDpi,
                              items: const [
                                DropdownMenuItem(
                                  value: 72,
                                  child: Text('72 DPI (Web)'),
                                ),
                                DropdownMenuItem(
                                  value: 96,
                                  child: Text('96 DPI (Screen)'),
                                ),
                                DropdownMenuItem(
                                  value: 120,
                                  child: Text('120 DPI (Compact)'),
                                ),
                                DropdownMenuItem(
                                  value: 150,
                                  child: Text('150 DPI (Balanced)'),
                                ),
                                DropdownMenuItem(
                                  value: 200,
                                  child: Text('200 DPI (Crisp)'),
                                ),
                                DropdownMenuItem(
                                  value: 300,
                                  child: Text('300 DPI (Print)'),
                                ),
                              ],
                              onChanged: isLossless
                                  ? null
                                  : (v) {
                                      if (v != null)
                                        setState(
                                          () => _advanced = _advanced.copyWith(
                                            targetDpi: v,
                                          ),
                                        );
                                    },
                            ),
                          ],
                        );
                      }
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Target DPI Resolution:',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DropdownButton<int>(
                            value: _advanced.targetDpi,
                            items: const [
                              DropdownMenuItem(
                                value: 72,
                                child: Text('72 DPI (Web)'),
                              ),
                              DropdownMenuItem(
                                value: 96,
                                child: Text('96 DPI (Screen)'),
                              ),
                              DropdownMenuItem(
                                value: 120,
                                child: Text('120 DPI (Compact)'),
                              ),
                              DropdownMenuItem(
                                value: 150,
                                child: Text('150 DPI (Balanced)'),
                              ),
                              DropdownMenuItem(
                                value: 200,
                                child: Text('200 DPI (Crisp)'),
                              ),
                              DropdownMenuItem(
                                value: 300,
                                child: Text('300 DPI (Print)'),
                              ),
                            ],
                            onChanged: isLossless
                                ? null
                                : (v) {
                                    if (v != null)
                                      setState(
                                        () => _advanced = _advanced.copyWith(
                                          targetDpi: v,
                                        ),
                                      );
                                  },
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 8),

                  // JPEG Quality Slider
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'JPEG Quality Factor:',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${_advanced.jpegQuality}%',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _greenPrimary,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _advanced.jpegQuality.toDouble(),
                    min: 30,
                    max: 95,
                    divisions: 13,
                    activeColor: _greenPrimary,
                    label: '${_advanced.jpegQuality}%',
                    onChanged: isLossless
                        ? null
                        : (v) => setState(
                            () => _advanced = _advanced.copyWith(
                              jpegQuality: v.round(),
                            ),
                          ),
                  ),

                  // Grayscale Conversion Toggle
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: _greenPrimary,
                    activeTrackColor: _greenPrimary.withValues(alpha: 0.5),
                    title: const Text(
                      'Grayscale Conversion',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Convert color images to 8-bit DeviceGray for up to 70% extra savings',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: !isLossless && _advanced.convertToGrayscale,
                    onChanged: isLossless
                        ? null
                        : (v) => setState(
                            () => _advanced = _advanced.copyWith(
                              convertToGrayscale: v,
                            ),
                          ),
                  ),

                  // Strip Metadata Toggle
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: _greenPrimary,
                    activeTrackColor: _greenPrimary.withValues(alpha: 0.5),
                    title: const Text(
                      'Strip Non-Essential Metadata',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Remove author, keywords, producer, and private creator histories',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: _advanced.removeMetadata,
                    onChanged: (v) => setState(
                      () => _advanced = _advanced.copyWith(removeMetadata: v),
                    ),
                  ),

                  // Resource Compaction Toggle
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: _greenPrimary,
                    activeTrackColor: _greenPrimary.withValues(alpha: 0.5),
                    title: const Text(
                      'Resource & Object Stream Compaction',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Prune unused PDF objects and reconstruct binary xref stream',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: _advanced.removeUnusedResources,
                    onChanged: (v) => setState(
                      () => _advanced = _advanced.copyWith(
                        removeUnusedResources: v,
                      ),
                    ),
                  ),

                  // PDF Preservation Guarantees (shown for PDFs)
                  if (!_isImageFile) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Preservation Guarantees',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: _greenPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      fillColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.selected)
                            ? _greenPrimary
                            : null,
                      ),
                      title: const Text(
                        'Preserve Selectable Text Layer',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _advanced.preserveText,
                      onChanged: (v) => setState(
                        () => _advanced = _advanced.copyWith(
                          preserveText: v ?? true,
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      fillColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.selected)
                            ? _greenPrimary
                            : null,
                      ),
                      title: const Text(
                        'Preserve Hyperlinks & Bookmarks',
                        style: TextStyle(fontSize: 12),
                      ),
                      value:
                          _advanced.preserveLinks &&
                          _advanced.preserveBookmarks,
                      onChanged: (v) => setState(
                        () => _advanced = _advanced.copyWith(
                          preserveLinks: v ?? true,
                          preserveBookmarks: v ?? true,
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      fillColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.selected)
                            ? _greenPrimary
                            : null,
                      ),
                      title: const Text(
                        'Preserve Annotations & Form Fields',
                        style: TextStyle(fontSize: 12),
                      ),
                      value:
                          _advanced.preserveAnnotations &&
                          _advanced.preserveForms,
                      onChanged: (v) => setState(
                        () => _advanced = _advanced.copyWith(
                          preserveAnnotations: v ?? true,
                          preserveForms: v ?? true,
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      fillColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.selected)
                            ? _greenPrimary
                            : null,
                      ),
                      title: const Text(
                        'Preserve Exact Page Dimensions',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _advanced.preservePageDimensions,
                      onChanged: (v) => setState(
                        () => _advanced = _advanced.copyWith(
                          preservePageDimensions: v ?? true,
                        ),
                      ),
                    ),
                  ],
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
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isSuccess
                    ? Icons.check_circle_rounded
                    : Icons.info_outline_rounded,
                color: color,
                size: 22,
              ),
              const SizedBox(width: 8),
              Text(
                isSuccess
                    ? 'Compression Successful!'
                    : 'File Maximally Optimized',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            res.summaryMessage,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildMetricColumn(
                'Original',
                FileUtils.formatBytes(res.originalSizeBytes),
              ),
              Icon(
                Icons.arrow_forward_rounded,
                color: AppColors.textSecondaryColor(context),
                size: 16,
              ),
              _buildMetricColumn(
                'Compressed',
                FileUtils.formatBytes(res.compressedSizeBytes),
              ),
              Icon(
                Icons.arrow_forward_rounded,
                color: AppColors.textSecondaryColor(context),
                size: 16,
              ),
              _buildMetricColumn('Saved', '${res.reductionPercentage}%'),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: _greenPrimary,
                side: const BorderSide(color: _greenPrimary),
              ),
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
