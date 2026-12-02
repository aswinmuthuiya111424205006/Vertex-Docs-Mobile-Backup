import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/extraction_format_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/multi_document_result_sheet.dart';
import '../widgets/page_range_selector_widget.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for converting PDF documents into monochromatic grayscale.
class GrayscalePdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const GrayscalePdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<GrayscalePdfScreen> createState() => _GrayscalePdfScreenState();
}

class _GrayscalePdfScreenState extends State<GrayscalePdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final TextEditingController _pageRangeController = TextEditingController();
  List<int> _selectedPageNumbers = [];

  final TextEditingController _outputTitleController = TextEditingController(
    text: 'Grayscale_Document',
  );

  GrayscaleQuality _selectedQuality = GrayscaleQuality.medium;
  bool _isProcessing = false;
  bool _isCancelled = false;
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

  @override
  void dispose() {
    _pageRangeController.dispose();
    _outputTitleController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _selectedPageNumbers.clear();
      _pageRangeController.clear();
      _outputTitleController.text = '${name.replaceAll('.pdf', '')}_grayscale';
    });

    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      final count = doc.pages.count;
      doc.dispose();
      if (mounted) {
        setState(() {
          _pageCount = count;
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF for Grayscale Conversion',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      await _pickFromVault();
    } else {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (res.isNotEmpty && res.first.path != null && mounted) {
        final file = File(res.first.path!);
        _loadFile(file, res.first.name, 'Phone Storage');
      }
    }
  }

  Future<void> _pickFromVault() async {
    final docs = await LocalVaultPdfPickerModal.show(context);
    if (docs != null &&
        docs.isNotEmpty &&
        docs.first.storagePath != null &&
        mounted) {
      final file = File(docs.first.storagePath!);
      if (file.existsSync()) {
        _loadFile(file, docs.first.fileName, 'Local Vault');
      }
    }
  }

  void _cancelConversion() {
    setState(() {
      _isCancelled = true;
      _processingStep = 'Cancelling grayscale conversion...';
    });
  }

  Future<void> _executeGrayscale() async {
    if (_selectedFile == null) return;

    setState(() {
      _isCancelled = false;
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep =
          'Initializing grayscale engine (${_selectedQuality.dpi} DPI)...';
    });

    try {
      final result = await ExtractionFormatEngine.grayscalePdf(
        file: _selectedFile!,
        dpi: _selectedQuality.dpi,
        pageNumbers: _selectedPageNumbers.isNotEmpty
            ? _selectedPageNumbers
            : null,
        outputTitle: _outputTitleController.text.trim(),
        isCancelled: () => _isCancelled,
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
        title: 'PDF Converted to Grayscale!',
        subtitle:
            'Converted ${result.pageCount} page(s) to true DeviceGray monochrome at ${_selectedQuality.dpi} DPI.',
        documents: [result.document],
        executionTelemetry:
            'Processed ${result.pageCount} pages (${FileUtils.formatBytes(result.sizeBytes)}) at ${_selectedQuality.dpi} DPI',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      final isCancel =
          e is GrayscaleCancelledException ||
          e.toString().toLowerCase().contains('cancel');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isCancel
                ? 'Grayscale conversion was cancelled.'
                : 'Grayscale conversion failed: $e',
          ),
          backgroundColor: isCancel
              ? AppColors.textSecondaryColor(context)
              : AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Grayscale PDF',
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
              icon: Icons.filter_b_and_w_rounded,
              title: 'Convert PDF to Grayscale',
              subtitle: 'Transform color PDF documents into crisp monochromatic black & white. Eliminates color casts, saves printing ink and toner, and complies with archival standards.',
              highlightPills: const [
                'True DeviceGray Monochromatic',
                'Saves Printer Toner & Ink',
                'All or Selected Pages',
                'Lossless Text & Line Vectoring',
              ],
              onSelectPressed: _pickFile,
              onVaultPressed: _pickFromVault,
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
                  _buildComparisonVisualCard(),
                  const SizedBox(height: 16),
                  _buildQualitySelectorCard(),
                  const SizedBox(height: 16),
                  _buildPageRangeCard(),
                  const SizedBox(height: 16),
                  _buildOutputTitleCard(),
                ],
              ),
            ),
          if (_selectedFile != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: FixedBottomActionBar(
                label:
                    'Convert to Grayscale (${_selectedQuality.dpi} DPI • ${_selectedPageNumbers.isNotEmpty ? "${_selectedPageNumbers.length} pages" : "All pages"})',
                icon: Icons.invert_colors_rounded,
                isLoading: _isProcessing,
                onPressed: _executeGrayscale,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Converting to Grayscale',
              currentStep: _processingStep,
              progress: _processingProgress,
              onCancel: _cancelConversion,
              cancelLabel: 'Cancel Conversion',
            ),
        ],
      ),
    );
  }

  Widget _buildComparisonVisualCard() {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      color: AppColors.surfaceColor(context),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.palette_outlined,
                  size: 18,
                  color: AppColors.primary,
                ),
                SizedBox(width: 8),
                Text(
                  'Color Transformation Preview',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: AppColors.textColor(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMutedColor(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.borderColor(context)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _buildColorDot(Colors.red.shade400),
                            const SizedBox(width: 4),
                            _buildColorDot(Colors.green.shade400),
                            const SizedBox(width: 4),
                            _buildColorDot(Colors.blue.shade400),
                            const SizedBox(width: 4),
                            _buildColorDot(AppColors.primary),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'RGB Full Color',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        Text(
                          'Standard palette',
                          style: TextStyle(
                            fontSize: 10,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                ),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.primary, width: 1.5),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _buildColorDot(Colors.grey.shade800),
                            const SizedBox(width: 4),
                            _buildColorDot(Colors.grey.shade600),
                            const SizedBox(width: 4),
                            _buildColorDot(Colors.grey.shade400),
                            const SizedBox(width: 4),
                            _buildColorDot(Colors.grey.shade300),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'DeviceGray',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                        const Text(
                          'Monochrome output',
                          style: TextStyle(
                            fontSize: 10,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.blue.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: Colors.blue),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Applies standard CIE 1931 Rec. 601 Luminance (Y = 0.299R + 0.587G + 0.114B). Embedded color photos, logos, colored headings, and backgrounds are converted to pure monochromatic grayscale.',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textColor(context),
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

  Widget _buildQualitySelectorCard() {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      color: AppColors.surfaceColor(context),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.high_quality_rounded,
                  size: 20,
                  color: AppColors.primary,
                ),
                SizedBox(width: 8),
                Text(
                  'Conversion Resolution',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: AppColors.textColor(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Select rasterization resolution. Higher DPI yields sharper photographs and fine text with larger output size.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
                height: 1.3,
              ),
            ),
            const SizedBox(height: 12),
            Column(
              children: GrayscaleQuality.values.map((q) {
                final isSelected = _selectedQuality == q;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    onTap: _isProcessing
                        ? null
                        : () {
                            setState(() => _selectedQuality = q);
                          },
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.primary.withValues(alpha: 0.06)
                            : AppColors.surfaceMutedColor(context),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.borderColor(context),
                          width: isSelected ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isSelected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 20,
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.textSecondaryColor(context),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  q.label,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.w600,
                                    color: isSelected
                                        ? AppColors.primary
                                        : AppColors.textColor(context),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  q.description,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondaryColor(
                                      context,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildColorDot(Color color) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }

  Widget _buildPageRangeCard() {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      color: AppColors.surfaceColor(context),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Page Selection',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Convert entire document to grayscale, or specify target page sequences (e.g. 1, 3-5).',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            const SizedBox(height: 12),
            PageRangeSelectorWidget(
              totalPages: _pageCount,
              controller: _pageRangeController,
              onSelectionChanged: (pages) {
                setState(() {
                  _selectedPageNumbers = pages;
                });
              },
            ),
          ],
        ),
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
