import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../services/app_preferences.dart';
import 'glass_lens_backdrop.dart';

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

  static const fastDockTint = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xB31A1C22), Color(0xCF141519)],
  );

  static bool hasLens(LiquidGlassTreatment treatment, {required bool performance}) =>
      treatment == glass && !performance && GlassLensBackdrop.supported;

  static const _lensDockTint = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x68161A21), Color(0x8A111318)],
  );

  static LinearGradient dockSurface({required bool performance}) =>
      performance ? fastDockTint :
      hasLens(glass, performance: false) ? _lensDockTint : dockTint;

  static const cardTint = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xC425272D), Color(0xE01A1B1F), Color(0xC2222429)],
  );
}

/// A real spatial backdrop taper within the dock/mini-player clip. The first
/// strip is clear, then disjoint strips gradually increase blur strength.
/// A shared key lets the renderer sample the same underlying page; each pixel
/// receives at most one filter. Both Flutter rendering backends can use this.
class LiquidGlassBackdrop extends StatelessWidget {
  const LiquidGlassBackdrop({
    super.key,
    required this.treatment,
    required this.progressive,
    required this.performance,
    required this.sigma,
    required this.originalSigma,
    this.lens = false,
    required this.child,
  });

  final LiquidGlassTreatment treatment;
  final bool progressive;
  final bool performance;
  final double sigma;
  final double originalSigma;
  final bool lens;
  final Widget child;

  // (start, end, weight) are local vertical fractions. Leave a small clear
  // rim and constrain the expensive full blur to the body's rounded clip.
  static const _fullBands = <(double, double, double)>[
    (.065, .15, .18),
    (.15, .26, .36),
    (.26, .39, .63),
    (.39, 1, 1),
  ];
  static const _fastBands = <(double, double, double)>[
    (.10, .28, .17),
    (.28, 1, .40),
  ];

  @override
  Widget build(BuildContext context) {
    final Widget? backdrop;
    if (treatment == LiquidGlassTreatment.glass && progressive) {
      backdrop = BackdropGroup(
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (final (start, end, strength) in performance ? _fastBands : _fullBands)
              ClipRect(
                clipper: _GlassBandClipper(start, end),
                child: BackdropFilter.grouped(
                  filter: ImageFilter.blur(
                    sigmaX: sigma * strength,
                    sigmaY: sigma * strength,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
          ],
        ),
      );
    } else if (LiquidGlassTreatment.backdropEnabled(
      treatment, performance: performance,
    )) {
      final radius = treatment == LiquidGlassTreatment.original
          ? originalSigma : sigma;
      backdrop = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: radius, sigmaY: radius),
        child: const SizedBox.expand(),
      );
    } else {
      backdrop = null;
    }
    return Stack(
      fit: StackFit.passthrough,
      children: [
        if (lens && LiquidGlassTreatment.hasLens(treatment, performance: performance))
          Positioned.fill(
            child: IgnorePointer(
              child: GlassLensBackdrop(
                progressive: progressive,
                fallback: backdrop ?? const SizedBox.expand(),
              ),
            ),
          )
        else if (backdrop != null)
          Positioned.fill(child: IgnorePointer(child: backdrop)),
        child,
      ],
    );
  }
}

class _GlassBandClipper extends CustomClipper<Rect> {
  const _GlassBandClipper(this.start, this.end);

  final double start;
  final double end;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, size.height * start, size.width, size.height * end);

  @override
  bool shouldReclip(_GlassBandClipper oldClipper) =>
      oldClipper.start != start || oldClipper.end != end;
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
