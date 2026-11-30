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
    final sx = size.width / 512.0;
    final sy = size.height / 512.0;
    canvas.save();
    canvas.scale(sx, sy);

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

    // Big cloud (#ffffff)
    final cloudPaint = Paint()..color = Colors.white;
    canvas.drawCircle(const Offset(150, 260), 90, cloudPaint);
    canvas.drawCircle(const Offset(250, 190), 110, cloudPaint);
    canvas.drawCircle(const Offset(365, 250), 95, cloudPaint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(60, 240, 392, 110),
        const Radius.circular(55),
      ),
      cloudPaint,
    );

    // 7 Big sound wave bars (#ff6b6b -> #4ecdc4)
    final barPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(256, 130),
        const Offset(256, 320),
        const [Color(0xFFFF6B6B), Color(0xFF4ECDC4)],
      );
    const bars = [
      Rect.fromLTWH(117, 250, 26, 70),
      Rect.fromLTWH(159, 200, 26, 120),
      Rect.fromLTWH(201, 155, 26, 165),
      Rect.fromLTWH(243, 130, 26, 190),
      Rect.fromLTWH(285, 170, 26, 150),
      Rect.fromLTWH(327, 220, 26, 100),
      Rect.fromLTWH(369, 260, 26, 60),
    ];
    for (final rect in bars) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(13)),
        barPaint,
      );
    }

    // 5 Big rain drops
    final rainPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(128, 378), const Offset(112, 433), rainPaint);
    canvas.drawLine(const Offset(196, 378), const Offset(180, 453), rainPaint);
    canvas.drawLine(const Offset(264, 378), const Offset(248, 468), rainPaint);
    canvas.drawLine(const Offset(332, 378), const Offset(316, 448), rainPaint);
    canvas.drawLine(const Offset(400, 378), const Offset(384, 428), rainPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
