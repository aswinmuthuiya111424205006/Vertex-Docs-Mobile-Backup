import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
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
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.bottomSheet),
        ),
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
                    color: AppColors.borderColor(context),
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
                    Text(
                      context.l10n.createOrImportDocument,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textColor(context),
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      context.l10n.chooseHowToInitiate,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // 1. Blank Document
                    _buildOptionTile(
                      context,
                      icon: Icons.edit_note_rounded,
                      color: AppColors.primary,
                      title: context.l10n.blankDocument,
                      subtitle: context.l10n.blankDocumentDesc,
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
                      title: context.l10n.fromTemplate,
                      subtitle: context.l10n.fromTemplateDesc,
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
                      title: context.l10n.importExistingFile,
                      subtitle: context.l10n.importExistingFileDesc,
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
                      title: context.l10n.scanFromCameraOrGallery,
                      subtitle: context.l10n.scanFromCameraOrGalleryDesc,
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
                      title: context.l10n.askVertexAiAssistant,
                      subtitle: context.l10n.askVertexAiAssistantDesc,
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
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderColor(context)),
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
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textColor(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondaryColor(context),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 14,
              color: AppColors.textSecondaryColor(context),
            ),
          ],
        ),
      ),
    );
  }
}
