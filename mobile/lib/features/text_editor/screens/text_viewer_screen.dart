import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/jm_editor_theme.dart';
import '../../documents/models/document_model.dart';
import '../../documents/models/document_permission_model.dart';
import '../../documents/services/document_permission_service.dart';
import '../../documents/widgets/manage_access_sheet.dart';
import '../models/text_file_model.dart';
import '../services/rtf_service.dart';
import '../services/syntax_highlighter_service.dart';
import '../services/text_encoding_service.dart';
import 'markdown_preview_screen.dart';
import 'text_editor_screen.dart';

enum _StructuredViewMode { formatted, tree, raw }

/// Default Text View Mode for `.txt`, `.md`, `.rtf`, source code, JSON/XML,
/// and configuration files.
class TextViewerScreen extends StatefulWidget {
  final File file;
  final DocumentModel? document;
  final String? title;
  final DocumentPermissionsInfo? initialPermissions;

  const TextViewerScreen({
    super.key,
    required this.file,
    this.document,
    this.title,
    this.initialPermissions,
  });

  @override
  State<TextViewerScreen> createState() => _TextViewerScreenState();
}

class _TextViewerScreenState extends State<TextViewerScreen> {
  late File _activeFile;
  late String _fileName;
  late TextFormatInfo _format;
  TextDocumentData? _data;
  List<String> _lines = const [];
  String? _loadError;

  double _fontSize = 14.5;
  bool _wordWrap = true;
  bool _showLineNumbers = false;
  bool _showMarkdownRaw = false;
  _StructuredViewMode _structuredMode = _StructuredViewMode.formatted;

  // Search state
  bool _showSearch = false;
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<int> _matchingLineIndices = const [];
  int _activeMatchIdx = -1;

  DocumentPermissionsInfo _permissions = DocumentPermissionsInfo(
    documentId: '',
    fileName: '',
    currentUserRole: DocumentRole.owner,
    ownerId: '',
    ownerName: 'You',
    ownerEmail: '',
    collaborators: const [],
  );

  @override
  void initState() {
    super.initState();
    _activeFile = widget.file;
    _fileName =
        widget.title ??
        widget.document?.fileName ??
        _activeFile.path.split(RegExp(r'[\\/]')).last;
    _format = TextFormatRegistry.resolve(_fileName);
    _showLineNumbers = _format.showLineNumbersByDefault;
    if (widget.initialPermissions != null) {
      _permissions = widget.initialPermissions!;
    }
    _loadDocumentSync();
    _loadCloudPermissions();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _loadDocumentSync() {
    try {
      final data = _activeFile.existsSync()
          ? TextEncodingService.readFileSync(_activeFile)
          : const TextDocumentData(
              text: '',
              encoding: TextEncodingType.utf8,
              lineEnding: TextLineEnding.lf,
              byteLength: 0,
            );
      _data = data;
      _lines = _computeDisplayText(data.text).split('\n');
      _loadError = null;
    } catch (e) {
      _loadError = e.toString();
    }
  }

  String _computeDisplayText(String raw) {
    if (_format.isRtf) {
      return RtfService.toPlainText(raw);
    }
    if ((_format.isJson || _format.isXml) &&
        _structuredMode == _StructuredViewMode.formatted) {
      try {
        return _format.isJson
            ? SyntaxHighlighterService.formatJson(raw)
            : SyntaxHighlighterService.formatXml(raw);
      } catch (_) {
        return raw;
      }
    }
    return raw;
  }

  Future<void> _loadCloudPermissions() async {
    final doc = widget.document;
    if (widget.initialPermissions != null ||
        doc == null ||
        doc.id.startsWith('local_') ||
        doc.id.startsWith('ext_')) {
      return;
    }
    try {
      final info = await DocumentPermissionService.getPermissions(doc.id);
      if (mounted) {
        setState(() => _permissions = info);
      }
    } catch (_) {}
  }

  Future<void> _openEditor() async {
    final data = _data;
    if (data == null) return;
    if (data.isReadOnlyTooLarge) {
      _showSnack(
        'File exceeds 10 MB and opened in read-only large-file mode.',
        isError: true,
      );
      return;
    }
    if (!_permissions.currentUserRole.canEdit) {
      _showSnack(
        'View-only access. Ask the owner for Editor permission to edit this file.',
        isError: true,
      );
      return;
    }

    final updatedFile = await Navigator.of(context).push<File?>(
      MaterialPageRoute(
        builder: (_) => TextEditorScreen(
          file: _activeFile,
          document: widget.document,
          title: _fileName,
          initialData: data,
          formatInfo: _format,
        ),
      ),
    );
    if (updatedFile != null && mounted) {
      setState(() {
        _activeFile = updatedFile;
        _fileName = _activeFile.path.split(RegExp(r'[\\/]')).last;
        _format = TextFormatRegistry.resolve(_fileName);
        _loadDocumentSync();
      });
    } else if (mounted) {
      setState(_loadDocumentSync);
    }
  }

  Future<void> _shareOrManageAccess() async {
    final doc = widget.document;
    if (doc != null &&
        !doc.id.startsWith('local_') &&
        !doc.id.startsWith('ext_')) {
      await ManageAccessSheet.show(
        context,
        documentId: doc.id,
        fileName: _fileName,
        initialInfo: _permissions,
        onPermissionsUpdated: (updated) {
          if (mounted) setState(() => _permissions = updated);
        },
      );
      return;
    }
    await _shareFile();
  }

  Future<void> _shareFile() async {
    try {
      if (_activeFile.existsSync()) {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(_activeFile.path)], text: _fileName),
        );
      }
    } catch (e) {
      _showSnack('Share failed: $e', isError: true);
    }
  }

  void _runSearch(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() {
        _matchingLineIndices = const [];
        _activeMatchIdx = -1;
      });
      return;
    }
    final hits = <int>[];
    for (int i = 0; i < _lines.length; i++) {
      if (_lines[i].toLowerCase().contains(q)) {
        hits.add(i);
      }
    }
    setState(() {
      _matchingLineIndices = hits;
      _activeMatchIdx = hits.isEmpty ? -1 : 0;
    });
    _scrollToActiveMatch();
  }

  void _nextMatch() {
    if (_matchingLineIndices.isEmpty) return;
    setState(() {
      _activeMatchIdx = (_activeMatchIdx + 1) % _matchingLineIndices.length;
    });
    _scrollToActiveMatch();
  }

  void _prevMatch() {
    if (_matchingLineIndices.isEmpty) return;
    setState(() {
      _activeMatchIdx =
          (_activeMatchIdx - 1 + _matchingLineIndices.length) %
          _matchingLineIndices.length;
    });
    _scrollToActiveMatch();
  }

  void _scrollToActiveMatch() {
    if (_activeMatchIdx < 0 ||
        _activeMatchIdx >= _matchingLineIndices.length ||
        !_scrollController.hasClients) {
      return;
    }
    final lineIdx = _matchingLineIndices[_activeMatchIdx];
    final approxOffset = (lineIdx * (_fontSize * 1.65)).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      approxOffset,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _copyAllText() {
    final text = _data?.text ?? '';
    Clipboard.setData(
      ClipboardData(text: _format.isRtf ? RtfService.toPlainText(text) : text),
    );
    _showSnack('Copied all text to clipboard');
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
    final data = _data;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopToolbar(data),
            if (data != null && data.isLargeFile) _buildLargeFileBanner(data),
            if (_showSearch) _buildSearchBar(),
            if (_format.isMarkdown) _buildMarkdownSwitch(),
            if (_format.isJson || _format.isXml) _buildStructuredSwitch(),
            Expanded(
              child: _loadError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Could not read file: $_loadError',
                          style: const TextStyle(color: Color(0xFFB91C1C)),
                        ),
                      ),
                    )
                  : _buildViewerBody(data),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopToolbar(TextDocumentData? data) {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('text_viewer_back_btn'),
            onPressed: () => Navigator.of(context).pop(),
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
                  '${_format.displayName} • ${data?.encoding.label ?? 'UTF-8'} • ${_permissions.currentUserRole.displayLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: JmEditorTheme.forestGreen,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('text_viewer_search_btn'),
            onPressed: () => setState(() => _showSearch = !_showSearch),
            icon: const Icon(Icons.search_rounded),
            tooltip: 'Find',
          ),
          IconButton(
            key: const ValueKey('text_viewer_share_btn'),
            onPressed: _shareOrManageAccess,
            icon: const Icon(Icons.share_outlined),
            tooltip: 'Share',
          ),
          TextButton.icon(
            key: const ValueKey('text_viewer_edit_btn'),
            onPressed: _openEditor,
            icon: const Icon(
              Icons.edit_outlined,
              size: 17,
              color: JmEditorTheme.forestGreen,
            ),
            label: const Text(
              'Edit',
              style: TextStyle(
                color: JmEditorTheme.forestGreen,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          PopupMenuButton<String>(
            key: const ValueKey('text_viewer_more_btn'),
            onSelected: (v) {
              switch (v) {
                case 'copy_all':
                  _copyAllText();
                  break;
                case 'zoom_in':
                  setState(() => _fontSize = (_fontSize + 2).clamp(10.0, 28.0));
                  break;
                case 'zoom_out':
                  setState(() => _fontSize = (_fontSize - 2).clamp(10.0, 28.0));
                  break;
                case 'wrap':
                  setState(() => _wordWrap = !_wordWrap);
                  break;
                case 'lines':
                  setState(() => _showLineNumbers = !_showLineNumbers);
                  break;
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'copy_all',
                child: Text('Select & Copy All'),
              ),
              const PopupMenuItem(
                value: 'zoom_in',
                child: Text('Increase Font Size'),
              ),
              const PopupMenuItem(
                value: 'zoom_out',
                child: Text('Decrease Font Size'),
              ),
              PopupMenuItem(
                value: 'wrap',
                child: Text(_wordWrap ? 'Word Wrap: Off' : 'Word Wrap: On'),
              ),
              PopupMenuItem(
                value: 'lines',
                child: Text(
                  _showLineNumbers ? 'Hide Line Numbers' : 'Show Line Numbers',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLargeFileBanner(TextDocumentData data) {
    final mb = (data.byteLength / (1024 * 1024)).toStringAsFixed(1);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: const Color(0xFFFEF3C7),
      child: Text(
        data.isReadOnlyTooLarge
            ? 'Large file ($mb MB): Showing initial 2 MB preview in read-only mode.'
            : 'Large file ($mb MB): Lazy line rendering enabled.',
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF92400E),
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: const Color(0xFFF0FDF4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('text_viewer_find_field'),
              controller: _searchCtrl,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Find in file...',
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                border: const OutlineInputBorder(),
                suffixText: _matchingLineIndices.isEmpty
                    ? '0'
                    : '${_activeMatchIdx + 1}/${_matchingLineIndices.length}',
              ),
              onChanged: _runSearch,
            ),
          ),
          IconButton(
            onPressed: _prevMatch,
            icon: const Icon(Icons.keyboard_arrow_up),
          ),
          IconButton(
            onPressed: _nextMatch,
            icon: const Icon(Icons.keyboard_arrow_down),
          ),
          IconButton(
            onPressed: () => setState(() => _showSearch = false),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  Widget _buildMarkdownSwitch() {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          ChoiceChip(
            label: const Text('Preview', style: TextStyle(fontSize: 12)),
            selected: !_showMarkdownRaw,
            selectedColor: const Color(0xFFDCFCE7),
            onSelected: (_) => setState(() => _showMarkdownRaw = false),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Raw Markdown', style: TextStyle(fontSize: 12)),
            selected: _showMarkdownRaw,
            selectedColor: const Color(0xFFDCFCE7),
            onSelected: (_) => setState(() => _showMarkdownRaw = true),
          ),
        ],
      ),
    );
  }

  Widget _buildStructuredSwitch() {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          for (final m in _StructuredViewMode.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(switch (m) {
                  _StructuredViewMode.formatted => 'Formatted',
                  _StructuredViewMode.tree => 'Tree View',
                  _StructuredViewMode.raw => 'Raw',
                }, style: const TextStyle(fontSize: 12)),
                selected: _structuredMode == m,
                selectedColor: const Color(0xFFDCFCE7),
                onSelected: (_) {
                  setState(() {
                    _structuredMode = m;
                    if (_data != null) {
                      _lines = _computeDisplayText(_data!.text).split('\n');
                    }
                  });
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildViewerBody(TextDocumentData? data) {
    if (data == null) return const SizedBox.shrink();

    if (_format.isMarkdown && !_showMarkdownRaw) {
      return MarkdownPreviewBody(markdown: data.text, fontSize: _fontSize);
    }

    if (_format.isRtf) {
      final spans = RtfService.parse(data.text);
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText.rich(
          TextSpan(
            children: [
              for (final s in spans)
                TextSpan(
                  text: s.text,
                  style: TextStyle(
                    fontSize: s.fontSize,
                    fontWeight: s.bold ? FontWeight.w700 : FontWeight.w400,
                    fontStyle: s.italic ? FontStyle.italic : FontStyle.normal,
                    decoration: s.underline
                        ? TextDecoration.underline
                        : TextDecoration.none,
                    color: s.color,
                    height: 1.5,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    if ((_format.isJson || _format.isXml) &&
        _structuredMode == _StructuredViewMode.tree) {
      try {
        final nodes = _format.isJson
            ? SyntaxHighlighterService.buildJsonTree(data.text)
            : SyntaxHighlighterService.buildXmlTree(data.text);
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [for (final n in nodes) _buildTreeNode(n)],
        );
      } catch (e) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text('Could not build tree: $e'),
          ),
        );
      }
    }

    final isMono = _format.isCode || _format.isJson || _format.isXml;
    final baseStyle = TextStyle(
      fontFamily: isMono ? 'monospace' : null,
      fontSize: _fontSize,
      color: const Color(0xFF0F172A),
      height: 1.5,
    );

    final activeLine =
        (_activeMatchIdx >= 0 && _activeMatchIdx < _matchingLineIndices.length)
        ? _matchingLineIndices[_activeMatchIdx]
        : -1;

    return SelectionArea(
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(vertical: 10),
        itemCount: _lines.length,
        itemBuilder: (context, index) {
          final line = _lines[index];
          final isHighlighted = index == activeLine;
          final spans = data.isLargeFile
              ? [TextSpan(text: line, style: baseStyle)]
              : SyntaxHighlighterService.highlightLine(
                  line,
                  _format,
                  baseStyle,
                );

          final lineWidget = Text.rich(
            TextSpan(children: spans),
            softWrap: _wordWrap,
            overflow: _wordWrap ? TextOverflow.visible : TextOverflow.clip,
          );

          return Container(
            color: isHighlighted ? const Color(0xFFDCFCE7) : null,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_showLineNumbers)
                  SizedBox(
                    width: 40,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        '${index + 1}',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: _fontSize * 0.85,
                          color: const Color(0xFF94A3B8),
                          height: 1.5,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: _wordWrap
                      ? lineWidget
                      : SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: lineWidget,
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildTreeNode(StructuredTreeNode node) {
    if (!node.isExpandable) {
      return ListTile(
        dense: true,
        title: Text(
          node.label,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: Color(0xFF0F766E),
          ),
        ),
        subtitle: Text(
          node.valuePreview,
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF1E293B)),
        ),
      );
    }
    return ExpansionTile(
      initiallyExpanded: true,
      title: Text(
        '${node.label}  ${node.valuePreview}',
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 13.5,
          color: Color(0xFF0F172A),
        ),
      ),
      childrenPadding: const EdgeInsets.only(left: 14),
      children: [for (final c in node.children) _buildTreeNode(c)],
    );
  }
}
