import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_formatter.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';

class LocalVaultPdfPickerModal extends StatefulWidget {
  final List<String> alreadySelectedPaths;
  final List<String>? allowedExtensions;
  final String? itemTypeLabel;
  final bool allowMultiSelect;

  const LocalVaultPdfPickerModal({
    super.key,
    this.alreadySelectedPaths = const [],
    this.allowedExtensions,
    this.itemTypeLabel,
    this.allowMultiSelect = true,
  });

  static Future<List<DocumentModel>?> show(
    BuildContext context, {
    List<String> alreadySelectedPaths = const [],
    List<String>? allowedExtensions,
    String? itemTypeLabel,
    bool allowMultiSelect = true,
  }) {
    return showModalBottomSheet<List<DocumentModel>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => LocalVaultPdfPickerModal(
        alreadySelectedPaths: alreadySelectedPaths,
        allowedExtensions: allowedExtensions,
        itemTypeLabel: itemTypeLabel,
        allowMultiSelect: allowMultiSelect,
      ),
    );
  }

  @override
  State<LocalVaultPdfPickerModal> createState() =>
      _LocalVaultPdfPickerModalState();
}

class _LocalVaultPdfPickerModalState extends State<LocalVaultPdfPickerModal> {
  final Set<String> _selectedDocIds = {};
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matchesFilter(DocumentModel doc) {
    final exts = widget.allowedExtensions;
    if (exts == null || exts.isEmpty) {
      return doc.isPdf;
    }
    final normalizedExt = (doc.fileExtension ?? '').toLowerCase();
    final lowerName = doc.fileName.toLowerCase();
    return exts.any((raw) {
      final clean = raw.toLowerCase().replaceAll('.', '');
      return normalizedExt == clean || lowerName.endsWith('.$clean');
    });
  }

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();
    final label = widget.itemTypeLabel ?? 'PDF';

    // Filter matching documents available locally in app-private storage
    final localPdfs = docProvider.documents.where((doc) {
      if (!_matchesFilter(doc)) return false;
      if (!doc.isLocallyAvailable) return false;
      if (doc.storagePath == null || !File(doc.storagePath!).existsSync()) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final matchTitle = doc.title.toLowerCase().contains(query);
        final matchFile = doc.fileName.toLowerCase().contains(query);
        return matchTitle || matchFile;
      }
      return true;
    }).toList();

    final allLocalPdfs = docProvider.documents
        .where((d) => _matchesFilter(d) && d.isLocallyAvailable)
        .toList();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            // Drag Handle
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.borderColor(context),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Modal Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primaryColor(context)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.folder_shared_rounded,
                      color: AppColors.primaryColor(context),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Vertex Docs Local Vault',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        Text(
                          '${allLocalPdfs.length} Local $label ${allLocalPdfs.length == 1 ? "document" : "documents"} available',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryColor(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppColors.textSecondaryColor(context),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Search Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: TextField(
                controller: _searchController,
                style: TextStyle(color: AppColors.textColor(context)),
                onChanged: (val) => setState(() => _searchQuery = val.trim()),
                decoration: InputDecoration(
                  hintText: 'Search local vault ${label}s...',
                  hintStyle: TextStyle(
                    color: AppColors.textSecondaryColor(context),
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: AppColors.textSecondaryColor(context),
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Icons.clear,
                            size: 16,
                            color: AppColors.textSecondaryColor(context),
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: AppColors.inputFillColor(context),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: AppColors.borderColor(context),
                    ),
                  ),
                ),
              ),
            ),

            // Selection Controls Bar
            if (localPdfs.isNotEmpty && widget.allowMultiSelect)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${_selectedDocIds.length} Selected',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          if (_selectedDocIds.length == localPdfs.length) {
                            _selectedDocIds.clear();
                          } else {
                            _selectedDocIds.addAll(localPdfs.map((d) => d.id));
                          }
                        });
                      },
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(
                        _selectedDocIds.length == localPdfs.length
                            ? 'Deselect All'
                            : 'Select All',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.accentViolet,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            const Divider(height: 1),

            // Document List
            Expanded(
              child: localPdfs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceMutedColor(context),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.folder_open_rounded,
                                size: 40,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              _searchQuery.isNotEmpty
                                  ? 'No local ${label}s match "$_searchQuery"'
                                  : 'No ${label}s in Local Vault yet',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Import $label files or create documents to store them in your Local Vault.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      itemCount: localPdfs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final doc = localPdfs[index];
                        final isSelected = _selectedDocIds.contains(doc.id);
                        final isAlreadyAdded =
                            doc.storagePath != null &&
                            widget.alreadySelectedPaths.contains(
                              doc.storagePath,
                            );

                        return Material(
                          color: isSelected
                              ? AppColors.primaryColor(context)
                                    .withValues(alpha: 0.14)
                              : AppColors.surfaceCardColor(context),
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              setState(() {
                                if (!widget.allowMultiSelect) {
                                  _selectedDocIds
                                    ..clear()
                                    ..add(doc.id);
                                } else if (isSelected) {
                                  _selectedDocIds.remove(doc.id);
                                } else {
                                  _selectedDocIds.add(doc.id);
                                }
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected
                                      ? AppColors.primaryColor(context)
                                      : AppColors.borderColor(context),
                                  width: isSelected ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  // Selection Checkbox
                                  Checkbox(
                                    value: isSelected,
                                    activeColor: AppColors.primaryColor(
                                      context,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    onChanged: (checked) {
                                      setState(() {
                                        if (!widget.allowMultiSelect) {
                                          _selectedDocIds.clear();
                                          if (checked == true) {
                                            _selectedDocIds.add(doc.id);
                                          }
                                        } else if (checked == true) {
                                          _selectedDocIds.add(doc.id);
                                        } else {
                                          _selectedDocIds.remove(doc.id);
                                        }
                                      });
                                    },
                                  ),
                                  const SizedBox(width: 4),

                                  // File Type Icon
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color:
                                          (doc.isPdf
                                                  ? AppColors.pdfRed
                                                  : AppColors.primaryColor(
                                                      context,
                                                    ))
                                              .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      doc.isPdf
                                          ? Icons.picture_as_pdf_rounded
                                          : Icons.description_rounded,
                                      color: doc.isPdf
                                          ? AppColors.pdfRed
                                          : AppColors.primaryColor(context),
                                      size: 22,
                                    ),
                                  ),
                                  const SizedBox(width: 12),

                                  // Details
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          doc.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textColor(context),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${doc.fileName} • ${doc.formattedSize}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textSecondaryColor(
                                              context,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Saved ${DateFormatter.formatShortDate(doc.updatedAt)}',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: AppColors.textMutedColor(
                                              context,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  if (isAlreadyAdded)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.elevatedSurfaceColor(
                                          context,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        'In List',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textSecondaryColor(
                                            context,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // Confirm Selection Button
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surfaceColor(context),
                border: Border(
                  top: BorderSide(color: AppColors.borderColor(context)),
                ),
              ),
              child: ElevatedButton(
                onPressed: _selectedDocIds.isNotEmpty
                    ? () {
                        final selectedDocs = localPdfs
                            .where((d) => _selectedDocIds.contains(d.id))
                            .toList();
                        Navigator.of(context).pop(selectedDocs);
                      }
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryColor(context),
                  disabledBackgroundColor: AppColors.disabledBackgroundColor(
                    context,
                  ),
                  foregroundColor: Colors.white,
                  disabledForegroundColor: AppColors.disabledForegroundColor(
                    context,
                  ),
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  _selectedDocIds.isNotEmpty
                      ? 'Add ${_selectedDocIds.length} Selected ${_selectedDocIds.length == 1 ? label : "${label}s"}'
                      : 'Select $label ${widget.allowMultiSelect ? "Documents" : "Document"}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
