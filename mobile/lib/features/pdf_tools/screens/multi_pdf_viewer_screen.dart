import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/external_pdf_intent_service.dart';
import 'edit_pdf_screen.dart';

/// Multi-document host for externally opened PDFs (WPS Office-style tabs).
///
/// Wraps each open PDF in its own [EditPdfScreen] inside an [IndexedStack]
/// so page scroll positions, zoom levels, and annotations remain completely
/// independent across open documents.
class MultiPdfViewerScreen extends StatefulWidget {
  const MultiPdfViewerScreen({super.key});

  @override
  State<MultiPdfViewerScreen> createState() => _MultiPdfViewerScreenState();
}

class _MultiPdfViewerScreenState extends State<MultiPdfViewerScreen> {
  final ExternalPdfIntentService _intentService =
      ExternalPdfIntentService.instance;

  @override
  void dispose() {
    _intentService.markViewerClosed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _intentService,
      builder: (context, _) {
        final tabs = _intentService.openTabs;
        if (tabs.isEmpty) {
          return const SizedBox.shrink();
        }

        final activeIndex = _intentService.activeTabIndex.clamp(
          0,
          tabs.length - 1,
        );
        final showTabStrip = tabs.length > 1;

        return Column(
          children: [
            if (showTabStrip)
              Material(
                color: AppColors.surfaceColor(context),
                child: SafeArea(
                  bottom: false,
                  child: Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceColor(context),
                      border: Border(
                        bottom: BorderSide(
                          color: AppColors.borderColor(context),
                        ),
                      ),
                    ),
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      itemCount: tabs.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (ctx, i) {
                        final tab = tabs[i];
                        final selected = i == activeIndex;
                        final primary = AppColors.primaryColor(ctx);
                        return InkWell(
                          onTap: () => _intentService.selectTab(i),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 190),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? primary.withValues(alpha: 0.14)
                                  : AppColors.surfaceCardColor(ctx),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: selected
                                    ? primary
                                    : AppColors.borderColor(ctx),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.picture_as_pdf_rounded,
                                  size: 14,
                                  color: selected
                                      ? primary
                                      : AppColors.textSecondaryColor(ctx),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    tab.fileName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? primary
                                          : AppColors.textColor(ctx),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                GestureDetector(
                                  onTap: () {
                                    if (tabs.length <= 1) {
                                      Navigator.of(context).maybePop();
                                    } else {
                                      _intentService.closeTab(i);
                                    }
                                  },
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: AppColors.textSecondaryColor(ctx),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            Expanded(
              child: IndexedStack(
                index: activeIndex,
                children: tabs
                    .map(
                      (pdf) => EditPdfScreen(
                        key: ValueKey(pdf.eventId),
                        initialFile: pdf.file,
                        initialFileName: pdf.fileName,
                        externalPdfFile: pdf,
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        );
      },
    );
  }
}
