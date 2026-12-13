import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../constants/app_colors.dart';
import '../constants/file_type_registry.dart';
import '../services/external_pdf_intent_service.dart';
import '../storage/preference_storage.dart';
import '../theme/jm_editor_theme.dart';
import '../../features/documents/models/document_model.dart';
import '../../features/documents/providers/document_provider.dart';
import '../../features/editor/models/docx_document_model.dart';
import '../../features/editor/screens/word_editor_screen.dart';
import '../../features/pdf_tools/screens/full_screen_pdf_viewer_screen.dart';
import '../../features/preview/screens/office_document_viewer_screen.dart';
import '../../shared/widgets/smart_share_export_sheet.dart';

/// Universal Document Opener Service
///
/// Centralized routing destination for every document opened or generated
/// across the entire JM Doxs application.
///
/// Standardized Actions:
/// 1. openInJmDoxs: Opens supported documents in existing JM Doxs viewer/editor.
/// 2. openWithAnotherApp: Opens documents via OS-native FileProvider Intent / Document Viewer.
class UniversalDocumentOpener {
  /// Opens a document natively inside JM Doxs.
  ///
  /// - PDF output (*.pdf) -> Existing JM Vertex PDF Editor (EditPdfScreen)
  /// - Word output (*.docx, *.doc) -> Existing Word Viewer/Editor
  /// - Image output (*.jpg, *.png, *.webp) -> Interactive in-app viewer
  /// - Other formats -> Clear dialog with "Open with Another App" fallback
  static Future<void> openInJmDoxs(
    BuildContext context, {
    required File file,
    String? title,
    DocumentModel? document,
    bool respectOpenPreference = true,
  }) async {
    if (!file.existsSync()) {
      _showErrorSnackBar(context, 'File not found: ${file.path}');
      return;
    }

    final fileSize = file.lengthSync();
    if (fileSize == 0) {
      _showErrorSnackBar(
        context,
        'Cannot open document: File is empty (0 bytes).',
      );
      return;
    }

    final fileName =
        title ??
        (document != null ? document.fileName : file.uri.pathSegments.last);

    if (respectOpenPreference) {
      final preferredMode =
          await PreferenceStorage.getDefaultDocumentOpenMode();
      if (!context.mounted) return;
      if (preferredMode == 'external_app') {
        await openWithAnotherApp(
          context,
          file: file,
          title: fileName,
          document: document,
        );
        return;
      }
    }

    // 1. Word Documents (*.docx, *.doc) -> Word Document Editor (Reading Mode)
    if (FileTypeRegistry.isWord(file.path)) {
      if (context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (ctx) => WordEditorScreen(
              initialFile: file,
              initialDocument: document,
              originalFileName: fileName,
              initialMode: WordEditorMode.reading,
            ),
          ),
        );
      }
      return;
    }

    // 1b. PDF Documents -> Dedicated Full-Screen Google Drive-Style PDF Viewer
    if (FileTypeRegistry.isPdf(file.path)) {
      if (context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (ctx) => FullScreenPdfViewerScreen(
              initialFile: file,
              document: document,
              title: fileName,
            ),
          ),
        );
      }
      return;
    }

    // 2. Images & Interactive Office Workbooks/Decks (XLS, XLSX, PPT, PPTX)
    // -> Multi-Document Tab Workspace (up to 10 tabs, WebView concurrency capped)
    if (FileTypeRegistry.isImage(file.path) ||
        FileTypeRegistry.isSpreadsheetOrPresentation(file.path)) {
      await ExternalPdfIntentService.instance.openFileInTab(
        context,
        file: file,
        title: fileName,
        document: document,
      );
      return;
    }

    // 3. Plain Text / CSV / RTF / ODT / ODS -> Office Document Viewer
    final ext = FileTypeRegistry.extractExtension(file.path);
    if (const {'csv', 'ods', 'txt', 'rtf', 'odt'}.contains(ext)) {
      if (context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (ctx) => OfficeDocumentViewerScreen(
              file: file,
              document: document,
              title: fileName,
            ),
          ),
        );
      }
      return;
    }

    // 4. Other formats -> Show capability dialog with 1-tap open with another app
    final info = FileTypeRegistry.lookup(file.path);
    final typeName = info?.displayName ?? 'this file type';

    if (context.mounted) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: JmEditorTheme.forestGreen.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  info?.icon ?? Icons.insert_drive_file_rounded,
                  color: JmEditorTheme.forestGreen,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'External App Required',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: JmEditorTheme.forestGreen,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'JM Doxs does not support in-app editing for $typeName.\n\nWould you like to open it using an installed application (e.g. Office, Google Drive)?',
            style: const TextStyle(fontSize: 14, color: JmEditorTheme.black),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text(
                'Cancel',
                style: TextStyle(color: JmEditorTheme.textMuted),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: JmEditorTheme.forestGreen,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                openWithAnotherApp(
                  context,
                  file: file,
                  title: fileName,
                  document: document,
                );
              },
              child: const Text('Open with Another App'),
            ),
          ],
        ),
      );
    }
  }

  /// Opens a document natively using compatible installed third-party apps
  /// via OS-level Intent / FileProvider.
  static Future<void> openWithAnotherApp(
    BuildContext context, {
    required File file,
    String? title,
    DocumentModel? document,
  }) async {
    if (!file.existsSync()) {
      _showErrorSnackBar(context, 'File not found: ${file.path}');
      return;
    }

    final mimeType = FileTypeRegistry.getMimeType(file.path);

    try {
      final openResult = await OpenFilex.open(file.path, type: mimeType);

      if (!context.mounted) return;
      if (openResult.type == ResultType.noAppToOpen) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'No compatible application found to open this document. You can install an app from Google Play / App Store or use Share.',
            ),
            action: SnackBarAction(
              label: 'Share',
              textColor: JmEditorTheme.neonGreen,
              onPressed: () {
                SharePlus.instance.share(
                  ShareParams(
                    files: [XFile(file.path)],
                    text: title ?? file.uri.pathSegments.last,
                  ),
                );
              },
            ),
            duration: const Duration(seconds: 5),
          ),
        );
      } else if (openResult.type == ResultType.permissionDenied) {
        _showErrorSnackBar(
          context,
          'Permission denied while opening document.',
        );
      } else if (openResult.type == ResultType.error) {
        _showErrorSnackBar(
          context,
          'Error opening file: ${openResult.message}',
        );
      }
    } catch (e) {
      if (context.mounted) {
        _showErrorSnackBar(
          context,
          'Failed to launch external application: $e',
        );
      }
    }
  }

  /// Alias for backward compatibility: routes to [openInJmDoxs].
  static Future<void> openFile(
    BuildContext context, {
    required File file,
    String? title,
    DocumentModel? document,
  }) async {
    return openInJmDoxs(context, file: file, title: title, document: document);
  }

  /// Opens a [DocumentModel] reference, routing by MIME type and filename.
  static Future<void> openDocument(
    BuildContext context,
    DocumentModel document,
  ) async {
    try {
      context.read<DocumentProvider>().markDocumentOpened(document.id);
    } catch (_) {}

    // 1. If local storage file exists, open directly
    if (document.storagePath != null) {
      final file = File(document.storagePath!);
      if (file.existsSync() && file.lengthSync() > 0) {
        await openInJmDoxs(
          context,
          file: file,
          title: document.title,
          document: document,
        );
        return;
      }
    }

    // 2. Cloud Vault document: download securely before opening
    if (document.isCloudAvailable) {
      final docProvider = context.read<DocumentProvider>();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Downloading "${document.title}" from Cloud Vault...'),
          duration: const Duration(seconds: 2),
        ),
      );

      try {
        await docProvider.downloadDocumentToLocal(document);
        final updatedDoc = docProvider.documents.firstWhere(
          (d) => d.id == document.id,
          orElse: () => document,
        );

        if (updatedDoc.storagePath != null) {
          final file = File(updatedDoc.storagePath!);
          if (file.existsSync() && file.lengthSync() > 0) {
            if (context.mounted) {
              await openInJmDoxs(
                context,
                file: file,
                title: updatedDoc.title,
                document: updatedDoc,
              );
            }
            return;
          }
        }
      } catch (e) {
        if (context.mounted) {
          _showErrorSnackBar(
            context,
            'Failed to download document from Cloud Vault: $e',
          );
        }
        return;
      }
    }

    if (context.mounted) {
      _showErrorSnackBar(
        context,
        'Document file not found: ${document.storagePath ?? document.title}',
      );
    }
  }

  static void _showErrorSnackBar(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade700,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// Simple, high-fidelity in-app image preview screen
class InAppImageViewerScreen extends StatelessWidget {
  final File imageFile;
  final String title;

  const InAppImageViewerScreen({
    super.key,
    required this.imageFile,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            color: AppColors.text,
            fontWeight: FontWeight.bold,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.text),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_outlined, color: AppColors.text),
            tooltip: 'Share & Export',
            onPressed: () {
              SmartShareExportSheet.show(
                context,
                file: imageFile,
                title: title,
              );
            },
          ),
          IconButton(
            icon: const Icon(
              Icons.open_in_browser_rounded,
              color: AppColors.text,
            ),
            tooltip: 'Open with Another App',
            onPressed: () {
              UniversalDocumentOpener.openWithAnotherApp(
                context,
                file: imageFile,
                title: title,
              );
            },
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 4.0,
          child: Image.file(imageFile, fit: BoxFit.contain),
        ),
      ),
    );
  }
}
