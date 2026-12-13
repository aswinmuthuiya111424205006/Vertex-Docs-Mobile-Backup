import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../core/utils/file_utils.dart';

enum EditorMoreAction {
  rename,
  saveCopy,
  exportPdf,
  exportDocx,
  share,
  print,
  documentInfo,
  pageSetup,
}

class EditorMoreOptionsSheet extends StatelessWidget {
  final String title;
  final int fileSizeBytes;
  final int pageCount;
  final int wordCount;
  final int charCount;
  final DateTime lastModified;
  final bool isPdfMode;
  final ValueChanged<EditorMoreAction> onAction;
  final VoidCallback? onCloudSync;
  final String? cloudSyncLabel;

  const EditorMoreOptionsSheet({
    super.key,
    required this.title,
    required this.fileSizeBytes,
    required this.pageCount,
    required this.wordCount,
    required this.charCount,
    required this.lastModified,
    this.isPdfMode = false,
    required this.onAction,
    this.onCloudSync,
    this.cloudSyncLabel,
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required int fileSizeBytes,
    required int pageCount,
    required int wordCount,
    required int charCount,
    required DateTime lastModified,
    bool isPdfMode = false,
    required ValueChanged<EditorMoreAction> onAction,
    VoidCallback? onCloudSync,
    String? cloudSyncLabel,
  }) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => EditorMoreOptionsSheet(
        title: title,
        fileSizeBytes: fileSizeBytes,
        pageCount: pageCount,
        wordCount: wordCount,
        charCount: charCount,
        lastModified: lastModified,
        isPdfMode: isPdfMode,
        onAction: onAction,
        onCloudSync: onCloudSync,
        cloudSyncLabel: cloudSyncLabel,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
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
              // Document title header
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: JmEditorTheme.forestGreen.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isPdfMode
                          ? Icons.picture_as_pdf_rounded
                          : Icons.description_rounded,
                      color: JmEditorTheme.forestGreen,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          '$pageCount Page(s) • ${FileUtils.formatBytes(fileSizeBytes)} • $wordCount words',
                          style: const TextStyle(
                            fontSize: 11,
                            color: JmEditorTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1, color: JmEditorTheme.border),
              const SizedBox(height: 8),

              // Actions
              _buildTile(
                context,
                icon: Icons.edit_note_rounded,
                title: 'Rename Document',
                subtitle: 'Change document title',
                action: EditorMoreAction.rename,
              ),
              _buildTile(
                context,
                icon: Icons.copy_rounded,
                title: 'Save a Copy',
                subtitle: 'Create a duplicate version in your local vault',
                action: EditorMoreAction.saveCopy,
              ),
              if (onCloudSync != null)
                InkWell(
                  onTap: () {
                    Navigator.of(context).pop();
                    onCloudSync!();
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.cloud_sync_rounded,
                          size: 20,
                          color: JmEditorTheme.forestGreen,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Cloud Sync',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textColor(context),
                                ),
                              ),
                              Text(
                                cloudSyncLabel != null &&
                                        cloudSyncLabel!.isNotEmpty
                                    ? 'Status: $cloudSyncLabel'
                                    : 'Sync document with Vertex Cloud Vault',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondaryColor(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: JmEditorTheme.borderStrong,
                        ),
                      ],
                    ),
                  ),
                ),
              _buildTile(
                context,
                icon: Icons.picture_as_pdf_rounded,
                title: 'Export as PDF',
                subtitle: 'Generate high-resolution vector PDF',
                action: EditorMoreAction.exportPdf,
              ),
              if (!isPdfMode)
                _buildTile(
                  context,
                  icon: Icons.article_rounded,
                  title: 'Export as Word (.docx)',
                  subtitle: 'Save Microsoft Word compatible document',
                  action: EditorMoreAction.exportDocx,
                ),
              _buildTile(
                context,
                icon: Icons.share_rounded,
                title: 'Share Document',
                subtitle: 'Send file to other apps or contacts',
                action: EditorMoreAction.share,
              ),
              _buildTile(
                context,
                icon: Icons.print_rounded,
                title: 'Print Document',
                subtitle: 'Send directly to physical or virtual printer',
                action: EditorMoreAction.print,
              ),
              _buildTile(
                context,
                icon: Icons.info_outline_rounded,
                title: 'Document Information',
                subtitle: 'View size, words, characters and dates',
                action: EditorMoreAction.documentInfo,
              ),
              if (!isPdfMode)
                _buildTile(
                  context,
                  icon: Icons.tune_rounded,
                  title: 'Page Setup & Margins',
                  subtitle: 'Adjust margins, layout and page orientation',
                  action: EditorMoreAction.pageSetup,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required EditorMoreAction action,
  }) {
    return InkWell(
      onTap: () {
        Navigator.of(context).pop();
        onAction(action);
      },
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 20, color: JmEditorTheme.forestGreen),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: JmEditorTheme.borderStrong,
            ),
          ],
        ),
      ),
    );
  }
}
