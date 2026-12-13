import 'dart:io';

import 'package:flutter/material.dart';

import '../../documents/models/document_model.dart';
import '../../pdf_tools/screens/full_screen_pdf_viewer_screen.dart';

/// Unified PDF Viewer entry point delegated cleanly to
/// [FullScreenPdfViewerScreen] so every PDF opened from Vault, Downloads,
/// Cloud Storage, or PDF Tools launches in the full-screen reader first
/// with an on-demand "Edit PDF" mode.
class PdfPreviewScreen extends StatelessWidget {
  final DocumentModel document;

  const PdfPreviewScreen({super.key, required this.document});

  @override
  Widget build(BuildContext context) {
    final path = document.storagePath;
    final file = (path != null && File(path).existsSync()) ? File(path) : null;
    return FullScreenPdfViewerScreen(
      initialFile: file,
      document: document,
      title: document.title,
    );
  }
}
