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
import '../../pdf_tools/widgets/pdf_success_result_sheet.dart';
import '../models/ai_summary_model.dart';
import '../services/ai_intelligence_api_service.dart';
import '../services/local_pdf_intelligence_service.dart';
import 'ai_document_history_screen.dart';

class AiPdfSummarizerScreen extends StatefulWidget {
  final DocumentModel? initialDocument;

  const AiPdfSummarizerScreen({super.key, this.initialDocument});

  @override
  State<AiPdfSummarizerScreen> createState() => _AiPdfSummarizerScreenState();
}

class _AiPdfSummarizerScreenState extends State<AiPdfSummarizerScreen> {
  DocumentModel? _selectedDocument;
  Uint8List? _fileBytes;
  String? _fileName;
  int _fileSizeBytes = 0;

  SummaryMode _selectedMode = SummaryMode.executive;
  final TextEditingController _customInstructionController =
      TextEditingController();

  bool _isProcessing = false;
  String _processingStep = 'Preparing document...';
  String? _errorMessage;

  AiSummaryResult? _summaryResult;

  @override
  void initState() {
    super.initState();
    if (widget.initialDocument != null) {
      _loadInitialDocument(widget.initialDocument!);
    }
  }

  @override
  void dispose() {
    _customInstructionController.dispose();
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
          _selectedDocument = null; // direct local pick
          _fileBytes = bytes;
          _fileName = platformFile.name;
          _fileSizeBytes = size;
          _summaryResult = null;
          _errorMessage = null;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to select PDF: $e';
      });
    }
  }

  Future<void> _executeSummarization() async {
    if (_fileBytes == null && _selectedDocument == null) {
      setState(() {
        _errorMessage = 'Please select a PDF document first.';
      });
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _summaryResult = null;
      _processingStep = 'Extracting and cleaning PDF text...';
    });

    try {
      setState(() {
        _processingStep = 'Segmenting page-aware context chunks...';
      });

      final result = await AiIntelligenceApiService.summarize(
        fileBytes: _fileBytes,
        fileName: _fileName,
        documentId: _selectedDocument?.id,
        mode: _selectedMode,
        customInstruction: _selectedMode == SummaryMode.custom
            ? _customInstructionController.text.trim()
            : null,
      );

      setState(() {
        _summaryResult = result;
        _isProcessing = false;
      });
    } catch (e) {
      setState(() {
        _isProcessing = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _exportToPdf() async {
    if (_summaryResult == null) return;
    try {
      final docModel = await LocalPdfIntelligenceService.exportTextToPdf(
        title:
            '${_summaryResult!.documentTitle} - ${_selectedMode.label} Summary',
        subtitle:
            'Vertex AI Document Intelligence Synthesis • Generated on ${DateTime.now().toLocal()}',
        textContent: _summaryResult!.summary,
        keyTopics: _summaryResult!.keyTopics,
      );

      if (mounted) {
        context.read<DocumentProvider>().loadDocuments();
        PdfSuccessResultSheet.show(
          context,
          document: docModel,
          pageCount: 1,
          toolTitle: 'AI PDF Summarizer',
          originalFileName: _selectedDocument?.fileName ?? _fileName,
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

  Future<void> _exportToMarkdown() async {
    if (_summaryResult == null) return;
    try {
      final file = await LocalPdfIntelligenceService.saveMarkdownFile(
        _summaryResult!.summary,
        '${_summaryResult!.documentTitle}_summary',
      );
      if (mounted) {
        context.read<DocumentProvider>().loadDocuments();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved Markdown to Local Vault (${file.path.split('/').last})!',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save Markdown: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _copyToClipboard() {
    if (_summaryResult == null) return;
    Clipboard.setData(ClipboardData(text: _summaryResult!.summary));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Summary copied to clipboard!'),
        backgroundColor: AppColors.textColor(context),
      ),
    );
  }

  void _shareSummary() {
    if (_summaryResult == null) return;
    SharePlus.instance.share(
      ShareParams(
        text:
            '${_summaryResult!.documentTitle} Summary:\n\n${_summaryResult!.summary}',
        subject: '${_summaryResult!.documentTitle} - Summary',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text(
          'AI PDF Summarizer',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: AppColors.surfaceColor(context),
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
                    initialFilter: 'SUMMARIZATION',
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
            _buildModeSelector(),
            if (_selectedMode == SummaryMode.custom) ...[
              const SizedBox(height: 12),
              _buildCustomInstructionField(),
            ],
            const SizedBox(height: 20),
            _buildSubmitButton(),
            if (_isProcessing) ...[
              const SizedBox(height: 24),
              _buildProcessingIndicator(),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: 16),
              _buildErrorCard(),
            ],
            if (_summaryResult != null) ...[
              const SizedBox(height: 24),
              _buildResultCard(),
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
      borderRadius: BorderRadius.circular(16),
      elevation: 1,
      shadowColor: Colors.black12,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.picture_as_pdf_rounded,
                    color: AppColors.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasFile ? _fileName! : 'Select PDF Document',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: AppColors.textColor(context),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasFile
                            ? '$sizeKb KB • Ready for AI extraction'
                            : 'From Local Vault or Device Storage',
                        style: TextStyle(
                          color: Colors.grey.shade600,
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
          ],
        ),
      ),
    );
  }

  Widget _buildModeSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Summarization Mode',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14,
            color: AppColors.textColor(context),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: SummaryMode.values.map((mode) {
            final isSelected = _selectedMode == mode;
            return ChoiceChip(
              label: Text(mode.label),
              selected: isSelected,
              onSelected: (selected) {
                if (selected) {
                  setState(() {
                    _selectedMode = mode;
                  });
                }
              },
              selectedColor: AppColors.primary,
              backgroundColor: Colors.white,
              labelStyle: TextStyle(
                color: isSelected ? Colors.white : AppColors.textColor(context),
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: isSelected ? AppColors.primary : Colors.grey.shade300,
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          _selectedMode.description,
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey.shade600,
            fontStyle: FontStyle.italic,
          ),
        ),
      ],
    );
  }

  Widget _buildCustomInstructionField() {
    return TextField(
      style: TextStyle(color: AppColors.textColor(context)),
      controller: _customInstructionController,
      maxLines: 2,
      decoration: InputDecoration(
        labelText: 'Custom Instruction',
        hintText: 'e.g. Focus on risks and financial liabilities...',
        filled: true,
        fillColor: AppColors.inputFillColor(context),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.primary, width: 2),
        ),
      ),
    );
  }

  Widget _buildSubmitButton() {
    return ElevatedButton.icon(
      onPressed: _isProcessing ? null : _executeSummarization,
      icon: _isProcessing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(Icons.auto_awesome_rounded, size: 20),
      label: Text(
        _isProcessing ? 'Processing AI Pipeline...' : 'Generate AI Summary',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 2,
      ),
    );
  }

  Widget _buildProcessingIndicator() {
    return Material(
      color: AppColors.surfaceCardColor(context),
      borderRadius: BorderRadius.circular(16),
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            const LinearProgressIndicator(
              color: AppColors.primary,
              backgroundColor: Color(0xFFE0E7FF),
            ),
            const SizedBox(height: 16),
            Text(
              _processingStep,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textColor(context),
                fontSize: 13,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              'PDF → Text Extraction → Page Chunking → AI Synthesis',
              style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorCard() {
    return Material(
      color: const Color(0xFFFEF2F2),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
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
                style: const TextStyle(
                  color: AppColors.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard() {
    final res = _summaryResult!;
    final durationSec = (res.durationMs / 1000).toStringAsFixed(1);

    return Material(
      color: AppColors.surfaceCardColor(context),
      borderRadius: BorderRadius.circular(18),
      elevation: 1.5,
      shadowColor: Colors.black12,
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Bar
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        res.documentTitle,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: AppColors.textColor(context),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${res.totalPages} pages processed • ${durationSec}s duration',
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _selectedMode.label.toUpperCase(),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),

            // Key Topics Chips
            if (res.keyTopics.isNotEmpty) ...[
              Text(
                'Key Topics',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: AppColors.textColor(context),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: res.keyTopics.map((topic) {
                  return Chip(
                    label: Text(
                      topic,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                    backgroundColor: const Color(0xFFF3F0FF),
                    side: const BorderSide(color: Color(0xFFE9D5FF)),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
            ],

            // Markdown Summary
            Text(
              'Summary Overview',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.elevatedSurfaceColor(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: MarkdownBody(
                data: res.summary,
                styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context))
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
                      listBullet: TextStyle(
                        fontSize: 13,
                        color: AppColors.primaryColor(context),
                      ),
                    ),
              ),
            ),

            // Important Findings
            if (res.importantFindings.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Important Findings',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: AppColors.textColor(context),
                ),
              ),
              const SizedBox(height: 8),
              ...res.importantFindings.map((finding) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6.0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.success,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          finding,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondaryColor(context),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],

            // Conclusion
            if (res.conclusion.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFBFDBFE)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.lightbulb_rounded,
                      color: Color(0xFF2563EB),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Strategic Conclusion',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: Color(0xFF1E40AF),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            res.conclusion,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF1E3A8A),
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Page References
            if (res.pageReferences.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: res.pageReferences.map((ref) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.secondaryCardColor(context),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: Text(
                      'Page ${ref.page}: ${ref.topic}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF475569),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],

            const SizedBox(height: 20),

            // Action Toolbar
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _copyToClipboard,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textColor(context),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _exportToPdf,
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                  label: const Text('Export PDF'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _exportToMarkdown,
                  icon: const Icon(Icons.code_rounded, size: 16),
                  label: const Text('Export .md'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _shareSummary,
                  icon: Icon(
                    Icons.share_rounded,
                    color: AppColors.textColor(context),
                    size: 20,
                  ),
                  tooltip: 'Share Summary',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
