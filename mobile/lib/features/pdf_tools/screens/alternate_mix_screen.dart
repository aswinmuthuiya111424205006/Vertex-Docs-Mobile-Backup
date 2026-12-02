import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/advanced_split_mix_engine.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/multi_document_result_sheet.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for alternating and interleaving two PDF documents.
/// Perfect for double-sided scans (fronts in Doc A, backs in Doc B).
class AlternateMixScreen extends StatefulWidget {
  final File? initialFileA;
  final String? initialFileNameA;

  const AlternateMixScreen({
    super.key,
    this.initialFileA,
    this.initialFileNameA,
  });

  @override
  State<AlternateMixScreen> createState() => _AlternateMixScreenState();
}

class _AlternateMixScreenState extends State<AlternateMixScreen> {
  File? _fileA;
  String? _nameA;
  int _sizeA = 0;
  int _pagesA = 0;

  File? _fileB;
  String? _nameB;
  int _sizeB = 0;
  int _pagesB = 0;

  bool _reverseA = false;
  bool _reverseB = true; // Commonly true for scanners where backs are inverted
  bool _oddEven = false;
  UnmatchedPageBehavior _unmatched = UnmatchedPageBehavior.append;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';
  final TextEditingController _outputTitleController = TextEditingController(
    text: 'Interleaved_Document',
  );

  @override
  void initState() {
    super.initState();
    if (widget.initialFileA != null) {
      _loadDocA(
        widget.initialFileA!,
        widget.initialFileNameA ?? 'Document_A.pdf',
      );
    }
  }

  @override
  void dispose() {
    _outputTitleController.dispose();
    super.dispose();
  }

  void _loadDocA(File file, String name) {
    int pCount = 0;
    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      pCount = doc.pages.count;
      doc.dispose();
    } catch (_) {}

    setState(() {
      _fileA = file;
      _nameA = name;
      _sizeA = file.lengthSync();
      _pagesA = pCount;
    });
  }

  void _loadDocB(File file, String name) {
    int pCount = 0;
    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      pCount = doc.pages.count;
      doc.dispose();
    } catch (_) {}

    setState(() {
      _fileB = file;
      _nameB = name;
      _sizeB = file.lengthSync();
      _pagesB = pCount;
    });
  }

  Future<void> _pickFile(bool isDocA) async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: isDocA
          ? 'Select Document A (Fronts)'
          : 'Select Document B (Backs)',
      subtitle: isDocA
          ? 'First alternating document sequence.'
          : 'Second document to interleave between Document A pages.',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.deviceStorage) {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (pickedFiles.isNotEmpty && pickedFiles.first.path != null) {
        final f = File(pickedFiles.first.path!);
        final name = pickedFiles.first.name;
        if (isDocA) {
          _loadDocA(f, name);
        } else {
          _loadDocB(f, name);
        }
      }
    } else {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final f = File(docs.first.storagePath!);
        if (f.existsSync()) {
          if (isDocA) {
            _loadDocA(f, docs.first.fileName);
          } else {
            _loadDocB(f, docs.first.fileName);
          }
        }
      }
    }
  }

  Future<void> _executeAlternateMix() async {
    if (_fileA == null || _fileB == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Preparing documents...';
    });

    try {
      final result = await AlternateMixEngine.alternateAndMix(
        fileA: _fileA!,
        fileB: _fileB!,
        outputTitle: _outputTitleController.text.trim().isNotEmpty
            ? _outputTitleController.text.trim()
            : 'Interleaved_Document',
        reverseA: _reverseA,
        reverseB: _reverseB,
        oddEven: _oddEven,
        unmatched: _unmatched,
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
        title: 'Interleave & Mix Complete!',
        subtitle:
            '1 unified interleaved document with ${result.pageCount} pages saved.',
        documents: [result.document],
        executionTelemetry:
            'Generated in Local Vault (${FileUtils.formatBytes(result.sizeBytes)})',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Interleave failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasBoth = _fileA != null && _fileB != null;
    final sequence = hasBoth
        ? AlternateMixEngine.previewSequence(
            countA: _pagesA,
            countB: _pagesB,
            reverseA: _reverseA,
            reverseB: _reverseB,
            oddEven: _oddEven,
            unmatched: _unmatched,
          )
        : <String>[];

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Alternate & Mix PDF',
        actions: [
          if (hasBoth && !_isProcessing)
            TextButton(
              onPressed: () {
                setState(() {
                  _fileA = null;
                  _fileB = null;
                  _pagesA = 0;
                  _pagesB = 0;
                });
              },
              child: const Text(
                'Reset',
                style: TextStyle(color: AppColors.error),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildIntroBanner(),
                const SizedBox(height: 16),
                _buildDocumentCard(
                  label: 'Document A (Odd / Front Pages)',
                  file: _fileA,
                  fileName: _nameA,
                  pageCount: _pagesA,
                  fileSize: _sizeA,
                  badgeColor: AppColors.primary,
                  onPick: () => _pickFile(true),
                ),
                const SizedBox(height: 12),
                _buildDocumentCard(
                  label: 'Document B (Even / Back Pages)',
                  file: _fileB,
                  fileName: _nameB,
                  pageCount: _pagesB,
                  fileSize: _sizeB,
                  badgeColor: AppColors.deepPurple,
                  onPick: () => _pickFile(false),
                ),
                if (hasBoth) ...[
                  const SizedBox(height: 20),
                  _buildOptionsSection(),
                  const SizedBox(height: 20),
                  _buildSequencePreview(sequence),
                  const SizedBox(height: 20),
                  _buildOutputTitleField(),
                ],
              ],
            ),
          ),
          if (hasBoth)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: 'Alternate & Interleave (${sequence.length} Pages)',
                icon: Icons.shuffle_rounded,
                isLoading: _isProcessing,
                onPressed: _executeAlternateMix,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Interleaving Documents',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildIntroBanner() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
      ),
      child: const Row(
        children: [
          Icon(Icons.info_outline_rounded, color: AppColors.primary, size: 24),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Interleave two PDFs page-by-page (A1, B1, A2, B2). Ideal for combining single-sided scans into double-sided output.',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.primary,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentCard({
    required String label,
    required File? file,
    required String? fileName,
    required int pageCount,
    required int fileSize,
    required Color badgeColor,
    required VoidCallback onPick,
  }) {
    final isSelected = file != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected
              ? badgeColor.withValues(alpha: 0.4)
              : AppColors.borderColor(context),
          width: isSelected ? 1.5 : 1.0,
        ),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: badgeColor,
                  ),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onPick,
                icon: Icon(
                  isSelected
                      ? Icons.swap_horiz_rounded
                      : Icons.add_circle_outline_rounded,
                  size: 16,
                  color: badgeColor,
                ),
                label: Text(
                  isSelected ? 'Change' : 'Select PDF',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          if (isSelected) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.picture_as_pdf_rounded,
                  color: AppColors.error,
                  size: 28,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fileName ?? 'Selected.pdf',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textColor(context),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$pageCount pages • ${FileUtils.formatBytes(fileSize)}',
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
          ] else ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: onPick,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 20),
                decoration: BoxDecoration(
                  color: AppColors.surfaceCardColor(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.borderColor(context),
                    style: BorderStyle.solid,
                  ),
                ),
                child: Center(
                  child: Text(
                    'Tap to choose ${label.split(' ')[1]}',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondaryColor(context),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOptionsSection() {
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
          Text(
            'Interleave Settings',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Reverse Document B (Back Pages)',
              style: TextStyle(fontSize: 14),
            ),
            subtitle: Text(
              'Common for sheet scanners where back pages scan in reverse order (e.g. B10..B1)',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            value: _reverseB,
            activeTrackColor: AppColors.primary,
            onChanged: (val) => setState(() => _reverseB = val),
          ),
          const Divider(height: 16),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Reverse Document A (Front Pages)',
              style: TextStyle(fontSize: 14),
            ),
            value: _reverseA,
            activeTrackColor: AppColors.primary,
            onChanged: (val) => setState(() => _reverseA = val),
          ),
          const Divider(height: 16),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Odd / Even Split Source Filter',
              style: TextStyle(fontSize: 14),
            ),
            subtitle: Text(
              'Only take odd pages from A and even pages from B',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            value: _oddEven,
            activeTrackColor: AppColors.primary,
            onChanged: (val) => setState(() => _oddEven = val),
          ),
          const Divider(height: 16),
          Text(
            'Unmatched Page Strategy (When page counts differ):',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<UnmatchedPageBehavior>(
            segments: const [
              ButtonSegment(
                value: UnmatchedPageBehavior.append,
                label: Text('Append', style: TextStyle(fontSize: 12)),
              ),
              ButtonSegment(
                value: UnmatchedPageBehavior.alternateBlank,
                label: Text('Blank', style: TextStyle(fontSize: 12)),
              ),
              ButtonSegment(
                value: UnmatchedPageBehavior.drop,
                label: Text('Drop', style: TextStyle(fontSize: 12)),
              ),
            ],
            selected: {_unmatched},
            onSelectionChanged: (set) => setState(() => _unmatched = set.first),
          ),
        ],
      ),
    );
  }

  Widget _buildSequencePreview(List<String> sequence) {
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
            children: [
              Text(
                'Live Sequence Preview',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              Text(
                '${sequence.length} Output Pages',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: sequence.take(24).map((code) {
              final isA = code.startsWith('A');
              final isB = code.startsWith('B');
              final bg = isA
                  ? AppColors.primarySoft
                  : isB
                  ? AppColors.deepPurple.withValues(alpha: 0.12)
                  : Colors.grey.withValues(alpha: 0.2);
              final fg = isA
                  ? AppColors.primary
                  : isB
                  ? AppColors.deepPurple
                  : AppColors.textSecondaryColor(context);
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: fg.withValues(alpha: 0.3)),
                ),
                child: Text(
                  code,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: fg,
                  ),
                ),
              );
            }).toList(),
          ),
          if (sequence.length > 24) ...[
            const SizedBox(height: 8),
            Text(
              '+ ${sequence.length - 24} more pages following the same interleave rule...',
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOutputTitleField() {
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
          Text(
            'Output File Title',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            style: TextStyle(color: AppColors.textColor(context)),
            controller: _outputTitleController,
            decoration: InputDecoration(
              hintText: 'Interleaved_Document',
              suffixText: '.pdf',
              filled: true,
              fillColor: AppColors.inputFillColor(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
