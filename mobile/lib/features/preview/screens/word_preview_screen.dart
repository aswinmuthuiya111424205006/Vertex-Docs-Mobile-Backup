import 'dart:io';

import 'package:flutter/material.dart';

import '../../documents/models/document_model.dart';
import '../../editor/models/docx_document_model.dart';
import '../../editor/screens/word_editor_screen.dart';

/// Unified Word viewer facade delegating to [WordEditorScreen] in Reading Mode
/// so all `.docx` / `.doc` entry points share exact OpenXML fidelity and editing.
class WordPreviewScreen extends StatelessWidget {
  final DocumentModel document;
  final File? initialFile;

  const WordPreviewScreen({
    super.key,
    required this.document,
    this.initialFile,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedFile =
        initialFile ??
        (document.storagePath != null && document.storagePath!.isNotEmpty
            ? File(document.storagePath!)
            : null);

    return WordEditorScreen(
      initialDocument: document,
      initialFile: resolvedFile,
      originalFileName: document.fileName,
      initialMode: WordEditorMode.reading,
    );
  }
}
