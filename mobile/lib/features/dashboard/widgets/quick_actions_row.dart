import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../../editor/screens/word_editor_screen.dart';
import '../../pdf_tools/screens/image_to_pdf_screen.dart';
import '../../upload/screens/upload_document_screen.dart';

class QuickActionsRow extends StatelessWidget {
  final void Function(int tabIndex) onNavigateToTab;

  const QuickActionsRow({super.key, required this.onNavigateToTab});

  @override
  Widget build(BuildContext context) {
    final docProvider = context.watch<DocumentProvider>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Quick Actions',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: AppColors.navyPrimary,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 12),

        // Row 1: New Document & Image to PDF
        Row(
          children: [
            Expanded(
              child: _buildActionCard(
                context,
                title: 'New Document',
                subtitle: 'Blank A4 draft',
                icon: Icons.edit_note_rounded,
                iconColor: AppColors.royalBlue,
                bgColor: AppColors.royalBlueSoft,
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
                title: 'Image to PDF',
                subtitle: 'Scan & convert',
                icon: Icons.photo_library_rounded,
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

        // Row 2: Upload File & PDF Tools
        Row(
          children: [
            Expanded(
              child: _buildActionCard(
                context,
                title: 'Upload File',
                subtitle: 'Import PDF / Word',
                icon: Icons.cloud_upload_outlined,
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
                title: 'PDF Tools',
                subtitle: 'Utility suite',
                icon: Icons.auto_fix_high_rounded,
                iconColor: const Color(0xFF9333EA),
                bgColor: const Color(0xFFF3E8FF),
                onTap: () => onNavigateToTab(3),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Category Filter Quick Selectors
        Row(
          children: [
            // PDF Shortcut
            Expanded(
              child: _buildCategoryTile(
                title: 'PDFs',
                count: '${docProvider.pdfDocumentCount}',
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

            // Word Shortcut
            Expanded(
              child: _buildCategoryTile(
                title: 'Word Docs',
                count: '${docProvider.wordDocumentCount}',
                icon: Icons.description_rounded,
                color: AppColors.wordBlue,
                lightColor: AppColors.wordBlueLight,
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

  Widget _buildActionCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0510264B),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.navyPrimary,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryTile({
    required String title,
    required String count,
    required IconData icon,
    required Color color,
    required Color lightColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0410264B),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: lightColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navyPrimary,
                    ),
                  ),
                  Text(
                    '$count files',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              size: 12,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}
