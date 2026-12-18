import 'package:flutter/material.dart';

import '../../../core/theme/jm_editor_theme.dart';
import '../models/presentation_models.dart';
import 'slide_canvas.dart';

/// Collapsible horizontal slide thumbnail strip with optional Edit-mode
/// drag-and-drop reordering and slide management actions.
class SlideThumbnailPanel extends StatelessWidget {
  final PresentationDeck deck;
  final int activeIndex;
  final bool editable;
  final ValueChanged<int> onSelectSlide;
  final void Function(int oldIndex, int newIndex)? onReorderSlide;
  final VoidCallback? onAddSlide;
  final ValueChanged<int>? onDuplicateSlide;
  final ValueChanged<int>? onDeleteSlide;
  final ValueChanged<int>? onToggleHideSlide;

  const SlideThumbnailPanel({
    super.key,
    required this.deck,
    required this.activeIndex,
    required this.editable,
    required this.onSelectSlide,
    this.onReorderSlide,
    this.onAddSlide,
    this.onDuplicateSlide,
    this.onDeleteSlide,
    this.onToggleHideSlide,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 86,
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          Expanded(
            child: editable && onReorderSlide != null
                ? ReorderableListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    itemCount: deck.slides.length,
                    onReorder: onReorderSlide!,
                    buildDefaultDragHandles: true,
                    itemBuilder: (context, index) {
                      return _buildThumbTile(
                        context,
                        index,
                        key: ValueKey('thumb_${deck.slides[index].id}'),
                      );
                    },
                  )
                : ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    itemCount: deck.slides.length,
                    itemBuilder: (context, index) {
                      return _buildThumbTile(
                        context,
                        index,
                        key: ValueKey('thumb_${deck.slides[index].id}'),
                      );
                    },
                  ),
          ),
          if (editable && onAddSlide != null)
            Padding(
              padding: const EdgeInsets.only(right: 10, left: 4),
              child: InkWell(
                key: const ValueKey('ppt_add_slide_thumb_btn'),
                onTap: onAddSlide,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 54,
                  height: 66,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: JmEditorTheme.forestGreen.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: const [
                      Icon(
                        Icons.add_rounded,
                        color: JmEditorTheme.forestGreen,
                        size: 20,
                      ),
                      SizedBox(height: 2),
                      Text(
                        'New',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: JmEditorTheme.forestGreen,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildThumbTile(BuildContext context, int index, {required Key key}) {
    final slide = deck.slides[index];
    final isActive = index == activeIndex;
    return Padding(
      key: key,
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => onSelectSlide(index),
        onLongPress: editable ? () => _showSlideActions(context, index) : null,
        child: Container(
          width: 106,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isActive
                  ? JmEditorTheme.forestGreen
                  : const Color(0xFFCBD5E1),
              width: isActive ? 2.2 : 1.0,
            ),
            color: Colors.white,
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Center(
                    child: SlideCanvas(
                      slide: slide,
                      slideWidth: deck.slideWidth,
                      slideHeight: deck.slideHeight,
                      isThumbnail: true,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 4,
                bottom: 3,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: isActive
                        ? JmEditorTheme.forestGreen
                        : Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '${index + 1}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (slide.isHidden)
                Positioned(
                  right: 4,
                  top: 3,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Icon(
                      Icons.visibility_off_outlined,
                      color: Colors.white,
                      size: 11,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSlideActions(BuildContext context, int index) {
    final slide = deck.slides[index];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: Text('Duplicate Slide ${index + 1}'),
              onTap: () {
                Navigator.pop(ctx);
                onDuplicateSlide?.call(index);
              },
            ),
            ListTile(
              leading: Icon(
                slide.isHidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              title: Text(slide.isHidden ? 'Show Slide' : 'Hide Slide'),
              onTap: () {
                Navigator.pop(ctx);
                onToggleHideSlide?.call(index);
              },
            ),
            if (deck.slides.length > 1)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: Color(0xFFDC2626),
                ),
                title: const Text(
                  'Delete Slide',
                  style: TextStyle(color: Color(0xFFDC2626)),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  onDeleteSlide?.call(index);
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Slide Overview / Grid Mode modal sheet for jumping across slides or
/// managing slides in Edit mode.
class SlideOverviewGridSheet extends StatelessWidget {
  final PresentationDeck deck;
  final int activeIndex;
  final bool editable;
  final ValueChanged<int> onSelectSlide;
  final VoidCallback? onAddSlide;
  final ValueChanged<int>? onDuplicateSlide;
  final ValueChanged<int>? onDeleteSlide;

  const SlideOverviewGridSheet({
    super.key,
    required this.deck,
    required this.activeIndex,
    required this.editable,
    required this.onSelectSlide,
    this.onAddSlide,
    this.onDuplicateSlide,
    this.onDeleteSlide,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0.5,
        title: Text(
          'All Slides (${deck.slides.length})',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (editable && onAddSlide != null)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                onAddSlide!();
              },
              icon: const Icon(Icons.add, color: JmEditorTheme.forestGreen),
              label: const Text(
                'New Slide',
                style: TextStyle(color: JmEditorTheme.forestGreen),
              ),
            ),
        ],
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(14),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.35,
        ),
        itemCount: deck.slides.length,
        itemBuilder: (context, index) {
          final slide = deck.slides[index];
          final isActive = index == activeIndex;
          return GestureDetector(
            onTap: () {
              onSelectSlide(index);
              Navigator.pop(context);
            },
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isActive
                      ? JmEditorTheme.forestGreen
                      : const Color(0xFFE2E8F0),
                  width: isActive ? 2.2 : 1.0,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Center(
                      child: SlideCanvas(
                        slide: slide,
                        slideWidth: deck.slideWidth,
                        slideHeight: deck.slideHeight,
                        isThumbnail: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        'Slide ${index + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isActive
                              ? JmEditorTheme.forestGreen
                              : const Color(0xFF334155),
                        ),
                      ),
                      if (slide.isHidden) ...[
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.visibility_off_outlined,
                          size: 13,
                          color: Color(0xFF64748B),
                        ),
                      ],
                      const Spacer(),
                      if (editable && onDuplicateSlide != null)
                        InkWell(
                          onTap: () => onDuplicateSlide!(index),
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Icon(Icons.copy_outlined, size: 15),
                          ),
                        ),
                      if (editable &&
                          onDeleteSlide != null &&
                          deck.slides.length > 1)
                        InkWell(
                          onTap: () => onDeleteSlide!(index),
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Icon(
                              Icons.delete_outline,
                              size: 15,
                              color: Color(0xFFDC2626),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
