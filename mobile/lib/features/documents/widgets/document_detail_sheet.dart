import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/file_type_registry.dart';
import '../../../shared/widgets/smart_share_export_sheet.dart';
import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/print_utils.dart';
import '../../auth/providers/auth_provider.dart';
import '../../editor/screens/word_editor_screen.dart';
import '../../office/screens/office_editor_screen.dart';
import '../../presentation/screens/presentation_editor_screen.dart';
import '../../spreadsheet/screens/spreadsheet_editor_screen.dart';
import '../../text_editor/models/text_file_model.dart';
import '../../text_editor/screens/text_viewer_screen.dart';
import '../../pdf_intelligence/services/ocr_service.dart';
import '../../pdf_tools/screens/edit_pdf_screen.dart';
import '../../pdf_tools/screens/request_signatures_screen.dart';
import '../../subscription/screens/cloud_storage_upgrade_screen.dart';
import '../../ai_assistant/screens/ai_chat_screen.dart';
import '../models/document_model.dart';
import '../providers/document_provider.dart';

class DocumentDetailSheet extends StatelessWidget {
  final DocumentModel document;

  const DocumentDetailSheet({super.key, required this.document});

  void _showRenameDialog(BuildContext context) {
    final controller = TextEditingController(text: document.title);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Rename Document'),
        content: TextField(
          style: TextStyle(color: AppColors.textColor(context)),
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'New Document Title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final newTitle = controller.text.trim();
              if (newTitle.isNotEmpty) {
                context.read<DocumentProvider>().renameDocument(
                  document.id,
                  newTitle,
                );
              }
              Navigator.of(ctx).pop();
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showDeleteConfirmation({
    required BuildContext context,
    required String title,
    required String message,
    required VoidCallback onConfirm,
    String confirmLabel = 'Delete',
    Color confirmColor = AppColors.error,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              onConfirm();
            },
            style: ElevatedButton.styleFrom(backgroundColor: confirmColor),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  void _showFolderDialog(BuildContext context) {
    final folders = ['General', 'Invoices', 'Contracts', 'Personal', 'Work'];
    String current = document.folder ?? 'General';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Organize in Folder'),
        content: StatefulBuilder(
          builder: (context, setDialogState) => RadioGroup<String>(
            groupValue: current,
            onChanged: (val) {
              if (val != null) setDialogState(() => current = val);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: folders
                  .map((f) => RadioListTile<String>(title: Text(f), value: f))
                  .toList(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              context.read<DocumentProvider>().updateDocumentFolder(
                document.id,
                current,
              );
              Navigator.of(ctx).pop();
              Navigator.of(context).pop();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _runOcr(BuildContext context) async {
    if (document.storagePath == null) return;
    final file = File(document.storagePath!);
    if (!file.existsSync()) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Extracting text via Google ML Kit OCR...'),
        behavior: SnackBarBehavior.floating,
      ),
    );

    try {
      final text = await OcrService.extractTextFromImage(file);
      if (context.mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Text('Extracted OCR Text'),
            content: SingleChildScrollView(
              child: SelectableText(
                text.isNotEmpty ? text : 'No text recognized in document.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('OCR extraction error: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  void _showDetailsDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Document Details'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _detailRow('Title', document.title),
              _detailRow('File Name', document.fileName),
              _detailRow('File Size', document.formattedSize),
              _detailRow('Sync State', document.syncStatus.label),
              _detailRow(
                'Storage Path',
                document.storagePath ?? 'Not stored on device',
              ),
              if (document.storageKey != null)
                _detailRow('Cloud Storage Key', document.storageKey!),
              if (document.checksumSha256 != null)
                _detailRow('SHA-256 Checksum', document.checksumSha256!),
              _detailRow(
                'Created',
                DateFormatter.formatFullDateTime(document.createdAt),
              ),
              _detailRow(
                'Modified',
                DateFormatter.formatFullDateTime(document.updatedAt),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: AppColors.textMutedColor(context),
              ),
            ),
            const SizedBox(height: 1),
            SelectableText(
              value,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textColor(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPdf = document.isPdf;
    final docProvider = context.read<DocumentProvider>();
    final user = context.watch<AuthProvider>().currentUser;
    final hasCloudAccess =
        docProvider.hasCloudAccess || (user != null && user.hasCloudAccess);

    return SafeArea(
      child: SingleChildScrollView(
        child: Material(
          color: AppColors.surfaceColor(context),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.borderColor(context),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isPdf
                            ? AppColors.pdfRedLight
                            : document.isExcel
                            ? const Color(0xFFE8F5E9)
                            : document.isPowerPoint
                            ? const Color(0xFFFFF3E0)
                            : AppColors.wordBlueLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        isPdf
                            ? Icons.picture_as_pdf_rounded
                            : document.isExcel
                            ? Icons.table_chart_rounded
                            : document.isPowerPoint
                            ? Icons.slideshow_rounded
                            : Icons.description_rounded,
                        color: isPdf
                            ? AppColors.pdfRed
                            : document.isExcel
                            ? const Color(0xFF1B5E20)
                            : document.isPowerPoint
                            ? const Color(0xFFE65100)
                            : AppColors.wordBlue,
                        size: 24,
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
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${document.formattedSize} • ${document.fileName}',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: document.syncStatus.backgroundColor,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  document.syncStatus.icon,
                                  size: 11,
                                  color: document.syncStatus.color,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  document.syncStatus == SyncStatus.synced
                                      ? 'Synced (Local + Cloud Vault)'
                                      : document.syncStatus ==
                                            SyncStatus.cloudOnly
                                      ? 'Cloud Vault Document'
                                      : document.syncStatus ==
                                            SyncStatus.localOnly
                                      ? 'Local Device Storage'
                                      : document.syncStatus.label,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: document.syncStatus.color,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 24),

                // 1. Open / Preview
                ListTile(
                  leading: const Icon(
                    Icons.visibility_outlined,
                    color: AppColors.primary,
                  ),
                  title: const Text('Open / Preview Document'),
                  subtitle: document.syncStatus == SyncStatus.cloudOnly
                      ? const Text(
                          'Stored in Cloud Vault. Can be viewed & downloaded.',
                          style: TextStyle(fontSize: 11),
                        )
                      : null,
                  onTap: () {
                    Navigator.of(context).pop();
                    UniversalDocumentOpener.openDocument(context, document);
                  },
                ),

                // 1b. PDF Editor (if PDF and local file exists)
                if (isPdf &&
                    document.storagePath != null &&
                    File(document.storagePath!).existsSync())
                  ListTile(
                    leading: const Icon(
                      Icons.draw_rounded,
                      color: Color(0xFF00A844),
                    ),
                    title: const Text('Edit in JM Doxs PDF Editor'),
                    subtitle: const Text(
                      'Add text, links, forms, whiteout, signatures & annotations',
                      style: TextStyle(fontSize: 11),
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (ctx) => EditPdfScreen(
                            initialFile: File(document.storagePath!),
                            initialFileName: document.fileName,
                          ),
                        ),
                      );
                    },
                  ),

                // 2. Word Editor (if Word or Draft) -> Opens in Reading Mode for existing files
                if (document.isWord || document.isLocalDraft)
                  ListTile(
                    leading: const Icon(
                      Icons.edit_note_rounded,
                      color: AppColors.accentViolet,
                    ),
                    title: Text(
                      document.isWord
                          ? 'Open in Word Editor'
                          : 'Edit in Word-Style Editor',
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (ctx) => WordEditorScreen(
                            initialDocument: document,
                            initialMode: document.isWord ? null : null,
                          ),
                        ),
                      );
                    },
                  ),

                // 2b. Full Collabora Office Editor (Word, Excel, PowerPoint)
                if (FileTypeRegistry.isCollaboraOfficeFormat(
                      document.fileName,
                    ) &&
                    ((document.storagePath != null &&
                            File(document.storagePath!).existsSync()) ||
                        document.isCloudAvailable))
                  ListTile(
                    key: const ValueKey('detail_edit_office_btn'),
                    leading: const Icon(
                      Icons.edit_document,
                      color: JmEditorTheme.forestGreen,
                    ),
                    title: const Text('Edit in Office Editor (Collabora)'),
                    subtitle: Text(
                      document.isExcel
                          ? 'Edit sheets, formulas, charts & formatting'
                          : document.isPowerPoint
                          ? 'Edit slides, shapes, layouts & images'
                          : 'Full Word formatting & layout editor',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onTap: () async {
                      final hasLocal =
                          document.storagePath != null &&
                          File(document.storagePath!).existsSync();
                      final nav = Navigator.of(context);

                      bool proceed = !hasLocal;
                      if (hasLocal) {
                        proceed =
                            await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                title: const Text('Open in Office Editor?'),
                                content: Text(
                                  'Editing "${document.title}" in Collabora Office Editor will temporarily upload a copy over an authenticated session. Edits are saved back to your Local Vault only when you choose Save or Save as Copy.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(false),
                                    child: const Text('Cancel'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(true),
                                    child: const Text('Allow & Edit'),
                                  ),
                                ],
                              ),
                            ) ??
                            false;
                      }
                      if (!proceed || !context.mounted) return;
                      nav.pop();
                      await nav.push(
                        MaterialPageRoute(
                          builder: (_) => (document.isExcel && hasLocal)
                              ? SpreadsheetEditorScreen(
                                  document: document,
                                  file: File(
                                    document.storagePath ?? document.fileName,
                                  ),
                                  title: document.fileName,
                                )
                              : ((FileTypeRegistry.extractExtension(
                                            document.fileName,
                                          ) ==
                                          'ppt' ||
                                      FileTypeRegistry.extractExtension(
                                            document.fileName,
                                          ) ==
                                          'pptx') &&
                                  hasLocal)
                              ? PresentationEditorScreen(
                                  document: document,
                                  file: File(
                                    document.storagePath ?? document.fileName,
                                  ),
                                  title: document.fileName,
                                )
                              : (TextFormatRegistry.isSupportedExtension(
                                      document.fileName,
                                    ) &&
                                    !document.isExcel &&
                                    hasLocal)
                              ? TextViewerScreen(
                                  document: document,
                                  file: File(
                                    document.storagePath ?? document.fileName,
                                  ),
                                  title: document.fileName,
                                )
                              : OfficeEditorScreen(
                                  document: document,
                                  file: File(
                                    document.storagePath ?? document.fileName,
                                  ),
                                  cloudDocumentId: hasLocal
                                      ? null
                                      : document.id,
                                  uploadConsentGranted: hasLocal,
                                ),
                        ),
                      );
                    },
                  ),

                // 3. DUAL-STORAGE ACTIONS
                // CASE A: Cloud Only -> Download to device OR Delete from cloud
                if (document.syncStatus == SyncStatus.cloudOnly) ...[
                  ListTile(
                    leading: const Icon(
                      Icons.cloud_download_outlined,
                      color: AppColors.accentViolet,
                    ),
                    title: const Text('Download to Device'),
                    subtitle: const Text(
                      'Save an offline copy on this phone',
                      style: TextStyle(fontSize: 11),
                    ),
                    onTap: () async {
                      Navigator.of(context).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Downloading document from Cloud Vault...',
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      try {
                        await docProvider.downloadDocumentToLocal(document);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Document downloaded successfully!',
                              ),
                              backgroundColor: AppColors.success,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Download failed: $e'),
                              backgroundColor: AppColors.error,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.cloud_off_rounded,
                      color: AppColors.error,
                    ),
                    title: const Text(
                      'Delete from Cloud Vault',
                      style: TextStyle(
                        color: AppColors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      'Frees ${document.formattedSize} from your 100 MB cloud quota',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onTap: () {
                      _showDeleteConfirmation(
                        context: context,
                        title: 'Delete from Cloud Vault?',
                        message:
                            'Are you sure you want to delete "${document.title}" from your cloud vault? This will permanently remove the file and free ${document.formattedSize} of your 100 MB quota.',
                        onConfirm: () async {
                          Navigator.of(context).pop();
                          try {
                            await docProvider.deleteCloudCopy(document.id);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Deleted from Cloud Vault.'),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to delete: $e'),
                                  backgroundColor: AppColors.error,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          }
                        },
                      );
                    },
                  ),
                ],

                // CASE B: Local Only -> Upload to Cloud Vault (SUBSCRIPTION ONLY) OR Delete local file
                if (document.syncStatus == SyncStatus.localOnly) ...[
                  if (hasCloudAccess)
                    ListTile(
                      leading: const Icon(
                        Icons.cloud_upload_outlined,
                        color: AppColors.accentViolet,
                      ),
                      title: const Text('Move / Upload to Cloud Vault'),
                      subtitle: const Text(
                        'Backup to your Cloud Vault across all devices (Keeps local copy)',
                        style: TextStyle(fontSize: 11),
                      ),
                      onTap: () async {
                        Navigator.of(context).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Uploading document to Cloud Vault...',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        try {
                          await docProvider.uploadDocumentToCloud(document);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Document backed up to Cloud Vault! Local copy preserved.',
                                ),
                                backgroundColor: AppColors.success,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Upload failed: $e'),
                                backgroundColor: AppColors.error,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        }
                      },
                    )
                  else
                    ListTile(
                      leading: const Icon(
                        Icons.cloud_upload_outlined,
                        color: JmEditorTheme.forestGreen,
                      ),
                      title: const Text('Move to Cloud (5 GB Cloud Vault)'),
                      subtitle: const Text(
                        'Upgrade to sync and back up this file to the cloud',
                        style: TextStyle(fontSize: 11),
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const CloudStorageUpgradeScreen(),
                          ),
                        );
                      },
                    ),
                  ListTile(
                    leading: const Icon(
                      Icons.delete_outline_rounded,
                      color: AppColors.error,
                    ),
                    title: const Text(
                      'Delete Local Document',
                      style: TextStyle(
                        color: AppColors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Removes this document from this device',
                      style: TextStyle(fontSize: 11),
                    ),
                    onTap: () {
                      _showDeleteConfirmation(
                        context: context,
                        title: 'Delete Local Document?',
                        message:
                            'Are you sure you want to remove "${document.title}" from this device? This file is not backed up to the cloud and cannot be recovered.',
                        onConfirm: () async {
                          Navigator.of(context).pop();
                          await docProvider.deleteLocalCopy(document.id);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Local document removed.'),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        },
                      );
                    },
                  ),
                ],

                // CASE C: Synced -> Remove local copy ONLY OR Remove cloud copy ONLY OR Delete everywhere
                if (document.syncStatus == SyncStatus.synced) ...[
                  ListTile(
                    leading: Icon(
                      Icons.phonelink_erase_rounded,
                      color: AppColors.textSecondaryColor(context),
                    ),
                    title: const Text('Remove Local Copy Only'),
                    subtitle: const Text(
                      'Frees phone storage. File remains safe in Cloud Vault',
                      style: TextStyle(fontSize: 11),
                    ),
                    onTap: () {
                      _showDeleteConfirmation(
                        context: context,
                        title: 'Remove Local Copy Only?',
                        message:
                            'This will remove the file from this phone to free device space. "${document.title}" will stay safely in your Cloud Vault and can be redownloaded whenever you need it.',
                        confirmLabel: 'Remove Local Copy',
                        confirmColor: AppColors.primary,
                        onConfirm: () async {
                          Navigator.of(context).pop();
                          await docProvider.deleteLocalCopy(document.id);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Local copy removed. Kept in Cloud Vault.',
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        },
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.cloud_off_rounded,
                      color: AppColors.warning,
                    ),
                    title: const Text('Remove from Cloud Vault Only'),
                    subtitle: Text(
                      'Frees ${document.formattedSize} cloud quota. File remains on phone',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onTap: () {
                      _showDeleteConfirmation(
                        context: context,
                        title: 'Remove from Cloud Vault Only?',
                        message:
                            'This will delete the file from the cloud server and free ${document.formattedSize} of your 100 MB quota. The copy on this phone will remain intact.',
                        confirmLabel: 'Remove from Cloud',
                        confirmColor: AppColors.warning,
                        onConfirm: () async {
                          Navigator.of(context).pop();
                          try {
                            await docProvider.deleteCloudCopy(document.id);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Removed from Cloud Vault. Kept on phone.',
                                  ),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed: $e'),
                                  backgroundColor: AppColors.error,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          }
                        },
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.delete_forever_rounded,
                      color: AppColors.error,
                    ),
                    title: const Text(
                      'Delete Everywhere',
                      style: TextStyle(
                        color: AppColors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Permanently deletes from both this phone and Cloud Vault',
                      style: TextStyle(fontSize: 11),
                    ),
                    onTap: () {
                      _showDeleteConfirmation(
                        context: context,
                        title: 'Delete Everywhere?',
                        message:
                            'Are you sure you want to permanently delete "${document.title}" from both this device and your Cloud Vault? This cannot be undone.',
                        onConfirm: () async {
                          Navigator.of(context).pop();
                          await docProvider.deleteEverywhere(document.id);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Document deleted everywhere.'),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        },
                      );
                    },
                  ),
                ],

                // 4. Common Actions: AI Analysis, Rename, Share, Details
                ListTile(
                  leading: const Icon(
                    Icons.auto_awesome,
                    color: AppColors.accentViolet,
                  ),
                  title: const Text(
                    'Ask Vertex AI Assistant',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  subtitle: const Text(
                    'Q&A, summarize or translate this document',
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AiChatScreen(
                          initialDocumentId: document.id,
                          initialDocumentTitle: document.title,
                          initialIsLocal: document.isLocallyAvailable,
                          initialLocalPath: document.storagePath,
                        ),
                      ),
                    );
                  },
                ),
                if (document.storagePath != null) ...[
                  ListTile(
                    leading: const Icon(
                      Icons.open_in_new_rounded,
                      color: AppColors.primary,
                    ),
                    title: const Text('Open in External App'),
                    subtitle: const Text(
                      'Open with native Android/iOS document reader',
                    ),
                    onTap: () async {
                      Navigator.of(context).pop();
                      await UniversalDocumentOpener.openWithAnotherApp(
                        context,
                        file: File(document.storagePath!),
                        title: document.title,
                        document: document,
                      );
                    },
                  ),
                  if (document.isPdf)
                    ListTile(
                      leading: const Icon(
                        Icons.print_outlined,
                        color: AppColors.primary,
                      ),
                      title: const Text('Print Document'),
                      subtitle: const Text('Send to Wi-Fi / Bluetooth printer'),
                      onTap: () async {
                        Navigator.of(context).pop();
                        await PrintUtils.printFile(
                          File(document.storagePath!),
                          documentName: document.title,
                        );
                      },
                    ),
                  ListTile(
                    leading: const Icon(
                      Icons.document_scanner_outlined,
                      color: AppColors.accentViolet,
                    ),
                    title: const Text('Extract Text (OCR)'),
                    subtitle: const Text(
                      'Recognize text using Google ML Kit on-device',
                    ),
                    onTap: () => _runOcr(context),
                  ),
                ],
                ListTile(
                  leading: const Icon(
                    Icons.folder_open_rounded,
                    color: AppColors.primary,
                  ),
                  title: const Text('Organize in Folder'),
                  subtitle: Text(
                    document.folder != null && document.folder!.isNotEmpty
                        ? 'Folder: ${document.folder}'
                        : 'Not assigned to a folder',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onTap: () => _showFolderDialog(context),
                ),
                ListTile(
                  leading: Icon(
                    docProvider.isFavorite(document.id)
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    color: docProvider.isFavorite(document.id)
                        ? AppColors.warning
                        : AppColors.primary,
                  ),
                  title: Text(
                    docProvider.isFavorite(document.id)
                        ? 'Remove from Favorites'
                        : 'Add to Favorites',
                  ),
                  onTap: () async {
                    await docProvider.toggleFavorite(document.id);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.edit_outlined,
                    color: AppColors.primary,
                  ),
                  title: const Text('Rename Document'),
                  onTap: () => _showRenameDialog(context),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.share_outlined,
                    color: AppColors.primary,
                  ),
                  title: const Text('Share & Export'),
                  subtitle: const Text(
                    'Share original or convert to PDF, DOCX, images & more',
                    style: TextStyle(fontSize: 11),
                  ),
                  onTap: () {
                    final rootCtx = context;
                    Navigator.of(context).pop();
                    SmartShareExportSheet.show(
                      rootCtx,
                      file: document.storagePath != null
                          ? File(document.storagePath!)
                          : null,
                      document: document,
                      title: document.title,
                    );
                  },
                ),
                if (document.isPdf)
                  ListTile(
                    leading: const Icon(
                      Icons.draw_outlined,
                      color: AppColors.primary,
                    ),
                    title: const Text('Request Signature'),
                    subtitle: const Text(
                      'Send to one or more recipients for electronic signing',
                      style: TextStyle(fontSize: 11),
                    ),
                    onTap: () {
                      final nav = Navigator.of(context);
                      nav.pop();
                      final localFile =
                          document.storagePath != null &&
                              File(document.storagePath!).existsSync()
                          ? File(document.storagePath!)
                          : null;
                      nav.push(
                        MaterialPageRoute(
                          builder: (_) => RequestSignaturesScreen(
                            initialFile: localFile,
                            initialFileName: document.fileName,
                            initialDocumentId: document.isCloudAvailable
                                ? document.id
                                : null,
                          ),
                        ),
                      );
                    },
                  ),
                ListTile(
                  leading: Icon(
                    Icons.info_outline_rounded,
                    color: AppColors.textSecondaryColor(context),
                  ),
                  title: const Text('Document Details'),
                  subtitle: Text(
                    'Created: ${DateFormatter.formatShortDate(document.createdAt)} • Modified: ${DateFormatter.formatShortDate(document.updatedAt)}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    _showDetailsDialog(context);
                  },
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
