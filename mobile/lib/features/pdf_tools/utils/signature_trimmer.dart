import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Helper utility to trim empty transparent margins from drawn signature strokes
/// and export a clean, high-resolution transparent-background PNG.
class SignatureTrimmer {
  /// Converts raw drawing points into a cropped transparent PNG.
  /// Points can contain nulls as stroke segment delimiters.
  static Future<Uint8List?> renderTrimmedSignaturePng({
    required List<Offset?> points,
    required Color strokeColor,
    double strokeWidth = 3.5,
    double padding = 12.0,
  }) async {
    final validPoints = points.whereType<Offset>().toList();
    if (validPoints.length < 2) return null;

    // 1. Calculate bounding box of all strokes
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;

    for (final p in validPoints) {
      minX = min(minX, p.dx);
      minY = min(minY, p.dy);
      maxX = max(maxX, p.dx);
      maxY = max(maxY, p.dy);
    }

    final strokeBoundingWidth = maxX - minX;
    final strokeBoundingHeight = maxY - minY;

    if (strokeBoundingWidth <= 1 || strokeBoundingHeight <= 1) {
      return null;
    }

    // 2. Add padding to avoid clipping the rounded stroke caps
    final targetWidth = (strokeBoundingWidth + (padding * 2)).ceilToDouble();
    final targetHeight = (strokeBoundingHeight + (padding * 2)).ceilToDouble();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, targetWidth, targetHeight),
    );

    final paint = Paint()
      ..color = strokeColor
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    // 3. Shift coordinates so bounding box starts at (padding, padding)
    final offsetX = -minX + padding;
    final offsetY = -minY + padding;

    for (int i = 0; i < points.length - 1; i++) {
      final p1 = points[i];
      final p2 = points[i + 1];
      if (p1 != null && p2 != null) {
        canvas.drawLine(
          Offset(p1.dx + offsetX, p1.dy + offsetY),
          Offset(p2.dx + offsetX, p2.dy + offsetY),
          paint,
        );
      }
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(
      targetWidth.toInt(),
      targetHeight.toInt(),
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  /// Renders a typed signature string into a high-resolution cropped transparent PNG.
  static Future<Uint8List?> renderTypedSignaturePng({
    required String typedText,
    required Color inkColor,
    double fontSize = 44.0,
    double padding = 14.0,
  }) async {
    final clean = typedText.trim();
    if (clean.isEmpty) return null;

    final painter = TextPainter(
      text: TextSpan(
        text: clean,
        style: TextStyle(
          color: inkColor,
          fontSize: fontSize,
          fontStyle: FontStyle.italic,
          fontWeight: FontWeight.w600,
          fontFamily: 'serif',
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final targetWidth = (painter.width + padding * 2).ceilToDouble();
    final targetHeight = (painter.height + padding * 2).ceilToDouble();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, targetWidth, targetHeight),
    );
    painter.paint(canvas, Offset(padding, padding));

    final picture = recorder.endRecording();
    final image = await picture.toImage(
      targetWidth.toInt(),
      targetHeight.toInt(),
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }
}
