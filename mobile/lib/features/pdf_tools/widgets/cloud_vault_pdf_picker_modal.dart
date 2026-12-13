import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_formatter.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';

/// Picker modal for choosing a PDF already stored in the user's Cloud Storage / Cloud Vault.
class CloudVaultPdfPickerModal extends StatefulWidget {
  const CloudVaultPdfPickerModal({super.key});

  static Future<DocumentModel?> show(BuildContext context) {
    return showModalBottomSheet<DocumentModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const CloudVaultPdfPickerModal(),
    );
  }

  @override
  State<CloudVaultPdfPickerModal> createState() =>
      _CloudVaultPdfPickerModalState();
}

class _CloudVaultPdfPickerModalState extends State<CloudVaultPdfPickerModal> {
  String _query = '';
  bool _isRefreshing = false;

  Future<void> _refresh() async {
    setState(() => _isRefreshing = true);
    try {
      await context.read<DocumentProvider>().loadDocuments();
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();
    final cloudPdfs = docProvider.documents.where((doc) {
      if (!doc.isPdf || !doc.isCloudAvailable) return false;
      if (_query.trim().isEmpty) return true;
      final q = _query.trim().toLowerCase();
      return doc.title.toLowerCase().contains(q) ||
          doc.fileName.toLowerCase().contains(q);
    }).toList();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.78,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderColor(context),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.cloud_done_outlined,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Select PDF from Cloud Vault',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: _isRefreshing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                    tooltip: 'Sync Cloud Documents',
                    onPressed: _isRefreshing ? null : _refresh,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: TextField(
                decoration: InputDecoration(
                  hintText: 'Search cloud PDFs...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: cloudPdfs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          docProvider.hasCloudAccess
                              ? 'No cloud PDFs found. Upload a PDF to your Cloud Vault or tap refresh.'
                              : 'No synced cloud PDFs available on this account.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: cloudPdfs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (ctx, idx) {
                        final doc = cloudPdfs[idx];
                        return ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: AppColors.borderColor(context),
                            ),
                          ),
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFFEEF2FF),
                            child: Icon(
                              Icons.picture_as_pdf,
                              color: AppColors.primary,
                            ),
                          ),
                          title: Text(
                            doc.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${doc.fileName} • ${DateFormatter.formatShortDate(doc.updatedAt)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context).pop(doc),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
