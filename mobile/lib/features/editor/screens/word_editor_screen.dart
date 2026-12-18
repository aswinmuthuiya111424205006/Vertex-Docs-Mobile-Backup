import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/storage/local_storage_service.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../shared/widgets/smart_share_export_sheet.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../controllers/rich_paragraph_controller.dart';
import '../models/docx_document_model.dart';
import '../services/docx_export_service.dart';
import '../services/docx_import_service.dart';
import '../services/pdf_export_service.dart';
import '../services/word_document_sync_service.dart';
import '../widgets/document_insertion_dialogs.dart';
import '../widgets/editor_header_bar.dart';
import '../widgets/editor_more_options_sheet.dart';
import '../widgets/word_document_canvas.dart';
import '../widgets/word_ribbon_bar.dart';

class WordEditorScreen extends StatefulWidget {
  final DocumentModel? initialDocument;
  final File? initialFile;
  final String? initialTemplateTitle;
  final String? initialTemplateContent;
  final WordEditorMode? initialMode;
  final String? originalFileName;

  const WordEditorScreen({
    super.key,
    this.initialDocument,
    this.initialFile,
    this.initialTemplateTitle,
    this.initialTemplateContent,
    this.initialMode,
    this.originalFileName,
  });

  @override
  State<WordEditorScreen> createState() => _WordEditorScreenState();
}

class _WordEditorScreenState extends State<WordEditorScreen> {
  late DocxDocument _document;
  late WordEditorMode _mode;
  WordRibbonTab _activeTab = WordRibbonTab.home;
  bool _isPageView = true;
  bool _isFullScreen = false;
  double _zoomScale = 1.0;
  double _fitWidthScale = 1.0;
  double _fitPageScale = 1.0;

  bool _isLoading = true;
  String? _loadError;
  EditorSaveStatus _saveStatus = EditorSaveStatus.saved;
  CloudSyncState _cloudSyncState = CloudSyncState.localOnly;
  DateTime? _lastSyncedAt;

  DocumentModel? _activeDocModel;
  String? _targetFilePath;
  String? _explicitFileName;
  bool _hasUnsavedChanges = false;
  bool _showFindReplace = false;

  final TextEditingController _findController = TextEditingController();
  final TextEditingController _replaceController = TextEditingController();
  String _searchQuery = '';
  List<String> _searchMatchBlockIds = [];
  int _activeSearchIndex = 0;

  final List<DocxDocument> _undoStack = [];
  final List<DocxDocument> _redoStack = [];
  Timer? _autosaveTimer;
  Timer? _undoDebounce;
  bool _pendingUndoSnapshot = false;

  String? _activeBlockId;
  int _blockSeed = 1000;
  final Map<String, RichParagraphController> _controllers = {};
  final Map<String, FocusNode> _focusNodes = {};
  final Map<String, TextEditingController> _tableCellControllers = {};

  @override
  void initState() {
    super.initState();
    _activeDocModel = widget.initialDocument;
    _targetFilePath =
        widget.initialFile?.path ?? widget.initialDocument?.storagePath;
    final hasExisting =
        widget.initialFile != null || widget.initialDocument != null;
    _mode =
        widget.initialMode ??
        (hasExisting ? WordEditorMode.reading : WordEditorMode.editing);

    final rawInitialFileName =
        widget.originalFileName ??
        widget.initialDocument?.fileName ??
        widget.initialFile?.uri.pathSegments.last;
    if (rawInitialFileName != null && rawInitialFileName.trim().isNotEmpty) {
      _explicitFileName = _stripExternalCachePrefix(rawInitialFileName.trim());
    }

    final initialTitle =
        widget.initialTemplateTitle ??
        widget.initialDocument?.title ??
        _stripExternalCachePrefix(
          widget.initialFile?.uri.pathSegments.last ?? '',
        ).replaceAll(RegExp(r'\.(docx|doc)$', caseSensitive: false), '');
    final resolvedTitle = initialTitle.trim().isEmpty
        ? 'Untitled Document'
        : initialTitle.trim();

    _document = DocxDocument.empty(
      title: resolvedTitle,
      initialText: widget.initialTemplateContent ?? '',
    );

    if (widget.initialDocument?.syncStatus == SyncStatus.synced) {
      _cloudSyncState = CloudSyncState.synced;
      _lastSyncedAt = widget.initialDocument?.updatedAt;
    }

    _initializeDocument();
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _undoDebounce?.cancel();
    _findController.dispose();
    _replaceController.dispose();
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final f in _focusNodes.values) {
      f.dispose();
    }
    for (final tc in _tableCellControllers.values) {
      tc.dispose();
    }
    super.dispose();
  }

  String _stripExternalCachePrefix(String name) {
    final match = RegExp(r'^\d{10,}_[^_]+_(.+)$').firstMatch(name);
    if (match != null && match.group(1) != null && match.group(1)!.isNotEmpty) {
      return match.group(1)!;
    }
    return name;
  }

  bool _isExternalCachePath(String path) =>
      path.replaceAll('\\', '/').contains('/external_pdfs/');

  String get _displayFileName {
    final explicit = _explicitFileName?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit;
    }
    return _document.title;
  }

  String _nextBlockId(String prefix) => '${prefix}_${_blockSeed++}';

  RichParagraphController _controllerFor(DocxParagraphBlock block) {
    return _controllers.putIfAbsent(
      block.id,
      () => RichParagraphController(
        runs: block.runs,
        defaultFontFamily: _document.defaultFontFamily,
        defaultFontSize: _document.defaultFontSize,
        headingLevel: block.headingLevel,
        hasResolvedHeadingStyle: block.hasResolvedHeadingStyle,
      ),
    );
  }

  TextEditingController _tableCellControllerFor(
    String tableId,
    int row,
    int col,
    String text,
  ) {
    final key = '${tableId}_${row}_$col';
    final ctrl = _tableCellControllers.putIfAbsent(
      key,
      () => TextEditingController(text: text),
    );
    if (ctrl.text != text) {
      final sel = ctrl.selection;
      final clamped = sel.isValid
          ? sel.baseOffset.clamp(0, text.length)
          : text.length;
      ctrl.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: clamped),
      );
    }
    return ctrl;
  }

  void _disposeTempControllers() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
    for (final tc in _tableCellControllers.values) {
      tc.dispose();
    }
    _tableCellControllers.clear();
  }

  FocusNode _focusNodeFor(String blockId) {
    return _focusNodes.putIfAbsent(blockId, () {
      final node = FocusNode();
      node.addListener(() {
        if (node.hasFocus && mounted) {
          setState(() => _activeBlockId = blockId);
        }
      });
      return node;
    });
  }

  Future<void> _initializeDocument() async {
    try {
      File? file = widget.initialFile;
      if (file == null && _activeDocModel != null) {
        final path = _activeDocModel!.storagePath;
        if (path != null && File(path).existsSync()) {
          file = File(path);
        } else if (_activeDocModel!.syncStatus == SyncStatus.cloudOnly &&
            mounted) {
          final provider = context.read<DocumentProvider>();
          await provider.downloadDocumentToLocal(_activeDocModel!);
          final updated = provider.documents
              .where((d) => d.id == _activeDocModel!.id)
              .firstOrNull;
          if (updated != null) {
            _activeDocModel = updated;
            _targetFilePath = updated.storagePath;
            if (updated.storagePath != null &&
                File(updated.storagePath!).existsSync()) {
              file = File(updated.storagePath!);
            }
          }
        }
      }

      if (file != null && await file.exists()) {
        _targetFilePath = file.path;
        final lower = file.path.toLowerCase();
        if (lower.endsWith('.docx') || lower.endsWith('.doc')) {
          _document = await DocxImportService.importRichDocxFile(file);
        } else {
          final txt = await file.readAsString();
          _document = DocxDocument.empty(
            title: _document.title,
            initialText: txt,
          );
        }

        // Check pending offline sync status
        if (await WordDocumentSyncService.isPendingSync(file.path)) {
          _cloudSyncState = CloudSyncState.pendingSync;
        }

        // Check for crash recovery draft newer than file modification time
        final stat = await file.stat();
        final recovery = await WordDocumentSyncService.loadRecoveryDraft(
          targetKey: file.path,
          originalModifiedAt: stat.modified,
        );
        if (recovery != null && mounted) {
          _offerRecoveryDialog(recovery, file.path);
        }
      }

      if (_document.blocks.isNotEmpty) {
        _activeBlockId = _document.blocks.first.id;
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
          _saveStatus = EditorSaveStatus.saved;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = 'Unable to open document cleanly: $e';
        });
      }
    }
  }

  Future<void> _offerRecoveryDialog(
    DocxDocument recovery,
    String targetKey,
  ) async {
    final restore = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Recover Unsaved Changes?'),
        content: const Text(
          'A newer local recovery snapshot from an interrupted editing session was found. Would you like to restore it?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Discard'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Restore Draft'),
          ),
        ],
      ),
    );

    if (restore == true && mounted) {
      setState(() {
        _disposeTempControllers();
        _document = recovery;
        _mode = WordEditorMode.editing;
        _hasUnsavedChanges = true;
        _saveStatus = EditorSaveStatus.unsaved;
      });
    } else {
      await WordDocumentSyncService.clearRecoveryDraft(targetKey);
    }
  }

  // ---------------------------------------------------------------------------
  // Undo / Redo & Mutation Pipeline
  // ---------------------------------------------------------------------------

  void _recordUndoSnapshot({bool immediate = false}) {
    if (immediate) {
      _undoDebounce?.cancel();
      _pendingUndoSnapshot = false;
      _pushUndo(_document.clone());
      return;
    }

    if (!_pendingUndoSnapshot) {
      _pushUndo(_document.clone());
      _pendingUndoSnapshot = true;
    }
    _undoDebounce?.cancel();
    _undoDebounce = Timer(const Duration(milliseconds: 900), () {
      _pendingUndoSnapshot = false;
    });
  }

  void _pushUndo(DocxDocument snapshot) {
    _undoStack.add(snapshot);
    if (_undoStack.length > 40) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_document.clone());
    final prev = _undoStack.removeLast();
    setState(() {
      _disposeTempControllers();
      _document = prev;
      _hasUnsavedChanges = true;
      _saveStatus = EditorSaveStatus.unsaved;
    });
    _scheduleAutosave();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_document.clone());
    final next = _redoStack.removeLast();
    setState(() {
      _disposeTempControllers();
      _document = next;
      _hasUnsavedChanges = true;
      _saveStatus = EditorSaveStatus.unsaved;
    });
    _scheduleAutosave();
  }

  void _applyDocumentEdit(
    DocxDocument Function(DocxDocument doc) mutator, {
    bool immediateUndo = true,
  }) {
    _recordUndoSnapshot(immediate: immediateUndo);
    setState(() {
      _document = mutator(_document);
      _hasUnsavedChanges = true;
      _saveStatus = EditorSaveStatus.unsaved;
    });
    _scheduleAutosave();
  }

  DocxParagraphBlock? _getActiveParagraph() {
    if (_activeBlockId != null) {
      for (final b in _document.blocks) {
        if (b is DocxParagraphBlock && b.id == _activeBlockId) return b;
      }
    }
    return _document.blocks.whereType<DocxParagraphBlock>().firstOrNull;
  }

  void _updateActiveParagraph(
    DocxParagraphBlock Function(DocxParagraphBlock p) updater,
  ) {
    final target = _getActiveParagraph();
    if (target == null) return;
    _applyDocumentEdit((doc) {
      final blocks = doc.blocks
          .map(
            (b) =>
                (b is DocxParagraphBlock && b.id == target.id) ? updater(b) : b,
          )
          .toList();
      return doc.copyWith(blocks: blocks);
    });
  }

  void _applyRunFormatting(DocxRun Function(DocxRun run) transform) {
    final target = _getActiveParagraph();
    if (target == null) return;
    final ctrl = _controllerFor(target);
    _recordUndoSnapshot(immediate: true);
    final updatedRuns = ctrl.applyRunTransform(transform);
    setState(() {
      _document = _document.copyWith(
        blocks: _document.blocks
            .map(
              (b) => (b is DocxParagraphBlock && b.id == target.id)
                  ? b.copyWith(runs: updatedRuns)
                  : b,
            )
            .toList(),
      );
      _hasUnsavedChanges = true;
      _saveStatus = EditorSaveStatus.unsaved;
    });
    _scheduleAutosave();
  }

  // ---------------------------------------------------------------------------
  // Paragraph Split / Merge / Editing Handlers
  // ---------------------------------------------------------------------------

  void _handleParagraphRunsChanged(String blockId, List<DocxRun> runs) {
    _recordUndoSnapshot(immediate: false);
    final idx = _document.blocks.indexWhere((b) => b.id == blockId);
    if (idx == -1) return;
    final block = _document.blocks[idx];
    if (block is! DocxParagraphBlock) return;
    final nextBlocks = List<DocxBlock>.from(_document.blocks);
    nextBlocks[idx] = block.copyWith(runs: runs);
    setState(() {
      _document = _document.copyWith(blocks: nextBlocks);
      _hasUnsavedChanges = true;
      _saveStatus = EditorSaveStatus.unsaved;
    });
    _scheduleAutosave();
  }

  void _handleParagraphSubmitted(String blockId) {
    final idx = _document.blocks.indexWhere((b) => b.id == blockId);
    if (idx == -1) return;
    final block = _document.blocks[idx];
    if (block is! DocxParagraphBlock) return;

    final ctrl = _controllerFor(block);
    final text = ctrl.text;
    final offset = ctrl.selection.isValid
        ? ctrl.selection.baseOffset.clamp(0, text.length)
        : text.length;

    // Pressing Enter on an empty list item exits the list instead of creating another bullet
    if (block.listType != DocxListType.none && text.trim().isEmpty) {
      _updateActiveParagraph(
        (p) => p.copyWith(listType: DocxListType.none, indentLevel: 0),
      );
      return;
    }

    final beforeText = text.substring(0, offset);
    final afterText = text.substring(offset);
    final baseStyle = ctrl.typingStyle;

    final newId = _nextBlockId('p');
    final newPara = DocxParagraphBlock(
      id: newId,
      runs: [baseStyle.toRun(afterText)],
      listType: block.listType,
      indentLevel: block.indentLevel,
      alignment: block.alignment,
      lineSpacing: block.lineSpacing,
      spaceAfterPt: block.spaceAfterPt,
    );

    _recordUndoSnapshot(immediate: true);
    final nextBlocks = List<DocxBlock>.from(_document.blocks);
    nextBlocks[idx] = block.copyWith(runs: [baseStyle.toRun(beforeText)]);
    nextBlocks.insert(idx + 1, newPara);

    setState(() {
      _document = _document.copyWith(blocks: nextBlocks);
      _activeBlockId = newId;
      _hasUnsavedChanges = true;
      _saveStatus = EditorSaveStatus.unsaved;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final newFocus = _focusNodeFor(newId);
      newFocus.requestFocus();
      final newCtrl = _controllerFor(newPara);
      newCtrl.selection = const TextSelection.collapsed(offset: 0);
    });
    _scheduleAutosave();
  }

  void _handleBackspaceAtStart(String blockId) {
    final idx = _document.blocks.indexWhere((b) => b.id == blockId);
    if (idx == -1) return;
    final current = _document.blocks[idx];
    if (current is! DocxParagraphBlock) return;

    if (current.listType != DocxListType.none) {
      _updateActiveParagraph(
        (p) => p.copyWith(listType: DocxListType.none, indentLevel: 0),
      );
      return;
    }

    if (idx == 0) return;
    final prev = _document.blocks[idx - 1];
    if (prev is! DocxParagraphBlock) return;

    final prevLen = prev.plainText.length;
    final mergedRuns = DocxParagraphBlock.normalizeRuns([
      ...prev.runs,
      ...current.runs,
    ]);

    _recordUndoSnapshot(immediate: true);
    final nextBlocks = List<DocxBlock>.from(_document.blocks);
    nextBlocks[idx - 1] = prev.copyWith(runs: mergedRuns);
    nextBlocks.removeAt(idx);

    setState(() {
      _document = _document.copyWith(blocks: nextBlocks);
      _activeBlockId = prev.id;
      _hasUnsavedChanges = true;
      _saveStatus = EditorSaveStatus.unsaved;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNodeFor(prev.id).requestFocus();
      _controllerFor(nextBlocks[idx - 1] as DocxParagraphBlock)
          .selection = TextSelection.collapsed(
        offset: prevLen,
      );
    });
    _scheduleAutosave();
  }

  // ---------------------------------------------------------------------------
  // Saving, Autosave, Cloud Sync, Save As, Export PDF, Share
  // ---------------------------------------------------------------------------

  void _enterEditMode() {
    final firstPara = _document.blocks
        .whereType<DocxParagraphBlock>()
        .firstOrNull;
    final targetId = _activeBlockId ?? firstPara?.id;
    setState(() {
      _mode = WordEditorMode.editing;
      if (targetId != null) {
        _activeBlockId = targetId;
      }
    });
    if (targetId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _focusNodes[targetId]?.requestFocus();
        }
      });
    }
  }

  void _scheduleAutosave() {
    if (_mode != WordEditorMode.editing) return;
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 1600), () async {
      final recoveryKey = _targetFilePath ?? 'draft_${_document.title}';
      await WordDocumentSyncService.saveRecoveryDraft(
        targetKey: recoveryKey,
        document: _document,
      );
      if (!_document.isLegacyDoc && _targetFilePath != null) {
        await _saveDocumentInternal(silent: true);
      }
    });
  }

  Future<String> _resolveTargetDocxPath({String? customTitle}) async {
    if (_targetFilePath != null &&
        _targetFilePath!.toLowerCase().endsWith('.docx') &&
        !_document.isLegacyDoc &&
        !_isExternalCachePath(_targetFilePath!) &&
        customTitle == null) {
      return _targetFilePath!;
    }
    final userId = context.read<AuthProvider>().currentUser?.id;
    final dir = await LocalStorageService.getLocalVaultDirectory(userId);
    final baseName =
        (customTitle ??
                _displayFileName.replaceAll(
                  RegExp(r'\.(docx|doc)$', caseSensitive: false),
                  '',
                ))
            .replaceAll(RegExp(r'[^\w\s\.-]'), '_');
    final safeName = baseName.trim().isEmpty ? 'Document' : baseName.trim();
    return '${dir.path}${Platform.pathSeparator}${safeName}_${DateTime.now().millisecondsSinceEpoch}.docx';
  }

  Future<bool> _saveDocumentInternal({bool silent = false}) async {
    if (mounted) {
      setState(() => _saveStatus = EditorSaveStatus.saving);
    }
    try {
      final outPath = await _resolveTargetDocxPath();
      final savedFile = await DocxExportService.exportRichDocx(
        document: _document.copyWith(isLegacyDoc: false, sourceFormat: 'docx'),
        filePath: outPath,
      );
      _targetFilePath = savedFile.path;
      await WordDocumentSyncService.clearRecoveryDraft(savedFile.path);
      await WordDocumentSyncService.markPendingSync(savedFile.path);

      if (mounted) {
        final docProvider = context.read<DocumentProvider>();
        final userId = context.read<AuthProvider>().currentUser?.id ?? 'local';
        final fileSize = await savedFile.length();
        final fileName = savedFile.uri.pathSegments.last;

        if (_activeDocModel != null) {
          final existsInProvider = docProvider.documents.any(
            (d) => d.id == _activeDocModel!.id,
          );
          final updated = _activeDocModel!.copyWith(
            title: _document.title,
            fileName: fileName,
            fileSizeBytes: fileSize,
            storagePath: savedFile.path,
            mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            updatedAt: DateTime.now(),
            syncStatus: _cloudSyncState == CloudSyncState.synced
                ? SyncStatus.localOnly
                : _activeDocModel!.syncStatus,
          );
          if (existsInProvider) {
            await docProvider.updateDocument(updated);
          } else {
            await docProvider.addDocument(updated);
          }
          _activeDocModel = updated;
        } else {
          final newModel = DocumentModel(
            id: 'word_${DateTime.now().millisecondsSinceEpoch}',
            userId: userId,
            title: _document.title,
            fileName: fileName,
            mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            fileSizeBytes: fileSize,
            storagePath: savedFile.path,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            syncStatus: SyncStatus.localOnly,
          );
          await docProvider.addDocument(newModel);
          _activeDocModel = newModel;
        }

        setState(() {
          _hasUnsavedChanges = false;
          _saveStatus = EditorSaveStatus.saved;
          _cloudSyncState = CloudSyncState.pendingSync;
          _document = _document.copyWith(
            isLegacyDoc: false,
            sourceFormat: 'docx',
          );
        });

        if (!silent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Saved "${_document.title}.docx"'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
      return true;
    } catch (e) {
      if (mounted) {
        setState(() => _saveStatus = EditorSaveStatus.failed);
        if (!silent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Save failed: $e'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
      }
      return false;
    }
  }

  Future<void> _syncToCloud() async {
    if (_hasUnsavedChanges || _targetFilePath == null) {
      final ok = await _saveDocumentInternal(silent: true);
      if (!ok) return;
    }
    if (_activeDocModel == null || !mounted) return;

    final provider = context.read<DocumentProvider>();
    if (WordDocumentSyncService.hasCloudConflict(
      docModel: _activeDocModel,
      provider: provider,
      localKnownSyncedAt: _lastSyncedAt,
    )) {
      setState(() => _cloudSyncState = CloudSyncState.conflict);
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cloud Sync Conflict'),
          content: const Text(
            'A newer version of this document exists in Cloud Storage. How would you like to proceed?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('cancel'),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('copy'),
              child: const Text('Save as Copy'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop('overwrite'),
              child: const Text('Upload Local'),
            ),
          ],
        ),
      );
      if (choice == 'copy') {
        await _saveAsCopy();
        return;
      }
      if (choice != 'overwrite') return;
    }

    setState(() => _cloudSyncState = CloudSyncState.syncing);
    try {
      final synced = await WordDocumentSyncService.syncDocumentToCloud(
        docModel: _activeDocModel!,
        provider: provider,
      );
      if (mounted && synced != null) {
        setState(() {
          _activeDocModel = synced;
          _cloudSyncState = CloudSyncState.synced;
          _lastSyncedAt = DateTime.now();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Document synced to Cloud Vault'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _cloudSyncState = CloudSyncState.pendingSync);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved locally. Cloud sync will retry when online ($e)',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _saveAsCopy() async {
    final nameCtrl = TextEditingController(text: '${_document.title} (Copy)');
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save As (.docx)'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'New Document Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
            child: const Text('Save Copy'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (newTitle == null || newTitle.isEmpty || !mounted) return;

    final copyPath = await _resolveTargetDocxPath(customTitle: newTitle);
    final copyDoc = _document.copyWith(
      title: newTitle,
      isLegacyDoc: false,
      sourceFormat: 'docx',
    );
    final savedFile = await DocxExportService.exportRichDocx(
      document: copyDoc,
      filePath: copyPath,
    );
    if (!mounted) return;
    final userId = context.read<AuthProvider>().currentUser?.id ?? 'local';
    final docProvider = context.read<DocumentProvider>();
    final newModel = DocumentModel(
      id: 'word_${DateTime.now().millisecondsSinceEpoch}',
      userId: userId,
      title: newTitle,
      fileName: savedFile.uri.pathSegments.last,
      mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      fileSizeBytes: await savedFile.length(),
      storagePath: savedFile.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      syncStatus: SyncStatus.localOnly,
    );
    await docProvider.addDocument(newModel);
    if (!mounted) return;
    setState(() {
      _document = copyDoc;
      _activeDocModel = newModel;
      _targetFilePath = savedFile.path;
      _hasUnsavedChanges = false;
      _saveStatus = EditorSaveStatus.saved;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Saved copy "$newTitle.docx"')));
  }

  Future<void> _exportAsPdf() async {
    try {
      final userId = context.read<AuthProvider>().currentUser?.id;
      final pdfFile = await PdfExportService.generatePdfFromRichDocument(
        document: _document,
        userId: userId,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exported PDF: ${pdfFile.uri.pathSegments.last}'),
          action: SnackBarAction(
            label: 'Share',
            onPressed: () => SharePlus.instance.share(
              ShareParams(files: [XFile(pdfFile.path)]),
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('PDF export failed: $e')));
      }
    }
  }

  Future<void> _shareDocx() async {
    if (_hasUnsavedChanges || _targetFilePath == null) {
      final ok = await _saveDocumentInternal(silent: true);
      if (!ok) return;
    }
    if (_targetFilePath != null &&
        File(_targetFilePath!).existsSync() &&
        mounted) {
      await SmartShareExportSheet.show(
        context,
        file: File(_targetFilePath!),
        document: _activeDocModel,
        title: _displayFileName,
      );
    }
  }

  Future<void> _printDocument() async {
    final userId = context.read<AuthProvider>().currentUser?.id;
    final pdfFile = await PdfExportService.generatePdfFromRichDocument(
      document: _document,
      userId: userId,
    );
    final bytes = await pdfFile.readAsBytes();
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  // ---------------------------------------------------------------------------
  // Insert & Review Actions
  // ---------------------------------------------------------------------------

  Future<void> _insertImage() async {
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Photo Gallery'),
              onTap: () => Navigator.of(ctx).pop('gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_rounded),
              title: const Text('Browse Image File'),
              onTap: () => Navigator.of(ctx).pop('file'),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    Uint8List? bytes;
    String fileName = 'image.png';
    if (source == 'gallery') {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (picked != null) {
        bytes = await picked.readAsBytes();
        fileName = picked.name;
      }
    } else {
      final result = await FilePicker.pickFiles(type: FileType.image);
      if (result.isNotEmpty && result.single.path != null) {
        final f = File(result.single.path!);
        bytes = await f.readAsBytes();
        fileName = result.single.name;
      }
    }

    if (bytes == null || bytes.isEmpty) return;

    final imgBlock = DocxImageBlock(
      id: _nextBlockId('img'),
      imageBytes: bytes,
      fileName: fileName,
      widthPt: 260,
      heightPt: 180,
    );

    _insertBlockAfterActive(imgBlock);
  }

  Future<void> _insertTable() async {
    final rowsData = await DocumentInsertionDialogs.showInsertTableDialog(
      context,
    );
    if (rowsData == null || rowsData.isEmpty) return;

    final tableBlock = DocxTableBlock(
      id: _nextBlockId('tbl'),
      rows: [
        for (int r = 0; r < rowsData.length; r++)
          [
            for (final cellText in rowsData[r])
              DocxTableCell(
                isHeader: r == 0,
                backgroundColorHex: r == 0 ? 'F1F5F9' : null,
                paragraphs: [
                  DocxParagraphBlock(
                    id: _nextBlockId('cp'),
                    runs: [DocxRun(text: cellText, bold: r == 0)],
                  ),
                ],
              ),
          ],
      ],
    );
    _insertBlockAfterActive(tableBlock);
  }

  Future<void> _insertHyperlink() async {
    final textCtrl = TextEditingController();
    final urlCtrl = TextEditingController(text: 'https://');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Insert Hyperlink'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: textCtrl,
              decoration: const InputDecoration(
                labelText: 'Display Text',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: 'URL',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Insert'),
          ),
        ],
      ),
    );
    final label = textCtrl.text.trim();
    final url = urlCtrl.text.trim();
    textCtrl.dispose();
    urlCtrl.dispose();

    if (confirmed != true || url.isEmpty) return;
    final display = label.isEmpty ? url : label;
    final target = _getActiveParagraph();
    if (target == null) return;

    _applyDocumentEdit((doc) {
      final blocks = doc.blocks.map((b) {
        if (b is DocxParagraphBlock && b.id == target.id) {
          final nextRuns = DocxParagraphBlock.normalizeRuns([
            ...b.runs,
            DocxRun(
              text: b.plainText.isEmpty ? display : ' $display',
              underline: true,
              textColorHex: '1D4ED8',
              hyperlinkUrl: url,
            ),
          ]);
          return b.copyWith(runs: nextRuns);
        }
        return b;
      }).toList();
      return doc.copyWith(blocks: blocks);
    });
  }

  Future<void> _editHeaderFooterDialog({required bool isHeader}) async {
    final ctrl = TextEditingController(
      text: isHeader ? _document.headerText : _document.footerText,
    );
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isHeader ? 'Edit Header' : 'Edit Footer'),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(
            labelText: isHeader ? 'Header Text' : 'Footer Text (use {page})',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    _applyDocumentEdit(
      (doc) => isHeader
          ? doc.copyWith(headerText: saved)
          : doc.copyWith(footerText: saved),
    );
  }

  void _insertBlockAfterActive(DocxBlock newBlock) {
    _applyDocumentEdit((doc) {
      final blocks = List<DocxBlock>.from(doc.blocks);
      final idx = blocks.indexWhere((b) => b.id == _activeBlockId);
      final insertAt = idx == -1 ? blocks.length : idx + 1;
      blocks.insert(insertAt, newBlock);
      // Ensure a trailing paragraph exists so user can always keep typing below
      if (insertAt == blocks.length - 1) {
        blocks.add(
          DocxParagraphBlock(
            id: _nextBlockId('p'),
            runs: const [DocxRun(text: '')],
          ),
        );
      }
      return doc.copyWith(blocks: blocks);
    });
  }

  // ---------------------------------------------------------------------------
  // Find & Replace
  // ---------------------------------------------------------------------------

  void _runSearch(String query) {
    final q = query.trim().toLowerCase();
    final matches = <String>[];
    if (q.isNotEmpty) {
      for (final b in _document.blocks) {
        if (b is DocxParagraphBlock && b.plainText.toLowerCase().contains(q)) {
          matches.add(b.id);
        }
      }
    }
    setState(() {
      _searchQuery = query;
      _searchMatchBlockIds = matches;
      _activeSearchIndex = 0;
    });
  }

  void _replaceAllOccurrences() {
    final q = _searchQuery.trim();
    if (q.isEmpty) return;
    final rep = _replaceController.text;
    final regex = RegExp(RegExp.escape(q), caseSensitive: false);
    _applyDocumentEdit((doc) {
      final blocks = doc.blocks.map((b) {
        if (b is DocxParagraphBlock) {
          final updatedRuns = b.runs
              .map((r) => r.copyWith(text: r.text.replaceAll(regex, rep)))
              .toList();
          return b.copyWith(
            runs: DocxParagraphBlock.normalizeRuns(updatedRuns),
          );
        }
        return b;
      }).toList();
      return doc.copyWith(blocks: blocks);
    });
    _runSearch(_searchQuery);
  }

  // ---------------------------------------------------------------------------
  // Dialogs & Back Navigation
  // ---------------------------------------------------------------------------

  void _jumpToSearchMatch(int delta) {
    if (_searchMatchBlockIds.isEmpty) return;
    setState(() {
      _activeSearchIndex =
          (_activeSearchIndex + delta) % _searchMatchBlockIds.length;
      if (_activeSearchIndex < 0) {
        _activeSearchIndex += _searchMatchBlockIds.length;
      }
      _activeBlockId = _searchMatchBlockIds[_activeSearchIndex];
    });
    _focusNodes[_activeBlockId]?.requestFocus();
  }

  Future<void> _handleBack() async {
    if (_isFullScreen) {
      setState(() => _isFullScreen = false);
      return;
    }
    if (!_hasUnsavedChanges) {
      Navigator.of(context).pop();
      return;
    }
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved Changes'),
        content: const Text(
          'Save your edits to this Word document before closing?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('discard'),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('Keep Editing'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop('save'),
            child: const Text('Save & Close'),
          ),
        ],
      ),
    );
    if (action == 'discard' && mounted) {
      Navigator.of(context).pop();
    } else if (action == 'save') {
      final ok = await _saveDocumentInternal(silent: true);
      if (ok && mounted) Navigator.of(context).pop();
    }
  }

  void _showDocumentInfoDialog() {
    final pages = WordDocumentCanvas.paginateBlocks(_document).length;
    final ps = _document.pageSettings;
    final fileSize =
        (_targetFilePath != null && File(_targetFilePath!).existsSync())
        ? File(_targetFilePath!).lengthSync()
        : DocxExportService.serializeRichDocx(_document).length;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Document Information'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _statRow('File Name', _displayFileName),
            _statRow(
              'Format',
              _document.isLegacyDoc ? '.doc (Legacy)' : '.docx',
            ),
            _statRow('Size', '${(fileSize / 1024).toStringAsFixed(1)} KB'),
            _statRow(
              'Page Layout',
              '${ps.pageSize.label} (${ps.orientation.name})',
            ),
            _statRow(
              'Margins (pt)',
              'T:${ps.marginTopPt.round()} B:${ps.marginBottomPt.round()} '
                  'L:${ps.marginLeftPt.round()} R:${ps.marginRightPt.round()}',
            ),
            _statRow('Pages / Words', '$pages / ${_document.wordCount}'),
            _statRow('Sync Status', _cloudSyncLabel()),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _applyHeadingLevel(int lvl) {
    final target = _getActiveParagraph();
    if (target == null) return;
    final targetSize = switch (lvl) {
      1 => 20.0,
      2 => 16.0,
      3 => 13.5,
      4 => 12.0,
      _ => _document.defaultFontSize,
    };
    final targetBold = lvl > 0;
    _updateActiveParagraph((p) {
      final updatedRuns = p.runs
          .map((r) => r.copyWith(fontSize: targetSize, bold: targetBold))
          .toList();
      return p.copyWith(
        headingLevel: lvl,
        hasResolvedHeadingStyle: true,
        styleId: lvl == 0 ? 'Normal' : 'Heading$lvl',
        runs: updatedRuns.isNotEmpty
            ? updatedRuns
            : [DocxRun(text: '', fontSize: targetSize, bold: targetBold)],
      );
    });
  }

  void _clearActiveFormatting() {
    final target = _getActiveParagraph();
    if (target == null) return;
    _recordUndoSnapshot(immediate: true);
    final ctrl = _controllerFor(target);
    final clearedRuns = ctrl.applyRunTransform((r) => DocxRun(text: r.text));
    setState(() {
      _document = _document.copyWith(
        blocks: _document.blocks
            .map(
              (b) => (b is DocxParagraphBlock && b.id == target.id)
                  ? b.copyWith(
                      headingLevel: 0,
                      hasResolvedHeadingStyle: false,
                      styleId: 'Normal',
                      runs: clearedRuns,
                    )
                  : b,
            )
            .toList(),
      );
      _hasUnsavedChanges = true;
      _saveStatus = EditorSaveStatus.unsaved;
    });
    _scheduleAutosave();
  }

  void _showWordCountDialog() {
    final pages = WordDocumentCanvas.paginateBlocks(_document).length;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Document Statistics'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _statRow('Pages', '$pages'),
            _statRow('Words', '${_document.wordCount}'),
            _statRow('Characters', '${_document.characterCount}'),
            _statRow('Paragraphs', '${_document.paragraphCount}'),
            _statRow('Tables', '${_document.tableCount}'),
            _statRow('Images', '${_document.imageCount}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _statRow(String label, String val) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Color(0xFF475569))),
        Text(val, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    ),
  );

  void _showMoreOptions() {
    final pages = WordDocumentCanvas.paginateBlocks(_document).length;
    final fileSize =
        (_targetFilePath != null && File(_targetFilePath!).existsSync())
        ? File(_targetFilePath!).lengthSync()
        : DocxExportService.serializeRichDocx(_document).length;

    EditorMoreOptionsSheet.show(
      context,
      title: _displayFileName,
      fileSizeBytes: fileSize,
      pageCount: pages,
      wordCount: _document.wordCount,
      charCount: _document.characterCount,
      lastModified: DateTime.now(),
      cloudSyncLabel: _cloudSyncLabel(),
      onCloudSync: _syncToCloud,
      onAction: (action) {
        switch (action) {
          case EditorMoreAction.rename:
            _promptRename();
            break;
          case EditorMoreAction.saveCopy:
            _saveAsCopy();
            break;
          case EditorMoreAction.exportPdf:
            _exportAsPdf();
            break;
          case EditorMoreAction.exportDocx:
            _saveDocumentInternal();
            break;
          case EditorMoreAction.share:
            _shareDocx();
            break;
          case EditorMoreAction.print:
            _printDocument();
            break;
          case EditorMoreAction.documentInfo:
            _showWordCountDialog();
            break;
          case EditorMoreAction.pageSetup:
            setState(() {
              _mode = WordEditorMode.editing;
              _activeTab = WordRibbonTab.layout;
            });
            break;
        }
      },
    );
  }

  Future<void> _promptRename() async {
    final ctrl = TextEditingController(text: _document.title);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Document'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName != null && newName.isNotEmpty) {
      setState(() {
        _explicitFileName = newName.endsWith('.docx')
            ? newName
            : '$newName.docx';
      });
      _applyDocumentEdit((doc) => doc.copyWith(title: newName));
    }
  }

  String _cloudSyncLabel() {
    switch (_cloudSyncState) {
      case CloudSyncState.synced:
        return 'Cloud Synced';
      case CloudSyncState.syncing:
        return 'Syncing...';
      case CloudSyncState.pendingSync:
        return 'Pending Sync';
      case CloudSyncState.conflict:
        return 'Sync Conflict';
      case CloudSyncState.failed:
        return 'Sync Failed';
      case CloudSyncState.savedLocal:
      case CloudSyncState.localOnly:
        return 'Local Vault';
    }
  }

  @override
  Widget build(BuildContext context) {
    final activePara = _getActiveParagraph();
    final activeCtrl = activePara != null ? _controllers[activePara.id] : null;
    final activeStyle = activeCtrl?.styleAtCursor();
    final activeRun = activePara?.runs.firstOrNull;
    final pages = WordDocumentCanvas.paginateBlocks(_document);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: const Color(0xFFE5E7EB),
        appBar: _isFullScreen
            ? null
            : EditorHeaderBar(
                title: _displayFileName,
                subtitle:
                    '${pages.length} ${pages.length == 1 ? 'page' : 'pages'}',
                showBrandBadge: true,
                isReadingMode: _mode == WordEditorMode.reading,
                onEnterEditMode: _enterEditMode,
                onSearch: () =>
                    setState(() => _showFindReplace = !_showFindReplace),
                isSearching: _showFindReplace,
                onShare: _shareDocx,
                onTitleChanged: (newTitle) {
                  setState(() {
                    _explicitFileName = newTitle.endsWith('.docx')
                        ? newTitle
                        : '$newTitle.docx';
                  });
                  _applyDocumentEdit((doc) => doc.copyWith(title: newTitle));
                },
                saveStatus: _saveStatus,
                cloudSyncLabel: _cloudSyncLabel(),
                isCloudSyncing: _cloudSyncState == CloudSyncState.syncing,
                canUndo: _undoStack.isNotEmpty,
                canRedo: _redoStack.isNotEmpty,
                onUndo: _undo,
                onRedo: _redo,
                onSave: () => _saveDocumentInternal(),
                onMoreOptions: _showMoreOptions,
                onBackPressed: _handleBack,
              ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (_loadError != null)
                    MaterialBanner(
                      content: Text(_loadError!),
                      actions: [
                        TextButton(
                          onPressed: () => setState(() => _loadError = null),
                          child: const Text('Dismiss'),
                        ),
                      ],
                    ),
                  if (_document.isLegacyDoc)
                    Container(
                      width: double.infinity,
                      color: const Color(0xFFFEF3C7),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: Color(0xFF92400E),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Legacy .doc opened safely. Saving creates a new .docx copy and preserves the original .doc file.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_mode == WordEditorMode.editing && !_isFullScreen)
                    WordRibbonBar(
                      activeTab: _activeTab,
                      onTabChanged: (t) => setState(() => _activeTab = t),
                      mode: _mode,
                      isPageView: _isPageView,
                      zoomScale: _zoomScale,
                      isFullScreen: _isFullScreen,
                      activeFontFamily:
                          activeStyle?.fontFamily ??
                          activeRun?.fontFamily ??
                          _document.defaultFontFamily,
                      activeFontSize:
                          activeStyle?.fontSize ??
                          activeRun?.fontSize ??
                          _document.defaultFontSize,
                      isBold: activeStyle?.bold ?? activeRun?.bold ?? false,
                      isItalic:
                          activeStyle?.italic ?? activeRun?.italic ?? false,
                      isUnderline:
                          activeStyle?.underline ??
                          activeRun?.underline ??
                          false,
                      isStrikethrough:
                          activeStyle?.strikethrough ??
                          activeRun?.strikethrough ??
                          false,
                      activeTextColorHex:
                          activeStyle?.textColorHex ?? activeRun?.textColorHex,
                      activeHighlightHex:
                          activeStyle?.highlightColorHex ??
                          activeRun?.highlightColorHex,
                      alignment: activePara?.alignment ?? DocxAlignment.left,
                      listType: activePara?.listType ?? DocxListType.none,
                      indentLevel: activePara?.indentLevel ?? 0,
                      headingLevel: activePara?.headingLevel ?? 0,
                      lineSpacing: activePara?.lineSpacing ?? 1.15,
                      spaceAfterPt: activePara?.spaceAfterPt ?? 6.0,
                      pageSettings: _document.pageSettings,
                      showPageNumbers: _document.showPageNumbers,
                      wordCount: _document.wordCount,
                      pageCount: pages.length,
                      onFontFamilyChanged: (f) =>
                          _applyRunFormatting((r) => r.copyWith(fontFamily: f)),
                      onFontSizeChanged: (s) =>
                          _applyRunFormatting((r) => r.copyWith(fontSize: s)),
                      onToggleBold: () => _applyRunFormatting(
                        (r) => r.copyWith(
                          bold:
                              !(activeStyle?.bold ?? activeRun?.bold ?? false),
                        ),
                      ),
                      onToggleItalic: () => _applyRunFormatting(
                        (r) => r.copyWith(
                          italic:
                              !(activeStyle?.italic ??
                                  activeRun?.italic ??
                                  false),
                        ),
                      ),
                      onToggleUnderline: () => _applyRunFormatting(
                        (r) => r.copyWith(
                          underline:
                              !(activeStyle?.underline ??
                                  activeRun?.underline ??
                                  false),
                        ),
                      ),
                      onToggleStrikethrough: () => _applyRunFormatting(
                        (r) => r.copyWith(
                          strikethrough:
                              !(activeStyle?.strikethrough ??
                                  activeRun?.strikethrough ??
                                  false),
                        ),
                      ),
                      onTextColorChanged: (hex) => _applyRunFormatting(
                        (r) => hex == null
                            ? r.copyWith(clearTextColor: true)
                            : r.copyWith(textColorHex: hex),
                      ),
                      onHighlightColorChanged: (hex) => _applyRunFormatting(
                        (r) => hex == null
                            ? r.copyWith(clearHighlightColor: true)
                            : r.copyWith(highlightColorHex: hex),
                      ),
                      onAlignmentChanged: (a) => _updateActiveParagraph(
                        (p) => p.copyWith(alignment: a),
                      ),
                      onToggleBullet: () => _updateActiveParagraph(
                        (p) => p.copyWith(
                          listType: p.listType == DocxListType.bullet
                              ? DocxListType.none
                              : DocxListType.bullet,
                        ),
                      ),
                      onToggleNumbered: () => _updateActiveParagraph(
                        (p) => p.copyWith(
                          listType: p.listType == DocxListType.numbered
                              ? DocxListType.none
                              : DocxListType.numbered,
                        ),
                      ),
                      onDecreaseIndent: () => _updateActiveParagraph(
                        (p) => p.copyWith(
                          indentLevel: (p.indentLevel - 1).clamp(0, 6),
                        ),
                      ),
                      onIncreaseIndent: () => _updateActiveParagraph(
                        (p) => p.copyWith(
                          indentLevel: (p.indentLevel + 1).clamp(0, 6),
                        ),
                      ),
                      onHeadingLevelChanged: _applyHeadingLevel,
                      onClearFormatting: _clearActiveFormatting,
                      onInsertImage: _insertImage,
                      onInsertTable: _insertTable,
                      onInsertHyperlink: _insertHyperlink,
                      onTogglePageNumber: () => _applyDocumentEdit(
                        (doc) =>
                            doc.copyWith(showPageNumbers: !doc.showPageNumbers),
                      ),
                      onEditHeader: () =>
                          _editHeaderFooterDialog(isHeader: true),
                      onEditFooter: () =>
                          _editHeaderFooterDialog(isHeader: false),
                      onInsertPageBreak: () => _insertBlockAfterActive(
                        DocxPageBreakBlock(id: _nextBlockId('pb')),
                      ),
                      onPageSizeChanged: (sz) => _applyDocumentEdit(
                        (doc) => doc.copyWith(
                          pageSettings: doc.pageSettings.copyWith(pageSize: sz),
                        ),
                      ),
                      onOrientationChanged: (o) => _applyDocumentEdit(
                        (doc) => doc.copyWith(
                          pageSettings: doc.pageSettings.copyWith(
                            orientation: o,
                          ),
                        ),
                      ),
                      onMarginPresetChanged: (m) => _applyDocumentEdit(
                        (doc) => doc.copyWith(
                          pageSettings: doc.pageSettings.withMarginPreset(m),
                        ),
                      ),
                      onParagraphSpacingChanged: (sp) => _updateActiveParagraph(
                        (p) => p.copyWith(spaceAfterPt: sp),
                      ),
                      onLineSpacingChanged: (ls) => _updateActiveParagraph(
                        (p) => p.copyWith(lineSpacing: ls),
                      ),
                      onPageBorderChanged: (b) => _applyDocumentEdit(
                        (doc) => doc.copyWith(
                          pageSettings: doc.pageSettings.copyWith(
                            pageBorderStyle: b,
                          ),
                        ),
                      ),
                      onToggleFindReplace: () =>
                          setState(() => _showFindReplace = !_showFindReplace),
                      onShowWordCount: _showWordCountDialog,
                      onShowDocumentInfo: _showDocumentInfoDialog,
                      onModeChanged: (m) => setState(() => _mode = m),
                      onPageViewChanged: (pv) =>
                          setState(() => _isPageView = pv),
                      onZoomChanged: (z) =>
                          setState(() => _zoomScale = z.clamp(0.5, 3.0)),
                      onFitWidth: () =>
                          setState(() => _zoomScale = _fitWidthScale),
                      onFitPage: () =>
                          setState(() => _zoomScale = _fitPageScale),
                      onToggleFullScreen: () =>
                          setState(() => _isFullScreen = !_isFullScreen),
                    ),
                  if (_showFindReplace &&
                      _mode == WordEditorMode.editing &&
                      !_isFullScreen)
                    _buildFindReplaceBar(),
                  Expanded(
                    child: Stack(
                      children: [
                        WordDocumentCanvas(
                          document: _document,
                          mode: _mode,
                          isPageView: _isPageView,
                          zoomScale: _zoomScale,
                          onZoomScaleChanged: (z) =>
                              setState(() => _zoomScale = z.clamp(0.5, 3.0)),
                          onViewportScalesChanged: (fw, fp) {
                            _fitWidthScale = fw;
                            _fitPageScale = fp;
                          },
                          controllerForTableCell: _tableCellControllerFor,
                          activeBlockId: _activeBlockId,
                          searchQuery: _searchQuery,
                          activeSearchBlockId: _searchMatchBlockIds.isNotEmpty
                              ? _searchMatchBlockIds[_activeSearchIndex.clamp(
                                  0,
                                  _searchMatchBlockIds.length - 1,
                                )]
                              : null,
                          controllerForBlock: _controllerFor,
                          focusNodeForBlock: _focusNodeFor,
                          onBlockFocused: (id) {
                            if (_activeBlockId != id) {
                              setState(() => _activeBlockId = id);
                            }
                          },
                          onParagraphRunsChanged: _handleParagraphRunsChanged,
                          onParagraphSubmitted: _handleParagraphSubmitted,
                          onBackspaceAtStart: _handleBackspaceAtStart,
                          onTableCellChanged: (tableId, row, col, text) {
                            _applyDocumentEdit((doc) {
                              final blocks = doc.blocks.map((b) {
                                if (b is DocxTableBlock && b.id == tableId) {
                                  final nextRows = b.rows
                                      .map(
                                        (r) => r.map((c) => c.clone()).toList(),
                                      )
                                      .toList();
                                  if (row < nextRows.length &&
                                      col < nextRows[row].length) {
                                    final oldCell = nextRows[row][col];
                                    final oldFirstRun = oldCell
                                        .paragraphs
                                        .firstOrNull
                                        ?.runs
                                        .firstOrNull;
                                    nextRows[row][col] = oldCell.copyWith(
                                      paragraphs: [
                                        DocxParagraphBlock(
                                          id: _nextBlockId('cp'),
                                          alignment:
                                              oldCell
                                                  .paragraphs
                                                  .firstOrNull
                                                  ?.alignment ??
                                              DocxAlignment.left,
                                          runs: [
                                            oldFirstRun != null
                                                ? oldFirstRun.copyWith(
                                                    text: text,
                                                  )
                                                : DocxRun(
                                                    text: text,
                                                    bold: oldCell.isHeader,
                                                  ),
                                          ],
                                        ),
                                      ],
                                    );
                                  }
                                  return b.copyWith(rows: nextRows);
                                }
                                return b;
                              }).toList();
                              return doc.copyWith(blocks: blocks);
                            }, immediateUndo: false);
                          },
                          onAddTableRow: (tableId) {
                            _applyDocumentEdit((doc) {
                              final blocks = doc.blocks.map((b) {
                                if (b is DocxTableBlock && b.id == tableId) {
                                  final cols = b.rows.isNotEmpty
                                      ? b.rows.first.length
                                      : 2;
                                  final newRow = List.generate(
                                    cols,
                                    (_) => DocxTableCell(
                                      paragraphs: [
                                        DocxParagraphBlock(
                                          id: _nextBlockId('cp'),
                                          runs: const [DocxRun(text: '')],
                                        ),
                                      ],
                                    ),
                                  );
                                  return b.copyWith(rows: [...b.rows, newRow]);
                                }
                                return b;
                              }).toList();
                              return doc.copyWith(blocks: blocks);
                            });
                          },
                          onDeleteBlock: (blockId) {
                            _applyDocumentEdit((doc) {
                              final next = doc.blocks
                                  .where((b) => b.id != blockId)
                                  .toList();
                              if (next.isEmpty) {
                                next.add(
                                  DocxParagraphBlock(
                                    id: _nextBlockId('p'),
                                    runs: const [DocxRun(text: '')],
                                  ),
                                );
                              }
                              return doc.copyWith(blocks: next);
                            });
                          },
                          onResizeImage: (imgId, w, h) {
                            _applyDocumentEdit((doc) {
                              final blocks = doc.blocks.map((b) {
                                if (b is DocxImageBlock && b.id == imgId) {
                                  return b.copyWith(widthPt: w, heightPt: h);
                                }
                                return b;
                              }).toList();
                              return doc.copyWith(blocks: blocks);
                            });
                          },
                          onAlignImage: (imgId, align) {
                            _applyDocumentEdit((doc) {
                              final blocks = doc.blocks.map((b) {
                                if (b is DocxImageBlock && b.id == imgId) {
                                  return b.copyWith(alignment: align);
                                }
                                return b;
                              }).toList();
                              return doc.copyWith(blocks: blocks);
                            });
                          },
                          onOpenHyperlink: (url) async {
                            final uri = Uri.tryParse(url);
                            if (uri != null && await canLaunchUrl(uri)) {
                              await launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              );
                            }
                          },
                        ),
                        if (_mode == WordEditorMode.reading || _isFullScreen)
                          Positioned(
                            bottom: 14,
                            left: 12,
                            right: 12,
                            child: SafeArea(
                              top: false,
                              child: Center(child: _buildReadingZoomBar()),
                            ),
                          ),
                        if (_isFullScreen)
                          Positioned(
                            top: 10,
                            right: 12,
                            child: SafeArea(
                              bottom: false,
                              child: Material(
                                color: const Color(0xFF1F2937)
                                    .withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(20),
                                child: InkWell(
                                  key: const ValueKey(
                                    'word_exit_fullscreen_btn',
                                  ),
                                  borderRadius: BorderRadius.circular(20),
                                  onTap: () =>
                                      setState(() => _isFullScreen = false),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.fullscreen_exit_rounded,
                                          size: 16,
                                          color: Colors.white,
                                        ),
                                        SizedBox(width: 5),
                                        Text(
                                          'Exit Full Screen',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildReadingZoomBar() {
    final percent = (_zoomScale * 100).round();
    final fitWidthActive = (_zoomScale - _fitWidthScale).abs() < 0.025;
    final fitPageActive =
        !fitWidthActive && (_zoomScale - _fitPageScale).abs() < 0.025;

    return Container(
      key: const ValueKey('word_reading_zoom_bar'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937).withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: const ValueKey('word_reading_zoom_out_btn'),
              constraints: const BoxConstraints(minWidth: 32, minHeight: 34),
              padding: EdgeInsets.zero,
              tooltip: 'Zoom Out',
              icon: const Icon(
                Icons.remove_rounded,
                size: 18,
                color: Colors.white,
              ),
              onPressed: _zoomScale <= 0.5
                  ? null
                  : () => setState(
                      () => _zoomScale = (_zoomScale - 0.15).clamp(0.5, 3.0),
                    ),
            ),
            InkWell(
              key: const ValueKey('word_reading_zoom_reset_btn'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _zoomScale = 1.0),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  '$percent%',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('word_reading_zoom_in_btn'),
              constraints: const BoxConstraints(minWidth: 32, minHeight: 34),
              padding: EdgeInsets.zero,
              tooltip: 'Zoom In',
              icon: const Icon(
                Icons.add_rounded,
                size: 18,
                color: Colors.white,
              ),
              onPressed: _zoomScale >= 3.0
                  ? null
                  : () => setState(
                      () => _zoomScale = (_zoomScale + 0.15).clamp(0.5, 3.0),
                    ),
            ),
            Container(
              width: 1,
              height: 18,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              color: Colors.white24,
            ),
            _ZoomModeChip(
              key: const ValueKey('word_reading_fit_width_btn'),
              label: 'Width',
              active: fitWidthActive,
              onTap: () => setState(() => _zoomScale = _fitWidthScale),
            ),
            _ZoomModeChip(
              key: const ValueKey('word_reading_fit_page_btn'),
              label: 'Page',
              active: fitPageActive,
              onTap: () => setState(() => _zoomScale = _fitPageScale),
            ),
            IconButton(
              key: const ValueKey('word_reading_fullscreen_btn'),
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              padding: EdgeInsets.zero,
              tooltip: _isFullScreen ? 'Exit Full Screen' : 'Full Screen',
              icon: Icon(
                _isFullScreen
                    ? Icons.fullscreen_exit_rounded
                    : Icons.fullscreen_rounded,
                size: 19,
                color: _isFullScreen ? JmEditorTheme.neonGreen : Colors.white,
              ),
              onPressed: () => setState(() => _isFullScreen = !_isFullScreen),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFindReplaceBar() {
    final matchDisplay = _searchMatchBlockIds.isEmpty
        ? '0'
        : '${_activeSearchIndex + 1}/${_searchMatchBlockIds.length}';
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('word_find_input'),
              controller: _findController,
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Find...',
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
              ),
              onChanged: _runSearch,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              key: const ValueKey('word_replace_input'),
              controller: _replaceController,
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Replace...',
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            matchDisplay,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
          IconButton(
            key: const ValueKey('word_find_prev_btn'),
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 18),
            tooltip: 'Previous Match',
            onPressed: _searchMatchBlockIds.isEmpty
                ? null
                : () => _jumpToSearchMatch(-1),
          ),
          IconButton(
            key: const ValueKey('word_find_next_btn'),
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
            tooltip: 'Next Match',
            onPressed: _searchMatchBlockIds.isEmpty
                ? null
                : () => _jumpToSearchMatch(1),
          ),
          TextButton(
            key: const ValueKey('word_replace_all_btn'),
            onPressed: _replaceAllOccurrences,
            child: const Text('All', style: TextStyle(fontSize: 12)),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () => setState(() {
              _showFindReplace = false;
              _searchQuery = '';
              _searchMatchBlockIds = [];
            }),
          ),
        ],
      ),
    );
  }
}

class _ZoomModeChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ZoomModeChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? JmEditorTheme.emerald.withValues(alpha: 0.35)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? JmEditorTheme.neonGreen : Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
