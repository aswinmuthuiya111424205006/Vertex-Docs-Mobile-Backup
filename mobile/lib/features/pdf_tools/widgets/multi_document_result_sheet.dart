import 'dart:io';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/models/document_model.dart';
import '../../documents/widgets/cloud_migration_sheet.dart';

/// Bottom sheet modal displaying multiple generated PDF documents
/// (e.g. from Split PDF, Batch Extraction, etc.) with preview, open, and share.
/// Adheres strictly to JM Doxs branding and routes all PDFs into the
/// JM Vertex PDF Editor.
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
    return showModalBottomSheet(
      context: context,
      isDismissible: true,
      enableDrag: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => MultiDocumentResultSheet(
        title: title,
        subtitle: subtitle,
        documents: documents,
        executionTelemetry: executionTelemetry,
        onDone: onDone,
      ),
    );
  }

  void _shareAll(BuildContext context) {
    final validFiles = documents
        .where((d) => d.storagePath != null && File(d.storagePath!).existsSync())
        .map((d) => XFile(d.storagePath!))
        .toList();

    if (validFiles.isNotEmpty) {
      SharePlus.instance.share(
        ShareParams(
          files: validFiles,
          text: '$title (${validFiles.length} files)',
        ),
      );
    }
  }

  void _openDocument(BuildContext context, DocumentModel doc) {
    UniversalDocumentOpener.openDocument(context, doc);
  }

  @override
  Widget build(BuildContext context) {
    final totalBytes = documents.fold<int>(0, (sum, d) => sum + d.fileSizeBytes);

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: JmEditorTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Success Icon
            Center(
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: JmEditorTheme.emerald.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: JmEditorTheme.emerald,
                  size: 36,
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Title & Subtitle
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: JmEditorTheme.forestGreen,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: JmEditorTheme.textMuted,
              ),
            ),
            const SizedBox(height: 12),

            // Telemetry Banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: JmEditorTheme.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: JmEditorTheme.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${documents.length} files • ${FileUtils.formatBytes(totalBytes)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: JmEditorTheme.black,
                    ),
                  ),
                  if (executionTelemetry != null)
                    Text(
                      executionTelemetry!,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: JmEditorTheme.emerald,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // List of Documents
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.35,
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: documents.length,
                separatorBuilder: (context, index) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final doc = documents[index];
                  final isPdf = doc.fileName.toLowerCase().endsWith('.pdf');

                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: JmEditorTheme.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: JmEditorTheme.surfaceMuted,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            isPdf ? Icons.picture_as_pdf_rounded : Icons.insert_drive_file_rounded,
                            size: 18,
                            color: JmEditorTheme.forestGreen,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                doc.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: JmEditorTheme.black,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                FileUtils.formatBytes(doc.fileSizeBytes),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: JmEditorTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            isPdf ? Icons.draw_rounded : Icons.visibility_outlined,
                            size: 18,
                            color: JmEditorTheme.emerald,
                          ),
                          tooltip: isPdf ? 'Open in JM Doxs PDF Editor' : 'Open Document',
                          onPressed: () => _openDocument(context, doc),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.open_in_browser_rounded,
                            size: 18,
                            color: JmEditorTheme.textMuted,
                          ),
                          tooltip: 'Open with Another App',
                          onPressed: () {
                            if (doc.storagePath != null) {
                              UniversalDocumentOpener.openWithAnotherApp(
                                context,
                                file: File(doc.storagePath!),
                                title: doc.fileName,
                                document: doc,
                              );
                            }
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.share_outlined,
                            size: 18,
                            color: JmEditorTheme.textMuted,
                          ),
                          tooltip: 'Share',
                          onPressed: () {
                            if (doc.storagePath != null &&
                                File(doc.storagePath!).existsSync()) {
                              SharePlus.instance.share(
                                ShareParams(
                                  files: [XFile(doc.storagePath!)],
                                  text: doc.fileName,
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 18),

            // Bottom Actions: Move to Cloud, Share All & Done
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      CloudMigrationSheet.show(context, documents: documents);
                    },
                    icon: const Icon(Icons.cloud_upload_outlined, size: 16, color: JmEditorTheme.forestGreen),
                    label: const Text('Move to Cloud', style: TextStyle(color: JmEditorTheme.forestGreen, fontWeight: FontWeight.w600, fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: JmEditorTheme.border),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _shareAll(context),
                    icon: const Icon(Icons.share_outlined, size: 16, color: JmEditorTheme.forestGreen),
                    label: const Text('Share All', style: TextStyle(color: JmEditorTheme.forestGreen, fontWeight: FontWeight.w600, fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: JmEditorTheme.border),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      if (onDone != null) {
                        onDone!();
                      } else {
                        Navigator.of(context).maybePop();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: JmEditorTheme.forestGreen,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Done',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
