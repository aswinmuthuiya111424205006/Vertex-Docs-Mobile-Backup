import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../editor/screens/word_editor_screen.dart';
import 'generic_local_pdf_tool_screen.dart';
import 'image_to_pdf_screen.dart';
import 'merge_pdf_screen.dart';

class PdfToolsScreen extends StatelessWidget {
  const PdfToolsScreen({super.key});

  void _showDevelopmentNotice(
    BuildContext context, {
    required String title,
    required String description,
    required IconData icon,
    required Color color,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navyPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceMuted,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Cloud Service In Development',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                description,
                style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppColors.border),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Close',
                  style: TextStyle(
                    color: AppColors.navyPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tools = [
      _ToolItem(
        title: 'Merge PDF',
        subtitle: 'Combine multiple PDF files in custom order on your device',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.call_merge_rounded,
        color: const Color(0xFF9333EA),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const MergePdfScreen()),
          );
        },
      ),
      _ToolItem(
        title: 'Split PDF',
        subtitle: 'Divide large documents into individual one-page PDF files',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.call_split_rounded,
        color: const Color(0xFF0284C7),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const GenericLocalPdfToolScreen(
                toolType: LocalPdfToolType.split,
              ),
            ),
          );
        },
      ),
      _ToolItem(
        title: 'Compress PDF',
        subtitle: 'Optimize streams and subset fonts to achieve compact file size',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.compress_rounded,
        color: const Color(0xFFD97706),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const GenericLocalPdfToolScreen(
                toolType: LocalPdfToolType.compress,
              ),
            ),
          );
        },
      ),
      _ToolItem(
        title: 'Rotate PDF',
        subtitle: 'Rotate PDF pages by 90°, 180°, or 270° orientation',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.rotate_right_rounded,
        color: const Color(0xFF2563EB),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const GenericLocalPdfToolScreen(
                toolType: LocalPdfToolType.rotate,
              ),
            ),
          );
        },
      ),
      _ToolItem(
        title: 'Add Watermark',
        subtitle: 'Stamp text watermarks diagonally across all document pages',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.branding_watermark_rounded,
        color: const Color(0xFF7C3AED),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const GenericLocalPdfToolScreen(
                toolType: LocalPdfToolType.watermark,
              ),
            ),
          );
        },
      ),
      _ToolItem(
        title: 'Add Page Numbers',
        subtitle: 'Add clear "Page X of Y" pagination numbering at bottom',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.format_list_numbered_rounded,
        color: const Color(0xFF059669),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const GenericLocalPdfToolScreen(
                toolType: LocalPdfToolType.pageNumbers,
              ),
            ),
          );
        },
      ),
      _ToolItem(
        title: 'Protect PDF',
        subtitle: 'Encrypt and set 256-bit AES password protection on files',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.lock_outline_rounded,
        color: const Color(0xFFDC2626),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const GenericLocalPdfToolScreen(
                toolType: LocalPdfToolType.protect,
              ),
            ),
          );
        },
      ),
      _ToolItem(
        title: 'Unlock PDF',
        subtitle: 'Remove password restriction from authorized protected files',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.lock_open_rounded,
        color: const Color(0xFF16A34A),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const GenericLocalPdfToolScreen(
                toolType: LocalPdfToolType.unlock,
              ),
            ),
          );
        },
      ),
      _ToolItem(
        title: 'Image to PDF',
        subtitle: 'Convert camera photos and gallery pictures into an A4 PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.photo_library_rounded,
        color: const Color(0xFFE11D48),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const ImageToPdfScreen()),
          );
        },
      ),
      _ToolItem(
        title: 'Word to PDF',
        subtitle: 'Open or draft Word documents and export directly to PDF format',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.edit_document,
        color: AppColors.wordBlue,
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const WordEditorScreen()),
          );
        },
      ),
      _ToolItem(
        title: 'PDF to Word OCR',
        subtitle: 'Convert PDF structure and text into an editable Word document',
        badge: 'CLOUD OCR PIPELINE',
        isActive: false,
        badgeColor: AppColors.textSecondary,
        icon: Icons.transform_rounded,
        color: const Color(0xFF475569),
        onTap: () {
          _showDevelopmentNotice(
            context,
            title: 'PDF to Word OCR Engine',
            description:
                'Optical Character Recognition (OCR) and layout decomposition into DOCX OpenXML formats will be available when the cloud translation service is deployed.',
            icon: Icons.transform_rounded,
            color: const Color(0xFF475569),
          );
        },
      ),
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('PDF & Document Tools'),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 340;
          final crossAxisCount = isNarrow ? 1 : 2;

          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
            children: [
              // Responsive Top Banner
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.navyPrimary, AppColors.royalBlue],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1F10264B),
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.auto_fix_high_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Local Document Utility Suite',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Merge, rotate, compress, protect, and convert PDFs 100% on your device for FREE.',
                            style: TextStyle(
                              color: Color(0xFFCBD5E1),
                              fontSize: 12,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Responsive Tool Cards Grid
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 175,
                ),
                itemCount: tools.length,
                itemBuilder: (context, index) {
                  final tool = tools[index];
                  return Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      onTap: tool.onTap,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.border),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x06000000),
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: tool.color.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(tool.icon, color: tool.color, size: 22),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tool.badgeColor.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    tool.badge,
                                    style: TextStyle(
                                      color: tool.badgeColor,
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const Spacer(),
                            Text(
                              tool.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navyPrimary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              tool.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }
}

class _ToolItem {
  final String title;
  final String subtitle;
  final String badge;
  final bool isActive;
  final Color badgeColor;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ToolItem({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.isActive,
    required this.badgeColor,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}
