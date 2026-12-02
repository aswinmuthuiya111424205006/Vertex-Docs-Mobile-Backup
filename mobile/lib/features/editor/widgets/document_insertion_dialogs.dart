import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/jm_editor_theme.dart';

class DocumentInsertionDialogs {
  /// Dialog to configure and insert a Table (rows x columns)
  static Future<List<List<String>>?> showInsertTableDialog(
    BuildContext context,
  ) async {
    int rows = 3;
    int cols = 3;

    return showDialog<List<List<String>>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          final isDark = AppColors.isDarkMode(context);
          final primary = isDark
              ? AppColors.darkPrimary
              : JmEditorTheme.forestGreen;
          final textColor = AppColors.textColor(context);
          return AlertDialog(
            backgroundColor: AppColors.surfaceColor(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Icon(Icons.table_chart_rounded, color: primary, size: 22),
                const SizedBox(width: 8),
                Text(
                  'Insert Table',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Rows Counter
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Rows (including Header):',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    Row(
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.remove_circle_outline,
                            size: 20,
                            color: primary,
                          ),
                          onPressed: rows > 2
                              ? () => setState(() => rows--)
                              : null,
                        ),
                        Text(
                          '$rows',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: textColor,
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.add_circle_outline,
                            size: 20,
                            color: primary,
                          ),
                          onPressed: rows < 10
                              ? () => setState(() => rows++)
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Columns Counter
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Columns:',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    Row(
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.remove_circle_outline,
                            size: 20,
                            color: primary,
                          ),
                          onPressed: cols > 1
                              ? () => setState(() => cols--)
                              : null,
                        ),
                        Text(
                          '$cols',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: textColor,
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.add_circle_outline,
                            size: 20,
                            color: primary,
                          ),
                          onPressed: cols < 6
                              ? () => setState(() => cols++)
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(
                  'Cancel',
                  style: TextStyle(
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: isDark
                      ? AppColors.darkBackground
                      : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () {
                  final table = List.generate(rows, (r) {
                    return List.generate(
                      cols,
                      (c) => r == 0 ? 'Header ${c + 1}' : 'Cell $r.${c + 1}',
                    );
                  });
                  Navigator.of(ctx).pop(table);
                },
                child: const Text('Insert Table'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Dialog to insert a Hyperlink
  static Future<Map<String, String>?> showInsertLinkDialog(
    BuildContext context,
  ) async {
    final textCtrl = TextEditingController(text: 'Visit Website');
    final urlCtrl = TextEditingController(text: 'https://');

    return showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) {
        final isDark = AppColors.isDarkMode(ctx);
        final primary = isDark
            ? AppColors.darkPrimary
            : JmEditorTheme.forestGreen;
        final textColor = AppColors.textColor(ctx);
        final secondaryText = AppColors.textSecondaryColor(ctx);
        final borderColor = AppColors.borderColor(ctx);
        return AlertDialog(
          backgroundColor: AppColors.surfaceColor(ctx),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Icon(Icons.link_rounded, color: primary, size: 22),
              const SizedBox(width: 8),
              Text(
                'Insert Hyperlink',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: textCtrl,
                style: TextStyle(color: textColor),
                cursorColor: primary,
                decoration: InputDecoration(
                  labelText: 'Display Text',
                  labelStyle: TextStyle(color: secondaryText),
                  filled: true,
                  fillColor: AppColors.inputFillColor(ctx),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: primary, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlCtrl,
                style: TextStyle(color: textColor),
                cursorColor: primary,
                decoration: InputDecoration(
                  labelText: 'URL (https://...)',
                  labelStyle: TextStyle(color: secondaryText),
                  filled: true,
                  fillColor: AppColors.inputFillColor(ctx),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: primary, width: 1.5),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Cancel', style: TextStyle(color: secondaryText)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: isDark
                    ? AppColors.darkBackground
                    : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () {
                if (urlCtrl.text.trim().isNotEmpty) {
                  Navigator.of(ctx).pop({
                    'text': textCtrl.text.trim(),
                    'url': urlCtrl.text.trim(),
                  });
                }
              },
              child: const Text('Insert Link'),
            ),
          ],
        );
      },
    );
  }

  /// Dialog to configure Watermark
  static Future<String?> showWatermarkDialog(
    BuildContext context, {
    String? currentWatermark,
  }) async {
    final ctrl = TextEditingController(
      text: currentWatermark ?? 'CONFIDENTIAL',
    );

    return showDialog<String>(
      context: context,
      builder: (ctx) {
        final isDark = AppColors.isDarkMode(ctx);
        final primary = isDark
            ? AppColors.darkPrimary
            : JmEditorTheme.forestGreen;
        final textColor = AppColors.textColor(ctx);
        final secondaryText = AppColors.textSecondaryColor(ctx);
        final borderColor = AppColors.borderColor(ctx);
        return AlertDialog(
          backgroundColor: AppColors.surfaceColor(ctx),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Icon(Icons.branding_watermark_rounded, color: primary, size: 22),
              const SizedBox(width: 8),
              Text(
                'Document Watermark',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                style: TextStyle(color: textColor),
                cursorColor: primary,
                decoration: InputDecoration(
                  labelText: 'Watermark Text',
                  labelStyle: TextStyle(color: secondaryText),
                  hintText: 'e.g. CONFIDENTIAL, DRAFT, COPY',
                  hintStyle: TextStyle(color: secondaryText),
                  filled: true,
                  fillColor: AppColors.inputFillColor(ctx),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: primary, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: ['CONFIDENTIAL', 'DRAFT', 'ORIGINAL', 'SAMPLE'].map((
                  preset,
                ) {
                  return ActionChip(
                    label: Text(preset, style: const TextStyle(fontSize: 10)),
                    onPressed: () => ctrl.text = preset,
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            if (currentWatermark != null && currentWatermark.isNotEmpty)
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(''),
                child: Text(
                  'Remove',
                  style: TextStyle(color: AppColors.errorColor(ctx)),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Cancel', style: TextStyle(color: secondaryText)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: isDark
                    ? AppColors.darkBackground
                    : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
              child: const Text('Apply'),
            ),
          ],
        );
      },
    );
  }

  /// Dialog to edit Header and Footer
  static Future<Map<String, String>?> showHeaderFooterDialog(
    BuildContext context, {
    String? currentHeader,
    String? currentFooter,
  }) async {
    final headerCtrl = TextEditingController(text: currentHeader ?? '');
    final footerCtrl = TextEditingController(text: currentFooter ?? '');

    return showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) {
        final isDark = AppColors.isDarkMode(ctx);
        final primary = isDark
            ? AppColors.darkPrimary
            : JmEditorTheme.forestGreen;
        final textColor = AppColors.textColor(ctx);
        final secondaryText = AppColors.textSecondaryColor(ctx);
        final borderColor = AppColors.borderColor(ctx);
        return AlertDialog(
          backgroundColor: AppColors.surfaceColor(ctx),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Icon(Icons.view_headline_rounded, color: primary, size: 22),
              const SizedBox(width: 8),
              Text(
                'Header & Footer',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: headerCtrl,
                style: TextStyle(color: textColor),
                cursorColor: primary,
                decoration: InputDecoration(
                  labelText: 'Header Text',
                  labelStyle: TextStyle(color: secondaryText),
                  hintText: 'e.g. JM Vertex Technologies',
                  hintStyle: TextStyle(color: secondaryText),
                  filled: true,
                  fillColor: AppColors.inputFillColor(ctx),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: primary, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: footerCtrl,
                style: TextStyle(color: textColor),
                cursorColor: primary,
                decoration: InputDecoration(
                  labelText: 'Footer Text',
                  labelStyle: TextStyle(color: secondaryText),
                  hintText: 'e.g. Confidential & Proprietary',
                  hintStyle: TextStyle(color: secondaryText),
                  filled: true,
                  fillColor: AppColors.inputFillColor(ctx),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: primary, width: 1.5),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Cancel', style: TextStyle(color: secondaryText)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: isDark
                    ? AppColors.darkBackground
                    : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () {
                Navigator.of(ctx).pop({
                  'header': headerCtrl.text.trim(),
                  'footer': footerCtrl.text.trim(),
                });
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  /// Pick an Image from Gallery or Camera
  static Future<String?> pickImage(BuildContext context) async {
    final picker = ImagePicker();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = AppColors.isDarkMode(ctx);
        final primary = isDark
            ? AppColors.darkPrimary
            : JmEditorTheme.forestGreen;
        final textColor = AppColors.textColor(ctx);
        return Container(
          decoration: BoxDecoration(
            color: AppColors.surfaceColor(ctx),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Insert Image',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Icon(Icons.photo_library_rounded, color: primary),
                title: Text(
                  'Choose from Gallery',
                  style: TextStyle(color: textColor),
                ),
                onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
              ),
              ListTile(
                leading: Icon(Icons.camera_alt_rounded, color: primary),
                title: Text(
                  'Take Photo with Camera',
                  style: TextStyle(color: textColor),
                ),
                onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
              ),
            ],
          ),
        );
      },
    );

    if (source != null) {
      final picked = await picker.pickImage(source: source);
      return picked?.path;
    }
    return null;
  }

  /// Format Date for direct insertion
  static String getFormattedDate() {
    return DateFormat('MMMM dd, yyyy').format(DateTime.now());
  }
}
