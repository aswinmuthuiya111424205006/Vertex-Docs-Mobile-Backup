import 'dart:async';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../services/pdf_export_service.dart';

class WordEditorScreen extends StatefulWidget {
  final DocumentModel? initialDocument;
  final String? initialTemplateTitle;
  final String? initialTemplateContent;

  const WordEditorScreen({
    super.key,
    this.initialDocument,
    this.initialTemplateTitle,
    this.initialTemplateContent,
  });

  @override
  State<WordEditorScreen> createState() => _WordEditorScreenState();
}

class _WordEditorScreenState extends State<WordEditorScreen> {
  late TextEditingController _titleController;
  late TextEditingController _contentController;
  late FocusNode _contentFocusNode;

  // Formatting state
  bool _isBold = false;
  bool _isItalic = false;
  bool _isUnderline = false;
  double _fontSize = 14.0;
  TextAlign _textAlign = TextAlign.left;

  // Undo / Redo history
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  bool _isHistoryAction = false;
  bool _hasUnsavedChanges = false;
  bool _isSaving = false;
  bool _isExporting = false;
  Timer? _autosaveTimer;

  @override
  void initState() {
    super.initState();
    final initTitle =
        widget.initialDocument?.title ??
        widget.initialTemplateTitle ??
        'Untitled Document';
    final initContent =
        widget.initialDocument?.content ?? widget.initialTemplateContent ?? '';

    _titleController = TextEditingController(text: initTitle);
    _contentController = TextEditingController(text: initContent);
    _contentFocusNode = FocusNode();

    _undoStack.add(initContent);

    _contentController.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    if (_isHistoryAction) return;

    final currentText = _contentController.text;
    if (_undoStack.isEmpty || _undoStack.last != currentText) {
      _undoStack.add(currentText);
      if (_undoStack.length > 50) _undoStack.removeAt(0);
      _redoStack.clear();
      setState(() {
        _hasUnsavedChanges = true;
      });

      // Debounce autosave: silently persist draft 2 seconds after user stops typing
      _autosaveTimer?.cancel();
      _autosaveTimer = Timer(const Duration(seconds: 2), () {
        if (_hasUnsavedChanges && mounted) {
          _saveDraftSilently();
        }
      });
    }
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _titleController.dispose();
    _contentController.removeListener(_onTextChanged);
    _contentController.dispose();
    _contentFocusNode.dispose();
    super.dispose();
  }

  void _undo() {
    if (_undoStack.length <= 1) return;

    _isHistoryAction = true;
    final current = _undoStack.removeLast();
    _redoStack.add(current);

    final previous = _undoStack.last;
    _contentController.text = previous;
    _contentController.selection = TextSelection.collapsed(
      offset: previous.length,
    );
    _isHistoryAction = false;

    setState(() {
      _hasUnsavedChanges = true;
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;

    _isHistoryAction = true;
    final next = _redoStack.removeLast();
    _undoStack.add(next);

    _contentController.text = next;
    _contentController.selection = TextSelection.collapsed(offset: next.length);
    _isHistoryAction = false;

    setState(() {
      _hasUnsavedChanges = true;
    });
  }

  void _insertTextAtCursor(String insertion) {
    final text = _contentController.text;
    final selection = _contentController.selection;
    final start = selection.start >= 0 ? selection.start : text.length;
    final end = selection.end >= 0 ? selection.end : text.length;

    final newText = text.replaceRange(start, end, insertion);
    _contentController.text = newText;
    _contentController.selection = TextSelection.collapsed(
      offset: start + insertion.length,
    );
    _contentFocusNode.requestFocus();
  }

  void _insertBulletList() {
    _insertTextAtCursor('\n• Key deliverable or note: ');
  }

  void _insertNumberedList() {
    _insertTextAtCursor('\n1. Action item or procedure: ');
  }

  void _insertTable() {
    const tableTemplate = '''

| Item / Feature | Specification | Status |
|---|---|---|
| Module Architecture | Microservice & REST | Approved |
| Security Hardening | SHA-256 & Token Rotation | Active |
| Storage Verification | PostgreSQL 18 Dedicated Role | Verified |
''';
    _insertTextAtCursor(tableTemplate);
  }

  void _insertHyperlink() {
    final textController = TextEditingController();
    final urlController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Insert Hyperlink',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: textController,
              decoration: const InputDecoration(
                labelText: 'Display Text',
                hintText: 'e.g. Vertex Documentation',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: urlController,
              decoration: const InputDecoration(
                labelText: 'Web Address (URL)',
                hintText: 'https://example.com',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final label = textController.text.trim();
              final url = urlController.text.trim();
              if (label.isNotEmpty && url.isNotEmpty) {
                _insertTextAtCursor(' [$label]($url) ');
              }
              Navigator.of(ctx).pop();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.navyPrimary,
            ),
            child: const Text('Insert'),
          ),
        ],
      ),
    );
  }

  void _insertPageBreak() {
    _insertTextAtCursor('\n\n--- [ PAGE BREAK / NEW SECTION ] ---\n\n');
  }

  Future<void> _insertImage() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.image,
      );
      if (files.isNotEmpty) {
        final file = files.first;
        final path = file.path;
        final name = file.name;
        if (path != null && path.isNotEmpty) {
          _insertTextAtCursor('\n\n![$name]($path)\n\n');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Inserted image: $name'),
                backgroundColor: AppColors.navyPrimary,
                duration: const Duration(seconds: 2),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not pick image: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _saveDraftSilently() async {
    if (!mounted || _isSaving) return;
    try {
      final docProvider = context.read<DocumentProvider>();
      final title = _titleController.text.trim().isEmpty
          ? 'Untitled Document'
          : _titleController.text.trim();
      final content = _contentController.text;
      final fileBytes = content.codeUnits.length;

      final doc = DocumentModel(
        id: widget.initialDocument?.id ??
            'draft-${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        fileName: '${title.replaceAll(' ', '_')}.docx',
        mimeType:
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        fileSizeBytes: fileBytes > 0 ? fileBytes : 1024,
        description: 'Document drafted in Vertex Docs Mobile Editor.',
        createdAt: widget.initialDocument?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
        isLocalDraft: true,
        content: content,
      );

      if (widget.initialDocument != null) {
        await docProvider.updateDocument(doc);
      } else {
        await docProvider.addDocument(doc);
      }

      if (mounted) {
        setState(() {
          _hasUnsavedChanges = false;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveDraft() async {
    setState(() {
      _isSaving = true;
    });

    final docProvider = context.read<DocumentProvider>();
    final title = _titleController.text.trim().isEmpty
        ? 'Untitled Document'
        : _titleController.text.trim();
    final content = _contentController.text;
    final fileBytes = content.codeUnits.length;

    final doc = DocumentModel(
      id:
          widget.initialDocument?.id ??
          'draft-${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      fileName: '${title.replaceAll(' ', '_')}.docx',
      mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      fileSizeBytes: fileBytes > 0 ? fileBytes : 1024,
      description: 'Document drafted in Vertex Docs Mobile Editor.',
      createdAt: widget.initialDocument?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
      isLocalDraft: true,
      content: content,
    );

    if (widget.initialDocument != null) {
      await docProvider.updateDocument(doc);
    } else {
      await docProvider.addDocument(doc);
    }

    setState(() {
      _isSaving = false;
      _hasUnsavedChanges = false;
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Document draft saved to secure local storage.'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _exportToPdf() async {
    setState(() {
      _isExporting = true;
    });

    try {
      final title = _titleController.text.trim().isEmpty
          ? 'Untitled Document'
          : _titleController.text.trim();
      final content = _contentController.text;

      String alignStr = 'left';
      if (_textAlign == TextAlign.center) alignStr = 'center';
      if (_textAlign == TextAlign.right) alignStr = 'right';
      if (_textAlign == TextAlign.justify) alignStr = 'justify';

      final pdfFile = await PdfExportService.generatePdfFromText(
        title: title,
        content: content,
        fontSize: _fontSize,
        isBold: _isBold,
        isItalic: _isItalic,
        alignment: alignStr,
      );

      // Register generated PDF in DocumentProvider library
      final pdfDoc = DocumentModel(
        id: 'pdf-export-${DateTime.now().millisecondsSinceEpoch}',
        title: '$title (Exported PDF)',
        fileName: pdfFile.path.split(RegExp(r'[\\/]')).last,
        mimeType: 'application/pdf',
        fileSizeBytes: await pdfFile.length(),
        storagePath: pdfFile.path,
        description: 'Exported from Word-Style Editor to high-resolution PDF.',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        isLocalDraft: false,
        content: content,
      );

      if (mounted) {
        await context.read<DocumentProvider>().addDocument(pdfDoc);
      }

      setState(() {
        _isExporting = false;
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('PDF generated successfully: ${pdfDoc.fileName}'),
          backgroundColor: AppColors.navyPrimary,
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Open',
            textColor: Colors.white,
            onPressed: () {
              OpenFilex.open(pdfFile.path);
            },
          ),
        ),
      );
    } catch (e) {
      setState(() {
        _isExporting = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('PDF export error: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final wordCount = _contentController.text.trim().isEmpty
        ? 0
        : _contentController.text.trim().split(RegExp(r'\s+')).length;
    final charCount = _contentController.text.length;

    return Scaffold(
      backgroundColor: const Color(
        0xFFE2E8F0,
      ), // Cool gray backdrop for A4 page elevation
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        elevation: 1,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () {
            if (_hasUnsavedChanges) {
              showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  title: const Text('Unsaved Changes'),
                  content: const Text(
                    'Do you want to save your document draft before leaving?',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        Navigator.of(context).pop();
                      },
                      child: const Text(
                        'Discard',
                        style: TextStyle(color: AppColors.error),
                      ),
                    ),
                    ElevatedButton(
                      onPressed: () async {
                        final nav = Navigator.of(context);
                        Navigator.of(ctx).pop();
                        await _saveDraft();
                        if (mounted) nav.pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.navyPrimary,
                      ),
                      child: const Text('Save Draft'),
                    ),
                  ],
                ),
              );
            } else {
              Navigator.of(context).pop();
            }
          },
        ),
        title: TextField(
          controller: _titleController,
          decoration: const InputDecoration(
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            hintText: 'Document Title',
            isDense: true,
            contentPadding: EdgeInsets.zero,
          ),
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.navyPrimary,
          ),
        ),
        actions: [
          // Undo
          IconButton(
            tooltip: 'Undo',
            icon: Icon(
              Icons.undo_rounded,
              color: _undoStack.length > 1
                  ? AppColors.navyPrimary
                  : AppColors.textMuted,
            ),
            onPressed: _undoStack.length > 1 ? _undo : null,
          ),
          // Redo
          IconButton(
            tooltip: 'Redo',
            icon: Icon(
              Icons.redo_rounded,
              color: _redoStack.isNotEmpty
                  ? AppColors.navyPrimary
                  : AppColors.textMuted,
            ),
            onPressed: _redoStack.isNotEmpty ? _redo : null,
          ),
          // Save Draft
          IconButton(
            tooltip: 'Save Draft',
            icon: _isSaving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.navyPrimary,
                    ),
                  )
                : Icon(
                    _hasUnsavedChanges
                        ? Icons.save_rounded
                        : Icons.check_circle_outline_rounded,
                    color: _hasUnsavedChanges
                        ? AppColors.royalBlue
                        : AppColors.success,
                  ),
            onPressed: _isSaving ? null : _saveDraft,
          ),
          // More options / Export menu
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (val) {
              if (val == 'export_pdf') {
                _exportToPdf();
              } else if (val == 'share') {
                SharePlus.instance.share(
                  ShareParams(
                    text:
                        '${_titleController.text}\n\n${_contentController.text}',
                  ),
                );
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'export_pdf',
                child: Row(
                  children: [
                    Icon(
                      Icons.picture_as_pdf_rounded,
                      color: AppColors.pdfRed,
                      size: 20,
                    ),
                    SizedBox(width: 10),
                    Text('Export to PDF'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'share',
                child: Row(
                  children: [
                    Icon(
                      Icons.share_outlined,
                      color: AppColors.navyPrimary,
                      size: 20,
                    ),
                    SizedBox(width: 10),
                    Text('Share Text'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // Formatting Ribbon / Toolbar (Inspired by Word Mobile)
          _buildFormattingRibbon(),

          // Document Page Canvas (A4 Sheet layout)
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 20.0,
              ),
              child: Center(
                child: Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(
                    maxWidth: 620,
                    minHeight: 800,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28.0,
                    vertical: 36.0,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.a4PageBackground,
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x18000000),
                        blurRadius: 12,
                        spreadRadius: 2,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header Page Info
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              _titleController.text.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.0,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'PAGE 1 OF ${(_contentController.text.length / 1800).ceil().clamp(1, 99)}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 20, color: AppColors.borderSubtle),
                      const SizedBox(height: 12),

                      // Editable text area
                      TextField(
                        controller: _contentController,
                        focusNode: _contentFocusNode,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        textAlign: _textAlign,
                        style: TextStyle(
                          fontSize: _fontSize,
                          fontWeight: _isBold
                              ? FontWeight.bold
                              : FontWeight.normal,
                          fontStyle: _isItalic
                              ? FontStyle.italic
                              : FontStyle.normal,
                          decoration: _isUnderline
                              ? TextDecoration.underline
                              : TextDecoration.none,
                          color: AppColors.textPrimary,
                          height: 1.6,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'Start typing your document here...\n\nUse the toolbar below for bold, bullet points, font sizing, tables, or export directly to PDF.',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          fillColor: Colors.transparent,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Bottom Word Count & Status Bar
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: const BoxDecoration(
                color: AppColors.surfaceWhite,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  // Save Status
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _hasUnsavedChanges
                              ? AppColors.warning
                              : AppColors.success,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _hasUnsavedChanges ? 'Unsaved' : 'Saved',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 8),

                  // Word and character count
                  Expanded(
                    child: Text(
                      '$wordCount words • $charCount chars',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Export to PDF
                  TextButton.icon(
                    onPressed: _isExporting ? null : _exportToPdf,
                    icon: const Icon(
                      Icons.picture_as_pdf_rounded,
                      size: 16,
                      color: AppColors.pdfRed,
                    ),
                    label: const Text(
                      'Export PDF',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.pdfRed,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormattingRibbon() {
    return Container(
      height: 48,
      decoration: const BoxDecoration(
        color: AppColors.surfaceWhite,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          // Bold
          IconButton(
            tooltip: 'Bold',
            icon: Icon(
              Icons.format_bold_rounded,
              color: _isBold ? AppColors.royalBlue : AppColors.navyPrimary,
            ),
            onPressed: () {
              setState(() {
                _isBold = !_isBold;
              });
            },
          ),
          // Italic
          IconButton(
            tooltip: 'Italic',
            icon: Icon(
              Icons.format_italic_rounded,
              color: _isItalic ? AppColors.royalBlue : AppColors.navyPrimary,
            ),
            onPressed: () {
              setState(() {
                _isItalic = !_isItalic;
              });
            },
          ),
          // Underline
          IconButton(
            tooltip: 'Underline',
            icon: Icon(
              Icons.format_underlined_rounded,
              color: _isUnderline ? AppColors.royalBlue : AppColors.navyPrimary,
            ),
            onPressed: () {
              setState(() {
                _isUnderline = !_isUnderline;
              });
            },
          ),
          const VerticalDivider(width: 16, indent: 10, endIndent: 10),

          // Font Size Dropdown
          DropdownButton<double>(
            value: _fontSize,
            underline: const SizedBox(),
            icon: const Icon(Icons.arrow_drop_down, size: 20),
            items: [11.0, 12.0, 14.0, 16.0, 18.0, 22.0, 26.0].map((size) {
              return DropdownMenuItem<double>(
                value: size,
                child: Text(
                  '${size.toInt()} pt',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
            }).toList(),
            onChanged: (val) {
              if (val != null) {
                setState(() {
                  _fontSize = val;
                });
              }
            },
          ),
          const VerticalDivider(width: 16, indent: 10, endIndent: 10),

          // Alignment: Left
          IconButton(
            tooltip: 'Align Left',
            icon: Icon(
              Icons.format_align_left_rounded,
              color: _textAlign == TextAlign.left
                  ? AppColors.royalBlue
                  : AppColors.navyPrimary,
            ),
            onPressed: () => setState(() => _textAlign = TextAlign.left),
          ),
          // Alignment: Center
          IconButton(
            tooltip: 'Align Center',
            icon: Icon(
              Icons.format_align_center_rounded,
              color: _textAlign == TextAlign.center
                  ? AppColors.royalBlue
                  : AppColors.navyPrimary,
            ),
            onPressed: () => setState(() => _textAlign = TextAlign.center),
          ),
          // Alignment: Right
          IconButton(
            tooltip: 'Align Right',
            icon: Icon(
              Icons.format_align_right_rounded,
              color: _textAlign == TextAlign.right
                  ? AppColors.royalBlue
                  : AppColors.navyPrimary,
            ),
            onPressed: () => setState(() => _textAlign = TextAlign.right),
          ),
          // Alignment: Justify
          IconButton(
            tooltip: 'Align Justify',
            icon: Icon(
              Icons.format_align_justify_rounded,
              color: _textAlign == TextAlign.justify
                  ? AppColors.royalBlue
                  : AppColors.navyPrimary,
            ),
            onPressed: () => setState(() => _textAlign = TextAlign.justify),
          ),
          const VerticalDivider(width: 16, indent: 10, endIndent: 10),

          // Insert Image
          IconButton(
            tooltip: 'Insert Image',
            icon: const Icon(
              Icons.add_photo_alternate_rounded,
              color: AppColors.navyPrimary,
            ),
            onPressed: _insertImage,
          ),

          // Bullet List
          IconButton(
            tooltip: 'Bullet List',
            icon: const Icon(
              Icons.format_list_bulleted_rounded,
              color: AppColors.navyPrimary,
            ),
            onPressed: _insertBulletList,
          ),
          // Numbered List
          IconButton(
            tooltip: 'Numbered List',
            icon: const Icon(
              Icons.format_list_numbered_rounded,
              color: AppColors.navyPrimary,
            ),
            onPressed: _insertNumberedList,
          ),
          // Table
          IconButton(
            tooltip: 'Insert Table',
            icon: const Icon(
              Icons.table_chart_outlined,
              color: AppColors.navyPrimary,
            ),
            onPressed: _insertTable,
          ),
          // Hyperlink
          IconButton(
            tooltip: 'Insert Link',
            icon: const Icon(Icons.link_rounded, color: AppColors.navyPrimary),
            onPressed: _insertHyperlink,
          ),
          // Page Break
          IconButton(
            tooltip: 'Insert Page Break',
            icon: const Icon(
              Icons.insert_page_break_rounded,
              color: AppColors.navyPrimary,
            ),
            onPressed: _insertPageBreak,
          ),
        ],
      ),
    );
  }
}
