import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/utils/date_formatter.dart';
import '../../documents/models/document_model.dart';
import '../../editor/screens/word_editor_screen.dart';
import '../../editor/services/docx_import_service.dart';

/// Screen for previewing Microsoft Word (.docx) documents in JM Doxs.
///
/// Features:
/// - Real-time on-device extraction from genuine OpenXML DOCX files
/// - Preserves headings, lists, paragraphs, and tabular structures
/// - Clean loading state with visual feedback
/// - Direct "Open in Word-Style Editor" routing with zero content loss
/// - Secondary "Open with Another App" fallback
class WordPreviewScreen extends StatefulWidget {
  final DocumentModel document;
  final File? initialFile;

  const WordPreviewScreen({
    super.key,
    required this.document,
    this.initialFile,
  });

  @override
  State<WordPreviewScreen> createState() => _WordPreviewScreenState();
}

class _WordPreviewScreenState extends State<WordPreviewScreen> {
  bool _isLoading = false;
  String? _errorMessage;
  ParsedDocxDocument? _parsedDoc;
  String _displayContent = '';
  File? _file;

  @override
  void initState() {
    super.initState();
    _file =
        widget.initialFile ??
        (widget.document.storagePath != null &&
                widget.document.storagePath!.isNotEmpty
            ? File(widget.document.storagePath!)
            : null);

    final initialText = widget.document.content?.trim() ?? '';
    if (initialText.isNotEmpty) {
      _displayContent = initialText;
    }

    _loadContent();
  }

  Future<void> _loadContent() async {
    final file = _file;
    if (file == null || !file.existsSync()) {
      if (_displayContent.isEmpty) {
        setState(() {
          _errorMessage = 'File does not exist on device storage.';
        });
      }
      return;
    }

    // If we don't have parsed content yet, show spinner
    if (_parsedDoc == null) {
      setState(() => _isLoading = true);
    }

    try {
      final parsed = await DocxImportService.importDocxFile(file);
      if (!mounted) return;

      if (parsed.isValid &&
          (parsed.fullText.isNotEmpty ||
              (parsed.primaryTable != null &&
                  parsed.primaryTable!.isNotEmpty))) {
        setState(() {
          _parsedDoc = parsed;
          _displayContent = parsed.fullText;
          _isLoading = false;
          _errorMessage = null;
        });
      } else {
        setState(() {
          _isLoading = false;
          if (_displayContent.isEmpty) {
            _errorMessage =
                parsed.errorMessage ??
                'Document contains no readable text content.';
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        if (_displayContent.isEmpty) {
          _errorMessage = 'Could not parse Word document: $e';
        }
      });
    }
  }

  void _openInEditor() {
    final updatedDoc = widget.document.copyWith(
      title: _parsedDoc?.title.isNotEmpty == true
          ? _parsedDoc!.title
          : widget.document.title,
      content: _displayContent,
      storagePath: _file?.path ?? widget.document.storagePath,
    );

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) =>
            WordEditorScreen(initialDocument: updatedDoc, initialFile: _file),
      ),
    );
  }

  Future<void> _shareDocument() async {
    final file = _file;
    if (file != null && file.existsSync()) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, name: widget.document.fileName)],
          text: widget.document.title,
        ),
      );
    } else {
      await SharePlus.instance.share(
        ShareParams(text: '${widget.document.title}\n\n$_displayContent'),
      );
    }
  }

  Future<void> _openWithAnotherApp() async {
    final file = _file;
    if (file != null && file.existsSync()) {
      await UniversalDocumentOpener.openWithAnotherApp(
        context,
        file: file,
        title: widget.document.title,
        document: widget.document,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('File is not stored locally.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.document;
    final title = _parsedDoc?.title.isNotEmpty == true
        ? _parsedDoc!.title
        : doc.title;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppColors.surfaceColor(context),
        foregroundColor: AppColors.textPrimary,
        elevation: 0.5,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Edit in Word-Style Editor',
            icon: const Icon(Icons.edit_note_rounded, color: AppColors.primary),
            onPressed: _openInEditor,
          ),
          IconButton(
            tooltip: 'Share Document',
            icon: const Icon(Icons.share_outlined),
            onPressed: _shareDocument,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (val) {
              if (val == 'external') {
                _openWithAnotherApp();
              } else if (val == 'reload') {
                _loadContent();
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'external',
                child: Row(
                  children: [
                    Icon(Icons.open_in_new_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('Open with another app'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'reload',
                child: Row(
                  children: [
                    Icon(Icons.refresh_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('Reload from disk'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Word Banner Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0A000000),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(
                      Icons.description_rounded,
                      color: AppColors.primary,
                      size: 36,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    doc.fileName,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildChip(Icons.data_usage_rounded, doc.formattedSize),
                      if (_parsedDoc != null) ...[
                        _buildChip(
                          Icons.auto_stories_rounded,
                          '${_parsedDoc!.pageCount} Page${_parsedDoc!.pageCount > 1 ? "s" : ""}',
                        ),
                        _buildChip(
                          Icons.text_fields_rounded,
                          '${_parsedDoc!.wordCount} Words',
                        ),
                      ] else ...[
                        _buildChip(
                          Icons.edit_document,
                          doc.isLocalDraft ? 'Editable Draft' : 'Word Doc',
                        ),
                      ],
                      _buildChip(
                        Icons.calendar_today_rounded,
                        DateFormatter.formatShortDate(doc.updatedAt),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Formatted Document Page Preview
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x06000000),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Document Preview',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'WORD FORMAT',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  if (_isLoading)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 36.0),
                      child: Center(
                        child: Column(
                          children: const [
                            CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: AppColors.primary,
                            ),
                            SizedBox(height: 14),
                            Text(
                              'Extracting document content...',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (_errorMessage != null && _displayContent.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.amber.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            color: Colors.amber.shade900,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.amber.shade900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    // Render Structured Paragraphs if available
                    if (_parsedDoc != null && _parsedDoc!.paragraphs.isNotEmpty)
                      ..._parsedDoc!.paragraphs.map(
                        (p) => _buildParagraphWidget(p),
                      )
                    else
                      SelectableText(
                        _displayContent.isNotEmpty
                            ? _displayContent
                            : 'No content available for this document.',
                        style: const TextStyle(
                          fontSize: 14.0,
                          color: AppColors.textPrimary,
                          height: 1.6,
                        ),
                      ),

                    // Render Embedded Table if present
                    if (_parsedDoc?.primaryTable != null &&
                        _parsedDoc!.primaryTable!.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      _buildTableWidget(_parsedDoc!.primaryTable!),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Primary Action: Open in Word-Style Editor
            ElevatedButton.icon(
              onPressed: _openInEditor,
              icon: const Icon(Icons.edit_note_rounded, size: 22),
              label: const Text(
                'Open in Word-Style Editor',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
            ),
            const SizedBox(height: 10),

            // Secondary Action: Open with Another App
            OutlinedButton.icon(
              onPressed: _openWithAnotherApp,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Open with another app'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                foregroundColor: AppColors.textPrimary,
                side: const BorderSide(color: AppColors.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildParagraphWidget(DocxParagraph p) {
    if (p.isTitle) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12.0),
        child: Text(
          p.text,
          textAlign: p.alignment,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: Color(0xFF003B20),
          ),
        ),
      );
    }

    if (p.isHeading) {
      final headingSize = p.headingLevel == 1
          ? 17.0
          : (p.headingLevel == 2 ? 15.5 : 14.5);
      return Padding(
        padding: const EdgeInsets.only(top: 10.0, bottom: 6.0),
        child: Text(
          p.text,
          textAlign: p.alignment,
          style: TextStyle(
            fontSize: headingSize,
            fontWeight: FontWeight.bold,
            color: const Color(0xFF003B20),
          ),
        ),
      );
    }

    if (p.isListItem) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6.0, left: 12.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              p.listMarker ?? '•',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                p.text.replaceFirst(RegExp(r'^(•|\*|-|\d+[\.\)])\s*'), ''),
                textAlign: p.alignment,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: p.isBold ? FontWeight.bold : FontWeight.normal,
                  fontStyle: p.isItalic ? FontStyle.italic : FontStyle.normal,
                  color: AppColors.textPrimary,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Text(
        p.text,
        textAlign: p.alignment,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: p.isBold ? FontWeight.bold : FontWeight.normal,
          fontStyle: p.isItalic ? FontStyle.italic : FontStyle.normal,
          color: AppColors.textPrimary,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _buildTableWidget(List<List<String>> table) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Table(
        border: TableBorder.all(color: AppColors.border, width: 0.5),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: table.asMap().entries.map((entry) {
          final rowIndex = entry.key;
          final row = entry.value;
          final isHeader = rowIndex == 0;

          return TableRow(
            decoration: BoxDecoration(
              color: isHeader
                  ? AppColors.primary.withValues(alpha: 0.08)
                  : Colors.white,
            ),
            children: row.map((cell) {
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Text(
                  cell,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isHeader ? FontWeight.bold : FontWeight.normal,
                    color: isHeader
                        ? const Color(0xFF003B20)
                        : AppColors.textPrimary,
                  ),
                ),
              );
            }).toList(),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildChip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 4),
          Text(
            text,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
