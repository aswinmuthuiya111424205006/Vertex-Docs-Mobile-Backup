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

/// Screen for creating saddle-stitch folded printable booklets.
class BookletScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const BookletScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<BookletScreen> createState() => _BookletScreenState();
}

class _BookletScreenState extends State<BookletScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  BookletReadingOrder _readingOrder = BookletReadingOrder.leftToRight;
  PageResizeStandard _sheetStandard = PageResizeStandard.a4;
  bool _drawFoldGuide = true;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  final TextEditingController _outputTitleController = TextEditingController(
    text: 'Booklet_Printable',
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
              '${name.replaceAll('.pdf', '')}_booklet';
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF for Booklet Imposition',
      subtitle: 'Prepare pages for saddle-stitch folding and printing.',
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

  Future<void> _executeBooklet() async {
    if (_selectedFile == null || _isProcessing) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Computing saddle-stitch 4-page imposition...';
    });

    try {
      final result = await BookletEngine.createBooklet(
        file: _selectedFile!,
        readingOrder: _readingOrder,
        sheetStandard: _sheetStandard,
        drawFoldGuide: _drawFoldGuide,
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
      final paddedCount = ((_pageCount + 3) ~/ 4) * 4;
      MultiDocumentResultSheet.show(
        context,
        title: 'Booklet Imposition Created!',
        subtitle:
            'Formatted $_pageCount original pages into ${result.pageCount} printable sheet sides ($paddedCount padded pages total).',
        documents: [result.document],
        executionTelemetry:
            '${result.pageCount} sides (${FileUtils.formatBytes(result.sizeBytes)}) • Saddle-Stitch Ready',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Booklet creation failed: $e'),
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
        title: 'Booklet Creation',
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
              icon: Icons.menu_book_rounded,
              title: 'Saddle-Stitch Booklet Imposition',
              subtitle: 'Arrange and re-sequence PDF pages into pairs ready for duplex printing, center folding, and stapling. Creates professional brochures, manuals, programs, and mini-books.',
              highlightPills: const [
                'Saddle-Stitch Order',
                'Multiple-of-4 Padding',
                'Center Spine Guideline',
                'Duplex Print Ready',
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
                  _buildInstructionsCard(),
                  const SizedBox(height: 16),
                  _buildImpositionVisualizer(),
                  const SizedBox(height: 16),
                  _buildBookletOptionsCard(),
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
                label: 'Create Saddle-Stitch Booklet',
                icon: Icons.auto_stories_rounded,
                isLoading: _isProcessing,
                onPressed: _executeBooklet,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Generating Booklet Layout',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildInstructionsCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primarySoft.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.print_rounded, color: AppColors.primary, size: 24),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'How to print this booklet:\n1. Print double-sided on your printer.\n2. Choose "Flip on short edge".\n3. Stack the printed sheets, fold along the center line, and staple the spine.',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.textColor(context),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImpositionVisualizer() {
    final paddedTotal = ((_pageCount + 3) ~/ 4) * 4;
    final totalSheets = paddedTotal ~/ 4;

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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Sheet 1 Pairing Imposition',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textColor(context),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$totalSheets Sheets ($paddedTotal Pages)',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              // Front side
              Expanded(
                child: Column(
                  children: [
                    Text(
                      'Sheet 1 — Front Side',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 90,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCardColor(context),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade400),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Center(
                              child: Text(
                                _readingOrder == BookletReadingOrder.leftToRight
                                    ? 'Page $paddedTotal'
                                    : 'Page 1',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ),
                          Container(
                            width: 1,
                            color: AppColors.borderColor(context),
                          ),
                          Expanded(
                            child: Center(
                              child: Text(
                                _readingOrder == BookletReadingOrder.leftToRight
                                    ? 'Page 1'
                                    : 'Page $paddedTotal',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '(Outside Cover)',
                      style: TextStyle(
                        fontSize: 10,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Back side
              Expanded(
                child: Column(
                  children: [
                    Text(
                      'Sheet 1 — Back Side',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textColor(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 90,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCardColor(context),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade400),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Center(
                              child: Text(
                                _readingOrder == BookletReadingOrder.leftToRight
                                    ? 'Page 2'
                                    : 'Page ${paddedTotal - 1}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ),
                          Container(
                            width: 1,
                            color: AppColors.borderColor(context),
                          ),
                          Expanded(
                            child: Center(
                              child: Text(
                                _readingOrder == BookletReadingOrder.leftToRight
                                    ? 'Page ${paddedTotal - 1}'
                                    : 'Page 2',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '(Inside Cover)',
                      style: TextStyle(
                        fontSize: 10,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBookletOptionsCard() {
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
            'Booklet Configuration',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          // Binding Direction
          Row(
            children: [
              Text(
                'Reading Direction:',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              DropdownButton<BookletReadingOrder>(
                value: _readingOrder,
                underline: const SizedBox(),
                borderRadius: BorderRadius.circular(12),
                dropdownColor: AppColors.surfaceColor(context),
                items: const [
                  DropdownMenuItem(
                    value: BookletReadingOrder.leftToRight,
                    child: Text('Left-to-Right (LTR)'),
                  ),
                  DropdownMenuItem(
                    value: BookletReadingOrder.rightToLeft,
                    child: Text('Right-to-Left (RTL)'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _readingOrder = val);
                },
              ),
            ],
          ),
          const Divider(),
          // Sheet Standard
          Row(
            children: [
              Text(
                'Paper Size:',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              DropdownButton<PageResizeStandard>(
                value: _sheetStandard,
                underline: const SizedBox(),
                borderRadius: BorderRadius.circular(12),
                dropdownColor: AppColors.surfaceColor(context),
                items: const [
                  DropdownMenuItem(
                    value: PageResizeStandard.a4,
                    child: Text('A4 Landscape (folds to A5)'),
                  ),
                  DropdownMenuItem(
                    value: PageResizeStandard.letter,
                    child: Text('Letter Landscape (folds to Half-Letter)'),
                  ),
                  DropdownMenuItem(
                    value: PageResizeStandard.legal,
                    child: Text('Legal Landscape'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _sheetStandard = val);
                },
              ),
            ],
          ),
          const Divider(),
          // Fold Guideline Switch
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Spine Fold Line',
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textColor(context),
              ),
            ),
            subtitle: Text(
              'Draws a subtle dashed vertical line for exact folding',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            value: _drawFoldGuide,
            activeThumbColor: AppColors.primary,
            onChanged: (val) => setState(() => _drawFoldGuide = val),
          ),
        ],
      ),
    );
  }

  Widget _buildOutputTitleCard() {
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
            'Output File Name',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _outputTitleController,
            style: TextStyle(
              color: AppColors.textColor(context),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              suffixText: '.pdf',
              suffixStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.neonGreen,
              ),
              filled: true,
              fillColor: AppColors.surfaceMutedColor(context),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.borderColor(context)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: AppColors.neonGreen,
                  width: 1.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
