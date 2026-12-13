import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/file_type_registry.dart';
import '../../core/navigation/universal_document_opener.dart';
import '../../core/theme/jm_editor_theme.dart';
import '../../core/utils/file_utils.dart';
import '../../features/documents/models/document_model.dart';
import '../../features/documents/providers/document_provider.dart';
import '../../features/documents/widgets/cloud_migration_sheet.dart';
import '../../features/pdf_tools/screens/compress_pdf_screen.dart';

/// Standardized Universal Operation Success Screen for all 72 JM Doxs PDF & Document Tools.
///
/// Follows the official JM Doxs visual identity:
/// - Deep Black: #020B07
/// - Forest Green: #003B20
/// - Emerald Green: #00A844
/// - Neon Green: #39FF14
/// - Soft White: #F7FAF8
/// - Pure White: #FFFFFF
///
/// Matches the Protect PDF completion design reference with:
/// 1. Success indicator: Green check icon, operation title, completion note.
/// 2. Generated file card: File type badge, real filename, real size, page count/image count.
/// 3. Compression / Security telemetry when available (savings %, AES-256 badge).
/// 4. Local Vault confirmation: Verified local-first isolation badge.
/// 5. Multi-document carousel / list when multiple files are generated (e.g. Split PDF).
/// 6. Primary Action: Prominent "OPEN IN JM DOXS" routing through [UniversalDocumentOpener].
/// 7. Secondary Actions: "Share", "Another App", "Save Copy", "Rename", "Cloud Backup".
/// 8. Navigation: "Return to Tools" / "Perform Another Operation".
class UniversalOperationSuccessScreen extends StatelessWidget {
  /// The primary output document registered in local vault
  final DocumentModel document;

  /// Optional list of multiple documents (e.g. for Split PDF or Batch tools)
  final List<DocumentModel>? additionalDocuments;

  /// Human-readable title of the operation (e.g. "Protect PDF", "Compress PDF", "Merge PDF")
  final String operationName;

  /// Optional custom completion heading (defaults to "[operationName] Complete!")
  final String? successTitle;

  /// Optional descriptive subtitle explaining what was done
  final String? successDescription;

  /// Original input file name before processing
  final String? originalFileName;

  /// Original file size in bytes (for compression or optimization comparison)
  final int? originalFileSizeBytes;

  /// Page count of output PDF, or 0 if not applicable
  final int pageCount;

  /// Image count when outputting images (e.g. PDF to PNG/JPG)
  final int? imageCount;

  /// Security note (e.g. "256-bit AES encryption applied • Password protected")
  final String? securityNote;

  /// Custom telemetry details map (e.g. DPI, compression ratio, words converted)
  final Map<String, String>? customMetrics;

  /// Whether presented as a standalone full screen or bottom sheet modal
  final bool isFullScreen;

  /// Optional callback invoked when user returns to tools
  final VoidCallback? onReturnToTools;

  const UniversalOperationSuccessScreen({
    super.key,
    required this.document,
    this.additionalDocuments,
    required this.operationName,
    this.successTitle,
    this.successDescription,
    this.originalFileName,
    this.originalFileSizeBytes,
    this.pageCount = 0,
    this.imageCount,
    this.securityNote,
    this.customMetrics,
    this.isFullScreen = false,
    this.onReturnToTools,
  });

  /// Displays this universal success screen as a modal bottom sheet matching the Protect PDF reference.
  static Future<void> show(
    BuildContext context, {
    required DocumentModel document,
    List<DocumentModel>? additionalDocuments,
    required String operationName,
    String? successTitle,
    String? successDescription,
    String? originalFileName,
    int? originalFileSizeBytes,
    int pageCount = 0,
    int? imageCount,
    String? securityNote,
    Map<String, String>? customMetrics,
    VoidCallback? onReturnToTools,
  }) {
    return showModalBottomSheet(
      context: context,
      isDismissible: true,
      enableDrag: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => UniversalOperationSuccessScreen(
        document: document,
        additionalDocuments: additionalDocuments,
        operationName: operationName,
        successTitle: successTitle,
        successDescription: successDescription,
        originalFileName: originalFileName,
        originalFileSizeBytes: originalFileSizeBytes,
        pageCount: pageCount,
        imageCount: imageCount,
        securityNote: securityNote,
        customMetrics: customMetrics,
        isFullScreen: false,
        onReturnToTools: onReturnToTools,
      ),
    );
  }

  /// Pushes this universal success screen as a full-screen route.
  static Future<void> push(
    BuildContext context, {
    required DocumentModel document,
    List<DocumentModel>? additionalDocuments,
    required String operationName,
    String? successTitle,
    String? successDescription,
    String? originalFileName,
    int? originalFileSizeBytes,
    int pageCount = 0,
    int? imageCount,
    String? securityNote,
    Map<String, String>? customMetrics,
    VoidCallback? onReturnToTools,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UniversalOperationSuccessScreen(
          document: document,
          additionalDocuments: additionalDocuments,
          operationName: operationName,
          successTitle: successTitle,
          successDescription: successDescription,
          originalFileName: originalFileName,
          originalFileSizeBytes: originalFileSizeBytes,
          pageCount: pageCount,
          imageCount: imageCount,
          securityNote: securityNote,
          customMetrics: customMetrics,
          isFullScreen: true,
          onReturnToTools: onReturnToTools,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filePath = document.storagePath ?? '';
    final file = File(filePath);
    final exists = file.existsSync();
    final isPdf = FileTypeRegistry.isPdf(filePath);
    final isWord = FileTypeRegistry.isWord(filePath);
    final isImage = FileTypeRegistry.isImage(filePath);
    final typeInfo = FileTypeRegistry.lookup(filePath);
    final originalName = originalFileName ?? document.title;
    final allDocs = [document, ...?additionalDocuments];
    final isMultiDoc = allDocs.length > 1;

    // Compression savings
    final hasSavings =
        originalFileSizeBytes != null &&
        originalFileSizeBytes! > document.fileSizeBytes;
    final savedBytes = hasSavings
        ? (originalFileSizeBytes! - document.fileSizeBytes)
        : 0;
    final savingsPercent = hasSavings
        ? ((savedBytes / originalFileSizeBytes!) * 100).round()
        : 0;

    final content = SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Center Drag Handle (when in sheet mode)
            if (!isFullScreen)
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: JmEditorTheme.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

            // A. Success Indicator: Green check circle, operation title, completion note
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: JmEditorTheme.emerald.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: JmEditorTheme.emerald,
                  size: 38,
                ),
              ),
            ),
            const SizedBox(height: 12),

            Text(
              successTitle ?? '$operationName Complete!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: isDark
                    ? AppColors.darkTextPrimary
                    : JmEditorTheme.forestGreen,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              successDescription ?? 'Document generated & verified in your private JM Doxs Vault.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: isDark
                    ? AppColors.darkTextSecondary
                    : JmEditorTheme.textMuted,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 16),

            // B. Generated File Information Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkSurfaceMuted
                    : JmEditorTheme.surfaceMuted,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.borderColor(context)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      // File Thumbnail or Icon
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
                                typeInfo?.icon ??
                                    Icons.insert_drive_file_rounded,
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
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textColor(context),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _buildSubtitleSummary(typeInfo),
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(
                    height: 20,
                    thickness: 1,
                    color: JmEditorTheme.border,
                  ),

                  // Metadata breakdown table
                  _buildMetaRow('Operation', operationName),
                  if (originalFileName != null &&
                      originalFileName != document.fileName)
                    _buildMetaRow('Original File', originalName),
                  _buildMetaRow('Output File', document.fileName),
                  _buildMetaRow(
                    'MIME Type',
                    typeInfo?.mimeType ?? document.mimeType,
                  ),
                  if (pageCount > 0)
                    _buildMetaRow(
                      'Pages',
                      '$pageCount page${pageCount > 1 ? "s" : ""}',
                    ),
                  if (imageCount != null && imageCount! > 0)
                    _buildMetaRow(
                      'Images',
                      '$imageCount image${imageCount! > 1 ? "s" : ""}',
                    ),
                  if (customMetrics != null)
                    for (final entry in customMetrics!.entries)
                      _buildMetaRow(entry.key, entry.value),
                  _buildMetaRow(
                    'Status',
                    'Success • Verified Integrity',
                    isStatus: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Optional: Compression Metrics Card
            if (hasSavings) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: JmEditorTheme.emerald.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: JmEditorTheme.emerald.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.speed_rounded,
                      color: JmEditorTheme.emerald,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Optimized by $savingsPercent% (${FileUtils.formatBytes(savedBytes)} saved)',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: JmEditorTheme.emerald,
                            ),
                          ),
                          Text(
                            'From ${FileUtils.formatBytes(originalFileSizeBytes!)} down to ${FileUtils.formatBytes(document.fileSizeBytes)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: JmEditorTheme.emerald.withValues(
                                alpha: 0.8,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Optional: Security / Encryption Badge
            if (securityNote != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF003B20).withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFF003B20).withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.shield_rounded,
                      size: 16,
                      color: Color(0xFF003B20),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        securityNote!,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF003B20),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Multi-Document Batch List (when multiple files were generated)
            if (isMultiDoc) ...[
              Text(
                'All Generated Files (${allDocs.length})',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: JmEditorTheme.forestGreen,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 180),
                decoration: BoxDecoration(
                  color: JmEditorTheme.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: JmEditorTheme.border),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: allDocs.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, idx) {
                    final d = allDocs[idx];
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 0,
                      ),
                      leading: Icon(
                        FileTypeRegistry.lookup(d.fileName)?.icon ??
                            Icons.insert_drive_file,
                        size: 20,
                        color: JmEditorTheme.forestGreen,
                      ),
                      title: Text(
                        d.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        FileUtils.formatBytes(d.fileSizeBytes),
                        style: const TextStyle(
                          fontSize: 10,
                          color: JmEditorTheme.textMuted,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(
                          Icons.open_in_new_rounded,
                          size: 16,
                          color: JmEditorTheme.forestGreen,
                        ),
                        tooltip: 'Open in JM Doxs',
                        onPressed: () {
                          if (!isFullScreen) Navigator.of(context).pop();
                          UniversalDocumentOpener.openDocument(context, d);
                        },
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],

            // C. Local Vault Storage Confirmation
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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
                    Icons.lock_outline_rounded,
                    size: 16,
                    color: JmEditorTheme.emerald,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Saved to JM Doxs Local Vault (App-Private Isolation)',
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

            // D. PRIMARY ACTION: OPEN IN JM DOXS
            ElevatedButton.icon(
              onPressed: () {
                if (!isFullScreen) Navigator.of(context).pop();
                UniversalDocumentOpener.openInJmDoxs(
                  context,
                  file: file,
                  title: document.title,
                  document: document,
                );
              },
              icon: Icon(
                isPdf
                    ? Icons.draw_rounded
                    : (isWord
                          ? Icons.edit_note_rounded
                          : Icons.visibility_rounded),
                size: 20,
                color: Colors.white,
              ),
              label: Text(
                isPdf
                    ? 'OPEN IN JM DOXS'
                    : (isWord ? 'OPEN IN WORD EDITOR' : 'OPEN IN JM DOXS'),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14.5,
                  letterSpacing: 0.3,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: JmEditorTheme.forestGreen,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
            ),
            const SizedBox(height: 10),

            // E. SECONDARY ACTIONS ROW: Share & Open with Another App
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      if (isMultiDoc) {
                        final validFiles = allDocs
                            .where(
                              (d) =>
                                  d.storagePath != null &&
                                  File(d.storagePath!).existsSync(),
                            )
                            .map((d) => XFile(d.storagePath!))
                            .toList();
                        if (validFiles.isNotEmpty) {
                          SharePlus.instance.share(
                            ShareParams(
                              files: validFiles,
                              text:
                                  '$operationName Results (${validFiles.length} files)',
                            ),
                          );
                        }
                      } else if (exists) {
                        SharePlus.instance.share(
                          ShareParams(
                            files: [XFile(file.path)],
                            text: document.title,
                          ),
                        );
                      }
                    },
                    icon: const Icon(
                      Icons.share_outlined,
                      size: 16,
                      color: JmEditorTheme.forestGreen,
                    ),
                    label: Text(
                      isMultiDoc ? 'Share All' : 'Share',
                      style: const TextStyle(
                        color: JmEditorTheme.forestGreen,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(
                        color: JmEditorTheme.forestGreen,
                        width: 1.2,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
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
                      size: 16,
                      color: JmEditorTheme.forestGreen,
                    ),
                    label: const Text(
                      'Another App',
                      style: TextStyle(
                        color: JmEditorTheme.forestGreen,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(
                        color: JmEditorTheme.forestGreen,
                        width: 1.2,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // ADDITIONAL OPTIONS: Save Copy & Rename
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _handleSaveCopy(context, file),
                    icon: const Icon(
                      Icons.download_rounded,
                      size: 16,
                      color: JmEditorTheme.forestGreen,
                    ),
                    label: const Text(
                      'Save Copy',
                      style: TextStyle(
                        color: JmEditorTheme.forestGreen,
                        fontSize: 12,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: JmEditorTheme.border),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _handleRename(context),
                    icon: const Icon(
                      Icons.drive_file_rename_outline,
                      size: 16,
                      color: JmEditorTheme.forestGreen,
                    ),
                    label: const Text(
                      'Rename',
                      style: TextStyle(
                        color: JmEditorTheme.forestGreen,
                        fontSize: 12,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: JmEditorTheme.border),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ],
            ),

            // Optional: Compress Again action (if PDF > 150 KB and not just compressed)
            if (isPdf &&
                document.fileSizeBytes > 150 * 1024 &&
                operationName != 'Compress PDF') ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () {
                  if (!isFullScreen) Navigator.of(context).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CompressPdfScreen(initialFile: file),
                    ),
                  );
                },
                icon: const Icon(
                  Icons.compress_rounded,
                  size: 16,
                  color: JmEditorTheme.emerald,
                ),
                label: const Text(
                  'Compress to Reduce Size',
                  style: TextStyle(
                    color: JmEditorTheme.emerald,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: JmEditorTheme.emerald.withValues(alpha: 0.4),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),

            // Move / Back Up to Cloud Vault
            OutlinedButton.icon(
              onPressed: () {
                if (!isFullScreen) Navigator.of(context).pop();
                CloudMigrationSheet.show(context, documents: allDocs);
              },
              icon: Icon(
                Icons.cloud_upload_outlined,
                size: 16,
                color: AppColors.primaryColor(context),
              ),
              label: Text(
                'Move / Back Up to Cloud Vault',
                style: TextStyle(
                  color: AppColors.primaryColor(context),
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: AppColors.borderColor(context)),
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 8),

            // F. Navigation: Return to Tools / Perform Another Operation
            TextButton(
              onPressed: () {
                if (onReturnToTools != null) {
                  onReturnToTools!();
                } else if (!isFullScreen) {
                  Navigator.of(context).pop(); // dismiss sheet
                  Navigator.of(context)
                      .pop(); // exit tool screen to tool selection
                } else {
                  Navigator.of(context).pop();
                }
              },
              child: Text(
                'Return to Tools',
                style: TextStyle(
                  color: AppColors.textSecondaryColor(context),
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (isFullScreen) {
      return Scaffold(
        backgroundColor: AppColors.backgroundColor(context),
        appBar: AppBar(
          backgroundColor: isDark
              ? AppColors.darkSurface
              : JmEditorTheme.forestGreen,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Text(
            '$operationName Result',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 17,
            ),
          ),
        ),
        body: content,
      );
    }

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: content,
    );
  }

  String _buildSubtitleSummary(FileTypeInfo? typeInfo) {
    final formattedSize = FileUtils.formatBytes(document.fileSizeBytes);
    if (pageCount > 0) {
      return '$formattedSize • $pageCount page${pageCount > 1 ? "s" : ""}';
    } else if (imageCount != null && imageCount! > 0) {
      return '$formattedSize • $imageCount image${imageCount! > 1 ? "s" : ""}';
    } else {
      return '$formattedSize • ${typeInfo?.displayName ?? "Document"}';
    }
  }

  Widget _buildMetaRow(String label, String value, {bool isStatus = false}) {
    return Builder(
      builder: (context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 95,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondaryColor(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: isStatus
                  ? Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: AppColors.primaryColor(context),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            value,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryColor(context),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Text(
                      value,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textColor(context),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleSaveCopy(BuildContext context, File file) async {
    try {
      Directory? targetDir;
      if (Platform.isAndroid) {
        targetDir = Directory('/storage/emulated/0/Download');
        if (!targetDir.existsSync()) {
          targetDir = await getExternalStorageDirectory();
        }
      } else {
        targetDir = await getApplicationDocumentsDirectory();
      }

      if (targetDir != null && targetDir.existsSync()) {
        final targetPath = '${targetDir.path}/${document.fileName}';
        await file.copy(targetPath);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Copy saved to: $targetPath'),
              backgroundColor: JmEditorTheme.emerald,
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save copy: $e'),
            backgroundColor: AppColors.error,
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
        title: const Text('Rename Document'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'New Document Title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (newName != null &&
        newName.isNotEmpty &&
        newName != document.title &&
        context.mounted) {
      final updated = document.copyWith(title: newName);
      await context.read<DocumentProvider>().updateDocument(updated);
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
