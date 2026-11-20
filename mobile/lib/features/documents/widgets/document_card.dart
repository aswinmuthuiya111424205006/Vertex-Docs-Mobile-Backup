import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/navigation/universal_document_opener.dart';
import '../../../core/theme/app_radius.dart';
import '../models/document_model.dart';
import 'document_detail_sheet.dart';

class DocumentCard extends StatelessWidget {
  final DocumentModel document;
  final bool isGrid;
  final bool isSelectionMode;
  final bool isSelected;
  final ValueChanged<bool?>? onSelectChanged;

  const DocumentCard({
    super.key,
    required this.document,
    this.isGrid = false,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.onSelectChanged,
  });

  void _openPreview(BuildContext context) {
    if (isSelectionMode) {
      onSelectChanged?.call(!isSelected);
    } else {
      UniversalDocumentOpener.openDocument(context, document);
    }
  }

  void _showOptions(BuildContext context) {
    if (isSelectionMode) {
      onSelectChanged?.call(!isSelected);
      return;
    }
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.bottomSheet)),
      ),
      builder: (ctx) => DocumentDetailSheet(document: document),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPdf = document.isPdf;
    final badgeColor = isPdf ? AppColors.pdfRed : AppColors.cloudAccent;
    final badgeLight = isPdf ? AppColors.pdfRedLight : const Color(0xFFEFF6FF);
    final iconData = isPdf
        ? Icons.picture_as_pdf_rounded
        : Icons.description_rounded;

    if (isGrid) {
      return InkWell(
        onTap: () => _openPreview(context),
        onLongPress: () => _showOptions(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surfaceCardColor(context),
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.borderColor(context)),
            boxShadow: AppColors.subtleShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: badgeLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(iconData, color: badgeColor, size: 22),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: document.syncStatus.backgroundColor,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              document.syncStatus.icon,
                              size: 11,
                              color: document.syncStatus.color,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              document.syncStatus.label,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: document.syncStatus.color,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                    if (isSelectionMode)
                      Checkbox(
                        value: isSelected,
                        onChanged: onSelectChanged,
                        activeColor: AppColors.primary,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                      )
                    else
                      IconButton(
                        icon: const Icon(
                          Icons.more_vert_rounded,
                          size: 18,
                          color: AppColors.textMuted,
                        ),
                        onPressed: () => _showOptions(context),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                ],
              ),
              const Spacer(),
              Text(
                document.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textColor(context),
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      document.formattedSize,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    document.formattedDate,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // List Item
    return InkWell(
      onTap: () => _openPreview(context),
      onLongPress: () => _showOptions(context),
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.borderColor(context)),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Row(
          children: [
            if (isSelectionMode) ...[
              Checkbox(
                value: isSelected,
                onChanged: onSelectChanged,
                activeColor: AppColors.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
              const SizedBox(width: 4),
            ],
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: badgeLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(iconData, color: badgeColor, size: 24),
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
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        document.formattedSize,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                      const Text(
                        '•',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
                      Text(
                        document.formattedDate,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                      const Text(
                        '•',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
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
                            const SizedBox(width: 3),
                            Text(
                              document.syncStatus.label,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: document.syncStatus.color,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (document.isLocalDraft) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.lightPurple,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Draft',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(
                Icons.more_vert_rounded,
                color: AppColors.textMuted,
                size: 20,
              ),
              onPressed: () => _showOptions(context),
            ),
          ],
        ),
      ),
    );
  }
}
