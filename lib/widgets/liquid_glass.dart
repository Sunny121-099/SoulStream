import 'package:flutter/material.dart';

import '../services/app_preferences.dart';

enum LiquidGlassTreatment {
  original,
  glass,
  opaque;

  static LiquidGlassTreatment resolve({
    required bool enabled,
    required bool highContrast,
  }) {
    if (!enabled) return original;
    return highContrast ? opaque : glass;
  }

  static LiquidGlassTreatment of(BuildContext context) => resolve(
        enabled: AppPreferences.instance.liquidGlass,
        // The material is static. Reduce Motion does not turn glass off.
        highContrast: MediaQuery.highContrastOf(context),
      );

  static const dockTint = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xAE52647A), Color(0x70131C2D), Color(0x9B24364D)],
    stops: [0.0, 0.48, 1.0],
  );

  static const cardTint = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xA0364254), Color(0xAE1A2230), Color(0x8B222E40)],
  );
}

class LiquidGlassRim extends StatelessWidget {
  const LiquidGlassRim({super.key, required this.radius, this.strength = 1});

  final double radius;
  final double strength;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: CustomPaint(painter: _LiquidGlassRimPainter(radius, strength)),
      );
}

class _LiquidGlassRimPainter extends CustomPainter {
  const _LiquidGlassRimPainter(this.radius, this.strength);

  final double radius;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 2 || size.height < 2 || strength <= 0) return;
    final rect = (Offset.zero & size).deflate(0.8);
    final radius = this.radius.clamp(0.0, rect.shortestSide / 2).toDouble();
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.67 * strength),
          const Color(0xFFE8F0FF).withValues(alpha: 0.26 * strength),
          const Color(0xFF91B7ED).withValues(alpha: 0.10 * strength),
          const Color(0xFFBDDCFF).withValues(alpha: 0.41 * strength),
        ],
        stops: const [0, .30, .70, 1],
      ).createShader(rect);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)), paint);
  }

  @override
  bool shouldRepaint(_LiquidGlassRimPainter old) =>
      old.radius != radius || old.strength != strength;
}
