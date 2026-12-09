import 'package:flutter/material.dart';
import '../../../core/theme/jm_editor_theme.dart';

enum EditorSaveStatus {
  saved,
  saving,
  unsaved,
  failed,
}

/// Unified Header Bar for JM Doxs Document & PDF Editors.
///
/// Features:
/// - Back navigation with unsaved prompt
/// - Editable inline title with tap-to-rename
/// - Dynamic 4-state autosave badge (Saving..., Saved, Unsaved changes, Save failed)
/// - Responsive Undo / Redo controls
/// - Fast Save button
/// - Overflow "More Options" menu
class EditorHeaderBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final ValueChanged<String> onTitleChanged;
  final EditorSaveStatus saveStatus;
  final bool canUndo;
  final bool canRedo;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onSave;
  final VoidCallback? onMoreOptions;
  final VoidCallback onBackPressed;
  final String? subtitle;

  const EditorHeaderBar({
    super.key,
    required this.title,
    required this.onTitleChanged,
    required this.saveStatus,
    required this.canUndo,
    required this.canRedo,
    required this.onUndo,
    required this.onRedo,
    required this.onSave,
    this.onMoreOptions,
    required this.onBackPressed,
    this.subtitle,
  });

  @override
  Size get preferredSize => const Size.fromHeight(60);

  void _showRenameDialog(BuildContext context) {
    final controller = TextEditingController(text: title);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.edit_note_rounded, color: JmEditorTheme.forestGreen, size: 24),
            SizedBox(width: 8),
            Text('Rename Document', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Enter document title',
            filled: true,
            fillColor: JmEditorTheme.surfaceMuted,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: JmEditorTheme.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: JmEditorTheme.emerald, width: 2),
            ),
          ),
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
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                onTitleChanged(newName);
              }
              Navigator.of(ctx).pop();
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );
  }

  Widget _buildSaveStatusIndicator() {
    switch (saveStatus) {
      case EditorSaveStatus.saving:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                valueColor: AlwaysStoppedAnimation<Color>(JmEditorTheme.neonGreen),
              ),
            ),
            SizedBox(width: 4),
            Flexible(
              child: Text(
                'Saving...',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: TextStyle(fontSize: 9, color: Color(0xFFB8CEBF), fontWeight: FontWeight.w500),
              ),
            ),
          ],
        );
      case EditorSaveStatus.saved:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_rounded, size: 11, color: JmEditorTheme.neonGreen),
            SizedBox(width: 4),
            Flexible(
              child: Text(
                'Saved',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: TextStyle(fontSize: 9, color: Color(0xFFB8CEBF), fontWeight: FontWeight.w500),
              ),
            ),
          ],
        );
      case EditorSaveStatus.unsaved:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 8, color: Colors.amberAccent),
            SizedBox(width: 4),
            Flexible(
              child: Text(
                'Unsaved',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: TextStyle(fontSize: 9, color: Colors.amberAccent, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        );
      case EditorSaveStatus.failed:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 10, color: Colors.redAccent),
            SizedBox(width: 4),
            Text(
              'Save failed',
              style: TextStyle(fontSize: 9, color: Colors.redAccent, fontWeight: FontWeight.w500),
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: JmEditorTheme.forestGreen,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
        tooltip: 'Back',
        onPressed: onBackPressed,
      ),
      titleSpacing: 0,
      title: InkWell(
        onTap: () => _showRenameDialog(context),
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.edit_rounded, color: Color(0xFFB8CEBF), size: 12),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: _buildSaveStatusIndicator()),
                  if (subtitle != null) ...[
                    const Text(' • ', style: TextStyle(color: Color(0xFFB8CEBF), fontSize: 9)),
                    Flexible(
                      child: Text(
                        subtitle!,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFB8CEBF), fontSize: 9),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        // Undo
        IconButton(
          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
          padding: EdgeInsets.zero,
          icon: Icon(
            Icons.undo_rounded,
            size: 19,
            color: canUndo ? Colors.white : Colors.white38,
          ),
          tooltip: 'Undo',
          onPressed: canUndo ? onUndo : null,
        ),
        // Redo
        IconButton(
          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
          padding: EdgeInsets.zero,
          icon: Icon(
            Icons.redo_rounded,
            size: 19,
            color: canRedo ? Colors.white : Colors.white38,
          ),
          tooltip: 'Redo',
          onPressed: canRedo ? onRedo : null,
        ),
        // Save Button
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: JmEditorTheme.emerald,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              minimumSize: const Size(60, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              elevation: 0,
            ),
            icon: const Icon(Icons.save_rounded, size: 14),
            label: const Text(
              'Save',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
            onPressed: onSave,
          ),
        ),
        // More Options
        if (onMoreOptions != null)
          IconButton(
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.more_vert_rounded, size: 20, color: Colors.white),
            tooltip: 'More Options',
            onPressed: onMoreOptions,
          ),
        const SizedBox(width: 4),
      ],
    );
  }
}
