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

/// Screen for resizing PDF pages to standard paper formats or custom dimensions.
class ResizePdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const ResizePdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<ResizePdfScreen> createState() => _ResizePdfScreenState();
}

class _ResizePdfScreenState extends State<ResizePdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  PageResizeStandard _standard = PageResizeStandard.a4;
  ResizeScaleMode _scaleMode = ResizeScaleMode.fitToPage;
  bool _preserveOrientation = true;

  double _originalWidth = 0;
  double _originalHeight = 0;

  final TextEditingController _customWidthController = TextEditingController(
    text: '595',
  );
  final TextEditingController _customHeightController = TextEditingController(
    text: '842',
  );

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  final TextEditingController _outputTitleController = TextEditingController(
    text: 'Resized_Document',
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
    _customWidthController.dispose();
    _customHeightController.dispose();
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
      double w = 0;
      double h = 0;
      if (count > 0) {
        w = doc.pages[0].size.width;
        h = doc.pages[0].size.height;
      }
      doc.dispose();
      if (mounted) {
        setState(() {
          _pageCount = count;
          _originalWidth = w;
          _originalHeight = h;
          _outputTitleController.text =
              '${name.replaceAll('.pdf', '')}_resized_${_standard.name}';
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Resize',
      subtitle: 'Change page dimensions to A4, Letter, Legal, or custom sizes.',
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

  Future<void> _executeResize() async {
    if (_selectedFile == null || _isProcessing) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Recalculating canvas geometry...';
    });

    try {
      Size? customSize;
      if (_standard == PageResizeStandard.custom) {
        final w = double.tryParse(_customWidthController.text.trim()) ?? 595.0;
        final h = double.tryParse(_customHeightController.text.trim()) ?? 842.0;
        customSize = Size(w, h);
      }

      final result = await ResizePdfEngine.resizePdf(
        file: _selectedFile!,
        standard: _standard,
        scaleMode: _scaleMode,
        customSize: customSize,
        preserveOrientation: _preserveOrientation,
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
        title: 'PDF Resized Successfully!',
        subtitle:
            'Adjusted ${result.pageCount} pages to ${_standard.name.toUpperCase()} format with ${_scaleMode.name} scaling.',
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
          content: Text('Resize failed: $e'),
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
        title: 'Resize PDF',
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
              icon: Icons.aspect_ratio_rounded,
              title: 'Resize PDF Page Dimensions',
              subtitle: 'Change page formats between A4, US Letter, US Legal, A3, A5, and custom canvas dimensions with fit, stretch, or canvas-only scaling options.',
              highlightPills: const [
                'A4 / Letter / Legal / A3',
                'Custom mm / pt Sizing',
                'Proportional Fit',
                'Orientation Auto-Detection',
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
                  _buildSizeComparisonBanner(),
                  const SizedBox(height: 16),
                  _buildStandardSelectorCard(),
                  const SizedBox(height: 16),
                  _buildScalingModeCard(),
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
                label: 'Resize to ${_standard.name.toUpperCase()}',
                icon: Icons.photo_size_select_large_rounded,
                isLoading: _isProcessing,
                onPressed: _executeResize,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Resizing Document Pages',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildSizeComparisonBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Current Page Size',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_originalWidth.toInt()} × ${_originalHeight.toInt()} pt',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textColor(context),
                  ),
                ),
                Text(
                  '${(_originalWidth * 0.3528).toStringAsFixed(0)} × ${(_originalHeight * 0.3528).toStringAsFixed(0)} mm',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.arrow_forward_rounded, color: AppColors.primary),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'Target Page Size',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _getTargetDimensionsString(),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
                Text(
                  _standard.name.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _getTargetDimensionsString() {
    switch (_standard) {
      case PageResizeStandard.letter:
        return '612 × 792 pt';
      case PageResizeStandard.legal:
        return '612 × 1008 pt';
      case PageResizeStandard.a3:
        return '842 × 1191 pt';
      case PageResizeStandard.a5:
        return '420 × 595 pt';
      case PageResizeStandard.custom:
        return '${_customWidthController.text} × ${_customHeightController.text} pt';
      case PageResizeStandard.a4:
        return '595 × 842 pt';
    }
  }

  Widget _buildStandardSelectorCard() {
    final standards = [
      {'std': PageResizeStandard.a4, 'label': 'A4', 'desc': '210 × 297 mm'},
      {
        'std': PageResizeStandard.letter,
        'label': 'Letter',
        'desc': '8.5 × 11 in',
      },
      {
        'std': PageResizeStandard.legal,
        'label': 'Legal',
        'desc': '8.5 × 14 in',
      },
      {'std': PageResizeStandard.a3, 'label': 'A3', 'desc': '297 × 420 mm'},
      {'std': PageResizeStandard.a5, 'label': 'A5', 'desc': '148 × 210 mm'},
      {
        'std': PageResizeStandard.custom,
        'label': 'Custom',
        'desc': 'User Defined',
      },
    ];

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
            'Target Paper Format',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 1.4,
            ),
            itemCount: standards.length,
            itemBuilder: (context, index) {
              final item = standards[index];
              final std = item['std'] as PageResizeStandard;
              final isSelected = _standard == std;

              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  setState(() {
                    _standard = std;
                    _outputTitleController.text =
                        '${_fileName?.replaceAll('.pdf', '') ?? 'Doc'}_resized_${std.name}';
                  });
                },
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.primarySoft
                        : AppColors.surfaceMutedColor(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? AppColors.primary
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        item['label'] as String,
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
                        item['desc'] as String,
                        style: TextStyle(
                          fontSize: 10,
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.textSecondaryColor(context),
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          if (_standard == PageResizeStandard.custom) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    style: TextStyle(color: AppColors.textColor(context)),
                    controller: _customWidthController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Width (pt)',
                      filled: true,
                      fillColor: AppColors.inputFillColor(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AppColors.borderColor(context),
                        ),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    style: TextStyle(color: AppColors.textColor(context)),
                    controller: _customHeightController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Height (pt)',
                      filled: true,
                      fillColor: AppColors.inputFillColor(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AppColors.borderColor(context),
                        ),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Preserve Landscape / Portrait',
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textColor(context),
              ),
            ),
            subtitle: Text(
              'Keeps existing page orientations automatically',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            value: _preserveOrientation,
            activeThumbColor: AppColors.primary,
            onChanged: (val) => setState(() => _preserveOrientation = val),
          ),
        ],
      ),
    );
  }

  Widget _buildScalingModeCard() {
    final modes = [
      {
        'mode': ResizeScaleMode.fitToPage,
        'title': 'Fit to Page (Proportional)',
        'desc': 'Scales content while preserving exact aspect ratio. Adds clean borders if needed.',
      },
      {
        'mode': ResizeScaleMode.stretchToFill,
        'title': 'Stretch to Fill',
        'desc': 'Scales width and height independently to fill entire sheet without borders.',
      },
      {
        'mode': ResizeScaleMode.canvasOnly,
        'title': 'Canvas Only (100% Size)',
        'desc': 'Keeps original content at 100% scale and centers it on the new sheet canvas.',
      },
    ];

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
            'Content Scaling Mode',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          Column(
            children: modes.map((item) {
              final mode = item['mode'] as ResizeScaleMode;
              final isSelected = _scaleMode == mode;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _scaleMode = mode),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.primarySoft
                          : AppColors.surfaceMutedColor(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primary
                            : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          isSelected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.textSecondaryColor(context),
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item['title'] as String,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: isSelected
                                      ? AppColors.primary
                                      : AppColors.textColor(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item['desc'] as String,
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
              );
            }).toList(),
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
