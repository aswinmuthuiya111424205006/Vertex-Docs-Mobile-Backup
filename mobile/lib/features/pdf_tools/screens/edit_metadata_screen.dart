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

/// Screen for inspecting, editing, and wiping PDF document metadata fields.
class EditMetadataScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const EditMetadataScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<EditMetadataScreen> createState() => _EditMetadataScreenState();
}

class _EditMetadataScreenState extends State<EditMetadataScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _authorController = TextEditingController();
  final TextEditingController _subjectController = TextEditingController();
  final TextEditingController _keywordsController = TextEditingController();
  final TextEditingController _creatorController = TextEditingController();
  final TextEditingController _producerController = TextEditingController();

  DateTime? _creationDate;
  DateTime? _modificationDate;
  bool _isLoadingMetadata = false;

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
    _titleController.dispose();
    _authorController.dispose();
    _subjectController.dispose();
    _keywordsController.dispose();
    _creatorController.dispose();
    _producerController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _isLoadingMetadata = true;
    });

    int pCount = 0;
    try {
      final doc = sf.PdfDocument(inputBytes: file.readAsBytesSync());
      pCount = doc.pages.count;
      doc.dispose();
    } catch (_) {}

    final meta = await EditMetadataEngine.readMetadata(file);

    if (mounted) {
      setState(() {
        _pageCount = pCount;
        _titleController.text = meta.title;
        _authorController.text = meta.author;
        _subjectController.text = meta.subject;
        _keywordsController.text = meta.keywords;
        _creatorController.text = meta.creator;
        _producerController.text = meta.producer;
        _creationDate = meta.creationDate;
        _modificationDate = meta.modificationDate;
        _isLoadingMetadata = false;
      });
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Edit Metadata',
      subtitle: 'View and edit document title, author, subject, and keywords.',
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

  void _clearAllFields() {
    setState(() {
      _titleController.clear();
      _authorController.clear();
      _subjectController.clear();
      _keywordsController.clear();
      _creatorController.clear();
      _producerController.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('All metadata fields cleared.')),
    );
  }

  Future<void> _executeSaveMetadata() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingProgress = 0.05;
      _processingStep = 'Updating document metadata...';
    });

    try {
      final updatedMeta = PdfMetadataModel(
        title: _titleController.text.trim(),
        author: _authorController.text.trim(),
        subject: _subjectController.text.trim(),
        keywords: _keywordsController.text.trim(),
        creator: _creatorController.text.trim(),
        producer: _producerController.text.trim(),
      );

      final result = await EditMetadataEngine.saveMetadata(
        file: _selectedFile!,
        metadata: updatedMeta,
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
        title: 'Metadata Saved!',
        subtitle: 'Document properties updated and saved to Local Vault.',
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
          content: Text('Failed to update metadata: $e'),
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
        title: 'Edit PDF Metadata',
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
              icon: Icons.info_outline_rounded,
              title: 'Edit PDF Metadata & Properties',
              subtitle: 'View, customize, or wipe internal PDF properties including Title, Author, Subject, Keywords, Creator application, and Producer engine.',
              highlightPills: const [
                'Full Metadata Editor',
                'Privacy Stripping',
                'SEO & Catalog Ready',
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
                  if (_isLoadingMetadata)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(
                          color: AppColors.primary,
                        ),
                      ),
                    )
                  else ...[
                    _buildFieldsCard(),
                    const SizedBox(height: 16),
                    _buildReadonlyInfoCard(),
                  ],
                ],
              ),
            ),
          if (_selectedFile != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: 'Save Updated Metadata',
                icon: Icons.save_rounded,
                isLoading: _isProcessing,
                onPressed: _executeSaveMetadata,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Writing PDF Metadata',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildFieldsCard() {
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
                'Document Information',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textColor(context),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _clearAllFields,
                icon: const Icon(
                  Icons.clear_all_rounded,
                  size: 16,
                  color: AppColors.error,
                ),
                label: const Text(
                  'Wipe All',
                  style: TextStyle(fontSize: 12, color: AppColors.error),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildTextField(
            'Document Title',
            _titleController,
            'e.g. Quarterly Financial Report',
          ),
          const SizedBox(height: 10),
          _buildTextField(
            'Author / Creator',
            _authorController,
            'e.g. Jane Doe, CPA',
          ),
          const SizedBox(height: 10),
          _buildTextField(
            'Subject / Summary',
            _subjectController,
            'e.g. Q4 2024 Audited Balance Sheet',
          ),
          const SizedBox(height: 10),
          _buildTextField(
            'Keywords (Comma-separated)',
            _keywordsController,
            'e.g. finance, audit, 2024, tax',
          ),
          const SizedBox(height: 10),
          _buildTextField(
            'Application / Creator',
            _creatorController,
            'e.g. Vertex Docs Mobile',
          ),
          const SizedBox(height: 10),
          _buildTextField(
            'PDF Producer',
            _producerController,
            'e.g. Syncfusion PDF Library',
          ),
        ],
      ),
    );
  }

  Widget _buildTextField(
    String label,
    TextEditingController ctrl,
    String hint,
  ) {
    return TextField(
      style: TextStyle(color: AppColors.textColor(context)),
      controller: ctrl,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: AppColors.inputFillColor(context),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
    );
  }

  Widget _buildReadonlyInfoCard() {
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
            'Timestamps & System Properties',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 12),
          _buildInfoRow(
            'Created Date',
            _creationDate != null
                ? _creationDate.toString().split('.')[0]
                : 'Not specified',
          ),
          const Divider(height: 12),
          _buildInfoRow(
            'Modified Date',
            _modificationDate != null
                ? _modificationDate.toString().split('.')[0]
                : 'Not specified',
          ),
          const Divider(height: 12),
          _buildInfoRow('Page Count', '$_pageCount pages'),
          const Divider(height: 12),
          _buildInfoRow('File Size', FileUtils.formatBytes(_fileSize)),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textColor(context),
          ),
        ),
      ],
    );
  }
}
