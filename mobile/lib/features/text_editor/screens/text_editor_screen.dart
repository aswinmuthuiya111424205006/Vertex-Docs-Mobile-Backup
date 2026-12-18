import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/local_storage_service.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/services/document_permission_service.dart';
import '../models/text_file_model.dart';
import '../services/text_editor_service.dart';
import '../services/text_encoding_service.dart';
import 'markdown_preview_screen.dart';

enum _MarkdownPaneMode { raw, preview, split }

/// Dedicated Text Edit Mode for plain text, Markdown, RTF, source code, and
/// configuration/data files.
class TextEditorScreen extends StatefulWidget {
  final File? file;
  final DocumentModel? document;
  final String? title;
  final TextDocumentData? initialData;
  final TextFormatInfo? formatInfo;

  const TextEditorScreen({
    super.key,
    this.file,
    this.document,
    this.title,
    this.initialData,
    this.formatInfo,
  });

  @override
  State<TextEditorScreen> createState() => _TextEditorScreenState();
}

class _TextEditorScreenState extends State<TextEditorScreen> {
  late TextEditorService _service;
  File? _activeFile;
  late String _fileName;
  late TextFormatInfo _format;
  bool _saving = false;
  bool _showFindReplace = false;
  bool _showReplaceRow = false;
  _MarkdownPaneMode _mdMode = _MarkdownPaneMode.raw;

  final TextEditingController _findCtrl = TextEditingController();
  final TextEditingController _replaceCtrl = TextEditingController();
  final FocusNode _editorFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _activeFile = widget.file;
    _fileName =
        widget.title ??
        widget.document?.fileName ??
        (widget.file != null
            ? widget.file!.path.split(RegExp(r'[\\/]')).last
            : 'Untitled.txt');
    _format = widget.formatInfo ?? TextFormatRegistry.resolve(_fileName);

    final data =
        widget.initialData ??
        ((_activeFile != null && _activeFile!.existsSync())
            ? TextEncodingService.readFileSync(_activeFile!)
            : const TextDocumentData(
                text: '',
                encoding: TextEncodingType.utf8,
                lineEnding: TextLineEnding.lf,
                byteLength: 0,
              ));

    _service = TextEditorService(format: _format, data: data);
    _service.addListener(_onServiceChanged);
    _checkDraftRecovery();
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    _service.dispose();
    _findCtrl.dispose();
    _replaceCtrl.dispose();
    _editorFocusNode.dispose();
    super.dispose();
  }

  String get _draftKey => 'text_draft_${_activeFile?.path ?? _fileName}';

  void _onServiceChanged() {
    if (_service.isDirty) {
      _persistDraft();
    }
    if (mounted) setState(() {});
  }

  Future<void> _persistDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_draftKey, _service.text);
    } catch (_) {}
  }

  Future<void> _clearDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_draftKey);
    } catch (_) {}
  }

  Future<void> _checkDraftRecovery() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final draft = prefs.getString(_draftKey);
      if (draft != null && draft != _service.text && mounted) {
        final recover = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Recover Unsaved Draft?'),
            content: const Text(
              'An unsaved draft was found for this file. Restore it?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Discard'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Restore'),
              ),
            ],
          ),
        );
        if (recover == true && mounted) {
          _service.setTextProgrammatically(draft);
        } else {
          await _clearDraft();
        }
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Save / Save As / Copy / Rename / Export / Share
  // ---------------------------------------------------------------------------

  Future<bool> _save({bool cloudSync = true}) async {
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      File target;
      if (_activeFile != null) {
        target = _activeFile!;
      } else {
        final dir = await LocalStorageService.getLocalVaultDirectory();
        target = LocalStorageService.resolveUniqueVaultFile(dir, _fileName);
      }

      final payload = _service.buildPersistableContent();
      final bytes = TextEncodingService.encodeText(
        payload,
        encoding: _service.encoding,
        lineEnding: _service.lineEnding,
      );

      final tmp = File('${target.path}.tmp');
      tmp.writeAsBytesSync(bytes, flush: true);
      if (target.existsSync()) {
        target.deleteSync();
      }
      tmp.renameSync(target.path);

      // Reopen verification
      final verified = TextEncodingService.readFileSync(target);
      if (verified.byteLength != bytes.length) {
        throw Exception('Saved file byte count mismatch.');
      }

      final doc = widget.document;
      if (cloudSync &&
          doc != null &&
          !doc.id.startsWith('local_') &&
          !doc.id.startsWith('ext_')) {
        await DocumentPermissionService.updateDocumentContent(
          documentId: doc.id,
          file: target,
        );
      }

      _activeFile = target;
      _service.markSaved();
      await _clearDraft();
      if (mounted) {
        try {
          context.read<DocumentProvider>().loadDocuments();
        } catch (_) {}
        _showSnack('Saved $_fileName');
      }
      return true;
    } catch (e) {
      _showSnack('Save failed: $e', isError: true);
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveAs({bool asCopy = false}) async {
    final defaultName = asCopy ? _copyName(_fileName) : _fileName;
    final ctrl = TextEditingController(text: defaultName);
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(asCopy ? 'Save a Copy' : 'Save As'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Filename'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (chosen == null || chosen.isEmpty) return;

    setState(() => _saving = true);
    try {
      final dir = await LocalStorageService.getLocalVaultDirectory();
      final outName = _preserveExtIfMissing(chosen, _format.extension);
      final target = LocalStorageService.resolveUniqueVaultFile(dir, outName);
      final payload = _service.buildPersistableContent();
      final bytes = TextEncodingService.encodeText(
        payload,
        encoding: _service.encoding,
        lineEnding: _service.lineEnding,
      );
      await target.writeAsBytes(bytes, flush: true);

      if (!asCopy) {
        _activeFile = target;
        _fileName = target.path.split(RegExp(r'[\\/]')).last;
        _format = TextFormatRegistry.resolve(_fileName);
        _service.markSaved();
        await _clearDraft();
      }
      if (mounted) {
        try {
          context.read<DocumentProvider>().loadDocuments();
        } catch (_) {}
        _showSnack('Saved ${target.path.split(RegExp(r'[\\/]')).last}');
      }
    } catch (e) {
      _showSnack('Save failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _copyName(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return '$name Copy';
    return '${name.substring(0, dot)} Copy${name.substring(dot)}';
  }

  String _preserveExtIfMissing(String name, String ext) {
    if (name.contains('.')) return name;
    return '$name.$ext';
  }

  Future<void> _renameFile() async {
    final ctrl = TextEditingController(text: _fileName);
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename File'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (nextName == null || nextName.isEmpty) return;
    final sanitized = _preserveExtIfMissing(nextName, _format.extension);
    if (_activeFile != null && await _activeFile!.exists()) {
      final renamed = File(
        '${_activeFile!.parent.path}${Platform.pathSeparator}$sanitized',
      );
      if (!await renamed.exists()) {
        _activeFile = await _activeFile!.rename(renamed.path);
      }
    }
    setState(() {
      _fileName = sanitized;
      _format = TextFormatRegistry.resolve(_fileName);
    });
  }

  Future<void> _exportPdf() async {
    try {
      final pdfBytes = await MarkdownPreviewScreen.exportTextToPdfBytes(
        title: _fileName,
        text: _service.text,
      );
      final dir = await LocalStorageService.getLocalVaultDirectory();
      final stem = _fileName.contains('.')
          ? _fileName.substring(0, _fileName.lastIndexOf('.'))
          : _fileName;
      final out = LocalStorageService.resolveUniqueVaultFile(dir, '$stem.pdf');
      await out.writeAsBytes(pdfBytes, flush: true);
      if (mounted) {
        _showSnack('Exported ${out.path.split(RegExp(r'[\\/]')).last}');
      }
      await SharePlus.instance.share(
        ShareParams(files: [XFile(out.path)], text: '$stem.pdf'),
      );
    } catch (e) {
      _showSnack('PDF export failed: $e', isError: true);
    }
  }

  Future<void> _shareFile() async {
    try {
      if (_activeFile == null || _service.isDirty) {
        await _save(cloudSync: false);
      }
      if (_activeFile != null && await _activeFile!.exists()) {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(_activeFile!.path)], text: _fileName),
        );
      }
    } catch (e) {
      _showSnack('Share failed: $e', isError: true);
    }
  }

  Future<void> _showGoToLineDialog() async {
    final ctrl = TextEditingController(text: '${_service.cursorPosition.line}');
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Go to Line'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Line number'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Go'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    final line = int.tryParse(raw ?? '');
    if (line != null) {
      _service.goToLine(line);
      _editorFocusNode.requestFocus();
    }
  }

  Future<bool> _confirmExitIfDirty() async {
    if (!_service.isDirty) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved Changes'),
        content: const Text('Save changes before leaving the editor?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (choice == 'save') return await _save();
    if (choice == 'discard') {
      await _clearDraft();
      return true;
    }
    return false;
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError
            ? const Color(0xFFB91C1C)
            : JmEditorTheme.forestGreen,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pos = _service.cursorPosition;
    final linesCount = _service.text.split('\n').length;

    return PopScope(
      canPop: !_service.isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        final ok = await _confirmExitIfDirty();
        if (ok && mounted) {
          nav.pop(_activeFile);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Column(
            children: [
              _buildTopToolbar(),
              _buildStatusStrip(pos),
              if (_showFindReplace) _buildFindReplaceBar(),
              if (_format.isMarkdown) _buildMarkdownModeStrip(),
              if (_format.isRtf) _buildRtfToolbar(),
              if (_format.category == TextFileCategory.code ||
                  _format.isJson ||
                  _format.isXml)
                _buildCodeAssistStrip(),
              Expanded(child: _buildEditorBody(linesCount)),
              _buildBottomToolbar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopToolbar() {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('text_editor_back_btn'),
            onPressed: () async {
              final nav = Navigator.of(context);
              final ok = await _confirmExitIfDirty();
              if (ok && mounted) nav.pop(_activeFile);
            },
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Back',
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                Text(
                  _saving
                      ? 'Saving...'
                      : (_service.isDirty ? 'Unsaved changes' : 'Saved'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _service.isDirty
                        ? const Color(0xFFD97706)
                        : JmEditorTheme.forestGreen,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('text_editor_undo_btn'),
            onPressed: _service.canUndo ? _service.undo : null,
            icon: const Icon(Icons.undo_rounded),
            tooltip: 'Undo',
          ),
          IconButton(
            key: const ValueKey('text_editor_redo_btn'),
            onPressed: _service.canRedo ? _service.redo : null,
            icon: const Icon(Icons.redo_rounded),
            tooltip: 'Redo',
          ),
          FilledButton(
            key: const ValueKey('text_editor_save_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, 34),
            ),
            onPressed: _saving ? null : () => _save(),
            child: const Text('Save', style: TextStyle(fontSize: 13)),
          ),
          PopupMenuButton<String>(
            key: const ValueKey('text_editor_more_btn'),
            onSelected: (v) {
              switch (v) {
                case 'save_as':
                  _saveAs(asCopy: false);
                  break;
                case 'save_copy':
                  _saveAs(asCopy: true);
                  break;
                case 'rename':
                  _renameFile();
                  break;
                case 'share':
                  _shareFile();
                  break;
                case 'export_pdf':
                  _exportPdf();
                  break;
                case 'line_numbers':
                  _service.toggleLineNumbers();
                  break;
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'save_as', child: Text('Save As...')),
              const PopupMenuItem(
                value: 'save_copy',
                child: Text('Save a Copy'),
              ),
              const PopupMenuItem(value: 'rename', child: Text('Rename')),
              const PopupMenuItem(value: 'share', child: Text('Share')),
              const PopupMenuItem(
                value: 'export_pdf',
                child: Text('Export as PDF'),
              ),
              PopupMenuItem(
                value: 'line_numbers',
                child: Text(
                  _service.showLineNumbers
                      ? 'Hide Line Numbers'
                      : 'Show Line Numbers',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusStrip(({int line, int column}) pos) {
    final bracketIdx = _service.matchingBracketIndex;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      color: const Color(0xFFF8FAFC),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Language: ${_format.languageName} | Line: ${pos.line} | Column: ${pos.column}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0xFF334155),
              ),
            ),
          ),
          if (bracketIdx != null)
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xFFDCFCE7),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'Bracket Matched',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: JmEditorTheme.forestGreen,
                ),
              ),
            ),
          Text(
            '${_service.encoding.label} • ${_service.lineEnding.label}',
            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }

  Widget _buildFindReplaceBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: const BoxDecoration(
        color: Color(0xFFF0FDF4),
        border: Border(bottom: BorderSide(color: Color(0xFFBBF7D0))),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('text_editor_find_field'),
                  controller: _findCtrl,
                  decoration: InputDecoration(
                    hintText: 'Find...',
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: const OutlineInputBorder(),
                    suffixText: _service.searchMatches.isEmpty
                        ? '0'
                        : '${_service.activeMatchIndex + 1}/${_service.searchMatches.length}',
                  ),
                  onChanged: (q) => _service.updateSearch(q),
                ),
              ),
              IconButton(
                key: const ValueKey('text_editor_prev_match_btn'),
                onPressed: _service.previousMatch,
                icon: const Icon(Icons.keyboard_arrow_up_rounded),
              ),
              IconButton(
                key: const ValueKey('text_editor_next_match_btn'),
                onPressed: _service.nextMatch,
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
              ),
              IconButton(
                onPressed: () => setState(() => _showFindReplace = false),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          if (_showReplaceRow) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('text_editor_replace_field'),
                    controller: _replaceCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Replace with...',
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  key: const ValueKey('text_editor_replace_one_btn'),
                  onPressed: () => _service.replaceCurrent(_replaceCtrl.text),
                  child: const Text('Replace'),
                ),
                TextButton(
                  key: const ValueKey('text_editor_replace_all_btn'),
                  onPressed: () {
                    final count = _service.replaceAll(_replaceCtrl.text);
                    _showSnack('Replaced $count occurrence(s)');
                  },
                  child: const Text('All'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMarkdownModeStrip() {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          for (final mode in _MarkdownPaneMode.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(switch (mode) {
                  _MarkdownPaneMode.raw => 'Raw',
                  _MarkdownPaneMode.preview => 'Preview',
                  _MarkdownPaneMode.split => 'Split',
                }, style: const TextStyle(fontSize: 12)),
                selected: _mdMode == mode,
                selectedColor: const Color(0xFFDCFCE7),
                onSelected: (_) => setState(() => _mdMode = mode),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRtfToolbar() {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: const BoxDecoration(
        color: Color(0xFFF0FDF4),
        border: Border(bottom: BorderSide(color: Color(0xFFBBF7D0))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          IconButton(
            onPressed: _service.toggleRtfBold,
            icon: Icon(
              Icons.format_bold_rounded,
              color: _service.rtfBold
                  ? JmEditorTheme.forestGreen
                  : const Color(0xFF334155),
            ),
          ),
          IconButton(
            onPressed: _service.toggleRtfItalic,
            icon: Icon(
              Icons.format_italic_rounded,
              color: _service.rtfItalic
                  ? JmEditorTheme.forestGreen
                  : const Color(0xFF334155),
            ),
          ),
          IconButton(
            onPressed: _service.toggleRtfUnderline,
            icon: Icon(
              Icons.format_underlined_rounded,
              color: _service.rtfUnderline
                  ? JmEditorTheme.forestGreen
                  : const Color(0xFF334155),
            ),
          ),
          IconButton(
            onPressed: () => _service.setRtfFontSize(_service.rtfFontSize - 1),
            icon: const Icon(Icons.text_decrease_rounded, size: 19),
          ),
          Center(
            child: Text(
              '${_service.rtfFontSize.round()}pt',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            onPressed: () => _service.setRtfFontSize(_service.rtfFontSize + 1),
            icon: const Icon(Icons.text_increase_rounded, size: 19),
          ),
          for (final c in const [
            Color(0xFF0F172A),
            Color(0xFF1B4332),
            Color(0xFF2563EB),
            Color(0xFFDC2626),
          ])
            GestureDetector(
              onTap: () => _service.setRtfColor(c),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _service.rtfColor == c
                        ? JmEditorTheme.forestGreen
                        : Colors.black26,
                    width: _service.rtfColor == c ? 2.5 : 1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCodeAssistStrip() {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _assistChip('Tab', _service.insertTab),
          _assistChip('Enter+', _service.insertAutoIndentedNewline),
          _assistChip('()', () => _service.insertBracketPair('(', ')')),
          _assistChip('{}', () => _service.insertBracketPair('{', '}')),
          _assistChip('[]', () => _service.insertBracketPair('[', ']')),
          _assistChip('""', () => _service.insertBracketPair('"', '"')),
          if (_format.isJson || _format.isXml)
            _assistChip('Format', () {
              try {
                _service.formatStructuredDocument();
              } catch (e) {
                _showSnack(
                  'Invalid ${_format.languageName}: $e',
                  isError: true,
                );
              }
            }),
        ],
      ),
    );
  }

  Widget _assistChip(String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 26),
          side: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        onPressed: onTap,
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
      ),
    );
  }

  Widget _buildEditorBody(int linesCount) {
    if (_format.isMarkdown && _mdMode == _MarkdownPaneMode.preview) {
      return MarkdownPreviewBody(
        markdown: _service.text,
        fontSize: _service.fontSize,
      );
    }

    final editorField = _buildRawTextField(linesCount);

    if (_format.isMarkdown && _mdMode == _MarkdownPaneMode.split) {
      return Column(
        children: [
          Expanded(child: editorField),
          const Divider(height: 1, color: Color(0xFFCBD5E1)),
          Expanded(
            child: MarkdownPreviewBody(
              markdown: _service.text,
              fontSize: _service.fontSize,
            ),
          ),
        ],
      );
    }
    return editorField;
  }

  Widget _buildRawTextField(int linesCount) {
    final isMono = _format.isCode || _format.isJson || _format.isXml;
    final textStyle = _format.isRtf
        ? TextStyle(
            fontSize: _service.rtfFontSize,
            fontWeight: _service.rtfBold ? FontWeight.w700 : FontWeight.w400,
            fontStyle: _service.rtfItalic ? FontStyle.italic : FontStyle.normal,
            decoration: _service.rtfUnderline
                ? TextDecoration.underline
                : TextDecoration.none,
            color: _service.rtfColor,
            height: 1.45,
          )
        : TextStyle(
            fontFamily: isMono ? 'monospace' : null,
            fontSize: _service.fontSize,
            color: const Color(0xFF0F172A),
            height: 1.45,
          );

    final field = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.tab): _service.insertTab,
      },
      child: TextField(
        key: const ValueKey('text_editor_input'),
        controller: _service.controller,
        focusNode: _editorFocusNode,
        maxLines: null,
        expands: false,
        keyboardType: TextInputType.multiline,
        style: textStyle,
        decoration: const InputDecoration(
          border: InputBorder.none,
          contentPadding: EdgeInsets.all(12),
        ),
      ),
    );

    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_service.showLineNumbers)
          Container(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
            color: const Color(0xFFF8FAFC),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (int i = 1; i <= linesCount; i++)
                  Text(
                    '$i',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: _service.fontSize * 0.86,
                      color: const Color(0xFF94A3B8),
                      height: 1.69,
                    ),
                  ),
              ],
            ),
          ),
        Expanded(child: field),
      ],
    );

    if (!_service.wordWrap) {
      return SingleChildScrollView(
        scrollDirection: Axis.vertical,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: 1400, child: row),
        ),
      );
    }

    return SingleChildScrollView(child: row);
  }

  Widget _buildBottomToolbar() {
    return Container(
      height: 56,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: [
          _bottomTool(
            key: const ValueKey('text_editor_find_btn'),
            icon: Icons.search_rounded,
            label: 'Find',
            onTap: () => setState(() {
              _showFindReplace = true;
              _showReplaceRow = false;
            }),
          ),
          _bottomTool(
            key: const ValueKey('text_editor_replace_btn'),
            icon: Icons.find_replace_rounded,
            label: 'Replace',
            onTap: () => setState(() {
              _showFindReplace = true;
              _showReplaceRow = true;
            }),
          ),
          _bottomTool(
            key: const ValueKey('text_editor_select_all_btn'),
            icon: Icons.select_all_rounded,
            label: 'Select All',
            onTap: () {
              _service.selectAll();
              _editorFocusNode.requestFocus();
            },
          ),
          _bottomTool(
            icon: Icons.format_size_rounded,
            label: 'Text Size',
            onTap: () => _showFontSizeDialog(),
          ),
          _bottomTool(
            icon: _service.wordWrap
                ? Icons.wrap_text_rounded
                : Icons.notes_rounded,
            label: _service.wordWrap ? 'Wrap On' : 'Wrap Off',
            onTap: _service.toggleWordWrap,
          ),
          _bottomTool(
            icon: Icons.low_priority_rounded,
            label: 'Go to Line',
            onTap: _showGoToLineDialog,
          ),
          _bottomTool(
            icon: Icons.more_horiz_rounded,
            label: 'More',
            onTap: () => _saveAs(asCopy: true),
          ),
        ],
      ),
    );
  }

  Widget _bottomTool({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 19, color: JmEditorTheme.forestGreen),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1E293B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showFontSizeDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Editor Font Size'),
        content: StatefulBuilder(
          builder: (ctx, setModalState) => Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: () {
                  _service.setFontSize(_service.fontSize - 1);
                  setModalState(() {});
                },
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text(
                '${_service.fontSize.round()} pt',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              IconButton(
                onPressed: () {
                  _service.setFontSize(_service.fontSize + 1);
                  setModalState(() {});
                },
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
