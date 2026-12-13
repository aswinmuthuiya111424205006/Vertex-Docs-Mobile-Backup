import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../features/documents/models/document_model.dart';
import '../../features/pdf_tools/screens/multi_pdf_viewer_screen.dart';
import '../constants/app_colors.dart';
import '../constants/file_type_registry.dart';
import '../models/external_pdf_file.dart';

enum TabOpenStatus { opened, focusedExisting, limitReached, invalidFile }

/// Manages incoming Android `ACTION_VIEW`, `ACTION_SEND`, and `ACTION_SEND_MULTIPLE`
/// PDF intents, handles cold-start and warm-start delivery, validates actual PDF
/// content, prevents duplicate processing, and maintains independent document tabs.
class ExternalPdfIntentService extends ChangeNotifier {
  ExternalPdfIntentService._();

  static final ExternalPdfIntentService instance = ExternalPdfIntentService._();

  static const MethodChannel _methodChannel = MethodChannel(
    'com.jmvertex.vertexdoxs/external_pdf_intent',
  );
  static const EventChannel _eventChannel = EventChannel(
    'com.jmvertex.vertexdoxs/external_pdf_intent_events',
  );

  /// Global navigator key attached to [VertexDocsApp]'s [MaterialApp].
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static const int maxOpenTabs = 10;

  bool _initialized = false;
  bool _navigationReady = false;
  bool _isViewerOpen = false;
  StreamSubscription<dynamic>? _eventSub;

  final Set<String> _processedEventIds = <String>{};
  String? _lastSignature;
  DateTime? _lastSignatureTime;

  final List<ExternalPdfFile> _pendingViewerPdfs = <ExternalPdfFile>[];
  final List<ExternalPdfFile> _openTabs = <ExternalPdfFile>[];
  int _activeTabIndex = 0;

  ExternalPdfFile? _pendingSaveAfterLogin;
  String? _pendingErrorMessage;

  final StreamController<ExternalPdfFile> _incomingPdfController =
      StreamController<ExternalPdfFile>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  Stream<ExternalPdfFile> get onIncomingPdf => _incomingPdfController.stream;
  Stream<String> get onError => _errorController.stream;

  ExternalPdfFile? get pendingViewerPdf =>
      _pendingViewerPdfs.isNotEmpty ? _pendingViewerPdfs.last : null;
  List<ExternalPdfFile> get openTabs => List.unmodifiable(_openTabs);
  int get activeTabIndex => _activeTabIndex;
  bool get isViewerOpen => _isViewerOpen;
  bool get isTabLimitReached => _openTabs.length >= maxOpenTabs;
  ExternalPdfFile? get pendingSaveAfterLogin => _pendingSaveAfterLogin;
  bool get isNavigationReady => _navigationReady;

  /// Initializes the native bridge and checks for cold-start PDF intents.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    if (!kIsWeb && Platform.isAndroid) {
      _eventSub = _eventChannel.receiveBroadcastStream().listen(
        (dynamic payload) {
          if (payload is Map) {
            unawaited(handleIncomingPayload(payload));
          }
        },
        onError: (Object error) {
          _emitError('Failed to receive external PDF: $error');
        },
      );

      try {
        final dynamic initialList = await _methodChannel.invokeMethod<dynamic>(
          'getInitialExternalPdfs',
        );
        if (initialList is List && initialList.isNotEmpty) {
          for (final item in initialList) {
            if (item is Map) {
              await handleIncomingPayload(item);
            }
          }
          return;
        }
      } on MissingPluginException {
        // Fall through to legacy single-intent method or test environment
      } catch (e) {
        if (kDebugMode) {
          debugPrint(
            '[ExternalPdfIntentService] Initial list intent error: $e',
          );
        }
      }

      try {
        final dynamic initialPayload = await _methodChannel
            .invokeMethod<dynamic>('getInitialExternalPdf');
        if (initialPayload is Map) {
          await handleIncomingPayload(initialPayload);
        }
      } on MissingPluginException {
        // Safe no-op in widget test environments without Android host
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[ExternalPdfIntentService] Initial intent error: $e');
        }
      }
    }
  }

  /// Marks the Flutter navigation tree as ready (called after splash/init)
  /// and opens any queued cold-start PDFs or displays queued errors.
  void markNavigationReady() {
    _navigationReady = true;

    if (_pendingErrorMessage != null) {
      final msg = _pendingErrorMessage!;
      _pendingErrorMessage = null;
      _showErrorBanner(msg);
    }

    if (_pendingViewerPdfs.isNotEmpty) {
      final queued = List<ExternalPdfFile>.from(_pendingViewerPdfs);
      _pendingViewerPdfs.clear();
      for (final pdf in queued) {
        _openInExistingPdfViewer(pdf);
      }
    }
  }

  /// Preserves an external PDF when an unauthenticated user chooses "Save to Vertex Docs"
  /// and is redirected to sign in.
  void setPendingSaveAfterLogin(ExternalPdfFile? pdf) {
    _pendingSaveAfterLogin = pdf;
  }

  /// Consumes and returns any external PDF preserved across login.
  ExternalPdfFile? consumePendingSaveAfterLogin() {
    final pdf = _pendingSaveAfterLogin;
    _pendingSaveAfterLogin = null;
    return pdf;
  }

  /// Switches to an open PDF tab by index.
  void selectTab(int index) {
    if (index < 0 || index >= _openTabs.length || index == _activeTabIndex) {
      return;
    }
    _activeTabIndex = index;
    notifyListeners();
  }

  /// Closes an open PDF tab by index while keeping remaining tabs intact.
  void closeTab(int index) {
    if (index < 0 || index >= _openTabs.length) return;
    _openTabs.removeAt(index);
    if (_openTabs.isEmpty) {
      _activeTabIndex = 0;
      _isViewerOpen = false;
    } else if (_activeTabIndex >= _openTabs.length) {
      _activeTabIndex = _openTabs.length - 1;
    } else if (index < _activeTabIndex) {
      _activeTabIndex -= 1;
    }
    notifyListeners();
  }

  /// Closes all open document tabs and resets viewer state.
  void closeAllTabs() {
    _openTabs.clear();
    _activeTabIndex = 0;
    _isViewerOpen = false;
    notifyListeners();
  }

  /// Safely closes any open tab referencing [filePath] (e.g. before deletion).
  void closeTabForPath(String? filePath) {
    if (filePath == null || filePath.isEmpty) return;
    final idx = _openTabs.indexWhere(
      (t) => t.file.path == filePath || t.sourceUri == filePath,
    );
    if (idx != -1) {
      closeTab(idx);
    }
  }

  /// Opens a local [file] (from library, viewer, or Save to Vertex Docs) in
  /// the multi-document tab workspace, enforcing [maxOpenTabs].
  Future<TabOpenStatus> openFileInTab(
    BuildContext context, {
    required File file,
    String? title,
    DocumentModel? document,
    ExternalPdfFile? externalPdf,
  }) async {
    if (!file.existsSync()) {
      if (context.mounted) {
        _showContextError(context, 'Document file not found.');
      }
      return TabOpenStatus.invalidFile;
    }
    final size = file.lengthSync();
    if (size <= 0) {
      if (context.mounted) {
        _showContextError(
          context,
          'Cannot open document: File is empty (0 bytes).',
        );
      }
      return TabOpenStatus.invalidFile;
    }

    final fileName =
        title ??
        (document != null ? document.fileName : file.uri.pathSegments.last);
    final docTab =
        externalPdf ??
        ExternalPdfFile(
          filePath: file.path,
          fileName: ExternalPdfFile.sanitizeFileName(
            fileName,
            fallbackExt: FileTypeRegistry.extractExtension(file.path).isNotEmpty
                ? FileTypeRegistry.extractExtension(file.path)
                : 'pdf',
          ),
          mimeType: document?.mimeType.isNotEmpty == true
              ? document!.mimeType
              : FileTypeRegistry.getMimeType(file.path),
          fileSizeBytes: size,
          sourceAction: document != null ? 'library' : 'in_app',
          sourceUri: file.path,
          eventId:
              'tab_${file.path.hashCode}_${DateTime.now().microsecondsSinceEpoch}',
          receivedAt: DateTime.now(),
        );

    final existingIdx = _findExistingTabIndex(docTab);
    if (existingIdx != -1) {
      _activeTabIndex = existingIdx;
      if (_isViewerOpen) {
        notifyListeners();
      } else if (context.mounted) {
        _isViewerOpen = true;
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const MultiPdfViewerScreen()),
          ),
        );
      }
      return TabOpenStatus.focusedExisting;
    }

    if (_openTabs.length >= maxOpenTabs) {
      const msg =
          'Maximum of $maxOpenTabs open documents reached. Close a tab before opening another.';
      _errorController.add(msg);
      if (context.mounted) {
        _showContextError(context, msg);
      }
      return TabOpenStatus.limitReached;
    }

    _openTabs.add(docTab);
    _activeTabIndex = _openTabs.length - 1;
    if (_isViewerOpen) {
      notifyListeners();
    } else if (context.mounted) {
      _isViewerOpen = true;
      unawaited(
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const MultiPdfViewerScreen())),
      );
    }
    return TabOpenStatus.opened;
  }

  int _findExistingTabIndex(ExternalPdfFile candidate) {
    return _openTabs.indexWhere((tab) {
      if (candidate.sourceUri != null &&
          candidate.sourceUri!.isNotEmpty &&
          tab.sourceUri == candidate.sourceUri) {
        return true;
      }
      return tab.file.path == candidate.file.path;
    });
  }

  void _showContextError(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// Called when [MultiPdfViewerScreen] is popped/disposed.
  void markViewerClosed() {
    _openTabs.clear();
    _activeTabIndex = 0;
    _isViewerOpen = false;
  }

  /// Validates that [file] exists, is non-empty, has a supported extension,
  /// and matches expected magic bytes for binary formats.
  static Future<bool> validateDocumentFile(File file, String fileName) async {
    try {
      if (!await file.exists()) return false;
      final length = await file.length();
      if (length <= 0) return false;

      final ext = FileTypeRegistry.extractExtension(fileName);
      if (!ExternalPdfFile.supportedExtensions.contains(ext)) {
        return false;
      }
      if (ext == 'pdf') {
        return await validatePdfFile(file);
      }
      if (ext == 'docx' || ext == 'xlsx' || ext == 'pptx') {
        if (length < 2) return false;
        final raf = await file.open(mode: FileMode.read);
        try {
          final header = await raf.read(2);
          return header.length == 2 && header[0] == 0x50 && header[1] == 0x4B;
        } finally {
          await raf.close();
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Validates that [file] exists, is non-empty, and begins with the `%PDF` magic header.
  static Future<bool> validatePdfFile(File file) async {
    try {
      if (!await file.exists()) return false;
      final length = await file.length();
      if (length < 4) return false;

      final raf = await file.open(mode: FileMode.read);
      try {
        final header = await raf.read(4);
        return header.length == 4 &&
            header[0] == 0x25 && // %
            header[1] == 0x50 && // P
            header[2] == 0x44 && // D
            header[3] == 0x46; // F
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// Processes a raw native map payload from MethodChannel or EventChannel.
  Future<ExternalPdfFile?> handleIncomingPayload(
    Map<dynamic, dynamic> payload,
  ) async {
    final errorCode = payload['error']?.toString();
    if (errorCode != null && errorCode.isNotEmpty) {
      final message =
          payload['message']?.toString() ??
          'Unable to open the external PDF document.';
      _emitError(message);
      return null;
    }

    final filePath = payload['filePath']?.toString() ?? '';
    if (filePath.isEmpty) {
      _emitError('The external PDF document path was empty or inaccessible.');
      return null;
    }

    final pdfFile = ExternalPdfFile.fromMap(payload);

    // Deduplicate by unique native eventId
    if (_processedEventIds.contains(pdfFile.eventId)) {
      return null;
    }

    // Deduplicate rapid identical URI+filename deliveries within 1.5s
    final sig =
        '${pdfFile.sourceAction ?? ''}|${pdfFile.sourceUri ?? pdfFile.fileName}';
    final now = DateTime.now();
    if (_lastSignature == sig &&
        _lastSignatureTime != null &&
        now.difference(_lastSignatureTime!).inMilliseconds < 1500) {
      return null;
    }

    // Validate supported format and actual file content on disk
    final ext = FileTypeRegistry.extractExtension(pdfFile.fileName);
    if (!ExternalPdfFile.supportedExtensions.contains(ext)) {
      _emitError('Unsupported document format: "${pdfFile.fileName}".');
      return null;
    }

    final isValid = await validateDocumentFile(pdfFile.file, pdfFile.fileName);
    if (!isValid) {
      _emitError(
        pdfFile.isPdf
            ? 'Invalid PDF document: "${pdfFile.fileName}" is corrupted or not a valid PDF.'
            : 'Invalid or unreadable document: "${pdfFile.fileName}".',
      );
      return null;
    }

    _processedEventIds.add(pdfFile.eventId);
    _lastSignature = sig;
    _lastSignatureTime = now;

    _incomingPdfController.add(pdfFile);

    if (_navigationReady && navigatorKey.currentState != null) {
      _openInExistingPdfViewer(pdfFile);
    } else {
      _pendingViewerPdfs.add(pdfFile);
    }

    return pdfFile;
  }

  void _openInExistingPdfViewer(ExternalPdfFile externalPdf) {
    final navState = navigatorKey.currentState;
    if (navState == null) {
      _pendingViewerPdfs.add(externalPdf);
      return;
    }

    // Reuse existing tab if the exact same source URI or file path is already open
    final existingIdx = _findExistingTabIndex(externalPdf);

    if (existingIdx != -1) {
      _activeTabIndex = existingIdx;
    } else if (_openTabs.length >= maxOpenTabs) {
      _emitError(
        'Maximum of $maxOpenTabs open documents reached. Close a tab before opening another.',
      );
      return;
    } else {
      _openTabs.add(externalPdf);
      _activeTabIndex = _openTabs.length - 1;
    }

    if (_isViewerOpen) {
      notifyListeners();
      return;
    }

    _isViewerOpen = true;
    navState.push(
      MaterialPageRoute(builder: (_) => const MultiPdfViewerScreen()),
    );
  }

  void _emitError(String message) {
    _errorController.add(message);
    if (_navigationReady && navigatorKey.currentContext != null) {
      _showErrorBanner(message);
    } else {
      _pendingErrorMessage = message;
    }
  }

  void _showErrorBanner(String message) {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    final messenger = ScaffoldMessenger.maybeOf(ctx);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// Cleans up temporary copied PDF files in the app-private cache directory.
  Future<void> clearTempExternalPdfs() async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        await _methodChannel.invokeMethod<bool>('clearTempExternalPdfs');
      }
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    await _eventSub?.cancel();
    _eventSub = null;
    _initialized = false;
    super.dispose();
  }

  @visibleForTesting
  void resetForTesting() {
    _initialized = false;
    _navigationReady = false;
    _isViewerOpen = false;
    _processedEventIds.clear();
    _lastSignature = null;
    _lastSignatureTime = null;
    _pendingViewerPdfs.clear();
    _openTabs.clear();
    _activeTabIndex = 0;
    _pendingSaveAfterLogin = null;
    _pendingErrorMessage = null;
  }
}
