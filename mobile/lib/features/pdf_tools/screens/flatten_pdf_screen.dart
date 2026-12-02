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

/// Screen for permanently flattening form fields, widgets, and annotations into static vectors.
class FlattenPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const FlattenPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<FlattenPdfScreen> createState() => _FlattenPdfScreenState();
}

class _FlattenPdfScreenState extends State<FlattenPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  int _formFieldsCount = 0;
  int _annotationsCount = 0;
  bool _isAnalyzing = false;

  bool _isProcessing = false;
  double _processingProgress = 0.0;
  String _processingStep = '';

  final TextEditingController _outputTitleController = TextEditingController(
    text: 'Flattened_Document',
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
      _isAnalyzing = true;
    });

    int pCount = 0;
    int fCount = 0;
    int aCount = 0;

    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      pCount = doc.pages.count;
      try {
        fCount = doc.form.fields.count;
      } catch (_) {}
      for (int i = 0; i < pCount; i++) {
        try {
          aCount += doc.pages[i].annotations.count;
        } catch (_) {}
      }
      doc.dispose();
    } catch (_) {}

    if (mounted) {
      setState(() {
        _pageCount = pCount;
        _formFieldsCount = fCount;
        _annotationsCount = aCount;
        _isAnalyzing = false;
        _outputTitleController.text =
            '${name.replaceAll(".pdf", "")}_flattened';
      });
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Flatten',
      subtitle: 'Lock in form values, signatures, and annotations permanently.',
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

  Future<void> _executeFlatten() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Preparing flattening pipeline...';
    });

    try {
      final result = await FlattenPdfEngine.flattenPdf(
        file: _selectedFile!,
        outputTitle: _outputTitleController.text.trim().isNotEmpty
            ? _outputTitleController.text.trim()
            : null,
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
        title: 'PDF Flattened Successfully!',
        subtitle: 'All forms and annotations are now permanently baked into the document background.',
        documents: [result.document],
        executionTelemetry:
            'Processed $pageCount pages (${FileUtils.formatBytes(result.sizeBytes)})',
        onDone: () => Navigator.of(context).pop(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Flatten failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  int get pageCount => _pageCount;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: ToolAppBar(
        title: 'Flatten PDF',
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
              icon: Icons.layers_clear_rounded,
              title: 'Flatten PDF Forms & Annotations',
              subtitle: 'Convert fillable form fields, checkboxes, digital signatures, and comments into permanent, non-editable graphics. Essential for legal archiving, insurance submissions, and print readiness.',
              highlightPills: const [
                'Forms Baked In',
                'Lock Signatures',
                'Print Compatible',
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
                  _buildAnalysisCard(),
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
                label: 'Flatten Document ($_pageCount Pages)',
                icon: Icons.layers_clear_rounded,
                isLoading: _isProcessing,
                onPressed: _executeFlatten,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Flattening PDF Document',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildAnalysisCard() {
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
            'Interactive Elements Found',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          if (_isAnalyzing)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            )
          else ...[
            _buildRow(
              'Form Fields Detected',
              '$_formFieldsCount fields',
              Icons.text_fields_rounded,
            ),
            const Divider(height: 14),
            _buildRow(
              'Annotations Detected',
              '$_annotationsCount annotations',
              Icons.edit_note_rounded,
            ),
            const Divider(height: 14),
            _buildRow('Page Count', '$_pageCount pages', Icons.pages_rounded),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'All interactive values will be drawn directly onto the page canvas. No form editors or PDF viewers can modify the text after flattening.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.primary,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRow(String label, String value, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.textSecondaryColor(context)),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: AppColors.textColor(context),
          ),
        ),
      ],
    );
  }

  Widget _buildOutputTitleCard() {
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
            'Output Filename',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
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
              hintText: 'Document_flattened',
              hintStyle: TextStyle(
                color: AppColors.textSecondaryColor(context),
              ),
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
