import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/providers/document_provider.dart';
import '../services/metadata_structure_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/multi_document_result_sheet.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// Screen for adding customizable headers and footers with page and date macros.
class HeaderFooterScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const HeaderFooterScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<HeaderFooterScreen> createState() => _HeaderFooterScreenState();
}

class _HeaderFooterScreenState extends State<HeaderFooterScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final TextEditingController _headerLeftController = TextEditingController();
  final TextEditingController _headerCenterController = TextEditingController(
    text: 'Document Header',
  );
  final TextEditingController _headerRightController = TextEditingController();

  final TextEditingController _footerLeftController = TextEditingController();
  final TextEditingController _footerCenterController = TextEditingController(
    text: 'Page {page} of {total}',
  );
  final TextEditingController _footerRightController = TextEditingController();

  final double _fontSize = 10.0;
  final double _margin = 36.0;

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
    _headerLeftController.dispose();
    _headerCenterController.dispose();
    _headerRightController.dispose();
    _footerLeftController.dispose();
    _footerCenterController.dispose();
    _footerRightController.dispose();
    super.dispose();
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
      title: 'Select PDF for Header & Footer',
      subtitle: 'Add page numbers, titles, or confidentiality tags.',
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

  String _resolvePreview(String text, int page) {
    final dateStr = DateTime.now().toLocal().toString().split(' ').first;
    return text
        .replaceAll('{page}', '$page')
        .replaceAll('{total}', '$_pageCount')
        .replaceAll('{date}', dateStr);
  }

  Future<void> _executeApply() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Formatting header & footer...';
    });

    try {
      final result = await HeaderFooterEngine.applyHeaderFooter(
        file: _selectedFile!,
        headerLeft: _headerLeftController.text,
        headerCenter: _headerCenterController.text,
        headerRight: _headerRightController.text,
        footerLeft: _footerLeftController.text,
        footerCenter: _footerCenterController.text,
        footerRight: _footerRightController.text,
        fontSize: _fontSize,
        margin: _margin,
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
        title: 'Header & Footer Applied!',
        subtitle: 'Custom page markings stamped across $_pageCount pages.',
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
          content: Text('Failed to apply headers/footers: $e'),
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
        title: 'Header & Footer',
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
              icon: Icons.vertical_align_top_rounded,
              title: 'Add Headers & Footers to PDF',
              subtitle: 'Stamp customizable running headers, footers, dates, and dynamic page counters ({page} of {total}) across your document with precision alignment.',
              highlightPills: const [
                'Dynamic Macros',
                '3-Zone Alignment',
                'Custom Typography',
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
                  _buildHeaderSection(),
                  const SizedBox(height: 16),
                  _buildFooterSection(),
                  const SizedBox(height: 16),
                  _buildLivePreviewCard(),
                ],
              ),
            ),
          if (_selectedFile != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: 'Apply to All $_pageCount Pages',
                icon: Icons.check_circle_rounded,
                isLoading: _isProcessing,
                onPressed: _executeApply,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Applying Header & Footer',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildHeaderSection() {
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
            'Running Header',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          _buildZoneField('Header Left', _headerLeftController),
          const SizedBox(height: 8),
          _buildZoneField('Header Center', _headerCenterController),
          const SizedBox(height: 8),
          _buildZoneField('Header Right', _headerRightController),
        ],
      ),
    );
  }

  Widget _buildFooterSection() {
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
            'Running Footer',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          _buildZoneField('Footer Left', _footerLeftController),
          const SizedBox(height: 8),
          _buildZoneField('Footer Center', _footerCenterController),
          const SizedBox(height: 8),
          _buildZoneField('Footer Right', _footerRightController),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildMacroChip('{page}', 'Current Page'),
              _buildMacroChip('{total}', 'Total Pages'),
              _buildMacroChip('{date}', 'Today Date'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildZoneField(String label, TextEditingController ctrl) {
    return TextField(
      style: TextStyle(color: AppColors.textColor(context)),
      controller: ctrl,
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: AppColors.inputFillColor(context),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  Widget _buildMacroChip(String macro, String label) {
    return ActionChip(
      label: Text('$macro ($label)', style: const TextStyle(fontSize: 11)),
      backgroundColor: AppColors.primarySoft,
      labelStyle: const TextStyle(
        color: AppColors.primary,
        fontWeight: FontWeight.bold,
      ),
      onPressed: () {
        setState(() {
          _footerCenterController.text += ' $macro';
        });
      },
    );
  }

  Widget _buildLivePreviewCard() {
    final hL = _resolvePreview(_headerLeftController.text, 1);
    final hC = _resolvePreview(_headerCenterController.text, 1);
    final hR = _resolvePreview(_headerRightController.text, 1);
    final fL = _resolvePreview(_footerLeftController.text, 1);
    final fC = _resolvePreview(_footerCenterController.text, 1);
    final fR = _resolvePreview(_footerRightController.text, 1);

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
            'Page 1 Live Simulation',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            height: 140,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.borderColor(context)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      hL,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    Text(
                      hC,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                    Text(
                      hR,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
                const Center(
                  child: Text(
                    '[Document Page Body Content]',
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: Colors.grey,
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      fL,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    Text(
                      fC,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                    Text(
                      fR,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
