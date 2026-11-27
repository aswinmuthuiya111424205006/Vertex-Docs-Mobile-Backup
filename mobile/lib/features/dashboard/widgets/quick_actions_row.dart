import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/theme/app_radius.dart';
import '../../documents/providers/document_provider.dart';
import '../../editor/screens/word_editor_screen.dart';
import '../../pdf_tools/screens/image_to_pdf_screen.dart';
import '../../pdf_tools/screens/merge_pdf_screen.dart';
import '../../pdf_tools/screens/pdf_tools_screen.dart';
import '../../upload/screens/upload_document_screen.dart';

class QuickActionsRow extends StatelessWidget {
  final void Function(int tabIndex, [PdfToolCategory? category])
  onNavigateToTab;

  const QuickActionsRow({super.key, required this.onNavigateToTab});

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // AI Assistant Hero Feature Card
        InkWell(
          onTap: () {
            onNavigateToTab(1);
          },
          borderRadius: BorderRadius.circular(AppRadius.card),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient,
              borderRadius: BorderRadius.circular(AppRadius.card),
              boxShadow: AppColors.primaryGlow,
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.auto_awesome,
                    size: 24,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.aiAssistantCardTitle,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        context.l10n.aiAssistantCardSubtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.9),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 15,
                  color: Colors.white70,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),

        // Section Title: Quick Actions
        Text(
          context.l10n.quickActions,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: AppColors.textColor(context),
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 12),

        // Quick Action Cards Grid (Row 1: Upload File & Image to PDF)
        Row(
          children: [
            Expanded(
              child: _buildActionCard(
                context,
                title: context.l10n.uploadFile,
                subtitle: context.l10n.uploadFileSubtitle,
                icon: Icons.cloud_upload_rounded,
                iconColor: const Color(0xFF0D9488),
                bgColor: const Color(0xFFCCFBF1),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (ctx) => const UploadDocumentScreen(),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildActionCard(
                context,
                title: context.l10n.imageToPdf,
                subtitle: context.l10n.imageToPdfSubtitle,
                icon: Icons.photo_camera_rounded,
                iconColor: const Color(0xFFE11D48),
                bgColor: const Color(0xFFFFE4E6),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (ctx) => const ImageToPdfScreen(),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Row 2: New Word Document & Merge PDF
        Row(
          children: [
            Expanded(
              child: _buildActionCard(
                context,
                title: context.l10n.newDocument,
                subtitle: context.l10n.newDocumentSubtitle,
                icon: Icons.edit_note_rounded,
                iconColor: AppColors.cloudAccent,
                bgColor: const Color(0xFFEFF6FF),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (ctx) => const WordEditorScreen(),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildActionCard(
                context,
                title: context.l10n.mergePdf,
                subtitle: context.l10n.mergePdfSubtitle,
                icon: Icons.call_merge_rounded,
                iconColor: AppColors.primary,
                bgColor: AppColors.lightPurple,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (ctx) => const MergePdfScreen()),
                  );
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),

        // STEP 4: Seven Tool Categories Section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                context.l10n.pdfToolCategories,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textColor(context),
                  letterSpacing: -0.4,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              onPressed: () => onNavigateToTab(3, PdfToolCategory.all),
              child: Text(context.l10n.viewAllWithCount(7)),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Horizontal Category Cards
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildCategoryBox(
                context,
                title: context.l10n.organizePdf,
                toolsCount: context.l10n.toolsCount(5),
                icon: Icons.folder_open_rounded,
                color: AppColors.primary,
                onTap: () => onNavigateToTab(3, PdfToolCategory.organize),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                context,
                title: context.l10n.optimizePdf,
                toolsCount: context.l10n.toolsCount(3),
                icon: Icons.speed_rounded,
                color: const Color(0xFFD97706),
                onTap: () => onNavigateToTab(3, PdfToolCategory.optimize),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                context,
                title: context.l10n.convertToPdf,
                toolsCount: context.l10n.toolsCount(4),
                icon: Icons.picture_as_pdf_rounded,
                color: const Color(0xFFE11D48),
                onTap: () => onNavigateToTab(3, PdfToolCategory.convertToPdf),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                context,
                title: context.l10n.convertFromPdf,
                toolsCount: context.l10n.toolsCount(4),
                icon: Icons.transform_rounded,
                color: const Color(0xFF0284C7),
                onTap: () => onNavigateToTab(3, PdfToolCategory.convertFromPdf),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                context,
                title: context.l10n.editPdf,
                toolsCount: context.l10n.toolsCount(4),
                icon: Icons.edit_note_rounded,
                color: AppColors.accentViolet,
                onTap: () => onNavigateToTab(3, PdfToolCategory.edit),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                context,
                title: context.l10n.pdfSecurity,
                toolsCount: context.l10n.toolsCount(4),
                icon: Icons.security_rounded,
                color: AppColors.deepPurple,
                onTap: () => onNavigateToTab(3, PdfToolCategory.security),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                context,
                title: context.l10n.pdfIntelligence,
                toolsCount: context.l10n.toolsCount(3),
                icon: Icons.auto_awesome,
                color: AppColors.primary,
                onTap: () => onNavigateToTab(3, PdfToolCategory.intelligence),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Category Filter Quick Selectors (PDF vs Word counts)
        Row(
          children: [
            Expanded(
              child: _buildCategoryTile(
                context,
                title: context.l10n.pdfsFilter,
                count: context.l10n.filesCount(docProvider.pdfDocumentCount),
                icon: Icons.picture_as_pdf_rounded,
                color: AppColors.pdfRed,
                lightColor: AppColors.pdfRedLight,
                onTap: () {
                  context.read<DocumentProvider>().setFilter(
                    DocumentFilter.pdf,
                  );
                  onNavigateToTab(1); // Go to Documents tab
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildCategoryTile(
                context,
                title: context.l10n.wordDocsFilter,
                count: context.l10n.filesCount(docProvider.wordDocumentCount),
                icon: Icons.article_rounded,
                color: AppColors.cloudAccent,
                lightColor: const Color(0xFFEFF6FF),
                onTap: () {
                  context.read<DocumentProvider>().setFilter(
                    DocumentFilter.word,
                  );
                  onNavigateToTab(1); // Go to Documents tab
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCategoryBox(
    BuildContext context, {
    required String title,
    required String toolsCount,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Container(
      width: 134,
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(AppRadius.cardSmall),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.cardSmall),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(height: 10),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textColor(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  toolsCount,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.all(14.0),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.isDarkMode(context)
                        ? iconColor.withValues(alpha: 0.16)
                        : bgColor,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: iconColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textColor(context),
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 2),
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
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryTile(
    BuildContext context, {
    required String title,
    required String count,
    required IconData icon,
    required Color color,
    required Color lightColor,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.isDarkMode(context)
                        ? color.withValues(alpha: 0.16)
                        : lightColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: color, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textColor(context),
                        ),
                      ),
                      Text(
                        count,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondaryColor(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 13,
                  color: AppColors.textSecondaryColor(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
