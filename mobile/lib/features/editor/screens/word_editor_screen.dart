import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../services/docx_export_service.dart';
import '../services/docx_import_service.dart';
import '../services/pdf_export_service.dart';
import '../widgets/a4_document_canvas.dart';
import '../widgets/advanced_formatting_bar.dart';
import '../widgets/document_insertion_dialogs.dart';
import '../widgets/editor_header_bar.dart';
import '../widgets/editor_more_options_sheet.dart';
import '../widgets/editor_tab_panel_bar.dart';

class WordEditorScreen extends StatefulWidget {
  final DocumentModel? initialDocument;
  final File? initialFile;
  final String? initialTemplateTitle;
  final String? initialTemplateContent;

  const WordEditorScreen({
    super.key,
    this.initialDocument,
    this.initialFile,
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

  // Active Tab & Formatting State
  EditorTab _activeTab = EditorTab.format;
  FormattingState _formatting = const FormattingState();

  // Document Elements
  List<List<String>>? _insertedTable;
  String? _watermarkText;
  String? _headerText;
  String? _footerText;
  final List<String> _insertedImagePaths = [];

  // Undo / Redo History
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  bool _isHistoryAction = false;

  // Autosave and Status
  EditorSaveStatus _saveStatus = EditorSaveStatus.saved;
  bool _hasUnsavedChanges = false;
  Timer? _autosaveTimer;
  int _pageCount = 1;

  // File & Document Loading State
  bool _isLoadingDocument = false;
  File? _sourceFile;

  @override
  void initState() {
    super.initState();
    final doc = widget.initialDocument;
    _sourceFile =
        widget.initialFile ??
        (doc?.storagePath != null && doc!.storagePath!.isNotEmpty
            ? File(doc.storagePath!)
            : null);

    final initTitle =
        doc?.title ??
        widget.initialTemplateTitle ??
        (_sourceFile != null
            ? _sourceFile!.path
                  .split(RegExp(r'[\\/]'))
                  .last
                  .replaceAll('.docx', '')
            : 'Untitled Document');
    final initContent = doc?.content ?? widget.initialTemplateContent ?? '';

    _titleController = TextEditingController(text: initTitle);
    _contentController = TextEditingController(text: initContent);
    _contentFocusNode = FocusNode();

    _undoStack.add(initContent);
    _contentController.addListener(_onTextChanged);

    if (_sourceFile != null && _sourceFile!.existsSync()) {
      _loadFromDocxFile(_sourceFile!);
    }
  }

  Future<void> _loadFromDocxFile(File file) async {
    final needsText = _contentController.text.trim().isEmpty;
    if (needsText) {
      setState(() => _isLoadingDocument = true);
    }

    try {
      final parsed = await DocxImportService.importDocxFile(file);
      if (!mounted) return;

      if (parsed.isValid &&
          (parsed.fullText.isNotEmpty || parsed.primaryTable != null)) {
        setState(() {
          if (needsText && parsed.fullText.isNotEmpty) {
            _contentController.text = parsed.fullText;
            _undoStack.clear();
            _undoStack.add(parsed.fullText);
          }

          if (parsed.title.isNotEmpty &&
              (_titleController.text.isEmpty ||
                  _titleController.text == 'Untitled Document')) {
            _titleController.text = parsed.title;
          }

          if (parsed.primaryTable != null &&
              parsed.primaryTable!.isNotEmpty &&
              _insertedTable == null) {
            _insertedTable = parsed.primaryTable;
          }

          if (parsed.isBold ||
              parsed.isItalic ||
              parsed.alignment != TextAlign.left) {
            _formatting = _formatting.copyWith(
              isBold: parsed.isBold,
              isItalic: parsed.isItalic,
              alignment: parsed.alignment,
              fontSize: parsed.fontSize > 0
                  ? parsed.fontSize
                  : _formatting.fontSize,
            );
          }

          _hasUnsavedChanges = false;
          _saveStatus = EditorSaveStatus.saved;
          _isLoadingDocument = false;
        });
      } else {
        if (mounted) {
          setState(() => _isLoadingDocument = false);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingDocument = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Notice: Could not load DOCX formatting ($e)'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    }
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
        _saveStatus = EditorSaveStatus.unsaved;
      });

      // Debounce autosave: 2 seconds after typing stops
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
    if (_undoStack.length > 1) {
      _isHistoryAction = true;
      final current = _undoStack.removeLast();
      _redoStack.add(current);
      final prev = _undoStack.last;
      _contentController.text = prev;
      _contentController.selection = TextSelection.collapsed(
        offset: prev.length,
      );
      setState(() {
        _hasUnsavedChanges = true;
        _saveStatus = EditorSaveStatus.unsaved;
      });
      _isHistoryAction = false;
    }
  }

  void _redo() {
    if (_redoStack.isNotEmpty) {
      _isHistoryAction = true;
      final next = _redoStack.removeLast();
      _undoStack.add(next);
      _contentController.text = next;
      _contentController.selection = TextSelection.collapsed(
        offset: next.length,
      );
      setState(() {
        _hasUnsavedChanges = true;
        _saveStatus = EditorSaveStatus.unsaved;
      });
      _isHistoryAction = false;
    }
  }

  Future<void> _saveDraftSilently() async {
    setState(() => _saveStatus = EditorSaveStatus.saving);
    try {
      final docProvider = context.read<DocumentProvider>();
      final authProvider = context.read<AuthProvider>();
      final userId = authProvider.currentUser?.id;
      final title = _titleController.text.trim();
      final effectiveTitle = title.isNotEmpty ? title : 'Untitled Document';

      final doc = DocumentModel(
        id:
            widget.initialDocument?.id ??
            'draft_${DateTime.now().millisecondsSinceEpoch}',
        userId: userId,
        title: effectiveTitle,
        fileName: '$effectiveTitle.docx',
        content: _contentController.text,
        fileExtension: 'docx',
        mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        fileSizeBytes: _contentController.text.length,
        storagePath: _sourceFile?.path ?? widget.initialDocument?.storagePath,
        isLocalDraft: true,
        createdAt: widget.initialDocument?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await docProvider.addDocument(doc);
      if (mounted) {
        setState(() {
          _hasUnsavedChanges = false;
          _saveStatus = EditorSaveStatus.saved;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _saveStatus = EditorSaveStatus.failed);
      }
    }
  }

  Future<void> _saveDraftExplicit() async {
    if (_sourceFile != null && _sourceFile!.existsSync()) {
      _showSaveOptionsDialog();
    } else {
      await _saveDraftSilently();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Document draft saved to JM Doxs Vault.'),
            backgroundColor: JmEditorTheme.forestGreen,
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  void _showSaveOptionsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(
              Icons.save_rounded,
              color: JmEditorTheme.forestGreen,
              size: 24,
            ),
            SizedBox(width: 8),
            Text(
              'Save Document',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          'Do you want to update the original file (${_sourceFile!.path.split(RegExp(r"[\\/]")).last}) or save as a new copy in JM Doxs Vault?',
          style: const TextStyle(fontSize: 13, color: JmEditorTheme.black),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Cancel',
              style: TextStyle(color: JmEditorTheme.textMuted),
            ),
          ),
          OutlinedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _exportAsDocx();
            },
            child: const Text('Save as New Copy'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _overwriteExistingFile();
            },
            child: const Text('Update Original'),
          ),
        ],
      ),
    );
  }

  Future<void> _overwriteExistingFile() async {
    if (_sourceFile == null) return;
    setState(() => _saveStatus = EditorSaveStatus.saving);

    try {
      await DocxExportService.exportDocx(
        targetFile: _sourceFile!,
        title: _titleController.text.trim(),
        content: _contentController.text,
        isBold: _formatting.isBold,
        isItalic: _formatting.isItalic,
        alignment: _formatting.alignment.name,
        fontSize: _formatting.fontSize,
        tableData: _insertedTable,
      );

      if (!mounted) return;
      final docProvider = context.read<DocumentProvider>();
      final updatedDoc =
          (widget.initialDocument ??
                  DocumentModel(
                    id: 'docx_${DateTime.now().millisecondsSinceEpoch}',
                    title: _titleController.text.trim(),
                    fileName: _sourceFile!.path.split(RegExp(r'[\\/]')).last,
                    mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                    storagePath: _sourceFile!.path,
                    fileSizeBytes: _sourceFile!.lengthSync(),
                    createdAt: DateTime.now(),
                    updatedAt: DateTime.now(),
                  ))
              .copyWith(
                title: _titleController.text.trim(),
                content: _contentController.text,
                fileSizeBytes: _sourceFile!.lengthSync(),
                updatedAt: DateTime.now(),
              );

      await docProvider.addDocument(updatedDoc);

      if (mounted) {
        setState(() {
          _hasUnsavedChanges = false;
          _saveStatus = EditorSaveStatus.saved;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Original DOCX document updated successfully!'),
            backgroundColor: JmEditorTheme.forestGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saveStatus = EditorSaveStatus.failed);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update file: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _exportAsPdf() async {
    setState(() => _saveStatus = EditorSaveStatus.saving);
    try {
      final authProvider = context.read<AuthProvider>();
      final docProvider = context.read<DocumentProvider>();
      final userId = authProvider.currentUser?.id;

      final file = await PdfExportService.generatePdfFromText(
        title: _titleController.text.trim(),
        content: _contentController.text,
        userId: userId,
        fontSize: _formatting.fontSize,
        isBold: _formatting.isBold,
        isItalic: _formatting.isItalic,
        isUnderline: _formatting.isUnderline,
        isStrikethrough: _formatting.isStrikethrough,
        alignment: _formatting.alignment.name,
        headerText: _headerText,
        footerText: _footerText,
        watermarkText: _watermarkText,
        tableData: _insertedTable,
        imagePaths: _insertedImagePaths,
      );

      // Register with DocumentProvider & LocalStorage
      final doc = DocumentModel(
        id: 'pdf_${DateTime.now().millisecondsSinceEpoch}',
        userId: userId,
        title: '${_titleController.text.trim()}.pdf',
        fileName: file.uri.pathSegments.last,
        storagePath: file.path,
        fileSizeBytes: await file.length(),
        mimeType: 'application/pdf',
        fileExtension: 'pdf',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await docProvider.addDocument(doc);

      if (mounted) {
        setState(() => _saveStatus = EditorSaveStatus.saved);
        _showExportSuccessDialog(file, 'PDF');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saveStatus = EditorSaveStatus.failed);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _exportAsDocx() async {
    setState(() => _saveStatus = EditorSaveStatus.saving);
    try {
      final authProvider = context.read<AuthProvider>();
      final docProvider = context.read<DocumentProvider>();
      final userId = authProvider.currentUser?.id;

      final vaultDir = await LocalStorageService.getLocalVaultDirectory(userId);
      final sanitizedTitle = _titleController.text.trim().replaceAll(
        RegExp(r'[^\w\s\.-]'),
        '_',
      );
      final targetFile = File(
        '${vaultDir.path}/${sanitizedTitle}_${DateTime.now().millisecondsSinceEpoch}.docx',
      );

      final file = await DocxExportService.exportDocx(
        targetFile: targetFile,
        title: _titleController.text.trim(),
        content: _contentController.text,
        isBold: _formatting.isBold,
        isItalic: _formatting.isItalic,
        alignment: _formatting.alignment.name,
        fontSize: _formatting.fontSize,
        tableData: _insertedTable,
      );

      final doc = DocumentModel(
        id: 'docx_${DateTime.now().millisecondsSinceEpoch}',
        userId: userId,
        title: '${_titleController.text.trim()}.docx',
        fileName: file.uri.pathSegments.last,
        storagePath: file.path,
        fileSizeBytes: await file.length(),
        mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        fileExtension: 'docx',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await docProvider.addDocument(doc);

      if (mounted) {
        setState(() => _saveStatus = EditorSaveStatus.saved);
        _showExportSuccessDialog(file, 'Word (.docx)');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saveStatus = EditorSaveStatus.failed);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('DOCX Export failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showExportSuccessDialog(File file, String format) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: JmEditorTheme.emerald,
              size: 24,
            ),
            const SizedBox(width: 8),
            Text(
              '$format Export Ready',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          'Document successfully exported and saved to JM Doxs Vault:\n\n${file.uri.pathSegments.last}',
          style: const TextStyle(fontSize: 13, color: JmEditorTheme.black),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Done',
              style: TextStyle(color: JmEditorTheme.textMuted),
            ),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: JmEditorTheme.forestGreen),
            ),
            icon: const Icon(
              Icons.share_rounded,
              size: 16,
              color: JmEditorTheme.forestGreen,
            ),
            label: const Text(
              'Share',
              style: TextStyle(color: JmEditorTheme.forestGreen),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
            },
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.visibility_rounded, size: 16),
            label: const Text('Open'),
            onPressed: () {
              Navigator.of(ctx).pop();
              UniversalDocumentOpener.openInJmDoxs(
                context,
                file: file,
                title: _titleController.text.trim(),
              );
            },
          ),
        ],
      ),
    );
  }

  void _handleMoreAction(EditorMoreAction action) {
    switch (action) {
      case EditorMoreAction.rename:
        // Title edit dialog triggered from header or menu
        break;
      case EditorMoreAction.saveCopy:
        _saveDraftExplicit();
        break;
      case EditorMoreAction.exportPdf:
        _exportAsPdf();
        break;
      case EditorMoreAction.exportDocx:
        _exportAsDocx();
        break;
      case EditorMoreAction.share:
        SharePlus.instance.share(
          ShareParams(
            text: '${_titleController.text}\n\n${_contentController.text}',
          ),
        );
        break;
      case EditorMoreAction.print:
        _printDocument();
        break;
      case EditorMoreAction.documentInfo:
        _showDocumentInfoDialog();
        break;
      case EditorMoreAction.pageSetup:
        _showPageSetupDialog();
        break;
    }
  }

  Future<void> _printDocument() async {
    try {
      final file = await PdfExportService.generatePdfFromText(
        title: _titleController.text.trim(),
        content: _contentController.text,
        fontSize: _formatting.fontSize,
        isBold: _formatting.isBold,
        isItalic: _formatting.isItalic,
        tableData: _insertedTable,
        watermarkText: _watermarkText,
      );
      await Printing.layoutPdf(onLayout: (_) => file.readAsBytes());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Print failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showDocumentInfoDialog() {
    final text = _contentController.text;
    final words = text.trim().isEmpty
        ? 0
        : text.trim().split(RegExp(r'\s+')).length;
    final chars = text.length;
    final lines = text.split('\n').length;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(
              Icons.info_outline_rounded,
              color: JmEditorTheme.forestGreen,
              size: 22,
            ),
            SizedBox(width: 8),
            Text(
              'Document Information',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildInfoRow('Title', _titleController.text),
            _buildInfoRow('Words', '$words words'),
            _buildInfoRow('Characters', '$chars characters'),
            _buildInfoRow('Paragraphs / Lines', '$lines lines'),
            _buildInfoRow('Estimated Pages', '$_pageCount A4 page(s)'),
            _buildInfoRow('Status', _saveStatus.name.toUpperCase()),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: JmEditorTheme.textMuted,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: JmEditorTheme.black,
            ),
          ),
        ],
      ),
    );
  }

  void _showPageSetupDialog() {
    DocumentInsertionDialogs.showHeaderFooterDialog(
      context,
      currentHeader: _headerText,
      currentFooter: _footerText,
    ).then((res) {
      if (res != null) {
        setState(() {
          _headerText = res['header'];
          _footerText = res['footer'];
          _hasUnsavedChanges = true;
          _saveStatus = EditorSaveStatus.unsaved;
        });
      }
    });
  }

  Widget _buildContextualToolPanel() {
    switch (_activeTab) {
      case EditorTab.home:
        return Container(
          height: 48,
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _buildPanelAction(
                icon: Icons.save_outlined,
                label: 'Save Draft',
                onTap: _saveDraftExplicit,
              ),
              _buildPanelAction(
                icon: Icons.picture_as_pdf_rounded,
                label: 'Export PDF',
                onTap: _exportAsPdf,
              ),
              _buildPanelAction(
                icon: Icons.article_rounded,
                label: 'Export DOCX',
                onTap: _exportAsDocx,
              ),
              _buildPanelAction(
                icon: Icons.today_rounded,
                label: 'Insert Date',
                onTap: () {
                  final date = DocumentInsertionDialogs.getFormattedDate();
                  _contentController.text += '\n$date\n';
                },
              ),
              _buildPanelAction(
                icon: Icons.format_clear_rounded,
                label: 'Clear Format',
                onTap: () =>
                    setState(() => _formatting = const FormattingState()),
              ),
            ],
          ),
        );

      case EditorTab.format:
        return AdvancedFormattingBar(
          state: _formatting,
          onChanged: (newState) => setState(() => _formatting = newState),
          onClearFormatting: () =>
              setState(() => _formatting = const FormattingState()),
        );

      case EditorTab.insert:
        return Container(
          height: 48,
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _buildPanelAction(
                icon: Icons.table_chart_rounded,
                label: 'Table',
                onTap: () async {
                  final table =
                      await DocumentInsertionDialogs.showInsertTableDialog(
                        context,
                      );
                  if (table != null) {
                    setState(() {
                      _insertedTable = table;
                      _hasUnsavedChanges = true;
                      _saveStatus = EditorSaveStatus.unsaved;
                    });
                  }
                },
              ),
              _buildPanelAction(
                icon: Icons.image_rounded,
                label: 'Image',
                onTap: () async {
                  final path = await DocumentInsertionDialogs.pickImage(
                    context,
                  );
                  if (path != null) {
                    setState(() {
                      _insertedImagePaths.add(path);
                      _hasUnsavedChanges = true;
                      _saveStatus = EditorSaveStatus.unsaved;
                    });
                  }
                },
              ),
              _buildPanelAction(
                icon: Icons.link_rounded,
                label: 'Hyperlink',
                onTap: () async {
                  final link =
                      await DocumentInsertionDialogs.showInsertLinkDialog(
                        context,
                      );
                  if (link != null) {
                    _contentController.text +=
                        ' [${link['text']}](${link['url']}) ';
                  }
                },
              ),
              _buildPanelAction(
                icon: Icons.view_headline_rounded,
                label: 'Header / Footer',
                onTap: _showPageSetupDialog,
              ),
              _buildPanelAction(
                icon: Icons.branding_watermark_rounded,
                label: 'Watermark',
                onTap: () async {
                  final wm = await DocumentInsertionDialogs.showWatermarkDialog(
                    context,
                    currentWatermark: _watermarkText,
                  );
                  if (wm != null) {
                    setState(() => _watermarkText = wm.isEmpty ? null : wm);
                  }
                },
              ),
              _buildPanelAction(
                icon: Icons.calendar_today_rounded,
                label: 'Date',
                onTap: () {
                  final d = DocumentInsertionDialogs.getFormattedDate();
                  _contentController.text += ' $d ';
                },
              ),
            ],
          ),
        );

      case EditorTab.annotate:
        return Container(
          height: 48,
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _buildPanelAction(
                icon: Icons.border_color_rounded,
                label: 'Highlight Text',
                onTap: () {
                  setState(() {
                    _formatting = _formatting.copyWith(
                      highlightColor: JmEditorTheme.highlightPalette[0],
                    );
                  });
                },
              ),
              _buildPanelAction(
                icon: Icons.note_add_rounded,
                label: 'Sticky Note',
                onTap: () {
                  _contentController.text +=
                      '\n[NOTE: Add important revision details here]\n';
                },
              ),
              _buildPanelAction(
                icon: Icons.format_underlined_rounded,
                label: 'Underline',
                onTap: () {
                  setState(() {
                    _formatting = _formatting.copyWith(
                      isUnderline: !_formatting.isUnderline,
                    );
                  });
                },
              ),
            ],
          ),
        );

      case EditorTab.pages:
        return Container(
          height: 48,
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _buildPanelAction(
                icon: Icons.auto_awesome_mosaic_rounded,
                label: 'A4 Layout',
                onTap: () {},
              ),
              _buildPanelAction(
                icon: Icons.view_headline_rounded,
                label: 'Headers & Footers',
                onTap: _showPageSetupDialog,
              ),
              _buildPanelAction(
                icon: Icons.exposure_plus_1_rounded,
                label: 'Page Numbers',
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Page numbers are automatically enabled on A4 canvas.',
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );

      case EditorTab.sign:
        return Container(
          height: 48,
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _buildPanelAction(
                icon: Icons.draw_rounded,
                label: 'Add Signature Stamp',
                onTap: () {
                  final date = DocumentInsertionDialogs.getFormattedDate();
                  _contentController.text +=
                      '\n\n_______________________\nAuthorized Signature\nDate: $date\n';
                },
              ),
              _buildPanelAction(
                icon: Icons.today_rounded,
                label: 'Signature Date',
                onTap: () {
                  final date = DocumentInsertionDialogs.getFormattedDate();
                  _contentController.text += ' Signed on: $date ';
                },
              ),
            ],
          ),
        );

      case EditorTab.security:
        return Container(
          height: 48,
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _buildPanelAction(
                icon: Icons.branding_watermark_rounded,
                label: _watermarkText != null
                    ? 'Edit Watermark'
                    : 'Add Watermark',
                onTap: () async {
                  final wm = await DocumentInsertionDialogs.showWatermarkDialog(
                    context,
                    currentWatermark: _watermarkText,
                  );
                  if (wm != null) {
                    setState(() => _watermarkText = wm.isEmpty ? null : wm);
                  }
                },
              ),
              _buildPanelAction(
                icon: Icons.lock_outline_rounded,
                label: 'Local Vault Protected',
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Document is securely encrypted in your on-device vault.',
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );

      case EditorTab.export:
        return Container(
          height: 48,
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _buildPanelAction(
                icon: Icons.picture_as_pdf_rounded,
                label: 'Export PDF',
                onTap: _exportAsPdf,
              ),
              _buildPanelAction(
                icon: Icons.article_rounded,
                label: 'Export DOCX',
                onTap: _exportAsDocx,
              ),
              _buildPanelAction(
                icon: Icons.save_alt_rounded,
                label: 'Save Draft',
                onTap: _saveDraftExplicit,
              ),
              _buildPanelAction(
                icon: Icons.share_rounded,
                label: 'Share',
                onTap: () => _handleMoreAction(EditorMoreAction.share),
              ),
              _buildPanelAction(
                icon: Icons.print_rounded,
                label: 'Print',
                onTap: _printDocument,
              ),
            ],
          ),
        );
    }
  }

  Widget _buildPanelAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: JmEditorTheme.surfaceMuted,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: JmEditorTheme.border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: JmEditorTheme.forestGreen),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: JmEditorTheme.forestGreen,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _onWillPop() async {
    if (!_hasUnsavedChanges) return true;

    final shouldLeave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Unsaved Changes'),
        content: const Text(
          'You have unsaved changes in this document. Do you want to save your draft before exiting?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard', style: TextStyle(color: Colors.red)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              await _saveDraftSilently();
              if (ctx.mounted) Navigator.of(ctx).pop(true);
            },
            child: const Text('Save & Exit'),
          ),
        ],
      ),
    );

    return shouldLeave ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final canLeave = await _onWillPop();
        if (canLeave && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.backgroundColor(context),
        appBar: EditorHeaderBar(
          title: _titleController.text,
          onTitleChanged: (newTitle) {
            setState(() {
              _titleController.text = newTitle;
              _hasUnsavedChanges = true;
              _saveStatus = EditorSaveStatus.unsaved;
            });
          },
          saveStatus: _saveStatus,
          canUndo: _undoStack.length > 1,
          canRedo: _redoStack.isNotEmpty,
          onUndo: _undo,
          onRedo: _redo,
          onSave: _saveDraftExplicit,
          onMoreOptions: () {
            EditorMoreOptionsSheet.show(
              context,
              title: _titleController.text,
              fileSizeBytes: _contentController.text.length,
              pageCount: _pageCount,
              wordCount: _contentController.text.trim().isEmpty
                  ? 0
                  : _contentController.text.trim().split(RegExp(r'\s+')).length,
              charCount: _contentController.text.length,
              lastModified: DateTime.now(),
              isPdfMode: false,
              onAction: _handleMoreAction,
            );
          },
          onBackPressed: () async {
            final canLeave = await _onWillPop();
            if (canLeave && context.mounted) {
              Navigator.of(context).pop();
            }
          },
        ),
        body: Column(
          children: [
            if (_isLoadingDocument)
              const LinearProgressIndicator(
                backgroundColor: JmEditorTheme.border,
                valueColor: AlwaysStoppedAnimation<Color>(
                  JmEditorTheme.forestGreen,
                ),
                minHeight: 3,
              ),

            // 8-Tab Navigation Bar
            EditorTabPanelBar(
              activeTab: _activeTab,
              onTabSelected: (tab) => setState(() => _activeTab = tab),
              isPdfMode: false,
            ),

            // Active Tab Contextual Options Panel
            _buildContextualToolPanel(),

            // Multi-Page A4 Canvas
            Expanded(
              child: A4DocumentCanvas(
                contentController: _contentController,
                focusNode: _contentFocusNode,
                formatting: _formatting,
                title: _titleController.text,
                headerText: _headerText,
                footerText: _footerText,
                watermarkText: _watermarkText,
                insertedTable: _insertedTable,
                onPageChanged: (pages) => setState(() => _pageCount = pages),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
