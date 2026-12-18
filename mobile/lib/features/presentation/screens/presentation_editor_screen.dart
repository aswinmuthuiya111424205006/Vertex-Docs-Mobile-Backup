import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/storage/local_storage_service.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../documents/models/document_model.dart';
import '../../documents/models/document_permission_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/services/document_permission_service.dart';
import '../../documents/widgets/manage_access_sheet.dart';
import '../../office/screens/office_editor_screen.dart';
import '../models/presentation_models.dart';
import '../services/presentation_export_service.dart';
import '../services/presentation_import_service.dart';
import '../services/presentation_service.dart';
import '../widgets/slide_canvas.dart';
import '../widgets/slide_thumbnail_panel.dart';
import 'presentation_slideshow_screen.dart';

/// Complete PowerPoint (.pptx / .ppt) experience with:
/// - Presentation View Mode (default)
/// - Presentation Edit Mode (permission-gated)
/// - Full-Screen Slideshow Mode
class PresentationEditorScreen extends StatefulWidget {
  final DocumentModel? document;
  final File? file;
  final String? title;
  final bool embeddedInTab;
  final bool isExternalFile;
  final ValueChanged<bool>? onUnsavedChanged;
  final DocumentPermissionsInfo? initialPermissions;

  const PresentationEditorScreen({
    super.key,
    this.document,
    this.file,
    this.title,
    this.embeddedInTab = false,
    this.isExternalFile = false,
    this.onUnsavedChanged,
    this.initialPermissions,
  });

  @override
  State<PresentationEditorScreen> createState() =>
      _PresentationEditorScreenState();
}

class _PresentationEditorScreenState extends State<PresentationEditorScreen> {
  PresentationService? _service;
  File? _activeFile;
  String _fileName = 'Presentation.pptx';
  bool _loading = true;
  bool _saving = false;
  bool _isLegacyPpt = false;
  String? _errorMessage;
  bool _showThumbnails = true;

  DocumentPermissionsInfo _permissions = DocumentPermissionsInfo(
    documentId: '',
    fileName: '',
    currentUserRole: DocumentRole.owner,
    ownerId: '',
    ownerName: 'You',
    ownerEmail: '',
    collaborators: const [],
  );

  String? _inlineEditingObjectId;
  final TextEditingController _inlineTextController = TextEditingController();
  final FocusNode _inlineFocusNode = FocusNode();
  final TransformationController _viewTransformController =
      TransformationController();

  @override
  void initState() {
    super.initState();
    _activeFile = widget.file;
    _fileName =
        widget.title ??
        widget.document?.title ??
        (widget.file != null
            ? _basename(widget.file!.path)
            : 'Presentation.pptx');
    if (widget.initialPermissions != null) {
      _permissions = widget.initialPermissions!;
    }
    _initDeckAndPermissions();
  }

  @override
  void dispose() {
    _service?.removeListener(_onServiceChanged);
    _service?.dispose();
    _inlineTextController.dispose();
    _inlineFocusNode.dispose();
    _viewTransformController.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    widget.onUnsavedChanged?.call(_service?.isDirty ?? false);
    if (mounted) setState(() {});
  }

  void _initDeckAndPermissions() {
    try {
      PresentationDeck deck;
      if (_activeFile != null && _activeFile!.existsSync()) {
        final bytes = _activeFile!.readAsBytesSync();
        deck = PresentationImportService.importBytes(
          bytes,
          fileName: _fileName,
        );
      } else {
        deck = PresentationImportService.createBlankDeck(fileName: _fileName);
      }

      final svc = PresentationService(deck: deck);
      svc.addListener(_onServiceChanged);
      _service = svc;
      _loading = false;
      _isLegacyPpt = false;
    } on LegacyPptUnsupportedException catch (e) {
      _loading = false;
      _isLegacyPpt = true;
      _errorMessage = e.message;
    } catch (e) {
      _loading = false;
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
    }

    _loadCloudPermissions();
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
    } catch (_) {
      // Keep safe default if offline or permission endpoint unavailable.
    }
  }

  // ---------------------------------------------------------------------------
  // Mode & Permissions
  // ---------------------------------------------------------------------------

  void _enterEditMode() {
    final svc = _service;
    if (svc == null) return;
    if (!_permissions.currentUserRole.canEdit) {
      _showSnack(
        'View-only access. Ask the owner for Editor permission to edit this presentation.',
        isError: true,
      );
      return;
    }
    svc.setMode(PresentationMode.edit);
  }

  void _exitEditMode() {
    _commitInlineTextEdit();
    _service?.setMode(PresentationMode.view);
  }

  Future<void> _startSlideshow() async {
    final svc = _service;
    if (svc == null) return;
    _commitInlineTextEdit();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PresentationSlideshowScreen(
          deck: svc.deck.deepCopy(),
          initialSlideIndex: svc.activeSlideIndex,
        ),
      ),
    );
  }

  Future<void> _openManageAccessOrShare() async {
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
    await _shareCurrentFile();
  }

  Future<void> _shareCurrentFile() async {
    final svc = _service;
    if (svc == null) return;
    try {
      File? target = _activeFile;
      if (target == null || !await target.exists() || svc.isDirty) {
        final dir = await LocalStorageService.getLocalVaultDirectory();
        final outName = _ensurePptxExtension(_fileName);
        target = LocalStorageService.resolveUniqueVaultFile(dir, outName);
        await PresentationExportService.saveToFile(svc.deck, target);
      }
      await SharePlus.instance.share(
        ShareParams(files: [XFile(target.path)], text: _fileName),
      );
    } catch (e) {
      _showSnack('Share failed: $e', isError: true);
    }
  }

  // ---------------------------------------------------------------------------
  // Save / Save As / Export PDF / Collabora Fallback
  // ---------------------------------------------------------------------------

  String _ensurePptxExtension(String name) {
    final trimmed = name.trim().isEmpty ? 'Presentation' : name.trim();
    if (trimmed.toLowerCase().endsWith('.pptx')) return trimmed;
    final stem = _basenameWithoutExtension(trimmed);
    return '$stem.pptx';
  }

  String _basename(String path) => path.split(RegExp(r'[\\/]')).last;

  String _basenameWithoutExtension(String path) {
    final name = _basename(path);
    final idx = name.lastIndexOf('.');
    return idx > 0 ? name.substring(0, idx) : name;
  }

  String _extension(String path) {
    final name = _basename(path);
    final idx = name.lastIndexOf('.');
    return idx >= 0 ? name.substring(idx) : '';
  }

  Future<bool> _save() async {
    final svc = _service;
    if (svc == null || _saving) return false;
    _commitInlineTextEdit();
    setState(() => _saving = true);
    try {
      File targetFile;
      if (_activeFile != null) {
        final ext = _extension(_activeFile!.path).toLowerCase();
        if (ext == '.pptx') {
          targetFile = _activeFile!;
        } else {
          final dir = _activeFile!.parent;
          targetFile = File(
            '${dir.path}${Platform.pathSeparator}${_ensurePptxExtension(_fileName)}',
          );
        }
      } else {
        final dir = await LocalStorageService.getLocalVaultDirectory();
        targetFile = LocalStorageService.resolveUniqueVaultFile(
          dir,
          _ensurePptxExtension(_fileName),
        );
      }

      await PresentationExportService.saveToFile(svc.deck, targetFile);

      // Reopen verification
      final savedBytes = await targetFile.readAsBytes();
      PresentationImportService.importBytes(
        savedBytes,
        fileName: _basename(targetFile.path),
      );

      final doc = widget.document;
      if (doc != null &&
          !doc.id.startsWith('local_') &&
          !doc.id.startsWith('ext_')) {
        await DocumentPermissionService.updateDocumentContent(
          documentId: doc.id,
          file: targetFile,
        );
      }

      _activeFile = targetFile;
      svc.markSaved();
      if (mounted) {
        try {
          context.read<DocumentProvider>().loadDocuments();
        } catch (_) {}
        _showSnack('Saved ${_basename(targetFile.path)}');
      }
      return true;
    } catch (e) {
      _showSnack('Save failed: $e', isError: true);
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveAs() async {
    final svc = _service;
    if (svc == null) return;
    _commitInlineTextEdit();
    final ctrl = TextEditingController(text: _ensurePptxExtension(_fileName));
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save As'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Presentation filename',
            hintText: 'Deck.pptx',
          ),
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
      final outName = _ensurePptxExtension(chosen);
      final target = LocalStorageService.resolveUniqueVaultFile(dir, outName);
      await PresentationExportService.saveToFile(svc.deck, target);
      _activeFile = target;
      _fileName = _basename(target.path);
      svc.markSaved();
      if (mounted) {
        try {
          context.read<DocumentProvider>().loadDocuments();
        } catch (_) {}
        _showSnack('Saved as $_fileName');
      }
    } catch (e) {
      _showSnack('Save As failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _exportPdf() async {
    final svc = _service;
    if (svc == null) return;
    _commitInlineTextEdit();
    setState(() => _saving = true);
    try {
      final pdfBytes = await PresentationExportService.exportToPdfBytes(
        svc.deck,
      );
      final dir = await LocalStorageService.getLocalVaultDirectory();
      final pdfName = '${_basenameWithoutExtension(_fileName)}.pdf';
      final target = LocalStorageService.resolveUniqueVaultFile(dir, pdfName);
      await target.writeAsBytes(pdfBytes, flush: true);
      if (mounted) {
        _showSnack('Exported PDF: ${_basename(target.path)}');
      }
      await SharePlus.instance.share(
        ShareParams(files: [XFile(target.path)], text: pdfName),
      );
    } catch (e) {
      _showSnack('PDF export failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openInCollaboraFallback() async {
    final targetFile = _activeFile;
    if (targetFile == null) {
      _showSnack(
        'Save the presentation first before opening in Collabora.',
        isError: true,
      );
      return;
    }
    final now = DateTime.now();
    final ext = _extension(targetFile.path).replaceFirst('.', '').toLowerCase();
    final doc =
        widget.document ??
        DocumentModel(
          id: 'ppt_fallback_${now.microsecondsSinceEpoch}',
          title: _fileName,
          fileName: _basename(targetFile.path),
          fileExtension: ext.isEmpty ? 'pptx' : ext,
          mimeType: ext == 'ppt' ? 'application/vnd.ms-powerpoint' : 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
          fileSizeBytes: targetFile.existsSync() ? targetFile.lengthSync() : 0,
          storagePath: targetFile.path,
          createdAt: now,
          updatedAt: now,
        );
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OfficeEditorScreen(
          document: doc,
          file: targetFile,
          uploadConsentGranted: true,
        ),
      ),
    );
  }

  Future<void> _renamePresentation() async {
    final ctrl = TextEditingController(
      text: _basenameWithoutExtension(_fileName),
    );
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Presentation'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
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
    setState(() => _fileName = _ensurePptxExtension(nextName));
    if (_activeFile != null && await _activeFile!.exists()) {
      try {
        final newFile = File(
          '${_activeFile!.parent.path}${Platform.pathSeparator}$_fileName',
        );
        if (!await newFile.exists()) {
          _activeFile = await _activeFile!.rename(newFile.path);
        }
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------------------
  // Inline Text Editing & Object Modals
  // ---------------------------------------------------------------------------

  void _startInlineTextEdit(SlideObject obj) {
    setState(() {
      _inlineEditingObjectId = obj.id;
      _inlineTextController.text = obj.text;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inlineFocusNode.requestFocus();
    });
  }

  void _commitInlineTextEdit() {
    final objId = _inlineEditingObjectId;
    final svc = _service;
    if (objId == null || svc == null) return;
    final nextText = _inlineTextController.text;
    _inlineEditingObjectId = null;
    for (final obj in svc.activeSlide.objects) {
      if (obj.id == objId && obj.text != nextText) {
        svc.updateObject(objId, (o) => o.copyWith(text: nextText));
        break;
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _pickAndInsertImage({String? replaceObjectId}) async {
    final svc = _service;
    if (svc == null) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final ext = _extension(picked.path).replaceFirst('.', '').toLowerCase();
      final safeExt = ext.isEmpty ? 'png' : ext;
      if (replaceObjectId != null) {
        svc.replaceImage(replaceObjectId, bytes, ext: safeExt);
      } else {
        svc.addImage(bytes: bytes, ext: safeExt);
      }
    } catch (e) {
      _showSnack('Could not load image: $e', isError: true);
    }
  }

  Future<void> _editTableCellDialog(
    SlideObject tableObj,
    int row,
    int col,
  ) async {
    final svc = _service;
    if (svc == null) return;
    final initial = tableObj.tableRows[row][col];
    final ctrl = TextEditingController(text: initial);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Cell (${row + 1}, ${col + 1})'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated != null && updated != initial) {
      svc.updateTableCell(tableObj.id, row, col, updated);
    }
  }

  Future<void> _showSearchSheet() async {
    final svc = _service;
    if (svc == null) return;
    final ctrl = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final matches = svc.search(ctrl.text);
          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
            ),
            child: SizedBox(
              height: 360,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search slides...',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setModalState(() {}),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: matches.isEmpty
                        ? const Center(
                            child: Text(
                              'No matching slide text',
                              style: TextStyle(color: Color(0xFF64748B)),
                            ),
                          )
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (_, i) {
                              final m = matches[i];
                              return ListTile(
                                title: Text('Slide ${m.slideIndex + 1}'),
                                subtitle: Text(
                                  m.snippet,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () {
                                  svc.selectSlide(m.slideIndex);
                                  Navigator.pop(ctx);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    ctrl.dispose();
  }

  Future<void> _showJumpToSlideDialog() async {
    final svc = _service;
    if (svc == null) return;
    final ctrl = TextEditingController(text: '${svc.activeSlideIndex + 1}');
    final numStr = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Jump to Slide (1 - ${svc.slideCount})'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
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
    final parsed = int.tryParse(numStr ?? '');
    if (parsed != null) {
      svc.selectSlide(parsed - 1);
    }
  }

  void _openSlideOverviewGrid() {
    final svc = _service;
    if (svc == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SlideOverviewGridSheet(
          deck: svc.deck,
          activeIndex: svc.activeSlideIndex,
          editable: svc.mode == PresentationMode.edit,
          onSelectSlide: svc.selectSlide,
          onAddSlide: () => svc.addSlide(),
          onDuplicateSlide: svc.duplicateSlide,
          onDeleteSlide: svc.deleteSlide,
        ),
      ),
    );
  }

  Future<bool> _handleBackNavigation() async {
    final svc = _service;
    if (svc == null) return true;
    if (svc.mode == PresentationMode.edit) {
      _exitEditMode();
      return false;
    }
    if (!svc.isDirty) return true;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved Changes'),
        content: const Text('Save your presentation changes before leaving?'),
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
    if (action == 'save') {
      return await _save();
    }
    return action == 'discard';
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError
            ? const Color(0xFFB91C1C)
            : JmEditorTheme.forestGreen,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFFF8FAFC),
        body: Center(
          child: CircularProgressIndicator(color: JmEditorTheme.forestGreen),
        ),
      );
    }

    if (_isLegacyPpt || _service == null) {
      return _buildFallbackState();
    }

    final svc = _service!;
    final isEdit = svc.mode == PresentationMode.edit;

    return PopScope(
      canPop: !isEdit && !svc.isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final shouldPop = await _handleBackNavigation();
        if (shouldPop && mounted) {
          navigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F5F9),
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(svc, isEdit),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onHorizontalDragEnd: isEdit
                            ? null
                            : (details) {
                                final v = details.primaryVelocity ?? 0;
                                if (v < -250) {
                                  svc.nextSlide();
                                } else if (v > 250) {
                                  svc.previousSlide();
                                }
                              },
                        child: Center(
                          child: InteractiveViewer(
                            transformationController: _viewTransformController,
                            minScale: 0.75,
                            maxScale: 3.0,
                            panEnabled: !isEdit,
                            scaleEnabled: !isEdit,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Transform.scale(
                                scale: isEdit ? 1.0 : svc.zoom,
                                child: SlideCanvas(
                                  slide: svc.activeSlide,
                                  slideWidth: svc.deck.slideWidth,
                                  slideHeight: svc.deck.slideHeight,
                                  editable: isEdit,
                                  selectedObjectId: svc.selectedObjectId,
                                  inlineEditingObjectId: _inlineEditingObjectId,
                                  inlineTextController: _inlineTextController,
                                  inlineFocusNode: _inlineFocusNode,
                                  onSelectObject: svc.selectObject,
                                  onStartInlineTextEdit: _startInlineTextEdit,
                                  onCommitInlineTextEdit: _commitInlineTextEdit,
                                  onGestureStart: svc.beginGestureUndo,
                                  onMoveObject: (id, dx, dy) =>
                                      svc.moveObject(id, dx, dy),
                                  onResizeObject: (id, dw, dh) =>
                                      svc.resizeObject(id, dw, dh),
                                  onEditTableCell: _editTableCellDialog,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (isEdit && svc.selectedObject != null)
                      _buildObjectFormattingStrip(svc, svc.selectedObject!),
                    _buildSlideNavBar(svc, isEdit),
                    if (_showThumbnails)
                      SlideThumbnailPanel(
                        deck: svc.deck,
                        activeIndex: svc.activeSlideIndex,
                        editable: isEdit,
                        onSelectSlide: svc.selectSlide,
                        onReorderSlide: svc.reorderSlide,
                        onAddSlide: () => _showAddSlideSheet(svc),
                        onDuplicateSlide: svc.duplicateSlide,
                        onDeleteSlide: svc.deleteSlide,
                        onToggleHideSlide: svc.toggleHideSlide,
                      ),
                    if (isEdit) _buildEditBottomToolbar(svc),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackState() {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0.5,
        title: Text(_fileName),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.slideshow_outlined,
                size: 56,
                color: JmEditorTheme.forestGreen,
              ),
              const SizedBox(height: 16),
              Text(
                _isLegacyPpt
                    ? 'Legacy .ppt Format'
                    : 'Unable to Open Presentation',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _errorMessage ??
                    'This presentation could not be parsed locally.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF475569)),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: JmEditorTheme.forestGreen,
                ),
                onPressed: _openInCollaboraFallback,
                icon: const Icon(Icons.cloud_outlined),
                label: const Text('Open in Collabora Online'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(PresentationService svc, bool isEdit) {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          if (!widget.embeddedInTab || isEdit)
            IconButton(
              key: const ValueKey('ppt_back_btn'),
              onPressed: () async {
                if (isEdit) {
                  _exitEditMode();
                } else {
                  final navigator = Navigator.of(context);
                  final ok = await _handleBackNavigation();
                  if (ok && mounted) navigator.pop();
                }
              },
              icon: Icon(
                isEdit ? Icons.check_rounded : Icons.arrow_back_rounded,
                color: const Color(0xFF0F172A),
              ),
              tooltip: isEdit ? 'Done Editing' : 'Back',
            ),
          Expanded(
            child: InkWell(
              onTap: isEdit ? _renamePresentation : null,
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
                    isEdit
                        ? (svc.isDirty
                              ? 'Editing • Unsaved'
                              : 'Editing • Saved')
                        : 'View Mode • ${_permissions.currentUserRole.displayLabel}',
                    style: TextStyle(
                      fontSize: 11,
                      color: svc.isDirty
                          ? const Color(0xFFD97706)
                          : JmEditorTheme.forestGreen,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!isEdit) ...[
            IconButton(
              key: const ValueKey('ppt_slideshow_btn'),
              onPressed: _startSlideshow,
              icon: const Icon(
                Icons.play_arrow_rounded,
                color: JmEditorTheme.forestGreen,
              ),
              tooltip: 'Slideshow',
            ),
            TextButton.icon(
              key: const ValueKey('ppt_edit_btn'),
              onPressed: _enterEditMode,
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
            IconButton(
              key: const ValueKey('ppt_share_btn'),
              onPressed: _openManageAccessOrShare,
              icon: const Icon(Icons.share_outlined, color: Color(0xFF334155)),
              tooltip: 'Share / Manage Access',
            ),
          ] else ...[
            IconButton(
              key: const ValueKey('ppt_undo_btn'),
              onPressed: svc.canUndo ? svc.undo : null,
              icon: const Icon(Icons.undo_rounded),
              tooltip: 'Undo',
            ),
            IconButton(
              key: const ValueKey('ppt_redo_btn'),
              onPressed: svc.canRedo ? svc.redo : null,
              icon: const Icon(Icons.redo_rounded),
              tooltip: 'Redo',
            ),
            FilledButton(
              key: const ValueKey('ppt_save_btn'),
              style: FilledButton.styleFrom(
                backgroundColor: JmEditorTheme.forestGreen,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 34),
              ),
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save', style: TextStyle(fontSize: 13)),
            ),
          ],
          PopupMenuButton<String>(
            key: const ValueKey('ppt_more_btn'),
            onSelected: (value) {
              switch (value) {
                case 'search':
                  _showSearchSheet();
                  break;
                case 'grid':
                  _openSlideOverviewGrid();
                  break;
                case 'slideshow':
                  _startSlideshow();
                  break;
                case 'save_as':
                  _saveAs();
                  break;
                case 'export_pdf':
                  _exportPdf();
                  break;
                case 'rename':
                  _renamePresentation();
                  break;
                case 'collabora':
                  _openInCollaboraFallback();
                  break;
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'search',
                child: Text('Search slides'),
              ),
              const PopupMenuItem(value: 'grid', child: Text('Slide overview')),
              const PopupMenuItem(
                value: 'slideshow',
                child: Text('Start slideshow'),
              ),
              if (isEdit)
                const PopupMenuItem(
                  value: 'save_as',
                  child: Text('Save As...'),
                ),
              if (isEdit)
                const PopupMenuItem(value: 'rename', child: Text('Rename')),
              const PopupMenuItem(
                value: 'export_pdf',
                child: Text('Export as PDF'),
              ),
              const PopupMenuItem(
                value: 'collabora',
                child: Text('Open in Collabora Online'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSlideNavBar(PresentationService svc, bool isEdit) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      color: Colors.white,
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('ppt_prev_slide_btn'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: svc.activeSlideIndex > 0 ? svc.previousSlide : null,
            icon: const Icon(Icons.chevron_left_rounded, size: 22),
          ),
          InkWell(
            onTap: _showJumpToSlideDialog,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                'Slide ${svc.activeSlideIndex + 1} / ${svc.slideCount}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('ppt_next_slide_btn'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: svc.activeSlideIndex < svc.slideCount - 1
                ? svc.nextSlide
                : null,
            icon: const Icon(Icons.chevron_right_rounded, size: 22),
          ),
          const Spacer(),
          if (!isEdit) ...[
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: () => svc.setZoom(svc.zoom - 0.25),
              icon: const Icon(Icons.remove_rounded, size: 18),
            ),
            Text(
              '${(svc.zoom * 100).round()}%',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: () => svc.setZoom(svc.zoom + 0.25),
              icon: const Icon(Icons.add_rounded, size: 18),
            ),
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              onPressed: () {
                svc.setZoom(1.0);
                _viewTransformController.value = Matrix4.identity();
              },
              icon: const Icon(Icons.fit_screen_outlined, size: 18),
              tooltip: 'Fit to Screen',
            ),
          ],
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            onPressed: _openSlideOverviewGrid,
            icon: const Icon(Icons.grid_view_rounded, size: 18),
            tooltip: 'Slide Grid',
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            onPressed: () => setState(() => _showThumbnails = !_showThumbnails),
            icon: Icon(
              _showThumbnails
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.keyboard_arrow_up_rounded,
              size: 20,
            ),
            tooltip: 'Toggle Thumbnails',
          ),
        ],
      ),
    );
  }

  Widget _buildObjectFormattingStrip(PresentationService svc, SlideObject obj) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: const BoxDecoration(
        color: Color(0xFFF0FDF4),
        border: Border(top: BorderSide(color: Color(0xFFBBF7D0))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          if (obj.type == SlideObjectType.textBox) ...[
            _chipAction(
              icon: Icons.edit_note_rounded,
              label: 'Edit',
              onTap: () => _startInlineTextEdit(obj),
            ),
            _chipAction(
              icon: Icons.format_bold_rounded,
              active: obj.bold,
              onTap: () =>
                  svc.updateObject(obj.id, (o) => o.copyWith(bold: !o.bold)),
            ),
            _chipAction(
              icon: Icons.format_italic_rounded,
              active: obj.italic,
              onTap: () => svc.updateObject(
                obj.id,
                (o) => o.copyWith(italic: !o.italic),
              ),
            ),
            _chipAction(
              icon: Icons.format_underlined_rounded,
              active: obj.underline,
              onTap: () => svc.updateObject(
                obj.id,
                (o) => o.copyWith(underline: !o.underline),
              ),
            ),
            _chipAction(
              icon: Icons.text_decrease_rounded,
              onTap: () => svc.updateObject(
                obj.id,
                (o) => o.copyWith(fontSize: (o.fontSize - 2).clamp(8, 72)),
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '${obj.fontSize.round()}pt',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            _chipAction(
              icon: Icons.text_increase_rounded,
              onTap: () => svc.updateObject(
                obj.id,
                (o) => o.copyWith(fontSize: (o.fontSize + 2).clamp(8, 72)),
              ),
            ),
            _chipAction(
              icon: Icons.format_list_bulleted_rounded,
              active: obj.bulleted,
              onTap: () => svc.updateObject(
                obj.id,
                (o) => o.copyWith(bulleted: !o.bulleted),
              ),
            ),
            _chipAction(
              icon: Icons.format_align_center_rounded,
              active: obj.textAlign == TextAlign.center,
              onTap: () => svc.updateObject(
                obj.id,
                (o) => o.copyWith(
                  textAlign: o.textAlign == TextAlign.center
                      ? TextAlign.left
                      : TextAlign.center,
                ),
              ),
            ),
            _chipAction(
              icon: Icons.palette_outlined,
              label: 'Color',
              onTap: () => _pickColorDialog(
                title: 'Text Color',
                initial: obj.textColor,
                onPick: (c) =>
                    svc.updateObject(obj.id, (o) => o.copyWith(textColor: c)),
              ),
            ),
          ],
          if (obj.type == SlideObjectType.image)
            _chipAction(
              icon: Icons.image_search_outlined,
              label: 'Replace',
              onTap: () => _pickAndInsertImage(replaceObjectId: obj.id),
            ),
          if (obj.type == SlideObjectType.shape) ...[
            _chipAction(
              icon: Icons.format_color_fill_rounded,
              label: 'Fill',
              onTap: () => _pickColorDialog(
                title: 'Shape Fill',
                initial: obj.fillColor ?? const Color(0xFFD1FAE5),
                onPick: (c) =>
                    svc.updateObject(obj.id, (o) => o.copyWith(fillColor: c)),
              ),
            ),
            _chipAction(
              icon: Icons.border_color_outlined,
              label: 'Border',
              onTap: () => _pickColorDialog(
                title: 'Border Color',
                initial: obj.borderColor,
                onPick: (c) =>
                    svc.updateObject(obj.id, (o) => o.copyWith(borderColor: c)),
              ),
            ),
          ],
          if (obj.type == SlideObjectType.table) ...[
            _chipAction(
              icon: Icons.add_box_outlined,
              label: '+Row',
              onTap: () => svc.addTableRow(obj.id),
            ),
            _chipAction(
              icon: Icons.indeterminate_check_box_outlined,
              label: '-Row',
              onTap: () => svc.deleteTableRow(obj.id),
            ),
            _chipAction(
              icon: Icons.view_column_outlined,
              label: '+Col',
              onTap: () => svc.addTableColumn(obj.id),
            ),
            _chipAction(
              icon: Icons.view_week_outlined,
              label: '-Col',
              onTap: () => svc.deleteTableColumn(obj.id),
            ),
          ],
          _chipAction(
            icon: Icons.rotate_right_rounded,
            onTap: () => svc.rotateObject(obj.id, 15),
          ),
          _chipAction(
            icon: Icons.flip_to_front_rounded,
            onTap: () => svc.bringForward(obj.id),
          ),
          _chipAction(
            icon: Icons.flip_to_back_rounded,
            onTap: () => svc.sendBackward(obj.id),
          ),
          _chipAction(
            icon: Icons.copy_outlined,
            onTap: () => svc.duplicateObject(obj.id),
          ),
          _chipAction(
            icon: Icons.delete_outline,
            color: const Color(0xFFDC2626),
            onTap: () => svc.deleteObject(obj.id),
          ),
        ],
      ),
    );
  }

  Widget _chipAction({
    required IconData icon,
    String? label,
    bool active = false,
    Color? color,
    required VoidCallback onTap,
  }) {
    final fg = color ?? (active ? Colors.white : const Color(0xFF1E293B));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: active ? JmEditorTheme.forestGreen : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active
                  ? JmEditorTheme.forestGreen
                  : const Color(0xFFCBD5E1),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              if (label != null) ...[
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEditBottomToolbar(PresentationService svc) {
    return Container(
      height: 58,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          _bottomToolBtn(
            key: const ValueKey('ppt_tool_add_text'),
            icon: Icons.text_fields_rounded,
            label: 'Text Box',
            onTap: () => svc.addTextBox(),
          ),
          _bottomToolBtn(
            key: const ValueKey('ppt_tool_add_image'),
            icon: Icons.image_outlined,
            label: 'Image',
            onTap: () => _pickAndInsertImage(),
          ),
          _bottomToolBtn(
            key: const ValueKey('ppt_tool_add_shape'),
            icon: Icons.category_outlined,
            label: 'Shape',
            onTap: () => _showShapePicker(svc),
          ),
          _bottomToolBtn(
            key: const ValueKey('ppt_tool_add_table'),
            icon: Icons.table_chart_outlined,
            label: 'Table',
            onTap: () => svc.addTable(),
          ),
          _bottomToolBtn(
            key: const ValueKey('ppt_tool_slides'),
            icon: Icons.note_add_outlined,
            label: 'Slides',
            onTap: () => _showAddSlideSheet(svc),
          ),
          _bottomToolBtn(
            key: const ValueKey('ppt_tool_design'),
            icon: Icons.palette_outlined,
            label: 'Design',
            onTap: () => _showDesignSheet(svc),
          ),
          _bottomToolBtn(
            key: const ValueKey('ppt_tool_transition'),
            icon: Icons.auto_awesome_motion_outlined,
            label: 'Transition',
            onTap: () => _showTransitionSheet(svc),
          ),
        ],
      ),
    );
  }

  Widget _bottomToolBtn({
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 20, color: JmEditorTheme.forestGreen),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1E293B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showShapePicker(PresentationService svc) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Insert Shape',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            for (final kind in SlideShapeKind.values)
              ListTile(
                leading: const Icon(Icons.crop_square_rounded),
                title: Text(kind.label),
                onTap: () {
                  Navigator.pop(ctx);
                  svc.addShape(kind);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showAddSlideSheet(PresentationService svc) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Slide Actions & Layouts',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            for (final layout in SlideLayoutType.values)
              ListTile(
                leading: const Icon(Icons.add_to_photos_outlined),
                title: Text('Add ${layout.label}'),
                onTap: () {
                  Navigator.pop(ctx);
                  svc.addSlide(layout: layout);
                },
              ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: const Text('Duplicate Current Slide'),
              onTap: () {
                Navigator.pop(ctx);
                svc.duplicateSlide();
              },
            ),
            if (svc.slideCount > 1)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: Color(0xFFDC2626),
                ),
                title: const Text(
                  'Delete Current Slide',
                  style: TextStyle(color: Color(0xFFDC2626)),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  svc.deleteSlide();
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showDesignSheet(PresentationService svc) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Slide Themes',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in SlideThemePreset.presets)
                    ActionChip(
                      avatar: CircleAvatar(
                        backgroundColor: preset.backgroundColor,
                      ),
                      label: Text(preset.name),
                      onPressed: () {
                        Navigator.pop(ctx);
                        svc.applyThemePreset(preset);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Current Slide Background',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: [
                  for (final color in const [
                    Color(0xFFFFFFFF),
                    Color(0xFFF0FDF4),
                    Color(0xFFEFF6FF),
                    Color(0xFFFFFBEB),
                    Color(0xFFFDF2F8),
                    Color(0xFF0F172A),
                  ])
                    GestureDetector(
                      onTap: () {
                        Navigator.pop(ctx);
                        svc.setSlideBackground(color);
                      },
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFF94A3B8)),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showTransitionSheet(PresentationService svc) {
    bool applyAll = false;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'Slide Transition',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              SwitchListTile(
                title: const Text('Apply to all slides'),
                value: applyAll,
                onChanged: (v) => setModalState(() => applyAll = v),
              ),
              for (final t in SlideTransitionType.values)
                ListTile(
                  leading: Icon(
                    svc.activeSlide.transition == t
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: JmEditorTheme.forestGreen,
                  ),
                  title: Text(t.label),
                  onTap: () {
                    Navigator.pop(ctx);
                    svc.setSlideTransition(t, applyToAll: applyAll);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickColorDialog({
    required String title,
    required Color initial,
    required ValueChanged<Color> onPick,
  }) async {
    const palette = [
      Color(0xFF111827),
      Color(0xFF1B4332),
      Color(0xFF16A34A),
      Color(0xFF2563EB),
      Color(0xFFDC2626),
      Color(0xFFD97706),
      Color(0xFF7C3AED),
      Color(0xFFFFFFFF),
      Color(0xFFD1FAE5),
      Color(0xFFDBEAFE),
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final c in palette)
              GestureDetector(
                onTap: () {
                  Navigator.pop(ctx);
                  onPick(c);
                },
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: c == initial
                          ? JmEditorTheme.forestGreen
                          : const Color(0xFF94A3B8),
                      width: c == initial ? 3 : 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
