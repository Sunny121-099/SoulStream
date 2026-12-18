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

  static bool backdropEnabled(LiquidGlassTreatment treatment, {
    required bool performance,
  }) =>
      treatment == original || (treatment == glass && !performance);

  static const dockTint = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x9A17191D), Color(0x9F141519)],
  );

  // A single backdrop sample sits under this wash. A lighter top edge and
  // darker body make frosting feather into the scrolling page. No second
  // backdrop pass or animated shaders are used.
  static const progressiveDockTint = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x771B1D23), Color(0xAA17191D), Color(0xC3131417)],
    stops: [0, .48, 1],
  );

  static const fastDockTint = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xB31A1C22), Color(0xCF141519)],
  );

  static const fastProgressiveDockTint = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x9A1A1C22), Color(0xC417191D), Color(0xD8141519)],
    stops: [0, .48, 1],
  );

  static LinearGradient dockSurface({
    required bool progressive,
    required bool performance,
  }) =>
      performance
          ? (progressive ? fastProgressiveDockTint : fastDockTint)
          : (progressive ? progressiveDockTint : dockTint);

  static const cardTint = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xC425272D), Color(0xE01A1B1F), Color(0xC2222429)],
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
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.67 * strength),
          const Color(0xFFE8F0FF).withValues(alpha: 0.26 * strength),
          Colors.white.withValues(alpha: 0.09 * strength),
          Colors.white.withValues(alpha: 0.38 * strength),
        ],
        stops: const [0, .30, .70, 1],
      ).createShader(rect);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)), paint);
  }

  @override
  bool shouldRepaint(_LiquidGlassRimPainter old) =>
      old.radius != radius || old.strength != strength;
}
