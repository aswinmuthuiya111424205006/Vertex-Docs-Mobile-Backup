import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
// Transitive platform package re-exported by webview_flutter; avoids pubspec lock drift.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/file_type_registry.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/file_utils.dart';
import '../../../shared/widgets/smart_share_export_sheet.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../editor/models/docx_document_model.dart';
import '../../editor/screens/word_editor_screen.dart';
import '../../preview/screens/office_document_viewer_screen.dart';
import '../services/office_editor_service.dart';

/// WebView-hosted Collabora CODE Office Editor screen supporting Word
/// (`.doc`, `.docx`), Excel (`.xls`, `.xlsx`), and PowerPoint (`.ppt`, `.pptx`).
class OfficeEditorScreen extends StatefulWidget {
  final DocumentModel document;
  final File file;
  final String? cloudDocumentId;
  final bool uploadConsentGranted;
  final bool embeddedInTab;
  final bool suspendedByMemoryLimit;
  final VoidCallback? onWebViewSessionStarted;
  final VoidCallback? onResumeFromMemorySuspension;
  final ValueChanged<bool>? onUnsavedChanged;
  final OfficeEditSession? initialSessionForTesting;
  final Future<List<String>> Function(
    List<String> acceptTypes,
    bool allowMultiple,
  )?
  fileSelectorOverrideForTesting;

  const OfficeEditorScreen({
    super.key,
    required this.document,
    required this.file,
    this.cloudDocumentId,
    this.uploadConsentGranted = false,
    this.embeddedInTab = false,
    this.suspendedByMemoryLimit = false,
    this.onWebViewSessionStarted,
    this.onResumeFromMemorySuspension,
    this.onUnsavedChanged,
    this.initialSessionForTesting,
    this.fileSelectorOverrideForTesting,
  });

  /// Resolves Android `WebView` file-selector URIs (`file://...`) for inserting
  /// images or documents into Collabora Calc, Impress, or Writer.
  static Future<List<String>> resolveFileSelectorUris({
    required List<String> acceptTypes,
    required bool allowMultiple,
    Future<List<String>> Function(List<String> acceptTypes, bool allowMultiple)?
    overridePicker,
  }) async {
    if (overridePicker != null) {
      return overridePicker(acceptTypes, allowMultiple);
    }

    final wantsImage = acceptTypes.any((t) {
      final lower = t.toLowerCase();
      return lower.contains('image') ||
          lower.contains('.png') ||
          lower.contains('.jpg') ||
          lower.contains('.jpeg') ||
          lower.contains('.webp');
    });

    if (wantsImage) {
      final picker = ImagePicker();
      if (allowMultiple) {
        final images = await picker.pickMultiImage(imageQuality: 90);
        return images.map((x) => Uri.file(x.path).toString()).toList();
      }
      final image = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
      );
      if (image != null) {
        return [Uri.file(image.path).toString()];
      }
      return const [];
    }

    final picked = await FilePicker.pickFiles(type: FileType.any);
    final paths = picked
        .map((f) => f.path)
        .whereType<String>()
        .where((p) => p.isNotEmpty)
        .map((p) => Uri.file(p).toString())
        .toList();
    return allowMultiple ? paths : paths.take(1).toList();
  }

  @override
  State<OfficeEditorScreen> createState() => _OfficeEditorScreenState();
}

class _OfficeEditorScreenState extends State<OfficeEditorScreen> {
  OfficeEditSession? _session;
  WebViewController? _webViewController;
  Timer? _renewalTimer;

  bool _consentGranted = false;
  bool _isLoading = false;
  bool _isWebViewLoading = false;
  int _webViewProgress = 0;
  bool _isSaving = false;
  bool _hasUnsavedChanges = false;
  bool _isSessionExpired = false;
  String? _errorMessage;

  bool _isSupportedDocument() {
    return OfficeEditorService.isSupportedExtension(widget.document.fileName) ||
        OfficeEditorService.isSupportedExtension(widget.file.path);
  }

  @override
  void initState() {
    super.initState();
    if (!_isSupportedDocument()) {
      _consentGranted = false;
      _errorMessage =
          'Unsupported Office format "${FileTypeRegistry.extractExtension(widget.document.fileName)}". Supported formats: DOC, DOCX, XLS, XLSX, PPT, PPTX.';
      return;
    }

    _consentGranted =
        widget.uploadConsentGranted ||
        widget.initialSessionForTesting != null ||
        (widget.cloudDocumentId != null &&
            widget.cloudDocumentId!.trim().isNotEmpty);

    if (_consentGranted && !widget.suspendedByMemoryLimit) {
      unawaited(_initSession());
    }
  }

  @override
  void didUpdateWidget(covariant OfficeEditorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.suspendedByMemoryLimit && widget.suspendedByMemoryLimit) {
      _suspendActiveWebView();
    } else if (oldWidget.suspendedByMemoryLimit &&
        !widget.suspendedByMemoryLimit &&
        _consentGranted &&
        _session == null &&
        !_isLoading) {
      unawaited(_initSession());
    }
  }

  @override
  void dispose() {
    _renewalTimer?.cancel();
    _renewalTimer = null;
    _webViewController = null;
    final sid = _session?.sessionId;
    if (sid != null && sid.isNotEmpty) {
      unawaited(OfficeEditorService.closeSession(sid));
    }
    super.dispose();
  }

  void _setUnsaved(bool value) {
    if (_hasUnsavedChanges != value) {
      _hasUnsavedChanges = value;
      widget.onUnsavedChanged?.call(value);
    }
  }

  void _suspendActiveWebView() {
    _renewalTimer?.cancel();
    _renewalTimer = null;
    _webViewController = null;
    final sid = _session?.sessionId;
    _session = null;
    if (sid != null && sid.isNotEmpty) {
      unawaited(OfficeEditorService.closeSession(sid));
    }
    if (mounted) {
      setState(() {
        _isLoading = false;
        _isWebViewLoading = false;
        _setUnsaved(false);
      });
    }
  }

  void _scheduleSessionRenewal(OfficeEditSession session) {
    _renewalTimer?.cancel();
    _renewalTimer = null;
    if (session.expiresAt <= 0 || !session.canRenew) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final remainingMs = session.expiresAt - nowMs;
    if (remainingMs <= 0) return;

    // Renew proactively at 75% of the idle window (minimum 5s delay).
    final renewDelayMs = (remainingMs * 0.75).round().clamp(5000, remainingMs);
    _renewalTimer = Timer(Duration(milliseconds: renewDelayMs), () {
      unawaited(_renewActiveSession());
    });
  }

  Future<void> _renewActiveSession() async {
    final current = _session;
    if (!mounted || current == null || widget.suspendedByMemoryLimit) return;

    try {
      final renewed = await OfficeEditorService.renewSession(current);
      if (!mounted) return;
      setState(() {
        _session = renewed;
        _isSessionExpired = false;
      });
      _scheduleSessionRenewal(renewed);
    } on OfficeSessionExpiredException catch (e) {
      if (!mounted) return;
      _renewalTimer?.cancel();
      setState(() {
        _isSessionExpired = true;
        _errorMessage = e.message;
      });
    } catch (_) {
      // Transient renewal failure: schedule one bounded retry while session remains active.
      if (mounted &&
          _session != null &&
          _session!.canRenew &&
          !widget.suspendedByMemoryLimit) {
        _renewalTimer?.cancel();
        _renewalTimer = Timer(const Duration(seconds: 10), () {
          unawaited(_renewActiveSession());
        });
      }
    }
  }

  Future<void> _initSession() async {
    if (widget.suspendedByMemoryLimit) return;
    setState(() {
      _isLoading = true;
      _isSessionExpired = false;
      _errorMessage = null;
    });

    try {
      final session =
          widget.initialSessionForTesting ??
          await OfficeEditorService.startSession(
            widget.file,
            uploadConsent: _consentGranted,
            cloudDocumentId: widget.cloudDocumentId,
            originalFileName: widget.document.fileName,
          );
      if (!mounted) return;

      WebViewController? controller;
      if (WebViewPlatform.instance != null) {
        controller = WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setNavigationDelegate(
            NavigationDelegate(
              onPageStarted: (_) {
                if (mounted) {
                  setState(() {
                    _isWebViewLoading = true;
                    _webViewProgress = 10;
                  });
                }
              },
              onProgress: (progress) {
                if (mounted) {
                  setState(() => _webViewProgress = progress);
                }
              },
              onPageFinished: (_) {
                if (mounted) {
                  setState(() {
                    _isWebViewLoading = false;
                    _webViewProgress = 100;
                    _setUnsaved(true);
                  });
                }
              },
              onWebResourceError: (err) {
                if (mounted && (err.isForMainFrame ?? true)) {
                  setState(() {
                    _isWebViewLoading = false;
                    _errorMessage = OfficeEditorService.redactUrlForLog(
                      'Unable to reach Collabora Office server (${err.description}). Check network or local Collabora host.',
                    );
                  });
                }
              },
              onHttpError: (err) {
                final status = err.response?.statusCode ?? 0;
                if (mounted && status >= 400) {
                  setState(() {
                    _isWebViewLoading = false;
                    _errorMessage =
                        'Collabora Office editor returned HTTP $status. Please retry or reopen the document.';
                  });
                }
              },
            ),
          );

        final platform = controller.platform;
        if (platform is AndroidWebViewController) {
          await platform.setOnShowFileSelector((params) async {
            return OfficeEditorScreen.resolveFileSelectorUris(
              acceptTypes: params.acceptTypes,
              allowMultiple: params.mode == FileSelectorMode.openMultiple,
              overridePicker: widget.fileSelectorOverrideForTesting,
            );
          });
        }

        await controller.loadRequest(Uri.parse(session.editorUrl));
      }

      if (!mounted) return;
      setState(() {
        _session = session;
        _webViewController = controller;
        _isLoading = false;
      });
      _scheduleSessionRenewal(session);
      widget.onWebViewSessionStarted?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = OfficeEditorService.redactUrlForLog(
          e.toString().replaceAll('Exception: ', ''),
        );
      });
    }
  }

  Future<bool> _saveBackToVault() async {
    final session = _session;
    if (session == null || _isSaving) return false;

    setState(() => _isSaving = true);
    try {
      final docProvider = context.read<DocumentProvider>();
      await OfficeEditorService.saveSessionBackToVault(
        session: session,
        document: widget.document,
        targetFile: widget.file,
        docProvider: docProvider,
      );
      if (!mounted) return true;
      setState(() {
        _isSaving = false;
        _setUnsaved(false);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Saved edited document to Vertex Docs vault.'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return true;
    } on OfficeSessionExpiredException catch (e) {
      if (!mounted) return false;
      setState(() {
        _isSaving = false;
        _isSessionExpired = true;
      });
      _showErrorSnack(e.message);
      return false;
    } on StorageQuotaExceededException catch (e) {
      if (!mounted) return false;
      setState(() => _isSaving = false);
      _showErrorSnack(e.message);
      return false;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _isSaving = false);
      _showErrorSnack(
        'Save failed: ${OfficeEditorService.redactUrlForLog(e.toString().replaceAll('Exception: ', ''))}',
      );
      return false;
    }
  }

  Future<bool> _saveAsCopy() async {
    final session = _session;
    if (session == null || _isSaving) return false;

    setState(() => _isSaving = true);
    try {
      final docProvider = context.read<DocumentProvider>();
      final copyDoc = await OfficeEditorService.saveSessionAsCopy(
        session: session,
        document: widget.document,
        originalFile: widget.file,
        docProvider: docProvider,
      );
      if (!mounted) return true;
      setState(() {
        _isSaving = false;
        _setUnsaved(false);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved copy "${copyDoc.fileName}" to Local Vault.'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return true;
    } on OfficeSessionExpiredException catch (e) {
      if (!mounted) return false;
      setState(() {
        _isSaving = false;
        _isSessionExpired = true;
      });
      _showErrorSnack(e.message);
      return false;
    } on StorageQuotaExceededException catch (e) {
      if (!mounted) return false;
      setState(() => _isSaving = false);
      _showErrorSnack(e.message);
      return false;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _isSaving = false);
      _showErrorSnack(
        'Save as Copy failed: ${OfficeEditorService.redactUrlForLog(e.toString().replaceAll('Exception: ', ''))}',
      );
      return false;
    }
  }

  void _showErrorSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _openOfflinePreview() {
    if (FileTypeRegistry.isWord(widget.file.path)) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => WordEditorScreen(
            initialFile: widget.file,
            initialDocument: widget.document,
            originalFileName: widget.document.fileName,
            initialMode: WordEditorMode.reading,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OfficeDocumentViewerScreen(
          file: widget.file,
          document: widget.document,
          title: widget.document.title,
        ),
      ),
    );
  }

  Future<void> _handleBackNavigation() async {
    if (!_hasUnsavedChanges) {
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Unsaved Office Changes'),
        content: const Text(
          'Save your Collabora edits back into Vertex Docs before closing?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('discard'),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('copy'),
            child: const Text('Save as Copy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop('save'),
            child: const Text('Save & Close'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (choice == 'discard') {
      setState(() => _setUnsaved(false));
      Navigator.of(context).pop();
    } else if (choice == 'copy') {
      final saved = await _saveAsCopy();
      if (saved && mounted) {
        Navigator.of(context).pop();
      }
    } else if (choice == 'save') {
      final saved = await _saveBackToVault();
      if (saved && mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  Widget _buildConsentGate(BuildContext context) {
    final ext = FileTypeRegistry.extractExtension(widget.document.fileName)
        .toUpperCase();
    final sizeLabel = widget.file.existsSync()
        ? FileUtils.formatBytes(widget.file.lengthSync())
        : widget.document.formattedSize;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.borderColor(context)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                FileTypeRegistry.lookup(widget.file.path)?.icon ??
                    Icons.edit_document,
                size: 44,
                color: AppColors.primaryColor(context),
              ),
              const SizedBox(height: 12),
              Text(
                widget.document.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textColor(context),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$ext • $sizeLabel',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'To edit $ext documents with full formatting, formulas, charts, and slides, Vertex Docs will temporarily upload this file over an authenticated session to the Collabora Office editor. Nothing is uploaded automatically without your permission.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                key: const ValueKey('office_consent_allow_btn'),
                onPressed: () {
                  setState(() => _consentGranted = true);
                  unawaited(_initSession());
                },
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: const Text('Allow Upload & Open Editor'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('office_offline_preview_btn'),
                onPressed: _openOfflinePreview,
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: const Text('Offline Read-Only Preview'),
              ),
              if (!widget.embeddedInTab) ...[
                const SizedBox(height: 4),
                TextButton(
                  key: const ValueKey('office_consent_cancel_btn'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMemorySuspendedView(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.memory_rounded,
              size: 48,
              color: AppColors.primaryColor(context),
            ),
            const SizedBox(height: 12),
            Text(
              'Office Editor Paused for Memory Safety',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Other active WebView editors reached the device limit. Your local document "${widget.document.fileName}" remains safe.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              key: const ValueKey('office_resume_editor_btn'),
              onPressed: () {
                widget.onResumeFromMemorySuspension?.call();
              },
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Resume Editor'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _openOfflinePreview,
              icon: const Icon(Icons.visibility_outlined),
              label: const Text('Offline Preview'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (widget.suspendedByMemoryLimit) {
      return _buildMemorySuspendedView(context);
    }
    if (!_isSupportedDocument() && _errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.block_rounded, size: 48, color: AppColors.error),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textColor(context)),
              ),
            ],
          ),
        ),
      );
    }
    if (!_consentGranted) {
      return _buildConsentGate(context);
    }
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _isSessionExpired
                    ? Icons.timer_off_rounded
                    : Icons.cloud_off_rounded,
                size: 48,
                color: AppColors.error,
              ),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textColor(context)),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: _initSession,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(_isSessionExpired ? 'Reopen Session' : 'Retry'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openOfflinePreview,
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('Offline Preview'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        if (_isWebViewLoading)
          LinearProgressIndicator(
            value: _webViewProgress > 0 && _webViewProgress < 100
                ? _webViewProgress / 100.0
                : null,
            minHeight: 3,
          ),
        Expanded(
          child: _webViewController != null
              ? WebViewWidget(controller: _webViewController!)
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Collabora session ready (${_session?.fileName ?? ''}). WebView requires an Android/iOS host.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scaffold = Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Colors.white,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embeddedInTab,
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        surfaceTintColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.document.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
            Text(
              _session?.engineDisplayName ??
                  OfficeEditorService.engineDisplayNameForPath(
                    widget.file.path,
                  ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_rounded),
            tooltip: 'Share & Export',
            onPressed: () => SmartShareExportSheet.show(
              context,
              file: widget.file,
              document: widget.document,
              title: widget.document.title,
            ),
          ),
          if (_session != null)
            TextButton.icon(
              key: const ValueKey('office_save_btn'),
              onPressed: _isSaving ? null : _saveBackToVault,
              icon: _isSaving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_rounded, size: 18),
              label: const Text('Save'),
            ),
          if (_session != null)
            PopupMenuButton<String>(
              key: const ValueKey('office_more_menu_btn'),
              onSelected: (action) {
                switch (action) {
                  case 'save_copy':
                    unawaited(_saveAsCopy());
                    break;
                  case 'renew':
                    unawaited(_renewActiveSession());
                    break;
                  case 'offline_preview':
                    _openOfflinePreview();
                    break;
                }
              },
              itemBuilder: (ctx) => const [
                PopupMenuItem(
                  key: ValueKey('office_save_copy_btn'),
                  value: 'save_copy',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.copy_rounded),
                    title: Text('Save as Copy'),
                  ),
                ),
                PopupMenuItem(
                  value: 'renew',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.autorenew_rounded),
                    title: Text('Renew Session'),
                  ),
                ),
                PopupMenuItem(
                  value: 'offline_preview',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.visibility_outlined),
                    title: Text('Offline Preview'),
                  ),
                ),
              ],
            ),
        ],
      ),
      body: _buildBody(context),
    );

    if (widget.embeddedInTab) {
      return scaffold;
    }

    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_handleBackNavigation());
        }
      },
      child: scaffold,
    );
  }
}
