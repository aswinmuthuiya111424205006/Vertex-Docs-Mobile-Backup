import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/jm_editor_theme.dart';
import '../models/presentation_models.dart';

/// Aspect-ratio-preserving slide renderer for View, Edit, Thumbnail, and
/// Full-Screen Slideshow modes.
class SlideCanvas extends StatelessWidget {
  final PresentationSlide slide;
  final double slideWidth;
  final double slideHeight;
  final bool editable;
  final bool isThumbnail;
  final String? selectedObjectId;
  final String? inlineEditingObjectId;
  final TextEditingController? inlineTextController;
  final FocusNode? inlineFocusNode;
  final ValueChanged<String?>? onSelectObject;
  final ValueChanged<SlideObject>? onStartInlineTextEdit;
  final VoidCallback? onCommitInlineTextEdit;
  final VoidCallback? onGestureStart;
  final void Function(String objectId, double dx, double dy)? onMoveObject;
  final void Function(String objectId, double dw, double dh)? onResizeObject;
  final void Function(SlideObject tableObj, int row, int col)? onEditTableCell;

  const SlideCanvas({
    super.key,
    required this.slide,
    required this.slideWidth,
    required this.slideHeight,
    this.editable = false,
    this.isThumbnail = false,
    this.selectedObjectId,
    this.inlineEditingObjectId,
    this.inlineTextController,
    this.inlineFocusNode,
    this.onSelectObject,
    this.onStartInlineTextEdit,
    this.onCommitInlineTextEdit,
    this.onGestureStart,
    this.onMoveObject,
    this.onResizeObject,
    this.onEditTableCell,
  });

  double get _aspectRatio =>
      slideHeight > 0 ? slideWidth / slideHeight : (16.0 / 9.0);

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: _aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final widthPx = constraints.maxWidth;
          final scale = slideWidth > 0 ? widthPx / slideWidth : 1.0;

          final content = Container(
            decoration: BoxDecoration(
              color: slide.backgroundColor,
              borderRadius: BorderRadius.circular(isThumbnail ? 4 : 6),
              boxShadow: isThumbnail
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.10),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
              border: Border.all(
                color: const Color(0xFFE2E8F0),
                width: isThumbnail ? 0.75 : 1.0,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: editable
                  ? () {
                      onCommitInlineTextEdit?.call();
                      onSelectObject?.call(null);
                    }
                  : null,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final obj in slide.objects)
                    _buildPositionedObject(context, obj, scale),
                ],
              ),
            ),
          );

          if (isThumbnail) {
            return IgnorePointer(child: content);
          }
          return content;
        },
      ),
    );
  }

  Widget _buildPositionedObject(
    BuildContext context,
    SlideObject obj,
    double scale,
  ) {
    final isSelected = editable && obj.id == selectedObjectId;
    final isInlineEditing =
        editable &&
        obj.id == inlineEditingObjectId &&
        inlineTextController != null;

    final left = obj.x * scale;
    final top = obj.y * scale;
    final w = math.max(20.0, obj.width * scale);
    final h = math.max(16.0, obj.height * scale);

    Widget child = _buildObjectContent(context, obj, scale, isInlineEditing);

    if (obj.rotationDeg.abs() > 0.01) {
      child = Transform.rotate(
        angle: obj.rotationDeg * math.pi / 180.0,
        child: child,
      );
    }

    if (editable) {
      child = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (inlineEditingObjectId != null &&
              inlineEditingObjectId != obj.id) {
            onCommitInlineTextEdit?.call();
          }
          if (obj.type == SlideObjectType.textBox && isSelected) {
            onStartInlineTextEdit?.call(obj);
          } else {
            onSelectObject?.call(obj.id);
          }
        },
        onDoubleTap: obj.type == SlideObjectType.textBox
            ? () {
                onSelectObject?.call(obj.id);
                onStartInlineTextEdit?.call(obj);
              }
            : null,
        onPanStart: (_) {
          onSelectObject?.call(obj.id);
          onGestureStart?.call();
        },
        onPanUpdate: (details) {
          if (scale <= 0) return;
          onMoveObject?.call(
            obj.id,
            details.delta.dx / scale,
            details.delta.dy / scale,
          );
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(child: child),
            if (isSelected)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: JmEditorTheme.forestGreen,
                        width: 1.6,
                      ),
                    ),
                  ),
                ),
              ),
            if (isSelected && !isInlineEditing)
              Positioned(
                right: -8,
                bottom: -8,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => onGestureStart?.call(),
                  onPanUpdate: (details) {
                    if (scale <= 0) return;
                    onResizeObject?.call(
                      obj.id,
                      details.delta.dx / scale,
                      details.delta.dy / scale,
                    );
                  },
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: JmEditorTheme.forestGreen,
                        width: 2,
                      ),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 3),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Positioned(
      key: ValueKey('slide_obj_${slide.id}_${obj.id}'),
      left: left,
      top: top,
      width: w,
      height: h,
      child: child,
    );
  }

  Widget _buildObjectContent(
    BuildContext context,
    SlideObject obj,
    double scale,
    bool isInlineEditing,
  ) {
    switch (obj.type) {
      case SlideObjectType.textBox:
        final scaledFont = (obj.fontSize * scale).clamp(6.0, 96.0);
        final style = TextStyle(
          fontFamily: obj.fontFamily,
          fontSize: scaledFont,
          fontWeight: obj.bold ? FontWeight.w700 : FontWeight.w400,
          fontStyle: obj.italic ? FontStyle.italic : FontStyle.normal,
          decoration: obj.underline
              ? TextDecoration.underline
              : TextDecoration.none,
          color: obj.textColor,
          height: obj.lineSpacing,
        );

        if (isInlineEditing) {
          return Container(
            color: Colors.white.withValues(alpha: 0.92),
            padding: EdgeInsets.all((4 * scale).clamp(1.0, 8.0)),
            child: TextField(
              controller: inlineTextController,
              focusNode: inlineFocusNode,
              autofocus: true,
              maxLines: null,
              textAlign: obj.textAlign,
              style: style,
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              onSubmitted: (_) => onCommitInlineTextEdit?.call(),
            ),
          );
        }

        final displayText = obj.bulleted ? _formatBullets(obj.text) : obj.text;
        return Padding(
          padding: EdgeInsets.all((4 * scale).clamp(1.0, 8.0)),
          child: Text(
            displayText,
            textAlign: obj.textAlign,
            style: style,
            overflow: TextOverflow.fade,
          ),
        );

      case SlideObjectType.image:
        if (obj.imageBytes != null && obj.imageBytes!.isNotEmpty) {
          return Image.memory(
            obj.imageBytes!,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _imageFallback(),
          );
        }
        return _imageFallback();

      case SlideObjectType.shape:
        return CustomPaint(
          painter: _SlideShapePainter(
            kind: obj.shapeKind,
            fillColor: obj.fillColor,
            borderColor: obj.borderColor,
            borderWidth: (obj.borderWidth * scale).clamp(0.8, 8.0),
          ),
        );

      case SlideObjectType.table:
        return _buildTable(obj, scale);
    }
  }

  Widget _imageFallback() {
    return Container(
      color: const Color(0xFFF1F5F9),
      alignment: Alignment.center,
      child: const Icon(
        Icons.image_outlined,
        color: Color(0xFF94A3B8),
        size: 28,
      ),
    );
  }

  Widget _buildTable(SlideObject obj, double scale) {
    if (obj.tableRows.isEmpty) {
      return const SizedBox.shrink();
    }
    final fontSize = (12.0 * scale).clamp(5.0, 22.0);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: obj.borderColor,
          width: (1.0 * scale).clamp(0.5, 2.5),
        ),
      ),
      child: Column(
        children: [
          for (var r = 0; r < obj.tableRows.length; r++)
            Expanded(
              child: Row(
                children: [
                  for (var c = 0; c < obj.tableRows[r].length; c++)
                    Expanded(
                      child: GestureDetector(
                        onTap: editable && onEditTableCell != null
                            ? () {
                                onSelectObject?.call(obj.id);
                                onEditTableCell!(obj, r, c);
                              }
                            : null,
                        child: Container(
                          alignment: Alignment.centerLeft,
                          padding: EdgeInsets.symmetric(
                            horizontal: (4 * scale).clamp(1.0, 8.0),
                            vertical: (2 * scale).clamp(0.5, 4.0),
                          ),
                          decoration: BoxDecoration(
                            color: r == 0
                                ? const Color(0xFFECFDF5)
                                : (r.isOdd
                                      ? Colors.white
                                      : const Color(0xFFF8FAFC)),
                            border: Border.all(
                              color: obj.borderColor,
                              width: (0.6 * scale).clamp(0.3, 1.5),
                            ),
                          ),
                          child: Text(
                            obj.tableRows[r][c],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: fontSize,
                              fontWeight: r == 0
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _formatBullets(String raw) {
    if (raw.trim().isEmpty) return raw;
    return raw
        .split('\n')
        .map((line) {
          final t = line.trim();
          if (t.isEmpty) return line;
          if (t.startsWith('•') || t.startsWith('- ')) return line;
          return '• $line';
        })
        .join('\n');
  }
}

class _SlideShapePainter extends CustomPainter {
  final SlideShapeKind kind;
  final Color? fillColor;
  final Color borderColor;
  final double borderWidth;

  _SlideShapePainter({
    required this.kind,
    required this.fillColor,
    required this.borderColor,
    required this.borderWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final fillPaint = fillColor != null
        ? (Paint()
            ..color = fillColor!
            ..style = PaintingStyle.fill)
        : null;
    final strokePaint = Paint()
      ..color = borderColor
      ..strokeWidth = borderWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    switch (kind) {
      case SlideShapeKind.rectangle:
        if (fillPaint != null) canvas.drawRect(rect, fillPaint);
        canvas.drawRect(rect, strokePaint);
        break;
      case SlideShapeKind.roundedRect:
        final rrect = RRect.fromRectAndRadius(
          rect,
          Radius.circular(math.min(size.width, size.height) * 0.14),
        );
        if (fillPaint != null) canvas.drawRRect(rrect, fillPaint);
        canvas.drawRRect(rrect, strokePaint);
        break;
      case SlideShapeKind.ellipse:
        if (fillPaint != null) canvas.drawOval(rect, fillPaint);
        canvas.drawOval(rect, strokePaint);
        break;
      case SlideShapeKind.line:
        final y = size.height / 2;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), strokePaint);
        break;
      case SlideShapeKind.arrow:
        final y = size.height / 2;
        final endX = size.width;
        canvas.drawLine(Offset(0, y), Offset(endX, y), strokePaint);
        final head = math.min(14.0, size.width * 0.22);
        canvas.drawLine(
          Offset(endX - head, y - head * 0.6),
          Offset(endX, y),
          strokePaint,
        );
        canvas.drawLine(
          Offset(endX - head, y + head * 0.6),
          Offset(endX, y),
          strokePaint,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _SlideShapePainter oldDelegate) {
    return kind != oldDelegate.kind ||
        fillColor != oldDelegate.fillColor ||
        borderColor != oldDelegate.borderColor ||
        borderWidth != oldDelegate.borderWidth;
  }
}
