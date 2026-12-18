import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../shared/widgets/smart_share_export_sheet.dart';
import '../../documents/providers/document_provider.dart';

/// Complete Image Viewer & Editor with separated View Mode and Edit Mode.
///
/// View Mode: pinch/double-tap zoom, full-screen reading, share/export.
/// Edit Mode: Crop, Rotate, Resize, Flip H/V, Convert (PNG/JPG), Undo/Redo,
/// Save & Save As.
class ImageEditorScreen extends StatefulWidget {
  final File imageFile;
  final String title;

  const ImageEditorScreen({
    super.key,
    required this.imageFile,
    required this.title,
  });

  @override
  State<ImageEditorScreen> createState() => _ImageEditorScreenState();
}

class _ImageEditorScreenState extends State<ImageEditorScreen> {
  late File _activeFile;
  late String _title;
  late String _format; // 'png' | 'jpg'

  Uint8List? _currentBytes;
  int _width = 0;
  int _height = 0;
  bool _isEditMode = false;
  bool _isFullScreen = false;
  bool _isDirty = false;
  bool _isProcessing = false;
  String? _loadError;

  final List<Uint8List> _undoStack = [];
  final List<Uint8List> _redoStack = [];
  final TransformationController _transformCtrl = TransformationController();

  @override
  void initState() {
    super.initState();
    _activeFile = widget.imageFile;
    _title = widget.title;
    final ext = _activeFile.path.split('.').last.toLowerCase();
    _format = (ext == 'jpg' || ext == 'jpeg') ? 'jpg' : 'png';
    _loadImageSync();
  }

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _loadImageSync() {
    try {
      if (!_activeFile.existsSync()) {
        _loadError = 'Image file not found.';
        return;
      }
      final bytes = _activeFile.readAsBytesSync();
      final decoded = img.decodeImage(bytes);
      _currentBytes = bytes;
      _width = decoded?.width ?? 0;
      _height = decoded?.height ?? 0;
      _loadError = null;
    } catch (e) {
      _loadError = e.toString();
    }
  }

  void _applyTransform(img.Image Function(img.Image src) op, String label) {
    final bytes = _currentBytes;
    if (bytes == null || _isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        _showSnack('Could not decode image.', isError: true);
        return;
      }
      final transformed = op(decoded);
      final encoded = _encodeImage(transformed, _format);

      _undoStack.add(bytes);
      if (_undoStack.length > 20) _undoStack.removeAt(0);
      _redoStack.clear();

      setState(() {
        _currentBytes = encoded;
        _width = transformed.width;
        _height = transformed.height;
        _isDirty = true;
      });
      _showSnack('$label applied');
    } catch (e) {
      _showSnack('$label failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Uint8List _encodeImage(img.Image image, String targetFormat) {
    if (targetFormat == 'jpg') {
      return Uint8List.fromList(img.encodeJpg(image, quality: 92));
    }
    return Uint8List.fromList(img.encodePng(image));
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final current = _currentBytes;
    if (current != null) _redoStack.add(current);
    final prev = _undoStack.removeLast();
    final decoded = img.decodeImage(prev);
    setState(() {
      _currentBytes = prev;
      _width = decoded?.width ?? _width;
      _height = decoded?.height ?? _height;
      _isDirty = _undoStack.isNotEmpty;
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final current = _currentBytes;
    if (current != null) _undoStack.add(current);
    final next = _redoStack.removeLast();
    final decoded = img.decodeImage(next);
    setState(() {
      _currentBytes = next;
      _width = decoded?.width ?? _width;
      _height = decoded?.height ?? _height;
      _isDirty = true;
    });
  }

  Future<bool> _save() async {
    final bytes = _currentBytes;
    if (bytes == null || _isProcessing) return false;
    setState(() => _isProcessing = true);
    try {
      final tmp = File('${_activeFile.path}.tmp');
      tmp.writeAsBytesSync(bytes, flush: true);
      if (_activeFile.existsSync()) _activeFile.deleteSync();
      tmp.renameSync(_activeFile.path);

      // Reopen verification
      final check = img.decodeImage(_activeFile.readAsBytesSync());
      if (check == null) throw Exception('Saved image verification failed.');

      setState(() => _isDirty = false);
      if (mounted) {
        try {
          context.read<DocumentProvider>().loadDocuments();
        } catch (_) {}
        _showSnack('Saved $_title');
      }
      return true;
    } catch (e) {
      _showSnack('Save failed: $e', isError: true);
      return false;
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _saveAs({String? forcedFormat}) async {
    final bytes = _currentBytes;
    if (bytes == null) return;
    final targetFmt = forcedFormat ?? _format;
    final stem = _title.contains('.')
        ? _title.substring(0, _title.lastIndexOf('.'))
        : _title;
    final ctrl = TextEditingController(text: '$stem.$targetFmt');
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(forcedFormat != null ? 'Convert & Save As' : 'Save As'),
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

    setState(() => _isProcessing = true);
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) throw Exception('Could not decode image.');
      final outBytes = _encodeImage(decoded, targetFmt);
      final dir = await LocalStorageService.getLocalVaultDirectory();
      final outName = chosen.contains('.') ? chosen : '$chosen.$targetFmt';
      final target = LocalStorageService.resolveUniqueVaultFile(dir, outName);
      target.writeAsBytesSync(outBytes, flush: true);

      setState(() {
        _activeFile = target;
        _title = target.path.split(RegExp(r'[\\/]')).last;
        _format = targetFmt;
        _currentBytes = outBytes;
        _isDirty = false;
      });
      if (mounted) {
        try {
          context.read<DocumentProvider>().loadDocuments();
        } catch (_) {}
        _showSnack('Saved as $_title');
      }
    } catch (e) {
      _showSnack('Save As failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _showCropDialog() async {
    if (_width <= 0 || _height <= 0) return;
    final preset = await showModalBottomSheet<String>(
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
                'Crop Image',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.crop_square_rounded),
              title: const Text('Center Square (1:1)'),
              onTap: () => Navigator.pop(ctx, 'square'),
            ),
            ListTile(
              leading: const Icon(Icons.crop_16_9_rounded),
              title: const Text('Widescreen (16:9)'),
              onTap: () => Navigator.pop(ctx, '16:9'),
            ),
            ListTile(
              leading: const Icon(Icons.crop_free_rounded),
              title: const Text('Trim 10% Margins'),
              onTap: () => Navigator.pop(ctx, 'trim10'),
            ),
          ],
        ),
      ),
    );
    if (preset == null) return;
    _applyTransform((src) {
      if (preset == 'square') {
        final side = src.width < src.height ? src.width : src.height;
        final x = ((src.width - side) / 2).round();
        final y = ((src.height - side) / 2).round();
        return img.copyCrop(src, x: x, y: y, width: side, height: side);
      } else if (preset == '16:9') {
        final targetH = (src.width * 9 / 16).round().clamp(1, src.height);
        final y = ((src.height - targetH) / 2).round();
        return img.copyCrop(src, x: 0, y: y, width: src.width, height: targetH);
      } else {
        final dx = (src.width * 0.1).round();
        final dy = (src.height * 0.1).round();
        return img.copyCrop(
          src,
          x: dx,
          y: dy,
          width: (src.width - dx * 2).clamp(1, src.width),
          height: (src.height - dy * 2).clamp(1, src.height),
        );
      }
    }, 'Crop');
  }

  Future<void> _showResizeDialog() async {
    final wCtrl = TextEditingController(text: '$_width');
    final hCtrl = TextEditingController(text: '$_height');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Resize Image'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: wCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Width (px)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: hCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Height (px)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Resize'),
          ),
        ],
      ),
    );
    final newW = int.tryParse(wCtrl.text.trim());
    final newH = int.tryParse(hCtrl.text.trim());
    wCtrl.dispose();
    hCtrl.dispose();
    if (confirmed != true || newW == null || newH == null) return;
    if (newW < 8 || newH < 8 || newW > 8000 || newH > 8000) {
      _showSnack('Dimensions must be between 8 and 8000 px.', isError: true);
      return;
    }
    _applyTransform(
      (src) => img.copyResize(src, width: newW, height: newH),
      'Resize',
    );
  }

  Future<void> _showConvertDialog() async {
    final target = await showModalBottomSheet<String>(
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
                'Convert Format',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('Convert to PNG'),
              onTap: () => Navigator.pop(ctx, 'png'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_outlined),
              title: const Text('Convert to JPEG'),
              onTap: () => Navigator.pop(ctx, 'jpg'),
            ),
          ],
        ),
      ),
    );
    if (target != null) {
      await _saveAs(forcedFormat: target);
    }
  }

  Future<bool> _confirmExitIfDirty() async {
    if (!_isDirty) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved Changes'),
        content: const Text('Save your image edits before leaving?'),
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
    return choice == 'discard';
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
    return PopScope(
      canPop: !_isDirty && !_isEditMode,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_isEditMode && !_isDirty) {
          setState(() => _isEditMode = false);
          return;
        }
        final nav = Navigator.of(context);
        final ok = await _confirmExitIfDirty();
        if (ok && mounted) nav.pop();
      },
      child: Scaffold(
        backgroundColor: _isFullScreen ? Colors.black : AppColors.background,
        body: SafeArea(
          child: Column(
            children: [
              if (!_isFullScreen) _buildHeader(),
              Expanded(
                child: GestureDetector(
                  onDoubleTap: () {
                    _transformCtrl.value = Matrix4.identity();
                  },
                  onTap: _isFullScreen
                      ? () => setState(() => _isFullScreen = false)
                      : null,
                  child: Center(
                    child: _loadError != null
                        ? Text(
                            _loadError!,
                            style: const TextStyle(color: Color(0xFFB91C1C)),
                          )
                        : (_currentBytes == null
                              ? const CircularProgressIndicator(
                                  color: JmEditorTheme.forestGreen,
                                )
                              : InteractiveViewer(
                                  transformationController: _transformCtrl,
                                  minScale: 0.5,
                                  maxScale: 4.0,
                                  child: Image.memory(
                                    _currentBytes!,
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                  ),
                                )),
                  ),
                ),
              ),
              if (_isEditMode && !_isFullScreen) _buildEditToolbar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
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
            key: const ValueKey('img_back_btn'),
            tooltip: _isEditMode ? 'Done Editing' : 'Back',
            icon: Icon(
              _isEditMode ? Icons.check_rounded : Icons.arrow_back_rounded,
              color: const Color(0xFF0F172A),
            ),
            onPressed: () async {
              if (_isEditMode) {
                setState(() => _isEditMode = false);
              } else {
                final nav = Navigator.of(context);
                final ok = await _confirmExitIfDirty();
                if (ok && mounted) nav.pop();
              }
            },
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                Text(
                  '${_width}x$_height • ${_format.toUpperCase()}${_isDirty ? ' • Unsaved' : ''}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: _isDirty
                        ? const Color(0xFFD97706)
                        : JmEditorTheme.forestGreen,
                  ),
                ),
              ],
            ),
          ),
          if (!_isEditMode) ...[
            IconButton(
              key: const ValueKey('img_fullscreen_btn'),
              tooltip: 'Full Screen',
              icon: const Icon(Icons.fullscreen_rounded),
              onPressed: () => setState(() => _isFullScreen = true),
            ),
            TextButton.icon(
              key: const ValueKey('img_edit_btn'),
              onPressed: () => setState(() => _isEditMode = true),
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
              key: const ValueKey('img_share_btn'),
              tooltip: 'Share & Export',
              icon: const Icon(Icons.share_outlined),
              onPressed: () {
                SmartShareExportSheet.show(
                  context,
                  file: _activeFile,
                  title: _title,
                );
              },
            ),
          ] else ...[
            IconButton(
              key: const ValueKey('img_undo_btn'),
              tooltip: 'Undo',
              onPressed: _undoStack.isNotEmpty ? _undo : null,
              icon: const Icon(Icons.undo_rounded),
            ),
            IconButton(
              key: const ValueKey('img_redo_btn'),
              tooltip: 'Redo',
              onPressed: _redoStack.isNotEmpty ? _redo : null,
              icon: const Icon(Icons.redo_rounded),
            ),
            FilledButton(
              key: const ValueKey('img_save_btn'),
              style: FilledButton.styleFrom(
                backgroundColor: JmEditorTheme.forestGreen,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 34),
              ),
              onPressed: _isProcessing ? null : _save,
              child: const Text('Save', style: TextStyle(fontSize: 13)),
            ),
          ],
          PopupMenuButton<String>(
            tooltip: 'More Options',
            onSelected: (v) {
              switch (v) {
                case 'save_as':
                  _saveAs();
                  break;
                case 'open_external':
                  UniversalDocumentOpener.openWithAnotherApp(
                    context,
                    file: _activeFile,
                    title: _title,
                  );
                  break;
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'save_as', child: Text('Save As...')),
              PopupMenuItem(
                value: 'open_external',
                child: Text('Open with Another App'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEditToolbar() {
    return Container(
      height: 60,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          _toolBtn(
            key: const ValueKey('img_tool_crop'),
            icon: Icons.crop_rounded,
            label: 'Crop',
            onTap: _showCropDialog,
          ),
          _toolBtn(
            key: const ValueKey('img_tool_rotate'),
            icon: Icons.rotate_right_rounded,
            label: 'Rotate',
            onTap: () => _applyTransform(
              (src) => img.copyRotate(src, angle: 90),
              'Rotate 90°',
            ),
          ),
          _toolBtn(
            key: const ValueKey('img_tool_resize'),
            icon: Icons.photo_size_select_large_rounded,
            label: 'Resize',
            onTap: _showResizeDialog,
          ),
          _toolBtn(
            key: const ValueKey('img_tool_flip_h'),
            icon: Icons.flip_rounded,
            label: 'Flip H',
            onTap: () => _applyTransform(
              (src) => img.flipHorizontal(src),
              'Flip Horizontal',
            ),
          ),
          _toolBtn(
            key: const ValueKey('img_tool_flip_v'),
            icon: Icons.flip_camera_android_rounded,
            label: 'Flip V',
            onTap: () => _applyTransform(
              (src) => img.flipVertical(src),
              'Flip Vertical',
            ),
          ),
          _toolBtn(
            key: const ValueKey('img_tool_convert'),
            icon: Icons.transform_rounded,
            label: 'Convert',
            onTap: _showConvertDialog,
          ),
        ],
      ),
    );
  }

  Widget _toolBtn({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: _isProcessing ? null : onTap,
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
}
