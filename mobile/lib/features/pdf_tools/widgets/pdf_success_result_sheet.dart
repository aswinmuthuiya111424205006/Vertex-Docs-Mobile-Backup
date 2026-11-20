import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/file_type_registry.dart';
import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../core/utils/file_utils.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/widgets/cloud_migration_sheet.dart';
import '../screens/compress_pdf_screen.dart';

/// Universal Document Operation Result Sheet
///
/// Displayed after successful completion of any of the 72 document operations.
/// Strictly follows JM Doxs visual identity (#020B07, #003B20, #00A844, #39FF14).
///
/// Provides:
/// - Full metadata: Document Name, File Type, File Size, Status, Original File, Output File.
/// - Primary Actions: Open in JM Doxs, Open with Another App.
/// - Additional Actions: Share, Save Copy, Rename, Compress Again, Another Operation.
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
    return showModalBottomSheet(
      context: context,
      isDismissible: true,
      enableDrag: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PdfSuccessResultSheet(
        document: document,
        pageCount: pageCount,
        toolTitle: toolTitle,
        originalFileName: originalFileName,
        customNote: customNote,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filePath = document.storagePath ?? '';
    final file = File(filePath);
    final exists = file.existsSync();
    final isPdf = FileTypeRegistry.isPdf(filePath);
    final isWord = FileTypeRegistry.isWord(filePath);
    final isImage = FileTypeRegistry.isImage(filePath);
    final typeInfo = FileTypeRegistry.lookup(filePath);
    final originalName = originalFileName ?? document.title;
    final canCompress = isPdf && (document.fileSizeBytes > 150 * 1024);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Center Drag Handle
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: JmEditorTheme.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Success Icon & Operation Title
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
              const SizedBox(height: 10),

              Text(
                '$toolTitle Complete!',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: JmEditorTheme.forestGreen,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                customNote ?? 'Document generated & verified in your private JM Doxs Vault.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  color: JmEditorTheme.textMuted,
                ),
              ),
              const SizedBox(height: 16),

              // Comprehensive Document Metadata Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: JmEditorTheme.surfaceMuted,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: JmEditorTheme.border),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        // Thumbnail or File Icon
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: JmEditorTheme.forestGreen,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: (isImage && exists)
                              ? Image.file(file, fit: BoxFit.cover)
                              : Icon(
                                  typeInfo?.icon ?? Icons.insert_drive_file_rounded,
                                  color: JmEditorTheme.neonGreen,
                                  size: 28,
                                ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                document.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: JmEditorTheme.black,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${FileUtils.formatBytes(document.fileSizeBytes)} • ${pageCount > 0 ? "$pageCount page${pageCount > 1 ? "s" : ""}" : (typeInfo?.displayName ?? "File")}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: JmEditorTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 20, thickness: 1, color: JmEditorTheme.border),

                    // Detailed breakdown table
                    _buildMetaRow('Operation', toolTitle),
                    _buildMetaRow('Original File', originalName),
                    _buildMetaRow('Output File', document.fileName),
                    _buildMetaRow('MIME Type', typeInfo?.mimeType ?? document.mimeType),
                    _buildMetaRow('Status', 'Success • Verified Integrity', isStatus: true),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Vault Badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: JmEditorTheme.emerald.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: JmEditorTheme.emerald.withValues(alpha: 0.25)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 16, color: JmEditorTheme.emerald),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Stored in Private JM Doxs Vault (App-Private Isolation)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: JmEditorTheme.emerald,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // PRIMARY ACTIONS: Open in JM Doxs & Open with Another App
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        UniversalDocumentOpener.openInJmDoxs(
                          context,
                          file: file,
                          title: document.title,
                          document: document,
                        );
                      },
                      icon: Icon(
                        isPdf ? Icons.draw_rounded : (isWord ? Icons.edit_note_rounded : Icons.visibility_rounded),
                        size: 18,
                        color: Colors.white,
                      ),
                      label: Text(
                        isPdf
                            ? 'Open in JM Doxs'
                            : (isWord ? 'Open in Word Editor' : 'Open in JM Doxs'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: JmEditorTheme.forestGreen,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        if (exists) {
                          UniversalDocumentOpener.openWithAnotherApp(
                            context,
                            file: file,
                            title: document.title,
                            document: document,
                          );
                        }
                      },
                      icon: const Icon(
                        Icons.open_in_browser_rounded,
                        size: 17,
                        color: JmEditorTheme.forestGreen,
                      ),
                      label: const Text(
                        'Another App',
                        style: TextStyle(
                          color: JmEditorTheme.forestGreen,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: JmEditorTheme.forestGreen, width: 1.2),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // ADDITIONAL ACTIONS ROW: Share, Download/Copy, Rename
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        if (exists) {
                          SharePlus.instance.share(
                            ShareParams(
                              files: [XFile(file.path)],
                              text: document.title,
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.share_outlined, size: 16, color: JmEditorTheme.forestGreen),
                      label: const Text('Share', style: TextStyle(color: JmEditorTheme.forestGreen, fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: JmEditorTheme.border),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _handleSaveCopy(context, file),
                      icon: const Icon(Icons.download_rounded, size: 16, color: JmEditorTheme.forestGreen),
                      label: const Text('Save Copy', style: TextStyle(color: JmEditorTheme.forestGreen, fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: JmEditorTheme.border),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _handleRename(context),
                      icon: const Icon(Icons.drive_file_rename_outline, size: 16, color: JmEditorTheme.forestGreen),
                      label: const Text('Rename', style: TextStyle(color: JmEditorTheme.forestGreen, fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: JmEditorTheme.border),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
              ),

              // Optional: Compress Again action (if PDF > 150 KB)
              if (canCompress) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => CompressPdfScreen(initialFile: file),
                      ),
                    );
                  },
                  icon: const Icon(Icons.compress_rounded, size: 16, color: JmEditorTheme.emerald),
                  label: const Text(
                    'Compress Again to Reduce Size',
                    style: TextStyle(color: JmEditorTheme.emerald, fontWeight: FontWeight.w600, fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: JmEditorTheme.emerald.withValues(alpha: 0.4)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
              const SizedBox(height: 8),

              // Move / Back Up to Cloud Vault
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  CloudMigrationSheet.show(context, documents: [document]);
                },
                icon: const Icon(Icons.cloud_upload_outlined, size: 16, color: JmEditorTheme.forestGreen),
                label: const Text(
                  'Move / Back Up to Cloud Vault',
                  style: TextStyle(color: JmEditorTheme.forestGreen, fontWeight: FontWeight.w600, fontSize: 12),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: JmEditorTheme.border),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 8),

              // Perform Another Operation / Return to Tools
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop(); // dismiss sheet
                  Navigator.of(context).pop(); // exit tool screen to tool selection
                },
                child: const Text(
                  'Perform Another Operation',
                  style: TextStyle(
                    color: JmEditorTheme.textMuted,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetaRow(String label, String value, {bool isStatus = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11, color: JmEditorTheme.textMuted, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isStatus ? FontWeight.bold : FontWeight.w500,
                color: isStatus ? JmEditorTheme.emerald : JmEditorTheme.black,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSaveCopy(BuildContext context, File file) async {
    try {
      final extDir = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
      final downloadsDir = Directory('${extDir.path}/Downloads');
      if (!await downloadsDir.exists()) {
        await downloadsDir.create(recursive: true);
      }
      final destPath = '${downloadsDir.path}/${document.fileName}';
      await file.copy(destPath);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Copy saved to: $destPath'),
            backgroundColor: JmEditorTheme.forestGreen,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not save copy: $e'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }

  Future<void> _handleRename(BuildContext context) async {
    final controller = TextEditingController(text: document.title);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Rename Document', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Document Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (newName != null && newName.isNotEmpty && context.mounted) {
      final docProvider = context.read<DocumentProvider>();
      await docProvider.renameDocument(document.id, newName);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Renamed to "$newName"'),
            backgroundColor: JmEditorTheme.emerald,
          ),
        );
      }
    }
  }
}
