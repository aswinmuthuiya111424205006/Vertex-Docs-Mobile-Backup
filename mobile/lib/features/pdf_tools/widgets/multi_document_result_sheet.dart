import 'package:flutter/material.dart';

import '../../../core/widgets/universal_operation_success_screen.dart';
import '../../documents/models/document_model.dart';

/// Bottom sheet modal displaying multiple generated PDF documents
/// (e.g. from Split PDF, Batch Extraction, etc.) with preview, open, and share.
/// Adheres strictly to JM Doxs branding and routes all PDFs into the
/// JM Vertex PDF Editor.
///
/// Delegates directly to [UniversalOperationSuccessScreen] for unified design & telemetry.
class MultiDocumentResultSheet extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<DocumentModel> documents;
  final String? executionTelemetry;
  final VoidCallback? onDone;

  const MultiDocumentResultSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.documents,
    this.executionTelemetry,
    this.onDone,
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<DocumentModel> documents,
    String? executionTelemetry,
    VoidCallback? onDone,
  }) {
    if (documents.isEmpty) return Future.value();
    return UniversalOperationSuccessScreen.show(
      context,
      document: documents.first,
      additionalDocuments: documents.length > 1 ? documents.sublist(1) : null,
      operationName: title,
      successTitle: title,
      successDescription: subtitle,
      customMetrics:
          (executionTelemetry != null && executionTelemetry.isNotEmpty)
          ? {'Details': executionTelemetry}
          : null,
      onReturnToTools: onDone,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (documents.isEmpty) return const SizedBox.shrink();
    final telemetry = executionTelemetry;
    return UniversalOperationSuccessScreen(
      document: documents.first,
      additionalDocuments: documents.length > 1 ? documents.sublist(1) : null,
      operationName: title,
      successTitle: title,
      successDescription: subtitle,
      customMetrics: (telemetry != null && telemetry.isNotEmpty)
          ? {'Details': telemetry}
          : null,
      isFullScreen: false,
      onReturnToTools: onDone,
    );
  }
}
