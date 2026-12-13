import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Official Google "G" Logo rendered cleanly via CustomPainter.
/// Strictly follows Google Identity visual brand standards:
/// - Red: #EA4335
/// - Yellow: #FBBC05
/// - Green: #34A853
/// - Blue: #4285F4
class GoogleLogo extends StatelessWidget {
  final double size;

  const GoogleLogo({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size(size, size), painter: _GoogleLogoPainter());
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double radius = w / 2;
    final center = Offset(w / 2, h / 2);
    final strokeWidth = w * 0.20;

    final rect = Rect.fromCircle(
      center: center,
      radius: radius - strokeWidth / 2,
    );

    final bluePaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    final greenPaint = Paint()
      ..color = const Color(0xFF34A853)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    final yellowPaint = Paint()
      ..color = const Color(0xFFFBBC05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    final redPaint = Paint()
      ..color = const Color(0xFFEA4335)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    // Draw the 4 colored arcs
    // 1. Blue arc: from -45 deg to 45 deg (right side)
    canvas.drawArc(rect, -math.pi / 4, math.pi / 2, false, bluePaint);

    // 2. Green arc: from 45 deg to 135 deg (bottom)
    canvas.drawArc(rect, math.pi / 4, math.pi / 2, false, greenPaint);

    // 3. Yellow arc: from 135 deg to 225 deg (left)
    canvas.drawArc(rect, 3 * math.pi / 4, math.pi / 2, false, yellowPaint);

    // 4. Red arc: from 225 deg to 315 deg (top)
    canvas.drawArc(rect, 5 * math.pi / 4, math.pi / 2, false, redPaint);

    // 5. Blue horizontal center bar inside the G
    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;

    final barRect = Rect.fromLTWH(
      center.dx - strokeWidth * 0.2,
      center.dy - strokeWidth / 2,
      radius + strokeWidth * 0.2,
      strokeWidth,
    );
    canvas.drawRect(barRect, barPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
