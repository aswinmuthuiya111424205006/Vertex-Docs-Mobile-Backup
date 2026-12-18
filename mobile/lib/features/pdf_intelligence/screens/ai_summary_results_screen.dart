import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../documents/providers/document_provider.dart';
import '../../pdf_tools/widgets/pdf_success_result_sheet.dart';
import '../models/ai_summary_model.dart';
import '../services/ai_intelligence_api_service.dart';
import '../services/local_pdf_intelligence_service.dart';
import 'ask_ai_document_screen.dart';

class AiSummaryResultsScreen extends StatefulWidget {
  final AiSummaryResult result;
  final List<ExtractedPdfPage> extractedPages;
  final VoidCallback? onRegenerate;

  const AiSummaryResultsScreen({
    super.key,
    required this.result,
    required this.extractedPages,
    this.onRegenerate,
  });

  @override
  State<AiSummaryResultsScreen> createState() => _AiSummaryResultsScreenState();
}

class _AiSummaryResultsScreenState extends State<AiSummaryResultsScreen> {
  bool _isExporting = false;

  void _copySummary() {
    Clipboard.setData(ClipboardData(text: widget.result.summary));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Summary copied to clipboard'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  void _shareSummary() {
    SharePlus.instance.share(
      ShareParams(
        text: '${widget.result.documentTitle} — AI Summary\n\n${widget.result.summary}',
        subject: '${widget.result.documentTitle} - Summary',
      ),
    );
  }

  Future<void> _exportPdfAndSave({required bool showSheet}) async {
    setState(() => _isExporting = true);
    try {
      final docModel = await LocalPdfIntelligenceService.exportTextToPdf(
        title: '${widget.result.documentTitle} - Summary',
        subtitle:
            'Vertex Docs AI Summary (${widget.result.language}) • ${widget.result.totalPages} page(s)',
        textContent: widget.result.summary,
        keyTopics: widget.result.keyTopics,
      );
      if (!mounted) return;
      await context.read<DocumentProvider>().loadDocuments();
      if (!mounted) return;
      if (showSheet) {
        PdfSuccessResultSheet.show(
          context,
          document: docModel,
          pageCount: 1,
          toolTitle: 'AI PDF Summarizer',
          originalFileName: widget.result.documentTitle,
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved "${docModel.fileName}" to Vertex Docs Vault'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportDocx() async {
    setState(() => _isExporting = true);
    try {
      final bytes = await AiIntelligenceApiService.exportSummaryBytes(
        documentTitle: widget.result.documentTitle,
        summaryText: widget.result.summary,
        keyFindings: widget.result.importantFindings,
        conclusion: widget.result.conclusion,
        format: 'DOCX',
      );
      final safeBase = widget.result.documentTitle
          .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_');
      final fileName = '${safeBase}_summary.docx';
      final savedFile = await LocalStorageService.writeBytesToManagedVault(
        targetFileName: fileName,
        bytes: bytes,
      );
      if (!mounted) return;
      await context.read<DocumentProvider>().loadDocuments();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exported DOCX: ${savedFile.file.path.split(Platform.pathSeparator).last}'),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('DOCX export failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportTxt() async {
    setState(() => _isExporting = true);
    try {
      final safeBase = widget.result.documentTitle
          .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_');
      final fileName = '${safeBase}_summary.txt';
      final bytes = Uint8List.fromList(utf8.encode(widget.result.summary));
      final savedFile = await LocalStorageService.writeBytesToManagedVault(
        targetFileName: fileName,
        bytes: bytes,
      );
      if (!mounted) return;
      await context.read<DocumentProvider>().loadDocuments();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exported TXT: ${savedFile.file.path.split(Platform.pathSeparator).last}'),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('TXT export failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _openAskAi() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AskAiDocumentScreen(
          documentTitle: widget.result.documentTitle,
          jobId: widget.result.jobId,
          pages: widget.extractedPages,
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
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
              Icon(icon, color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final res = widget.result;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: const Text(
          'Summary Results',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: AppColors.surfaceColor(context),
        foregroundColor: AppColors.textColor(context),
        elevation: 0.5,
        actions: [
          IconButton(
            tooltip: 'Copy summary',
            icon: const Icon(Icons.copy_rounded),
            onPressed: _copySummary,
          ),
          IconButton(
            tooltip: 'Share summary',
            icon: const Icon(Icons.share_rounded),
            onPressed: _shareSummary,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header stats card
            Container(
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    res.documentTitle,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _MetaChip(label: '${res.totalPages} page(s)'),
                      _MetaChip(label: '${res.length} • ${res.summaryType}'),
                      _MetaChip(label: res.language),
                      if (res.extractionQuality != null)
                        _MetaChip(
                          label: '${res.extractionQuality!.wordCount} words',
                        ),
                      if ((res.extractionQuality?.ocrProcessedPages ?? 0) > 0)
                        _MetaChip(
                          label:
                              'OCR: ${res.extractionQuality!.ocrProcessedPages} page(s)',
                        ),
                    ],
                  ),
                ],
              ),
            ),

            if (res.partialDisclosure != null)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.orange,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        res.partialDisclosure!,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textColor(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            if (res.overview.isNotEmpty)
              _buildSectionCard(
                title: 'Document Overview',
                icon: Icons.info_outline_rounded,
                child: SelectableText(
                  res.overview,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),

            _buildSectionCard(
              title: 'Executive Summary',
              icon: Icons.summarize_rounded,
              child: MarkdownBody(
                data: res.executiveSummary.isNotEmpty
                    ? res.executiveSummary
                    : res.summary,
                selectable: true,
              ),
            ),

            if (res.importantFindings.isNotEmpty)
              _buildSectionCard(
                title: 'Key Findings',
                icon: Icons.lightbulb_outline_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: res.importantFindings
                      .map(
                        (f) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '• ',
                                style: TextStyle(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Expanded(
                                child: SelectableText(
                                  f,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.4,
                                    color: AppColors.textColor(context),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),

            if (res.chapterSummaries.isNotEmpty)
              _buildSectionCard(
                title: 'Chapter-wise Summary',
                icon: Icons.menu_book_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: res.chapterSummaries
                      .map(
                        (c) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${c.chapterTitle} (${c.pageRange})',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              SelectableText(
                                c.summary,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.4,
                                  color: AppColors.textColor(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),

            if (res.importantDefinitions.isNotEmpty)
              _buildSectionCard(
                title: 'Important Definitions',
                icon: Icons.book_outlined,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: res.importantDefinitions
                      .map(
                        (d) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SelectableText.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${d.term}: ',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textColor(context),
                                  ),
                                ),
                                TextSpan(
                                  text:
                                      '${d.definition}${d.page != null ? ' [Page ${d.page}]' : ''}',
                                  style: TextStyle(
                                    color: AppColors.textColor(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),

            if (res.importantQuestions.isNotEmpty)
              _buildSectionCard(
                title: 'Important Questions',
                icon: Icons.help_outline_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: List.generate(res.importantQuestions.length, (i) {
                    final q = res.importantQuestions[i];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${i + 1}. ${q.question}${q.page != null ? ' [Page ${q.page}]' : ''}',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textColor(context),
                            ),
                          ),
                          if (q.answerHint != null &&
                              q.answerHint!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Answer: ${q.answerHint}',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
                ),
              ),

            if (res.conclusion.isNotEmpty)
              _buildSectionCard(
                title: 'Conclusions',
                icon: Icons.check_circle_outline_rounded,
                child: SelectableText(
                  res.conclusion,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),

            if (res.pageReferences.isNotEmpty)
              _buildSectionCard(
                title: 'Source Page References',
                icon: Icons.find_in_page_rounded,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: res.pageReferences
                      .map(
                        (p) => Chip(
                          backgroundColor: AppColors.primary.withValues(
                            alpha: 0.1,
                          ),
                          label: Text(
                            'Page ${p.page}: ${p.topic}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),

            const SizedBox(height: 8),
            // Primary Ask AI & Regenerate actions
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _openAskAi,
                    icon: const Icon(Icons.chat_bubble_outline_rounded),
                    label: const Text('Ask AI about Document'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                if (widget.onRegenerate != null) ...[
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onRegenerate!();
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Regenerate'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primary),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ],
            ),

            const SizedBox(height: 12),
            // Export & Save actions
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _isExporting ? null : _copySummary,
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy'),
                ),
                OutlinedButton.icon(
                  onPressed: _isExporting ? null : _shareSummary,
                  icon: const Icon(Icons.share_rounded, size: 18),
                  label: const Text('Share'),
                ),
                OutlinedButton.icon(
                  onPressed: _isExporting
                      ? null
                      : () => _exportPdfAndSave(showSheet: true),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: const Text('Export PDF'),
                ),
                OutlinedButton.icon(
                  onPressed: _isExporting ? null : _exportDocx,
                  icon: const Icon(Icons.description_rounded, size: 18),
                  label: const Text('Export DOCX'),
                ),
                OutlinedButton.icon(
                  onPressed: _isExporting ? null : _exportTxt,
                  icon: const Icon(Icons.text_snippet_rounded, size: 18),
                  label: const Text('Export TXT'),
                ),
                OutlinedButton.icon(
                  onPressed: _isExporting
                      ? null
                      : () => _exportPdfAndSave(showSheet: false),
                  icon: const Icon(Icons.save_alt_rounded, size: 18),
                  label: const Text('Save to Vertex Docs'),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final String label;
  const _MetaChip({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: AppColors.textColor(context),
        ),
      ),
    );
  }
}
