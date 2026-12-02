import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../../core/utils/file_utils.dart';
import '../models/document_model.dart';
import '../providers/document_provider.dart';
import '../../subscription/screens/cloud_storage_upgrade_screen.dart';

/// Modal bottom sheet implementing the safe 8-step Cloud Migration workflow.
///
/// Guarantees:
/// 1. Uploads securely to private cloud vault.
/// 2. Verifies size, checksum integrity and storage key.
/// 3. Strictly keeps the local original copy on device.
/// 4. Only offers a separate "Delete Local Copy" action after verified cloud backup
///    with explicit user confirmation.
class CloudMigrationSheet extends StatefulWidget {
  final List<DocumentModel> documentsToUpload;

  const CloudMigrationSheet({super.key, required this.documentsToUpload});

  static Future<void> show(
    BuildContext context, {
    required List<DocumentModel> documents,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CloudMigrationSheet(documentsToUpload: documents),
    );
  }

  @override
  State<CloudMigrationSheet> createState() => _CloudMigrationSheetState();
}

class _CloudMigrationSheetState extends State<CloudMigrationSheet> {
  bool _isUploading = false;
  int _completedCount = 0;
  double _uploadProgress = 0.0;
  String? _statusMessage;
  String? _errorMessage;
  bool _uploadFinished = false;
  final List<DocumentModel> _verifiedDocs = [];

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();
    final hasCloudAccess = docProvider.hasCloudAccess;
    final totalBytes = widget.documentsToUpload.fold<int>(
      0,
      (sum, d) => sum + d.fileSizeBytes,
    );

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag Handle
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
              const SizedBox(height: 16),

              // Title & Icon
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: JmEditorTheme.forestGreen.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.cloud_upload_rounded,
                    color: JmEditorTheme.forestGreen,
                    size: 32,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _uploadFinished
                    ? 'Cloud Migration Complete'
                    : 'Move to JM Doxs Cloud Vault',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: JmEditorTheme.forestGreen,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _uploadFinished
                    ? '${_verifiedDocs.length} document(s) securely backed up & verified.'
                    : 'Upload ${widget.documentsToUpload.length} document(s) (${FileUtils.formatBytes(totalBytes)}) to your private cloud storage.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  color: JmEditorTheme.textMuted,
                ),
              ),
              const SizedBox(height: 16),

              // Subscription Check
              if (!hasCloudAccess && !_uploadFinished) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber.shade300),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.workspace_premium_rounded,
                            color: Colors.amber.shade900,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Cloud Vault Subscription Required',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Cloud migration requires an active Pro subscription with 5 GB Cloud Vault. Upgrade to sync your documents.',
                        style: TextStyle(fontSize: 12, color: Colors.black87),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const CloudStorageUpgradeScreen(),
                            ),
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: JmEditorTheme.forestGreen,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: const Text('Upgrade to Pro Cloud Vault'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Preservation Guarantee Banner
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: JmEditorTheme.emerald.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: JmEditorTheme.emerald.withValues(alpha: 0.25),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      color: JmEditorTheme.emerald,
                      size: 20,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Local files are strictly preserved. Converted files will not be deleted from your device.',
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

              // Selected Files List
              Container(
                constraints: const BoxConstraints(maxHeight: 160),
                decoration: BoxDecoration(
                  color: JmEditorTheme.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: JmEditorTheme.border),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  itemCount: widget.documentsToUpload.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 8, color: JmEditorTheme.border),
                  itemBuilder: (ctx, i) {
                    final doc = widget.documentsToUpload[i];
                    return Row(
                      children: [
                        Icon(
                          doc.isPdf
                              ? Icons.picture_as_pdf_rounded
                              : Icons.insert_drive_file_rounded,
                          size: 18,
                          color: JmEditorTheme.forestGreen,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            doc.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          FileUtils.formatBytes(doc.fileSizeBytes),
                          style: const TextStyle(
                            fontSize: 11,
                            color: JmEditorTheme.textMuted,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),

              // Progress Indicator
              if (_isUploading) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: _uploadProgress,
                    minHeight: 8,
                    backgroundColor: Colors.grey.shade200,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      JmEditorTheme.emerald,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _statusMessage ??
                      (_completedCount > 0
                          ? 'Uploaded $_completedCount of ${widget.documentsToUpload.length} files...'
                          : 'Uploading and verifying integrity...'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    color: JmEditorTheme.textMuted,
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Error Banner
              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.errorSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.error,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Finished Actions vs Start Actions
              if (_uploadFinished) ...[
                // Upload Finished Actions:
                // 1. Keep Local & Cloud Copies (Default recommended)
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                  label: const Text(
                    'Keep Both Copies (Recommended)',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: Colors.white,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: JmEditorTheme.forestGreen,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // 2. Explicit Optional Action: Delete Local Copy to free space
                OutlinedButton.icon(
                  onPressed: () => _confirmDeleteLocalCopies(context),
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 16,
                    color: AppColors.error,
                  ),
                  label: const Text(
                    'Free Device Space (Delete Local Copy Only)',
                    style: TextStyle(
                      color: AppColors.error,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.error),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ] else ...[
                // Start Migration Button
                ElevatedButton.icon(
                  onPressed: (!hasCloudAccess || _isUploading)
                      ? null
                      : _startMigration,
                  icon: const Icon(
                    Icons.cloud_upload_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                  label: Text(
                    _isUploading ? 'Uploading...' : 'Confirm & Move to Cloud',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Colors.white,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: JmEditorTheme.forestGreen,
                    disabledBackgroundColor: Colors.grey.shade300,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _isUploading
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(color: JmEditorTheme.textMuted),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _startMigration() async {
    setState(() {
      _isUploading = true;
      _errorMessage = null;
      _statusMessage = 'Initiating cloud transfer...';
    });

    final docProvider = context.read<DocumentProvider>();

    try {
      final results = await docProvider.uploadDocumentsBatch(
        widget.documentsToUpload,
        onProgress: (completed, total, percent) {
          if (mounted) {
            setState(() {
              _completedCount = completed;
              _uploadProgress = percent;
              _statusMessage = 'Uploaded $completed of $total documents...';
            });
          }
        },
      );

      if (mounted) {
        setState(() {
          _isUploading = false;
          _uploadFinished = true;
          _verifiedDocs.addAll(results);
          _statusMessage =
              'All documents successfully backed up to Cloud Vault!';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  Future<void> _confirmDeleteLocalCopies(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Local Copies?'),
        content: const Text(
          'Your documents will remain permanently saved in your JM Doxs Cloud Vault, but will be removed from this phone to free device storage. You can redownload them anytime.\n\nAre you sure?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Local Copies'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete from Device'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      final docProvider = context.read<DocumentProvider>();
      for (final doc in widget.documentsToUpload) {
        await docProvider.deleteLocalCopy(doc.id);
      }
      if (context.mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Local copies deleted. Documents remain safely in Cloud Vault.',
            ),
            backgroundColor: JmEditorTheme.forestGreen,
          ),
        );
      }
    }
  }
}
