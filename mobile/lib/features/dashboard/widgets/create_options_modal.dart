import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../editor/screens/word_editor_screen.dart';
import '../../editor/widgets/template_selection_sheet.dart';
import '../../pdf_tools/screens/image_to_pdf_screen.dart';
import '../../upload/screens/upload_document_screen.dart';

class CreateOptionsModal extends StatelessWidget {
  const CreateOptionsModal({super.key});

  /// Displays the responsive, scrollable CreateOptions bottom sheet
  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (ctx) => const CreateOptionsModal(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final maxHeight = mediaQuery.size.height * 0.88;

    return Container(
      constraints: BoxConstraints(
        maxHeight: maxHeight,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.bottomSheet)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Drag Handle
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 8),
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),

            // Scrollable Content
            Flexible(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Heading & Subtitle
                    const Text(
                      'Create or Import Document',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Choose how you would like to initiate your new document',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 18),

                    // 1. Blank Document
                    _buildOptionTile(
                      context,
                      icon: Icons.edit_note_rounded,
                      color: AppColors.primary,
                      title: 'Blank Document',
                      subtitle:
                          'Start with an unformatted Word-style A4 paper canvas',
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (ctx) => const WordEditorScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),

                    // 2. From Template
                    _buildOptionTile(
                      context,
                      icon: Icons.dashboard_customize_outlined,
                      color: AppColors.accentViolet,
                      title: 'From Template',
                      subtitle:
                          'Professional Resume, Project Proposal, Meeting Minutes',
                      onTap: () {
                        Navigator.of(context).pop();
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(AppRadius.bottomSheet),
                            ),
                          ),
                          builder: (ctx) => TemplateSelectionSheet(
                            onSelectTemplate: (tpl) {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (ctx) => WordEditorScreen(
                                    initialTemplateTitle: tpl.title,
                                    initialTemplateContent: tpl.content,
                                  ),
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),

                    // 3. Import Existing File
                    _buildOptionTile(
                      context,
                      icon: Icons.drive_folder_upload_outlined,
                      color: const Color(0xFF0D9488),
                      title: 'Import Existing File',
                      subtitle:
                          'Select PDF, Word, or Text files from your phone',
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (ctx) => const UploadDocumentScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),

                    // 4. Scan from Camera or Gallery
                    _buildOptionTile(
                      context,
                      icon: Icons.photo_library_rounded,
                      color: const Color(0xFFE11D48),
                      title: 'Scan from Camera or Gallery',
                      subtitle:
                          'Scan camera or gallery photos directly into an A4 PDF document',
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (ctx) => const ImageToPdfScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),

                    // 5. Ask Vertex AI Assistant
                    _buildOptionTile(
                      context,
                      icon: Icons.auto_awesome,
                      color: AppColors.primary,
                      title: 'Ask Vertex AI Assistant',
                      subtitle:
                          'Chat, summarize, translate, and question your documents',
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.of(context).pushNamed('/vertex_ai');
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionTile(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0617152D),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              size: 14,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}
