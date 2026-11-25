import 'package:flutter/material.dart';

import 'package:vertexdoxs/core/theme/ai_agent_theme.dart';

/// Friendly Vertex Docs AI Robot Illustration.
///
/// Custom-crafted native vector illustration matching the official
/// Vertex Docs green-and-white theme with glowing antennas, expressive eyes,
/// Vertex shield crest, and floating document particle accents.
class VertexAiRobotIllustration extends StatefulWidget {
  final double size;
  final bool animate;

  const VertexAiRobotIllustration({
    super.key,
    this.size = 110,
    this.animate = true,
  });

  @override
  State<VertexAiRobotIllustration> createState() =>
      _VertexAiRobotIllustrationState();
}

class _VertexAiRobotIllustrationState extends State<VertexAiRobotIllustration>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _floatAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );

    _floatAnimation = Tween<double>(
      begin: -4.0,
      end: 4.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

    if (widget.animate) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _floatAnimation,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(0, widget.animate ? _floatAnimation.value : 0),
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Ambient Glow Behind Robot
                Container(
                  width: widget.size * 0.85,
                  height: widget.size * 0.85,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AiAgentTheme.brightGreen.withValues(alpha: 0.35),
                        blurRadius: widget.size * 0.4,
                        spreadRadius: widget.size * 0.1,
                      ),
                    ],
                  ),
                ),

                // Custom Painted Robot
                CustomPaint(
                  size: Size(widget.size, widget.size),
                  painter: _RobotCustomPainter(
                    bounceOffset: widget.animate ? _floatAnimation.value : 0,
                  ),
                ),

                // Floating Document Badge (Right Side)
                Positioned(
                  right: widget.size * 0.04,
                  bottom: widget.size * 0.22,
                  child: Container(
                    padding: EdgeInsets.all(widget.size * 0.05),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.description_rounded,
                      color: AiAgentTheme.primaryGreen,
                      size: widget.size * 0.16,
                    ),
                  ),
                ),

                // Floating Sparkle (Top Left)
                Positioned(
                  left: widget.size * 0.08,
                  top: widget.size * 0.15,
                  child: Icon(
                    Icons.auto_awesome,
                    color: AiAgentTheme.brightGreen,
                    size: widget.size * 0.15,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RobotCustomPainter extends CustomPainter {
  final double bounceOffset;

  _RobotCustomPainter({required this.bounceOffset});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final paintWhite = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final paintShadow = Paint()
      ..color = const Color(0x18000000)
      ..style = PaintingStyle.fill;

    // 1. Antenna
    final antennaPaint = Paint()
      ..color = const Color(0xFFDCE9E1)
      ..strokeWidth = w * 0.035
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(
      Offset(w * 0.5, h * 0.28),
      Offset(w * 0.5, h * 0.14),
      antennaPaint,
    );

    // Antenna Glowing Tip (Emerald / Bright Green)
    final tipGlow = Paint()
      ..color = AiAgentTheme.brightGreen.withValues(alpha: 0.5)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.04);
    canvas.drawCircle(Offset(w * 0.5, h * 0.13), w * 0.08, tipGlow);

    final tipBall = Paint()
      ..shader =
          const RadialGradient(colors: [Colors.white, AiAgentTheme.brightGreen])
              .createShader(
                Rect.fromCircle(
                  center: Offset(w * 0.5, h * 0.13),
                  radius: w * 0.06,
                ),
              );
    canvas.drawCircle(Offset(w * 0.5, h * 0.13), w * 0.055, tipBall);

    // 2. Head (Rounded Capsule)
    final headRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.42),
        width: w * 0.58,
        height: h * 0.38,
      ),
      Radius.circular(w * 0.18),
    );

    // Subtle head shadow
    canvas.drawRRect(headRect.shift(Offset(0, w * 0.03)), paintShadow);
    canvas.drawRRect(headRect, paintWhite);

    // 3. Ear muffs / side ports
    final earPaint = Paint()
      ..shader = const LinearGradient(
        colors: [AiAgentTheme.deepEmerald, AiAgentTheme.primaryGreen],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    // Left Ear
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.20, h * 0.42),
          width: w * 0.08,
          height: h * 0.18,
        ),
        Radius.circular(w * 0.04),
      ),
      earPaint,
    );

    // Right Ear
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.80, h * 0.42),
          width: w * 0.08,
          height: h * 0.18,
        ),
        Radius.circular(w * 0.04),
      ),
      earPaint,
    );

    // 4. Dark Visor Screen
    final visorRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.42),
        width: w * 0.46,
        height: h * 0.24,
      ),
      Radius.circular(w * 0.11),
    );

    final visorPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF0F261B), Color(0xFF07140D)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(visorRect.outerRect);
    canvas.drawRRect(visorRect, visorPaint);

    // 5. Smiling Glowing Eyes (Curved Neon Green Arcs)
    final eyePaint = Paint()
      ..color = AiAgentTheme.brightGreen
      ..strokeWidth = w * 0.042
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // Eye Glow
    final eyeGlow = Paint()
      ..color = AiAgentTheme.brightGreen.withValues(alpha: 0.6)
      ..strokeWidth = w * 0.06
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.02);

    // Left smiling eye arc
    final leftEyePath = Path();
    leftEyePath.moveTo(w * 0.36, h * 0.43);
    leftEyePath.quadraticBezierTo(w * 0.41, h * 0.38, w * 0.46, h * 0.43);
    canvas.drawPath(leftEyePath, eyeGlow);
    canvas.drawPath(leftEyePath, eyePaint);

    // Right smiling eye arc
    final rightEyePath = Path();
    rightEyePath.moveTo(w * 0.54, h * 0.43);
    rightEyePath.quadraticBezierTo(w * 0.59, h * 0.38, w * 0.64, h * 0.43);
    canvas.drawPath(rightEyePath, eyeGlow);
    canvas.drawPath(rightEyePath, eyePaint);

    // Friendly little smile
    final smilePaint = Paint()
      ..color = AiAgentTheme.brightGreen
      ..strokeWidth = w * 0.024
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final smilePath = Path();
    smilePath.moveTo(w * 0.47, h * 0.48);
    smilePath.quadraticBezierTo(w * 0.50, h * 0.51, w * 0.53, h * 0.48);
    canvas.drawPath(smilePath, smilePaint);

    // 6. Body / Torso
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.73),
        width: w * 0.46,
        height: h * 0.26,
      ),
      Radius.circular(w * 0.12),
    );
    canvas.drawRRect(bodyRect.shift(Offset(0, w * 0.02)), paintShadow);
    canvas.drawRRect(bodyRect, paintWhite);

    // Vertex Shield Emblem on Chest
    final shieldPaint = Paint()
      ..shader =
          const LinearGradient(
            colors: [AiAgentTheme.deepEmerald, AiAgentTheme.primaryGreen],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(
            Rect.fromCenter(
              center: Offset(w * 0.5, h * 0.72),
              width: w * 0.2,
              height: h * 0.2,
            ),
          );

    final shieldPath = Path();
    shieldPath.moveTo(w * 0.42, h * 0.67);
    shieldPath.lineTo(w * 0.58, h * 0.67);
    shieldPath.lineTo(w * 0.58, h * 0.74);
    shieldPath.quadraticBezierTo(w * 0.50, h * 0.81, w * 0.50, h * 0.81);
    shieldPath.quadraticBezierTo(w * 0.42, h * 0.74, w * 0.42, h * 0.74);
    shieldPath.close();
    canvas.drawPath(shieldPath, shieldPaint);

    // Inner Star / V shape
    final starPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = w * 0.022
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final starPath = Path();
    starPath.moveTo(w * 0.46, h * 0.71);
    starPath.lineTo(w * 0.50, h * 0.76);
    starPath.lineTo(w * 0.54, h * 0.71);
    canvas.drawPath(starPath, starPaint);
  }

  @override
  bool shouldRepaint(covariant _RobotCustomPainter oldDelegate) {
    return oldDelegate.bounceOffset != bounceOffset;
  }
}
