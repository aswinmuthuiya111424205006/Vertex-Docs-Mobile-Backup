import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/print_utils.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../pdf_tools/screens/edit_pdf_screen.dart';

class PdfPreviewScreen extends StatefulWidget {
  final DocumentModel document;

  const PdfPreviewScreen({super.key, required this.document});

  @override
  State<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<PdfPreviewScreen> {
  bool _fileExists = false;
  bool _isDownloading = false;
  String? _localPath;

  @override
  void initState() {
    super.initState();
    _checkFile();
  }

  void _checkFile() {
    final path = _localPath ?? widget.document.storagePath;
    if (path != null) {
      final file = File(path);
      setState(() {
        _fileExists = file.existsSync();
        if (_fileExists) {
          _localPath = path;
        }
      });
    }
  }

  Future<void> _openInExternalViewer() async {
    final path = _localPath ?? widget.document.storagePath;
    if (path != null && File(path).existsSync()) {
      OpenFilex.open(path);
      return;
    }

    if (widget.document.isCloudAvailable) {
      final docProvider = context.read<DocumentProvider>();
      if (!docProvider.hasCloudAccess) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cloud Vault is available with a subscription. Upgrade your plan to access cloud storage.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      setState(() {
        _isDownloading = true;
      });

      try {
        await docProvider.downloadDocumentToLocal(widget.document);

        if (!mounted) return;

        final updatedDoc = docProvider.documents.firstWhere(
          (d) => d.id == widget.document.id,
          orElse: () => widget.document,
        );

        if (updatedDoc.storagePath != null &&
            File(updatedDoc.storagePath!).existsSync()) {
          setState(() {
            _fileExists = true;
            _localPath = updatedDoc.storagePath;
            _isDownloading = false;
          });

          OpenFilex.open(updatedDoc.storagePath!);
        } else {
          setState(() {
            _isDownloading = false;
          });
        }
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isDownloading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to download PDF: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'File not stored locally on device and not present in cloud.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _shareDocument() {
    final path = _localPath ?? widget.document.storagePath;
    if (path != null && File(path).existsSync()) {
      SharePlus.instance.share(
        ShareParams(files: [XFile(path)], text: widget.document.title),
      );
    } else {
      SharePlus.instance.share(
        ShareParams(
          text:
              '${widget.document.title}\n\nDocument stored securely in Vertex Docs Mobile.',
        ),
      );
    }
  }

  Future<void> _printDocument() async {
    final path = _localPath ?? widget.document.storagePath;
    if (path != null && File(path).existsSync()) {
      await PrintUtils.printFile(
        File(path),
        documentName: widget.document.title,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please download the document first to print.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _showDocumentDetails(BuildContext context) {
    final doc = widget.document;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.pdfRedLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.picture_as_pdf_rounded,
                    color: AppColors.pdfRed,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    doc.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildInfoRow('File Name', doc.fileName),
            const SizedBox(height: 8),
            _buildInfoRow('File Size', doc.formattedSize),
            const SizedBox(height: 8),
            _buildInfoRow('MIME Type', doc.mimeType),
            const SizedBox(height: 8),
            _buildInfoRow(
              'Created',
              DateFormatter.formatFullDateTime(doc.createdAt),
            ),
            const SizedBox(height: 8),
            _buildInfoRow(
              'Last Modified',
              DateFormatter.formatFullDateTime(doc.updatedAt),
            ),
            const SizedBox(height: 8),
            _buildInfoRow('Storage Path', doc.storagePath ?? 'Sandbox Memory'),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
              ),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.document;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: Text(doc.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_fileExists && widget.document.storagePath != null)
            IconButton(
              tooltip: 'Edit in JM Doxs PDF Editor',
              icon: const Icon(Icons.draw_rounded, color: Color(0xFF00A844)),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => EditPdfScreen(
                      initialFile: File(widget.document.storagePath!),
                      initialFileName: widget.document.fileName,
                    ),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: 'Print PDF',
            icon: const Icon(Icons.print_outlined),
            onPressed: _printDocument,
          ),
          IconButton(
            tooltip: 'Share Document',
            icon: const Icon(Icons.share_outlined),
            onPressed: _shareDocument,
          ),
          IconButton(
            tooltip: 'Document Details',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () => _showDocumentDetails(context),
          ),
          IconButton(
            tooltip: 'Open in PDF Reader',
            icon: const Icon(Icons.open_in_new_rounded),
            onPressed: _openInExternalViewer,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // PDF File Banner Card
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.border),
                boxShadow: AppColors.subtleShadow,
              ),
              child: Column(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: AppColors.pdfRedLight,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Icon(
                      Icons.picture_as_pdf_rounded,
                      color: AppColors.pdfRed,
                      size: 40,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    doc.title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.text,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    doc.fileName,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildChip(Icons.data_usage_rounded, doc.formattedSize),
                      _buildChip(Icons.security_rounded, 'AES-256 Vault'),
                      _buildChip(
                        Icons.calendar_today_rounded,
                        DateFormatter.formatShortDate(doc.updatedAt),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // In-App Content Preview / Summary
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.border),
                boxShadow: AppColors.subtleShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.menu_book_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Document Information & Content',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (doc.description != null &&
                      doc.description!.isNotEmpty) ...[
                    Text(
                      doc.description!,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    const Divider(height: 24),
                  ],
                  Text(
                    doc.content ?? 'PDF binary content verified in Local Vault. Tap "Open in PDF Reader" to view complete pages, inspect vector diagrams, and perform text search.',
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.text,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // AI Assistant Quick Action
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).pushNamed('/ai_chat');
              },
              icon: const Icon(
                Icons.auto_awesome,
                size: 18,
                color: AppColors.primary,
              ),
              label: const Text('Ask Vertex AI about this PDF'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
            ),
            const SizedBox(height: 12),

            // Primary Launch Button
            ElevatedButton.icon(
              onPressed: _isDownloading ? null : _openInExternalViewer,
              icon: _isDownloading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.picture_as_pdf_rounded, size: 20),
              label: Text(
                _isDownloading
                    ? 'Downloading from Cloud Vault...'
                    : _fileExists
                    ? 'Open in System PDF Viewer'
                    : 'Download & Read PDF',
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 4),
          Text(
            text,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
