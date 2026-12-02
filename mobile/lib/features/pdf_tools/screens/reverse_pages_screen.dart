import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/page_layout_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/multi_document_result_sheet.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for reversing the sequence of PDF pages or duplex sheet pairs.
class ReversePagesScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const ReversePagesScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<ReversePagesScreen> createState() => _ReversePagesScreenState();
}

class _ReversePagesScreenState extends State<ReversePagesScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  bool _reverseInPairs = false;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  final TextEditingController _outputTitleController = TextEditingController(
    text: 'Reversed_Document',
  );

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
    _outputTitleController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
    });

    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      final count = doc.pages.count;
      doc.dispose();
      if (mounted) {
        setState(() {
          _pageCount = count;
          _outputTitleController.text =
              '${name.replaceAll('.pdf', '')}_reversed';
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Reverse',
      subtitle: 'Invert page sequence or swap duplex sheet pairs.',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.deviceStorage) {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (pickedFiles.isNotEmpty && pickedFiles.first.path != null) {
        _loadFile(
          File(pickedFiles.first.path!),
          pickedFiles.first.name,
          'Phone Storage',
        );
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

  Future<void> _executeReverse() async {
    if (_selectedFile == null || _isProcessing) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Inverting page sequence indices...';
    });

    try {
      final result = await ReversePageOrderEngine.reversePages(
        file: _selectedFile!,
        reverseInPairs: _reverseInPairs,
        outputTitle: _outputTitleController.text.trim(),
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
        title: 'Pages Reversed Successfully!',
        subtitle: !_reverseInPairs
            ? 'Inverted sequence from $_pageCount ... 1.'
            : 'Inverted duplex 2-page pairs across $_pageCount pages.',
        documents: [result.document],
        executionTelemetry:
            'Processed ${result.pageCount} pages (${FileUtils.formatBytes(result.sizeBytes)})',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Reversal failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Reverse Page Order',
        actions: [
          if (_selectedFile != null && !_isProcessing)
            TextButton(
              onPressed: () => setState(() => _selectedFile = null),
              child: const Text(
                'Reset',
                style: TextStyle(color: AppColors.error),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          if (_selectedFile == null)
            DocumentPickerHeroCard(
              icon: Icons.swap_vert_rounded,
              title: 'Invert PDF Page Sequence',
              subtitle:
                  'Reverse the entire sequence from back to front ($pageCount ... 1), or flip 2-page duplex pairs. Perfect for fixing inverted feeder scanner batches.',
              highlightPills: const [
                'Full Inversion (N...1)',
                'Duplex Pair Inversion',
                'Lossless Preservation',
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
                  _buildReversalModeCard(),
                  const SizedBox(height: 16),
                  _buildSequencePreviewCard(),
                  const SizedBox(height: 16),
                  _buildOutputTitleCard(),
                ],
              ),
            ),
          if (_selectedFile != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: 'Invert Page Order',
                icon: Icons.swap_calls_rounded,
                isLoading: _isProcessing,
                onPressed: _executeReverse,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Reordering Pages',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  int get pageCount => _pageCount;

  Widget _buildReversalModeCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedSchemeBg = isDark
        ? AppColors.darkSurfaceMuted
        : AppColors.primarySoft;
    final unselectedSchemeBg = isDark
        ? AppColors.darkSurfaceCard
        : AppColors.surfaceMuted;
    final selectedSchemeBorder = isDark
        ? AppColors.neonGreen
        : AppColors.primary;
    final selectedSchemeIcon = isDark ? AppColors.neonGreen : AppColors.primary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Reversal Scheme',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _reverseInPairs = false),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: !_reverseInPairs ? selectedSchemeBg : unselectedSchemeBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: !_reverseInPairs
                      ? selectedSchemeBorder
                      : AppColors.borderColor(context),
                  width: 1.5,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    !_reverseInPairs
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: !_reverseInPairs
                        ? selectedSchemeIcon
                        : AppColors.textSecondaryColor(context),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Entire Document (N ... 1)',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Flips all pages from last to first (e.g., Page 10 becomes Page 1).',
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
          ),
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _reverseInPairs = true),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _reverseInPairs ? selectedSchemeBg : unselectedSchemeBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _reverseInPairs
                      ? selectedSchemeBorder
                      : AppColors.borderColor(context),
                  width: 1.5,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _reverseInPairs
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: _reverseInPairs
                        ? selectedSchemeIcon
                        : AppColors.textSecondaryColor(context),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Duplex Sheet Pairs ([5, 6], [3, 4], [1, 2])',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Preserves sheet front-and-back pairs while reversing sheet stack order from ADF scans.',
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
          ),
        ],
      ),
    );
  }

  Widget _buildSequencePreviewCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final count = _pageCount > 0 ? _pageCount : 6;
    final originalSeq = List.generate(count, (i) => i + 1);
    List<int> targetSeq;

    if (!_reverseInPairs) {
      targetSeq = originalSeq.reversed.toList();
    } else {
      targetSeq = <int>[];
      final pairCount = (count / 2).ceil();
      for (int p = pairCount - 1; p >= 0; p--) {
        final first = p * 2 + 1;
        final second = first + 1;
        if (first <= count) targetSeq.add(first);
        if (second <= count) targetSeq.add(second);
      }
    }

    final displayOriginal = originalSeq.take(8).toList();
    final displayTarget = targetSeq.take(8).toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Page Order Transformation Preview',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Original Sequence:',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          const SizedBox(height: 6),
          _buildPillRow(displayOriginal, isOriginal: true),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.arrow_downward_rounded,
                size: 18,
                color: isDark ? AppColors.neonGreen : AppColors.primary,
              ),
              const SizedBox(width: 6),
              Text(
                'Reversed Output Sequence:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? AppColors.neonGreen : AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _buildPillRow(displayTarget, isOriginal: false),
        ],
      ),
    );
  }

  Widget _buildPillRow(List<int> pages, {required bool isOriginal}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: pages.map((p) {
          final isPillOriginal = isOriginal;
          return Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isPillOriginal
                  ? AppColors.surfaceMutedColor(context)
                  : (isDark
                        ? AppColors.darkSurfaceMuted
                        : AppColors.primarySoft),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isPillOriginal
                    ? AppColors.borderColor(context)
                    : (isDark ? AppColors.neonGreen : AppColors.primary),
              ),
            ),
            child: Text(
              'Page $p',
              style: TextStyle(
                fontSize: 12,
                fontWeight: isPillOriginal
                    ? FontWeight.normal
                    : FontWeight.bold,
                color: isPillOriginal
                    ? AppColors.textColor(context)
                    : (isDark ? AppColors.neonGreen : AppColors.primary),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildOutputTitleCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: isDark ? null : AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.edit_note_rounded,
                size: 18,
                color: isDark ? AppColors.neonGreen : AppColors.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'Output File Name',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _outputTitleController,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
            decoration: InputDecoration(
              suffixText: '.pdf',
              suffixStyle: TextStyle(
                color: isDark ? AppColors.neonGreen : AppColors.primary,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
              filled: true,
              fillColor: AppColors.surfaceMutedColor(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: isDark ? AppColors.neonGreen : AppColors.primary,
                  width: 1.8,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
