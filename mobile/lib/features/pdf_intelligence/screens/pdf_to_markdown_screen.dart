import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../pdf_tools/widgets/local_vault_pdf_picker_modal.dart';
import '../../pdf_tools/widgets/pdf_source_selection_sheet.dart';
import '../../pdf_tools/widgets/pdf_success_result_sheet.dart';
import '../models/markdown_conversion_model.dart';
import '../services/ai_intelligence_api_service.dart';
import '../services/local_pdf_intelligence_service.dart';
import 'ai_document_history_screen.dart';

class PdfToMarkdownScreen extends StatefulWidget {
  final DocumentModel? initialDocument;

  const PdfToMarkdownScreen({super.key, this.initialDocument});

  @override
  State<PdfToMarkdownScreen> createState() => _PdfToMarkdownScreenState();
}

class _PdfToMarkdownScreenState extends State<PdfToMarkdownScreen>
    with SingleTickerProviderStateMixin {
  DocumentModel? _selectedDocument;
  Uint8List? _fileBytes;
  String? _fileName;
  int _fileSizeBytes = 0;

  bool _includePageBreaks = true;
  bool _detectTables = true;

  bool _isProcessing = false;
  String? _errorMessage;
  MarkdownConversionResult? _conversionResult;

  final TextEditingController _markdownTextController = TextEditingController();
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (widget.initialDocument != null) {
      _loadInitialDocument(widget.initialDocument!);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _markdownTextController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialDocument(DocumentModel doc) async {
    setState(() {
      _selectedDocument = doc;
      _fileName = doc.fileName.isNotEmpty ? doc.fileName : doc.title;
      _fileSizeBytes = doc.fileSizeBytes;
    });

    if (doc.storagePath != null && File(doc.storagePath!).existsSync()) {
      final bytes = await File(doc.storagePath!).readAsBytes();
      setState(() {
        _fileBytes = bytes;
      });
    }
  }

  Future<void> _pickFile() async {
    try {
      final choice = await PdfSourceSelectionSheet.show(
        context,
        title: 'Select PDF for Markdown',
      );
      if (choice == null || !mounted) return;

      if (choice == PdfSourceChoice.localVault) {
        final docs = await LocalVaultPdfPickerModal.show(context);
        if (docs != null && docs.isNotEmpty) {
          await _loadInitialDocument(docs.first);
        }
      } else {
        final pickedFiles = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pdf'],
        );

        if (pickedFiles.isNotEmpty) {
          final platformFile = pickedFiles.first;
          if (platformFile.path == null) return;
          final file = File(platformFile.path!);
          final bytes = await file.readAsBytes();
          final size = await file.length();

          setState(() {
            _selectedDocument = null;
            _fileBytes = bytes;
            _fileName = platformFile.name;
            _fileSizeBytes = size;
            _conversionResult = null;
            _errorMessage = null;
          });
        }
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to select PDF: $e';
      });
    }
  }

  Future<void> _executeConversion() async {
    if (_fileBytes == null && _selectedDocument == null) {
      setState(() {
        _errorMessage = 'Please select a PDF document first.';
      });
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _conversionResult = null;
    });

    try {
      MarkdownConversionResult result;
      // If we have fileBytes, we can also perform on-device extraction if desired or via backend
      if (_fileBytes != null) {
        // Try backend first; if offline, seamlessly fallback to on-device Syncfusion parser
        try {
          result = await AiIntelligenceApiService.convertToMarkdown(
            fileBytes: _fileBytes,
            fileName: _fileName,
            includePageBreaks: _includePageBreaks,
            detectTables: _detectTables,
          );
        } catch (_) {
          result = await LocalPdfIntelligenceService.convertToMarkdownOnDevice(
            _fileBytes!,
            _fileName ?? 'document.pdf',
            includePageBreaks: _includePageBreaks,
            detectTables: _detectTables,
          );
        }
      } else {
        result = await AiIntelligenceApiService.convertToMarkdown(
          documentId: _selectedDocument!.id,
          fileName: _fileName,
          includePageBreaks: _includePageBreaks,
          detectTables: _detectTables,
        );
      }

      setState(() {
        _conversionResult = result;
        _markdownTextController.text = result.markdown;
        _isProcessing = false;
      });
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _saveMarkdownToVault() async {
    if (_markdownTextController.text.trim().isEmpty) return;
    try {
      final file = await LocalPdfIntelligenceService.saveMarkdownFile(
        _markdownTextController.text,
        _fileName ?? 'converted_document',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved "${file.path.split('/').last}" to Local Vault!',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _exportToPdf() async {
    if (_markdownTextController.text.trim().isEmpty) return;
    try {
      final docModel = await LocalPdfIntelligenceService.exportTextToPdf(
        title:
            '${_fileName?.replaceAll('.pdf', '') ?? 'Document'} (Markdown Export)',
        subtitle: 'Exported from Markdown source • Vertex Docs PDF Engine',
        textContent: _markdownTextController.text,
      );

      if (mounted) {
        context.read<DocumentProvider>().loadDocuments();
        PdfSuccessResultSheet.show(
          context,
          document: docModel,
          pageCount: 1,
          toolTitle: 'PDF to Markdown',
          originalFileName: _fileName,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to export PDF: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _copyMarkdown() {
    Clipboard.setData(ClipboardData(text: _markdownTextController.text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Markdown copied to clipboard!'),
        backgroundColor: AppColors.textColor(context),
      ),
    );
  }

  void _shareMarkdown() {
    SharePlus.instance.share(
      ShareParams(
        text: _markdownTextController.text,
        subject: '${_fileName ?? 'Document'} - Markdown',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text(
          'PDF to Markdown',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textColor(context),
        elevation: 0.5,
        actions: [
          IconButton(
            icon: const Icon(Icons.history_rounded, color: AppColors.primary),
            tooltip: 'AI Document History',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (ctx) => const AiDocumentHistoryScreen(
                    initialFilter: 'CONVERSION',
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildFileSelectorCard(),
            const SizedBox(height: 16),
            _buildOptionsCard(),
            const SizedBox(height: 16),
            _buildSubmitButton(),
            if (_errorMessage != null) ...[
              const SizedBox(height: 16),
              _buildErrorCard(),
            ],
            if (_conversionResult != null) ...[
              const SizedBox(height: 20),
              _buildEditorAndPreviewCard(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFileSelectorCard() {
    final hasFile = _fileName != null;
    final sizeKb = (_fileSizeBytes / 1024).toStringAsFixed(1);

    return Material(
      color: AppColors.surfaceCardColor(context),
      borderRadius: BorderRadius.circular(18),
      elevation: 1,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.borderColor(context)),
        ),
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.lightPurple,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.code_rounded,
                color: AppColors.primary,
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasFile ? _fileName! : 'Select PDF to Convert',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: AppColors.textColor(context),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    hasFile
                        ? '$sizeKb KB • Local / Cloud Vault'
                        : 'Extract headings, lists, tables & code',
                    style: TextStyle(
                      color: AppColors.textSecondaryColor(context),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: _pickFile,
              icon: Icon(
                hasFile ? Icons.refresh_rounded : Icons.upload_file_rounded,
                size: 18,
              ),
              label: Text(hasFile ? 'Change' : 'Browse'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
                textStyle: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionsCard() {
    return Material(
      color: AppColors.surfaceCardColor(context),
      borderRadius: BorderRadius.circular(18),
      elevation: 1,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.borderColor(context)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Include Page Break Markers',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              subtitle: Text(
                'Inserts "--- Page X ---" dividers between pages',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              value: _includePageBreaks,
              activeThumbColor: AppColors.primary,
              onChanged: (val) => setState(() => _includePageBreaks = val),
            ),
            const Divider(height: 1),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Detect & Format Tables',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              subtitle: Text(
                'Converts tabular columns into GitHub Flavored Markdown tables',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              value: _detectTables,
              activeThumbColor: AppColors.primary,
              onChanged: (val) => setState(() => _detectTables = val),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubmitButton() {
    return ElevatedButton.icon(
      onPressed: _isProcessing ? null : _executeConversion,
      icon: _isProcessing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(Icons.transform_rounded, size: 20),
      label: Text(
        _isProcessing ? 'Extracting Structure...' : 'Convert PDF to Markdown',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 1.5,
      ),
    );
  }

  Widget _buildErrorCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppColors.error,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage!,
              style: const TextStyle(color: AppColors.error, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditorAndPreviewCard() {
    final res = _conversionResult!;

    return Material(
      color: AppColors.surfaceCardColor(context),
      borderRadius: BorderRadius.circular(18),
      elevation: 1.5,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.borderColor(context)),
        ),
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Stats pills
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _buildStatBadge(
                  Icons.article_rounded,
                  '${res.pageCount} Pages',
                ),
                _buildStatBadge(
                  Icons.title_rounded,
                  '${res.headingCount} Headings',
                ),
                _buildStatBadge(
                  Icons.table_chart_rounded,
                  '${res.tableCount} Tables',
                ),
                _buildStatBadge(Icons.notes_rounded, '${res.wordCount} Words'),
              ],
            ),
            if (res.unprocessablePages.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.warning.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: AppColors.warning,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pages ${res.unprocessablePages.join(', ')} contained minimal text and may be scanned images.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),

            // Tab bar (Editor vs Rendered Preview)
            TabBar(
              controller: _tabController,
              labelColor: AppColors.primary,
              unselectedLabelColor: AppColors.textSecondaryColor(context),
              indicatorColor: AppColors.primary,
              tabs: const [
                Tab(
                  icon: Icon(Icons.edit_note_rounded, size: 18),
                  text: 'Source Editor',
                ),
                Tab(
                  icon: Icon(Icons.visibility_rounded, size: 18),
                  text: 'Rendered Preview',
                ),
              ],
            ),
            const SizedBox(height: 12),

            SizedBox(
              height: 320,
              child: TabBarView(
                controller: _tabController,
                children: [
                  // 1. Source Editor (Editable)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMutedColor(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.borderColor(context)),
                    ),
                    child: TextField(
                      controller: _markdownTextController,
                      maxLines: null,
                      expands: true,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        height: 1.4,
                        color: AppColors.textColor(context),
                      ),
                      decoration: const InputDecoration.collapsed(
                        hintText: 'Markdown source...',
                      ),
                    ),
                  ),

                  // 2. Rendered Preview
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMutedColor(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.borderColor(context)),
                    ),
                    child: SingleChildScrollView(
                      child: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _markdownTextController,
                        builder: (ctx, val, _) {
                          return MarkdownBody(
                            data: val.text,
                            styleSheet:
                                MarkdownStyleSheet.fromTheme(Theme.of(context))
                                    .copyWith(
                                      p: TextStyle(
                                        fontSize: 13,
                                        height: 1.5,
                                        color: AppColors.textColor(context),
                                      ),
                                      h1: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textColor(context),
                                      ),
                                      h2: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textColor(context),
                                      ),
                                    ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Toolbar
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: _saveMarkdownToVault,
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: const Text('Save .md File'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _exportToPdf,
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                  label: const Text('Export to PDF'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textColor(context),
                    side: BorderSide(color: AppColors.borderColor(context)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _copyMarkdown,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textColor(context),
                    side: BorderSide(color: AppColors.borderColor(context)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _shareMarkdown,
                  icon: const Icon(
                    Icons.share_rounded,
                    size: 20,
                    color: AppColors.primary,
                  ),
                  tooltip: 'Share Markdown',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatBadge(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.lightPurple,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppColors.primary),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}
