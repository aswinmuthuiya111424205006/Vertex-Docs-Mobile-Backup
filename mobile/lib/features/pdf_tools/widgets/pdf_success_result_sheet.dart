import 'package:flutter/material.dart';

import '../../../core/widgets/universal_operation_success_screen.dart';
import '../../documents/models/document_model.dart';

/// Universal Document Operation Result Sheet
///
/// Displayed after successful completion of any of the 72 document operations.
/// Strictly follows JM Doxs visual identity (#020B07, #003B20, #00A844, #39FF14).
///
/// Delegates directly to [UniversalOperationSuccessScreen] for unified design & telemetry.
class PdfSuccessResultSheet extends StatelessWidget {
  final DocumentModel document;
  final int pageCount;
  final String toolTitle;
  final String? originalFileName;
  final String? customNote;

  const PdfSuccessResultSheet({
    super.key,
    required this.document,
    required this.pageCount,
    required this.toolTitle,
    this.originalFileName,
    this.customNote,
  });

  static Future<void> show(
    BuildContext context, {
    required DocumentModel document,
    required int pageCount,
    required String toolTitle,
    String? originalFileName,
    String? customNote,
  }) {
    return UniversalOperationSuccessScreen.show(
      context,
      document: document,
      pageCount: pageCount,
      operationName: toolTitle,
      originalFileName: originalFileName,
      securityNote: customNote,
    );
  }

  @override
  Widget build(BuildContext context) {
    return UniversalOperationSuccessScreen(
      document: document,
      pageCount: pageCount,
      operationName: toolTitle,
      originalFileName: originalFileName,
      securityNote: customNote,
      isFullScreen: false,
    );
  }
}
