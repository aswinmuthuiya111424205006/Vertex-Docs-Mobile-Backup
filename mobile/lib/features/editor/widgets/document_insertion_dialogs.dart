import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/jm_editor_theme.dart';

class DocumentInsertionDialogs {
  /// Dialog to configure and insert a Table (rows x columns)
  static Future<List<List<String>>?> showInsertTableDialog(BuildContext context) async {
    int rows = 3;
    int cols = 3;

    return showDialog<List<List<String>>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.table_chart_rounded, color: JmEditorTheme.forestGreen, size: 22),
                SizedBox(width: 8),
                Text('Insert Table', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Rows Counter
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Rows (including Header):', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline, size: 20, color: JmEditorTheme.forestGreen),
                          onPressed: rows > 2 ? () => setState(() => rows--) : null,
                        ),
                        Text('$rows', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline, size: 20, color: JmEditorTheme.forestGreen),
                          onPressed: rows < 10 ? () => setState(() => rows++) : null,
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
                    const Text('Columns:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline, size: 20, color: JmEditorTheme.forestGreen),
                          onPressed: cols > 1 ? () => setState(() => cols--) : null,
                        ),
                        Text('$cols', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline, size: 20, color: JmEditorTheme.forestGreen),
                          onPressed: cols < 6 ? () => setState(() => cols++) : null,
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
                child: const Text('Cancel', style: TextStyle(color: JmEditorTheme.textMuted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: JmEditorTheme.forestGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () {
                  final table = List.generate(rows, (r) {
                    return List.generate(cols, (c) => r == 0 ? 'Header ${c + 1}' : 'Cell $r.${c + 1}');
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
  static Future<Map<String, String>?> showInsertLinkDialog(BuildContext context) async {
    final textCtrl = TextEditingController(text: 'Visit Website');
    final urlCtrl = TextEditingController(text: 'https://');

    return showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.link_rounded, color: JmEditorTheme.forestGreen, size: 22),
            SizedBox(width: 8),
            Text('Insert Hyperlink', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: textCtrl,
              decoration: InputDecoration(
                labelText: 'Display Text',
                filled: true,
                fillColor: JmEditorTheme.surfaceMuted,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: urlCtrl,
              decoration: InputDecoration(
                labelText: 'URL (https://...)',
                filled: true,
                fillColor: JmEditorTheme.surfaceMuted,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel', style: TextStyle(color: JmEditorTheme.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
      ),
    );
  }

  /// Dialog to configure Watermark
  static Future<String?> showWatermarkDialog(BuildContext context, {String? currentWatermark}) async {
    final ctrl = TextEditingController(text: currentWatermark ?? 'CONFIDENTIAL');

    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.branding_watermark_rounded, color: JmEditorTheme.forestGreen, size: 22),
            SizedBox(width: 8),
            Text('Document Watermark', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              decoration: InputDecoration(
                labelText: 'Watermark Text',
                hintText: 'e.g. CONFIDENTIAL, DRAFT, COPY',
                filled: true,
                fillColor: JmEditorTheme.surfaceMuted,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: ['CONFIDENTIAL', 'DRAFT', 'ORIGINAL', 'SAMPLE'].map((preset) {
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
              child: const Text('Remove', style: TextStyle(color: Colors.red)),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel', style: TextStyle(color: JmEditorTheme.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Apply'),
          ),
        ],
      ),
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
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.view_headline_rounded, color: JmEditorTheme.forestGreen, size: 22),
            SizedBox(width: 8),
            Text('Header & Footer', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: headerCtrl,
              decoration: InputDecoration(
                labelText: 'Header Text',
                hintText: 'e.g. JM Vertex Technologies',
                filled: true,
                fillColor: JmEditorTheme.surfaceMuted,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: footerCtrl,
              decoration: InputDecoration(
                labelText: 'Footer Text',
                hintText: 'e.g. Confidential & Proprietary',
                filled: true,
                fillColor: JmEditorTheme.surfaceMuted,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel', style: TextStyle(color: JmEditorTheme.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.forestGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
      ),
    );
  }

  /// Pick an Image from Gallery or Camera
  static Future<String?> pickImage(BuildContext context) async {
    final picker = ImagePicker();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Insert Image', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: JmEditorTheme.forestGreen),
              title: const Text('Choose from Gallery'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_rounded, color: JmEditorTheme.forestGreen),
              title: const Text('Take Photo with Camera'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
          ],
        ),
      ),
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
