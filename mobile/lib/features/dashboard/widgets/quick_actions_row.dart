import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../documents/providers/document_provider.dart';
import '../../editor/screens/word_editor_screen.dart';
import '../../pdf_tools/screens/image_to_pdf_screen.dart';
import '../../pdf_tools/screens/merge_pdf_screen.dart';
import '../../pdf_tools/screens/pdf_tools_screen.dart';
import '../../upload/screens/upload_document_screen.dart';

class QuickActionsRow extends StatelessWidget {
  final void Function(int tabIndex, [PdfToolCategory? category]) onNavigateToTab;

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
            Navigator.of(context).pushNamed('/ai_chat');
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
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Vertex AI Document Assistant',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: -0.2,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Conversational Q&A with page provenance citations',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFFF1EAFF),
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
        const Text(
          'Quick Actions',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: AppColors.text,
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
                title: 'Upload File',
                subtitle: 'Import PDF or Word',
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
                title: 'Image to PDF',
                subtitle: 'Scan photos & camera',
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
                title: 'New Document',
                subtitle: 'A4 interactive editor',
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
                title: 'Merge PDF',
                subtitle: 'Combine on-device',
                icon: Icons.call_merge_rounded,
                iconColor: AppColors.primary,
                bgColor: AppColors.lightPurple,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (ctx) => const MergePdfScreen(),
                    ),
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
            const Text(
              'PDF Tool Categories',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
                letterSpacing: -0.4,
              ),
            ),
            TextButton(
              onPressed: () => onNavigateToTab(3, PdfToolCategory.all),
              child: const Text('View All (7)'),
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
                title: 'Organize PDF',
                toolsCount: '5 Tools',
                icon: Icons.folder_open_rounded,
                color: AppColors.primary,
                onTap: () => onNavigateToTab(3, PdfToolCategory.organize),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                title: 'Optimize PDF',
                toolsCount: '3 Tools',
                icon: Icons.speed_rounded,
                color: const Color(0xFFD97706),
                onTap: () => onNavigateToTab(3, PdfToolCategory.optimize),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                title: 'Convert to PDF',
                toolsCount: '4 Tools',
                icon: Icons.picture_as_pdf_rounded,
                color: const Color(0xFFE11D48),
                onTap: () => onNavigateToTab(3, PdfToolCategory.convertToPdf),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                title: 'Convert from PDF',
                toolsCount: '4 Tools',
                icon: Icons.transform_rounded,
                color: const Color(0xFF0284C7),
                onTap: () => onNavigateToTab(3, PdfToolCategory.convertFromPdf),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                title: 'Edit PDF',
                toolsCount: '4 Tools',
                icon: Icons.edit_note_rounded,
                color: AppColors.accentViolet,
                onTap: () => onNavigateToTab(3, PdfToolCategory.edit),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                title: 'PDF Security',
                toolsCount: '4 Tools',
                icon: Icons.security_rounded,
                color: AppColors.deepPurple,
                onTap: () => onNavigateToTab(3, PdfToolCategory.security),
              ),
              const SizedBox(width: 10),
              _buildCategoryBox(
                title: 'PDF Intelligence',
                toolsCount: '3 Tools',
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
            Expanded(
              child: _buildCategoryTile(
                title: 'Word / Docs',
                count: '${docProvider.wordDocumentCount}',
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

  Widget _buildCategoryBox({
    required String title,
    required String toolsCount,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Container(
      width: 134,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.cardSmall),
        border: Border.all(color: AppColors.border),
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
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  toolsCount,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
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
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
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
                    color: bgColor,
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
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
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

  Widget _buildCategoryTile({
    required String title,
    required String count,
    required IconData icon,
    required Color color,
    required Color lightColor,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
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
                    color: lightColor,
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
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                      Text(
                        '$count files',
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
                  size: 13,
                  color: AppColors.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
