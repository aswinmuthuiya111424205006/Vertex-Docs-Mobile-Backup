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

enum SplitHalfMode {
  documentParts, // Page 1..N/2 and N/2+1..N
  pageCanvasVertical, // Physical vertical cut (booklet/2-up spread)
  pageCanvasHorizontal, // Physical horizontal cut (top/bottom slides)
}

/// Screen for splitting a PDF in half either by page count or physical canvas cut.
class SplitInHalfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const SplitInHalfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<SplitInHalfScreen> createState() => _SplitInHalfScreenState();
}

class _SplitInHalfScreenState extends State<SplitInHalfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  SplitHalfMode _mode = SplitHalfMode.documentParts;
  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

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
      title: 'Select PDF to Split in Half',
      subtitle:
          'Divide large documents or bisect scanned two-page booklet spreads.',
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

  Future<void> _executeSplit() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Analyzing cut geometry...';
    });

    try {
      if (_mode == SplitHalfMode.documentParts) {
        final result = await SplitInHalfEngine.splitDocumentInHalf(
          file: _selectedFile!,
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
        final docProvider = Provider.of<DocumentProvider>(
          context,
          listen: false,
        );
        await docProvider.loadDocuments();

        setState(() => _isProcessing = false);

        if (!mounted) return;
        MultiDocumentResultSheet.show(
          context,
          title: 'Split in Half Complete!',
          subtitle: 'Generated Part 1 and Part 2 saved to Local Vault.',
          documents: result.documents,
          executionTelemetry:
              'Generated in ${result.telemetry.formattedDuration}',
          onDone: () => Navigator.of(context).pop(),
        );
      } else {
        final isVertical = _mode == SplitHalfMode.pageCanvasVertical;
        final result = await SplitInHalfEngine.splitPagesInHalf(
          file: _selectedFile!,
          isVertical: isVertical,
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
        final docProvider = Provider.of<DocumentProvider>(
          context,
          listen: false,
        );
        await docProvider.loadDocuments();

        setState(() => _isProcessing = false);

        if (!mounted) return;
        MultiDocumentResultSheet.show(
          context,
          title: 'Physical Page Split Complete!',
          subtitle:
              'Each page sliced in half (${result.pageCount} total single pages created).',
          documents: [result.document],
          executionTelemetry:
              'Saved in Local Vault (${FileUtils.formatBytes(result.sizeBytes)})',
          onDone: () => Navigator.of(context).pop(),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Split in Half failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final midpoint = (_pageCount / 2).ceil();

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Split in Half',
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
              icon: Icons.safety_divider_rounded,
              title: 'Split PDF in Half',
              subtitle: 'Divide a PDF evenly into Part 1 and Part 2, or physically bisect 2-page scanned book spreads into individual single pages.',
              highlightPills: const [
                'Even Half Partition',
                'Booklet Left/Right Cut',
                'Slide Top/Bottom Cut',
                'Lossless Quality',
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
                  _buildModeSelectorCard(),
                  const SizedBox(height: 16),
                  if (_mode == SplitHalfMode.documentParts)
                    _buildDocumentPartsPreview(midpoint)
                  else
                    _buildCanvasCutPreview(
                      _mode == SplitHalfMode.pageCanvasVertical,
                    ),
                ],
              ),
            ),
          if (_selectedFile != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: _mode == SplitHalfMode.documentParts
                    ? 'Split into 2 Equal Documents'
                    : 'Cut $_pageCount Pages in Half (${_pageCount * 2} Pages)',
                icon: Icons.safety_divider_rounded,
                isLoading: _isProcessing,
                onPressed: _executeSplit,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Splitting Document in Half',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildModeSelectorCard() {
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
            'Half Splitting Method',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          _buildModeTile(
            mode: SplitHalfMode.documentParts,
            title: 'Document Partition (2 Files)',
            subtitle:
                'Split page count evenly: Pages 1–$halfPageCount vs ${halfPageCount + 1}–$_pageCount',
            icon: Icons.file_copy_rounded,
          ),
          const SizedBox(height: 8),
          _buildModeTile(
            mode: SplitHalfMode.pageCanvasVertical,
            title: 'Booklet Cut: Left & Right (Vertical)',
            subtitle:
                'Cut each 2-up scanned page vertically into 2 individual pages',
            icon: Icons.vertical_split_rounded,
          ),
          const SizedBox(height: 8),
          _buildModeTile(
            mode: SplitHalfMode.pageCanvasHorizontal,
            title: 'Slide Cut: Top & Bottom (Horizontal)',
            subtitle: 'Cut landscape slides or invoices horizontally into 2 individual pages',
            icon: Icons.horizontal_split_rounded,
          ),
        ],
      ),
    );
  }

  int get halfPageCount => (_pageCount / 2).ceil();

  Widget _buildModeTile({
    required SplitHalfMode mode,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final isSelected = _mode == mode;
    return InkWell(
      onTap: () => setState(() => _mode = mode),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primarySoft
              : AppColors.surfaceColor(context),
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
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primary : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.textColor(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: isSelected
                  ? AppColors.primary
                  : AppColors.textSecondaryColor(context),
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocumentPartsPreview(int midpoint) {
    final part1Pages = midpoint;
    final part2Pages = _pageCount - midpoint;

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
            'Generated Parts Plan',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.picture_as_pdf_rounded,
                        color: AppColors.primary,
                        size: 32,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Part 1',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                      Text(
                        'Pages 1–$midpoint\n($part1Pages pages)',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Icon(
                  Icons.compare_arrows_rounded,
                  color: AppColors.primary,
                  size: 28,
                ),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.deepPurple.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.deepPurple.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.picture_as_pdf_rounded,
                        color: AppColors.deepPurple,
                        size: 32,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Part 2',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppColors.deepPurple,
                        ),
                      ),
                      Text(
                        'Pages ${midpoint + 1}–$_pageCount\n($part2Pages pages)',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                        ),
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

  Widget _buildCanvasCutPreview(bool isVertical) {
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
                isVertical
                    ? 'Vertical Centerline Cut'
                    : 'Horizontal Centerline Cut',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${_pageCount * 2} Pages Output',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: AppColors.success,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 180,
              height: 120,
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.primary, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: Stack(
                children: [
                  if (isVertical) ...[
                    Align(
                      alignment: Alignment.center,
                      child: Container(
                        width: 2,
                        height: double.infinity,
                        color: AppColors.error,
                      ),
                    ),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: EdgeInsets.only(left: 20),
                        child: Text(
                          'Left Page\n(Odd)',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: EdgeInsets.only(right: 20),
                        child: Text(
                          'Right Page\n(Even)',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppColors.deepPurple,
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    Align(
                      alignment: Alignment.center,
                      child: Container(
                        width: double.infinity,
                        height: 2,
                        color: AppColors.error,
                      ),
                    ),
                    const Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.only(top: 14),
                        child: Text(
                          'Top Page (Slide 1)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                    const Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: 14),
                        child: Text(
                          'Bottom Page (Slide 2)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppColors.deepPurple,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            isVertical
                ? 'Each page will be cut down the center. The left side becomes page 2N-1 and the right side becomes page 2N in the output PDF.'
                : 'Each page will be cut across the middle. The top half becomes page 2N-1 and the bottom half becomes page 2N in the output PDF.',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondaryColor(context),
              height: 1.35,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
