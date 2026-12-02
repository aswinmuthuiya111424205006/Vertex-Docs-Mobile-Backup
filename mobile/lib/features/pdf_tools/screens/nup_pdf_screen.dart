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

/// Screen for placing 2, 4, 6, or 9 pages onto a single sheet.
class NUpPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const NUpPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<NUpPdfScreen> createState() => _NUpPdfScreenState();
}

class _NUpPdfScreenState extends State<NUpPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  NUpLayout _layout = NUpLayout.twoUp;
  SheetOrientation _orientation = SheetOrientation.auto;
  PageResizeStandard _sheetStandard = PageResizeStandard.a4;
  double _margin = 24.0;
  double _spacing = 10.0;
  bool _drawBorders = true;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  final TextEditingController _outputTitleController = TextEditingController(
    text: 'NUp_Document',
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

  int get _pagesPerSheet {
    switch (_layout) {
      case NUpLayout.twoUp:
        return 2;
      case NUpLayout.fourUp:
        return 4;
      case NUpLayout.sixUp:
        return 6;
      case NUpLayout.nineUp:
        return 9;
    }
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
              '${name.replaceAll('.pdf', '')}_${_pagesPerSheet}up';
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF for N-Up Layout',
      subtitle: 'Place multiple pages onto a single output sheet.',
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

  Future<void> _executeNUp() async {
    if (_selectedFile == null || _isProcessing) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Preparing N-Up layout imposition...';
    });

    try {
      final result = await NUpPdfEngine.createNUp(
        file: _selectedFile!,
        layout: _layout,
        orientation: _orientation,
        sheetStandard: _sheetStandard,
        margin: _margin,
        spacing: _spacing,
        drawBorders: _drawBorders,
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
        title: 'N-Up PDF Created!',
        subtitle:
            'Combined $_pageCount original pages into ${result.pageCount} sheets ($_pagesPerSheet pages per sheet).',
        documents: [result.document],
        executionTelemetry:
            'Generated ${result.pageCount} sheets (${FileUtils.formatBytes(result.sizeBytes)})',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('N-Up generation failed: $e'),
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
        title: 'N-Up PDF',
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
              icon: Icons.grid_view_rounded,
              title: 'Multi-Page N-Up Grid',
              subtitle: 'Combine 2, 4, 6, or 9 PDF pages onto each output sheet. Ideal for handouts, compact slides, cheatsheets, and printing paper conservation.',
              highlightPills: const [
                '2, 4, 6, 9-Up Grids',
                'Custom Margins',
                'A4 / Letter / Legal',
                'Page Cell Borders',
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
                  _buildLayoutGridSelector(),
                  const SizedBox(height: 16),
                  _buildPreviewVisualizer(),
                  const SizedBox(height: 16),
                  _buildPageSetupCard(),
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
                label: 'Generate $_pagesPerSheet-Up PDF',
                icon: Icons.layers_rounded,
                isLoading: _isProcessing,
                onPressed: _executeNUp,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Rendering N-Up Layout',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildLayoutGridSelector() {
    final options = [
      {'layout': NUpLayout.twoUp, 'title': '2-Up', 'desc': '1×2 pages'},
      {'layout': NUpLayout.fourUp, 'title': '4-Up', 'desc': '2×2 grid'},
      {'layout': NUpLayout.sixUp, 'title': '6-Up', 'desc': '2×3 grid'},
      {'layout': NUpLayout.nineUp, 'title': '9-Up', 'desc': '3×3 grid'},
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
          Row(
            children: [
              Icon(
                Icons.dashboard_customize_rounded,
                color: AppColors.primary,
                size: 20,
              ),
              SizedBox(width: 8),
              Text(
                'Pages Per Sheet',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: options.map((opt) {
              final lay = opt['layout'] as NUpLayout;
              final isSelected = _layout == lay;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        _layout = lay;
                        _outputTitleController.text =
                            '${_fileName?.replaceAll('.pdf', '') ?? 'Doc'}_${_pagesPerSheet}up';
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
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
                        children: [
                          Text(
                            opt['title'] as String,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textColor(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            opt['desc'] as String,
                            style: TextStyle(
                              fontSize: 11,
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textSecondaryColor(context),
                            ),
                          ),
                        ],
                      ),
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

  Widget _buildPreviewVisualizer() {
    int expectedSheets = (_pageCount / _pagesPerSheet).ceil();
    if (expectedSheets < 1) expectedSheets = 1;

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
                'Sheet Imposition Preview',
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
                  'Output: $expectedSheets ${expectedSheets == 1 ? 'Sheet' : 'Sheets'}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 180,
              height: 130,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.surfaceCardColor(context),
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: _buildMiniGridPreview(),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              'Showing Sheet 1 layout packing ($_pagesPerSheet pages per sheet)',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniGridPreview() {
    int rows = 1;
    int cols = 2;
    if (_layout == NUpLayout.fourUp) {
      rows = 2;
      cols = 2;
    } else if (_layout == NUpLayout.sixUp) {
      rows = 2;
      cols = 3;
    } else if (_layout == NUpLayout.nineUp) {
      rows = 3;
      cols = 3;
    }

    return Column(
      children: List.generate(rows, (r) {
        return Expanded(
          child: Row(
            children: List.generate(cols, (c) {
              final cellIdx = r * cols + c + 1;
              return Expanded(
                child: Container(
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft.withValues(alpha: 0.6),
                    border: Border.all(
                      color: _drawBorders
                          ? AppColors.primary
                          : Colors.grey.shade300,
                      width: 1,
                    ),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Center(
                    child: Text(
                      'P$cellIdx',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        );
      }),
    );
  }

  Widget _buildPageSetupCard() {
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
            'Page Setup & Layout Options',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          // Target Sheet Size
          Row(
            children: [
              Text(
                'Sheet Standard:',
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
                    child: Text('ISO A4 (210×297 mm)'),
                  ),
                  DropdownMenuItem(
                    value: PageResizeStandard.letter,
                    child: Text('US Letter (8.5×11 in)'),
                  ),
                  DropdownMenuItem(
                    value: PageResizeStandard.legal,
                    child: Text('US Legal (8.5×14 in)'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _sheetStandard = val);
                },
              ),
            ],
          ),
          const Divider(),
          // Orientation
          Row(
            children: [
              Text(
                'Sheet Orientation:',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              DropdownButton<SheetOrientation>(
                value: _orientation,
                underline: const SizedBox(),
                borderRadius: BorderRadius.circular(12),
                dropdownColor: AppColors.surfaceColor(context),
                items: const [
                  DropdownMenuItem(
                    value: SheetOrientation.auto,
                    child: Text('Auto Balanced'),
                  ),
                  DropdownMenuItem(
                    value: SheetOrientation.portrait,
                    child: Text('Portrait'),
                  ),
                  DropdownMenuItem(
                    value: SheetOrientation.landscape,
                    child: Text('Landscape'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _orientation = val);
                },
              ),
            ],
          ),
          const Divider(),
          // Border switch
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Draw Cell Borders',
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textColor(context),
              ),
            ),
            subtitle: Text(
              'Add a clean outline around each page cell',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            value: _drawBorders,
            activeThumbColor: AppColors.primary,
            onChanged: (val) => setState(() => _drawBorders = val),
          ),
          const Divider(),
          // Margins Slider
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Sheet Margins:',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textColor(context),
                ),
              ),
              Text(
                '${_margin.toInt()} pt',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          Slider(
            value: _margin,
            min: 0,
            max: 54,
            divisions: 6,
            activeColor: AppColors.primary,
            onChanged: (v) => setState(() => _margin = v),
          ),
          // Spacing Slider
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Cell Spacing:',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textColor(context),
                ),
              ),
              Text(
                '${_spacing.toInt()} pt',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          Slider(
            value: _spacing,
            min: 0,
            max: 30,
            divisions: 6,
            activeColor: AppColors.primary,
            onChanged: (v) => setState(() => _spacing = v),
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
