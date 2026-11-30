import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Vector-accurate Flutter rendering of `assets/soulstream_logo.svg`.
class SoulStreamLogo extends StatelessWidget {
  final double size;

  const SoulStreamLogo({super.key, this.size = 36});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SoulStreamLogoPainter(),
      ),
    );
  }
}

class _SoulStreamLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 512.0;
    canvas.save();
    canvas.scale(s, size.height / 512.0);

    // Background rounded rect (#667eea -> #764ba2)
    final bgPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(512, 512),
        const [Color(0xFF667EEA), Color(0xFF764BA2)],
      );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 512, 512),
        const Radius.circular(112),
      ),
      bgPaint,
    );

    // Cloud (#ffffff)
    final cloudPaint = Paint()..color = Colors.white;
    canvas.drawCircle(const Offset(190, 290), 65, cloudPaint);
    canvas.drawCircle(const Offset(265, 240), 85, cloudPaint);
    canvas.drawCircle(const Offset(345, 285), 62, cloudPaint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(125, 285, 285, 70),
        const Radius.circular(35),
      ),
      cloudPaint,
    );

    // Sound wave bars (#ff6b6b -> #4ecdc4)
    final barPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(256, 230),
        const Offset(256, 330),
        const [Color(0xFFFF6B6B), Color(0xFF4ECDC4)],
      );
    const bars = [
      Rect.fromLTWH(183, 290, 18, 40),
      Rect.fromLTWH(215, 260, 18, 70),
      Rect.fromLTWH(247, 230, 18, 100),
      Rect.fromLTWH(279, 270, 18, 60),
      Rect.fromLTWH(311, 295, 18, 35),
    ];
    for (final rect in bars) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(9)),
        barPaint,
      );
    }

    // Rain drops
    final rainPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.65)
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(205, 385), const Offset(195, 420), rainPaint);
    canvas.drawLine(const Offset(261, 385), const Offset(251, 430), rainPaint);
    canvas.drawLine(const Offset(317, 385), const Offset(307, 420), rainPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
