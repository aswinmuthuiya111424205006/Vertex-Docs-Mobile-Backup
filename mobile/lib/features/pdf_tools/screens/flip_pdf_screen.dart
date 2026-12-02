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

/// Screen for mirroring PDF pages horizontally, vertically, or both.
class FlipPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const FlipPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<FlipPdfScreen> createState() => _FlipPdfScreenState();
}

class _FlipPdfScreenState extends State<FlipPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  FlipDirection _direction = FlipDirection.horizontal;
  final TextEditingController _pageRangeController = TextEditingController();
  List<int> _selectedPageNumbers = [];

  final TextEditingController _outputTitleController = TextEditingController(
    text: 'Flipped_Document',
  );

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
      _outputTitleController.text =
          '${name.replaceAll('.pdf', '')}_${_direction == FlipDirection.horizontal
              ? 'flipped_h'
              : _direction == FlipDirection.vertical
              ? 'flipped_v'
              : 'flipped_both'}';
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
      title: 'Select PDF to Flip',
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

  Future<void> _executeFlip() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Configuring reflection transforms...';
    });

    try {
      final result = await ExtractionFormatEngine.flipPdf(
        file: _selectedFile!,
        direction: _direction,
        pageNumbers: _selectedPageNumbers.isNotEmpty
            ? _selectedPageNumbers
            : null,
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
      final dirLabel = _direction == FlipDirection.horizontal
          ? 'Horizontally (Mirror Left-Right)'
          : _direction == FlipDirection.vertical
          ? 'Vertically (Upside-Down)'
          : 'Both Horizontally & Vertically';

      MultiDocumentResultSheet.show(
        context,
        title: 'PDF Flipped Successfully!',
        subtitle:
            'Flipped ${result.pageCount} pages $dirLabel with lossless vector quality.',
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
          content: Text('Flip failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _onDirectionChanged(FlipDirection dir) {
    setState(() {
      _direction = dir;
      if (_fileName != null) {
        final suffix = dir == FlipDirection.horizontal
            ? 'flipped_h'
            : dir == FlipDirection.vertical
            ? 'flipped_v'
            : 'flipped_both';
        _outputTitleController.text =
            '${_fileName!.replaceAll('.pdf', '')}_$suffix';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Flip PDF',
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
              icon: Icons.flip_rounded,
              title: 'Flip PDF Page Orientation',
              subtitle: 'Mirror page contents horizontally, vertically, or across both axes. Perfect for iron-on transfers, backlit films, teleprompter scripts, and mirror printing.',
              highlightPills: const [
                'Horizontal Mirror (X-Axis)',
                'Vertical Inversion (Y-Axis)',
                'Selective Page Application',
                'Lossless Vector Graphics',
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
                  _buildSimulationPreviewCard(),
                  const SizedBox(height: 16),
                  _buildDirectionSelectorCard(),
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
                    'Flip Pages (${_direction == FlipDirection.horizontal
                        ? "Horizontal"
                        : _direction == FlipDirection.vertical
                        ? "Vertical"
                        : "Both"})',
                icon: Icons.flip_camera_android_rounded,
                isLoading: _isProcessing,
                onPressed: _executeFlip,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Mirroring PDF Content',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildSimulationPreviewCard() {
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
                  Icons.remove_red_eye_outlined,
                  size: 18,
                  color: AppColors.primary,
                ),
                SizedBox(width: 8),
                Text(
                  'Live Reflection Simulation',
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
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildSimulationPage(
                  label: 'Original',
                  flipX: false,
                  flipY: false,
                ),
                const Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.primary,
                  size: 22,
                ),
                _buildSimulationPage(
                  label: 'Reflected',
                  flipX:
                      _direction == FlipDirection.horizontal ||
                      _direction == FlipDirection.both,
                  flipY:
                      _direction == FlipDirection.vertical ||
                      _direction == FlipDirection.both,
                  isTarget: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSimulationPage({
    required String label,
    required bool flipX,
    required bool flipY,
    bool isTarget = false,
  }) {
    return Column(
      children: [
        Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(
            flipX ? -1.0 : 1.0,
            flipY ? -1.0 : 1.0,
            1.0,
          ),
          child: Container(
            width: 84,
            height: 110,
            decoration: BoxDecoration(
              color: isTarget
                  ? AppColors.primary.withValues(alpha: 0.06)
                  : AppColors.surfaceMutedColor(context),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isTarget
                    ? AppColors.primary
                    : AppColors.borderColor(context),
                width: isTarget ? 1.5 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Stack(
              children: [
                // Corner notch
                Positioned(
                  top: 6,
                  left: 6,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: isTarget
                          ? AppColors.primary
                          : AppColors.borderStrong,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                // Stylized "F" character to clearly show asymmetry
                Center(
                  child: Text(
                    'F',
                    style: TextStyle(
                      fontSize: 44,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ),
                // Bottom lines
                Positioned(
                  bottom: 8,
                  left: 10,
                  right: 10,
                  child: Column(
                    children: [
                      Container(
                        height: 3,
                        color: AppColors.borderColor(context),
                      ),
                      const SizedBox(height: 3),
                      Container(
                        height: 3,
                        width: 40,
                        color: AppColors.borderColor(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isTarget ? FontWeight.bold : FontWeight.w500,
            color: isTarget
                ? AppColors.primary
                : AppColors.textSecondaryColor(context),
          ),
        ),
      ],
    );
  }

  Widget _buildDirectionSelectorCard() {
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
              'Flip Direction',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 12),
            _buildDirectionTile(
              direction: FlipDirection.horizontal,
              title: 'Horizontal Flip (Mirror X)',
              subtitle:
                  'Flips page left-to-right across the vertical center axis.',
              icon: Icons.swap_horiz_rounded,
            ),
            const SizedBox(height: 8),
            _buildDirectionTile(
              direction: FlipDirection.vertical,
              title: 'Vertical Flip (Invert Y)',
              subtitle:
                  'Flips page upside-down across the horizontal center axis.',
              icon: Icons.swap_vert_rounded,
            ),
            const SizedBox(height: 8),
            _buildDirectionTile(
              direction: FlipDirection.both,
              title: 'Both Axes (Horizontal & Vertical)',
              subtitle: 'Reflects both coordinates, equivalent to a 180° mirror reflection.',
              icon: Icons.sync_rounded,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDirectionTile({
    required FlipDirection direction,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final isSelected = _direction == direction;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => _onDirectionChanged(direction),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.primary.withValues(alpha: 0.08)
                : Colors.transparent,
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
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primary
                      : AppColors.surfaceMutedColor(context),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  icon,
                  color: isSelected
                      ? Colors.white
                      : AppColors.textSecondaryColor(context),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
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
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected
                        ? AppColors.primary
                        : AppColors.borderColor(context),
                    width: 2,
                  ),
                ),
                child: isSelected
                    ? Center(
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.primary,
                          ),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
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
              'Choose whether to flip every page or only selected page sequences (e.g. 1, 3-5).',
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
