import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Expression moods for the Soul-with-headphones mascot character.
enum SoulMascotMood {
  calm,
  listening,
  gathering,
  excited,
  cold,
  sunny,
  rainy,
}

/// Iconic SoulStream "Soul Wearing Headphones" logo rendered in vector canvas.
class SoulStreamLogo extends StatelessWidget {
  final double size;
  final SoulMascotMood mood;
  final double phase;
  final Color glowColor;
  final bool showBackdrop;

  const SoulStreamLogo({
    super.key,
    this.size = 36,
    this.mood = SoulMascotMood.listening,
    this.phase = 0.0,
    this.glowColor = const Color(0xFF4ECDC4),
    this.showBackdrop = true,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SoulHeadphonesPainter(
          mood: mood,
          phase: phase,
          glowColor: glowColor,
          showBackdrop: showBackdrop,
        ),
      ),
    );
  }
}

class _SoulHeadphonesPainter extends CustomPainter {
  const _SoulHeadphonesPainter({
    required this.mood,
    required this.phase,
    required this.glowColor,
    required this.showBackdrop,
  });

  final SoulMascotMood mood;
  final double phase;
  final Color glowColor;
  final bool showBackdrop;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 512.0;
    final sy = size.height / 512.0;
    canvas.save();
    canvas.scale(sx, sy);

    if (showBackdrop) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 0, 512, 512),
          const Radius.circular(116),
        ),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0B1028),
              Color(0xFF1F143B),
              Color(0xFF090B16),
            ],
          ).createShader(const Rect.fromLTWH(0, 0, 512, 512)),
      );
    }

    final bob = mood == SoulMascotMood.gathering
        ? math.sin(phase * math.pi * 2) * 10.0
        : math.sin(phase * math.pi * 2) * 4.5;
    final shiverX = mood == SoulMascotMood.cold
        ? math.sin(phase * math.pi * 10) * 4.0
        : 0.0;

    canvas.translate(shiverX, bob);

    // Soft aurora aura behind the Soul character
    final pulse = 0.5 + 0.5 * math.sin(phase * math.pi * 2);
    final auraRadius = 154.0 + pulse * 14.0;
    canvas.drawCircle(
      const Offset(256, 250),
      auraRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            glowColor.withValues(alpha: 0.34),
            const Color(0xFFFF6B8B).withValues(alpha: 0.14),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(center: const Offset(256, 250), radius: auraRadius),
        ),
    );

    // Headphone cushioned headband arch
    canvas.drawArc(
      Rect.fromCenter(center: const Offset(256, 240), width: 228, height: 196),
      math.pi,
      math.pi,
      false,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF8CD3FF), Colors.white, Color(0xFFFF8DA8)],
        ).createShader(const Rect.fromLTWH(130, 128, 252, 120))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 22
        ..strokeCap = StrokeCap.round,
    );

    // Luminous floating Soul spirit silhouette
    final soulPath = Path()
      ..moveTo(256, 162)
      ..cubicTo(308, 162, 340, 198, 340, 248)
      ..cubicTo(340, 296, 348, 340, 328, 362)
      ..quadraticBezierTo(312, 378, 296, 364)
      ..quadraticBezierTo(278, 350, 256, 372)
      ..quadraticBezierTo(234, 350, 216, 364)
      ..quadraticBezierTo(200, 378, 184, 362)
      ..cubicTo(164, 340, 172, 296, 172, 248)
      ..cubicTo(172, 198, 204, 162, 256, 162)
      ..close();

    final bottomTint = mood == SoulMascotMood.cold
        ? const Color(0xFF9EE7FF)
        : mood == SoulMascotMood.sunny
            ? const Color(0xFFFFEAB0)
            : const Color(0xFFCDEEFF);

    canvas.drawPath(
      soulPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, bottomTint],
        ).createShader(const Rect.fromLTWH(168, 162, 176, 214)),
    );

    // Expressive eyes & mouth reactive to mascot state
    final facePaint = Paint()
      ..color = const Color(0xFF151C36)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;

    if (mood == SoulMascotMood.excited) {
      // Joyful star / sparkle eyes
      for (final cx in const [226.0, 286.0]) {
        canvas.drawLine(Offset(cx - 12, 236), Offset(cx + 12, 236), facePaint);
        canvas.drawLine(Offset(cx, 224), Offset(cx, 248), facePaint);
      }
      canvas.drawArc(
        Rect.fromCenter(center: const Offset(256, 260), width: 38, height: 22),
        0.1 * math.pi,
        0.8 * math.pi,
        false,
        facePaint,
      );
    } else if (mood == SoulMascotMood.gathering) {
      // Curious wide eyes + open 'o' wonder mouth
      canvas.drawCircle(const Offset(228, 236), 11, Paint()..color = const Color(0xFF151C36));
      canvas.drawCircle(const Offset(284, 236), 11, Paint()..color = const Color(0xFF151C36));
      canvas.drawCircle(const Offset(232, 232), 4, Paint()..color = Colors.white);
      canvas.drawCircle(const Offset(288, 232), 4, Paint()..color = Colors.white);
      canvas.drawCircle(
        const Offset(256, 268),
        9,
        facePaint..strokeWidth = 7,
      );
    } else {
      // Vibing closed music eyes + relaxed smile
      final leftEye = Path()
        ..moveTo(214, 240)
        ..quadraticBezierTo(228, 224, 242, 240);
      final rightEye = Path()
        ..moveTo(270, 240)
        ..quadraticBezierTo(284, 224, 298, 240);
      final smile = Path()
        ..moveTo(240, 264)
        ..quadraticBezierTo(256, 277, 272, 264);
      canvas.drawPath(leftEye, facePaint);
      canvas.drawPath(rightEye, facePaint);
      canvas.drawPath(smile, facePaint..strokeWidth = 8);
    }

    // Studio Earcups (Left & Right)
    final cupPaint = Paint()..color = const Color(0xFF182038);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(114, 202, 64, 104),
        const Radius.circular(32),
      ),
      cupPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(334, 202, 64, 104),
        const Radius.circular(32),
      ),
      cupPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(126, 220, 34, 68),
        const Radius.circular(17),
      ),
      Paint()..color = const Color(0xFF4ECDC4),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(352, 220, 34, 68),
        const Radius.circular(17),
      ),
      Paint()..color = const Color(0xFFFF6B8B),
    );

    // Levitation ripples beneath the floating spirit
    final wave1 = Path()
      ..moveTo(196, 400)
      ..quadraticBezierTo(256, 418, 316, 400);
    final wave2 = Path()
      ..moveTo(222, 424)
      ..quadraticBezierTo(256, 436, 290, 424);
    canvas.drawPath(
      wave1,
      Paint()
        ..color = const Color(0xAA84D9FF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      wave2,
      Paint()
        ..color = const Color(0x77FF8DA8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SoulHeadphonesPainter old) =>
      old.mood != mood ||
      old.phase != phase ||
      old.glowColor != glowColor ||
      old.showBackdrop != showBackdrop;
}
