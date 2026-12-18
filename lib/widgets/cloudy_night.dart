import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'soulstream_logo.dart';

/// A single clock drives the lake, cloud banks and the existing launcher mark.
/// The surrounding banner owns visibility and reduced motion.
class CloudyNightScene extends StatelessWidget {
  const CloudyNightScene(
      {super.key, required this.phase, required this.topInset});
  final Animation<double> phase;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (_, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final size = math.min(w * .264, (h - topInset) * .69);
          final foot = h - (h - topInset) * .116;
          return Stack(clipBehavior: Clip.hardEdge, children: [
            Positioned.fill(
              child: CustomPaint(painter: _Lake(phase, topInset, size)),
            ),
            Positioned(
              left: w * .803 - size / 2,
              top: foot - size * .726,
              child: AnimatedBuilder(
                animation: phase,
                child: RepaintBoundary(
                  child: SoulStreamLogo(size: size, mood: SoulMascotMood.calm),
                ),
                builder: (_, child) {
                  // Pivot at the hem so the contact point stays on the bank.
                  final angle = phase.value * math.pi * 2;
                  final nod = (.5 - .5 * math.cos(angle * 5));
                  const anchor = Alignment(0, .452);
                  return Transform.rotate(
                    alignment: anchor,
                    angle: -.048 * nod,
                    child: Transform.scale(
                      alignment: anchor,
                      scaleX: 1,
                      scaleY: 1 - .047 * nod * nod,
                      child: child,
                    ),
                  );
                },
              ),
            ),
          ]);
        }),
      ),
    );
  }
}

/// Small periodic details only. Their geometry stays anchored between frames.
class CloudyNightMotion {
  const CloudyNightMotion._();

  static double starAlpha(double angle, double seed, double base) {
    final change = seed < .74 ? 0.0 : .065 * math.sin(angle + seed * 9);
    return (base + change).clamp(0.0, 1.0).toDouble();
  }

  static double grassBend(double angle, double shoreX, double length) =>
      math.sin(angle * 2 - shoreX * 14) * math.min(1.8, length * .15);

  static double fireflyGlow(double angle, double seed) {
    final pulse = .5 + .5 * math.sin(angle * 2 + seed * 11);
    return .24 + .56 * pulse * pulse;
  }
}

class _Lake extends CustomPainter {
  _Lake(this.phase, this.inset, this.logoSize) : super(repaint: phase);
  final Animation<double> phase;
  final double inset;
  final double logoSize;

  // Fixed points prevent flicker. Time is periodic for every moving layer.
  static final _points = List.generate(168, (i) {
    final r = math.Random(i * 571 + 57);
    return (x: r.nextDouble(), y: r.nextDouble(), z: r.nextDouble());
  });

  @override
  void paint(Canvas c, Size size) {
    final w = size.width;
    final height = size.height;
    final h = height - inset;
    if (h <= 0 || w <= 0) return;
    final t = phase.value * 2 * math.pi;
    final moon = Offset(.556 * w, inset + .244 * h);
    final horizon = inset + .608 * h;
    final radius = math.min(.043 * w, .117 * h);
    final ink = Paint();
    void fill(Rect rect, List<Color> colors) {
      c.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
            ).createShader(rect));
    }

    fill(Rect.fromLTRB(0, 0, w, horizon + 1), const [
      Color(0xff060e29),
      Color(0xff132958),
      Color(0xff315799),
      Color(0xff96b3da)
    ]);
    for (final p in _points.take(58)) {
      c.drawCircle(Offset(p.x * w, p.y * horizon * .8), .23 + p.z * .54,
          ink..color = Colors.white.withValues(
            alpha: CloudyNightMotion.starAlpha(t, p.z, .14 + p.z * .52),
          ));
    }
    c.drawCircle(
        moon,
        radius * 6,
        Paint()
          ..shader = const RadialGradient(
            colors: [
              Color(0xffd9faff),
              Color(0x7987c9ff),
              Color(0x252f86df),
              Color(0x002f86df)
            ],
            stops: [0, .18, .6, 1],
          ).createShader(Rect.fromCircle(center: moon, radius: radius * 6)));
    c.drawCircle(moon, radius, ink..color = const Color(0xffe5f9ff));
    for (final p in _points.take(16)) {
      final d = Offset((p.x - .5) * 1.55, (p.y - .5) * 1.55);
      if (d.distance < .78) {
        c.drawCircle(moon + d * radius, radius * (.05 + p.z * .13),
            ink..color = const Color(0x1683a9d6));
      }
    }

    // Long, tapered silhouettes with a fine band of light on the cloud tops.
    void cloud(
        double x, double y, double width, double depth, Color rim, Color base) {
      c.save();
      c.translate(x, y);
      c.scale(width / 200, depth / 48);
      final cloud = Path()
        ..moveTo(0, 43)
        ..cubicTo(11, 39, 18, 42, 27, 35)
        ..cubicTo(34, 27, 45, 23, 56, 26)
        ..cubicTo(66, 8, 79, 9, 86, 11)
        ..cubicTo(103, -8, 129, 0, 139, 22)
        ..cubicTo(154, 17, 167, 25, 171, 34)
        ..cubicTo(185, 39, 194, 38, 200, 41)
        ..cubicTo(142, 48, 53, 49, 0, 43)
        ..close();
      c.drawPath(
          cloud,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [rim, base, base.withValues(alpha: base.a * .68)],
              stops: const [0, .38, 1],
            ).createShader(const Rect.fromLTWH(0, 0, 200, 48)));
      c.restore();
    }

    final drift = w * .048 * math.sin(t);
    cloud(w * .04 + drift, inset + h * .145, w * .48, h * .21,
        const Color(0xff7193cc), const Color(0xff304e89));
    cloud(w * .59 + drift, inset + h * .097, w * .6, h * .286,
        const Color(0xff7193cb), const Color(0xff20396c));
    cloud(w * .34 + drift * .68, inset + h * .309, w * .38, h * .073,
        const Color(0xb3c8e8fe), const Color(0x94658dc1));
    cloud(-w * .225 + drift * 1.6, inset - h * .071, w * .63, h * .438,
        const Color(0xff345088), const Color(0xff13285a));
    cloud(w * .65 + drift * 1.35, inset + h * .23, w * .54, h * .218,
        const Color(0xff5175aa), const Color(0xff1e3864));
    cloud(w * .05 + drift * 1.35, inset + h * .331, w * .43, h * .131,
        const Color(0xff5074ae), const Color(0xff243e77));

    // Overlapping ridges recede towards the moonlit gap in the centre.
    for (var layer = 0; layer < 3; layer++) {
      final path = Path()..moveTo(0, horizon);
      for (var i = 0; i <= 104; i++) {
        final x = i / 104;
        final distance = (x - .556).abs();
        final elevation = .137 -
            layer * .054 +
            distance *
                (.27 +
                    .093 * math.cos(x * 23 + layer * 4) +
                    .034 * math.sin(x * 61)) +
            .012 * math.sin(34 * x + 2 * layer) +
            .015 * _points[i].x;
        path.lineTo(x * w, horizon - h * elevation);
      }
      path.lineTo(w, horizon);
      c.drawPath(
          path..close(),
          ink
            ..color = const [
              Color(0xff496a9e),
              Color(0xff284977),
              Color(0xff152e56)
            ][layer]);
    }

    fill(Rect.fromLTRB(0, horizon, w, height), const [
      Color(0xff578abd),
      Color(0xff2c5892),
      Color(0xff142e5b),
      Color(0xff0a1634)
    ]);
    ink
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < _points.length; i++) {
      final p = _points[i];
      final light = i < 45;
      final depth = light ? i / 45 : p.y;
      final wave = math.sin(4 * t - 22 * depth + p.x * 4);
      final x = light
          ? moon.dx + ((p.x - .5) * (.062 + .14 * depth) + wave * .009) * w
          : w * p.x + 3 * wave;
      final y = horizon + 1 + (height - horizon) * depth + wave * .48;
      final r = light
          ? (1 - depth * .61) * (1.7 + p.z * w * .044)
          : 1 + p.z * w * .027;
      final alpha =
          light ? (.55 + .16 * wave) * (1 - depth * .89) : .044 + .13 * p.z;
      ink
        ..color = const Color(0xffd6f6ff).withValues(alpha: alpha)
        ..strokeWidth = light ? 1.17 + .7 * p.z : .45 + depth * .53;
      c.drawLine(Offset(x - r, y), Offset(x + r, y + .18 * wave), ink);
    }
    ink.style = PaintingStyle.fill;

    // Dark shore, moonlit grass shelf and a few reeds in silhouette.
    double bank(double x) =>
        height -
        h *
            (.092 +
                .087 * (2 / (1 + math.exp((.668 - x) * 22)) - 1) +
                .011 * math.sin(x * 28) +
                .083 * math.max(0, x - .84));
    final land = Path()..moveTo(.53 * w, height);
    for (var i = 53; i <= 100; i++) {
      land.lineTo(w * i / 100, bank(i / 100));
    }
    land
      ..lineTo(w, height)
      ..close();
    c.drawPath(
        land,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xff4c838d),
              Color(0xff295d6b),
              Color(0xff10273c),
              Color(0xff050d20)
            ],
          ).createShader(land.getBounds()));
    var fireflies = 0;
    for (final p in _points) {
      final x = .61 + .39 * p.x;
      final y = bank(x);
      final tall = (x - .803).abs() > .11;
      final length = (tall ? 12 : 4) * p.z + .6;
      final a = Offset(x * w, y + 1);
      final bend = tall ? CloudyNightMotion.grassBend(t, x, length) : 0.0;
      final b = a + Offset((p.y - .5) * length + bend, -length);
      final blade = Path()
        ..moveTo(a.dx - 1, a.dy)
        ..quadraticBezierTo(a.dx - .6 + bend * .17, a.dy - length * .45, b.dx, b.dy)
        ..quadraticBezierTo(a.dx + .7 + bend * .17, a.dy - length * .45, a.dx + .7, a.dy);
      c.drawPath(
          blade,
          ink
            ..color =
                p.y > .66 ? const Color(0xff649ba4) : const Color(0xff20465a));
      if (tall && p.z > .87 && fireflies < 5) {
        fireflies++;
        final glow = CloudyNightMotion.fireflyGlow(t, p.y);
        final point = a + Offset(
          (p.y - .5) * 8 + .65 * math.sin(t + p.x * 8),
          -length - 2.5 - p.x * 4,
        );
        c.drawCircle(point, 2.5,
            ink..color = const Color(0xfff8d592).withValues(alpha: glow * .15));
        c.drawCircle(point, .78,
            ink..color = const Color(0xfff8d592).withValues(alpha: glow));
      }
    }
    final shade = Offset(w * .803, height - h * .116);
    c.drawOval(
        Rect.fromCenter(
            center: shade, width: logoSize * .54, height: logoSize * .082),
        Paint()
          ..color = const Color(0xc6040d23)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.8));

    // Blend this preview into Home's existing black shelf background.
    final fadeHeight = math.min(28.0, h * .22);
    fill(
      Rect.fromLTRB(0, height - fadeHeight, w, height),
      const [Color(0x00000000), Colors.black],
    );

    // Reserve contrast for the unchanged weather summary and headline.
    c.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = const LinearGradient(
            colors: [
              Color(0xe0040d24),
              Color(0xc106122c),
              Color(0x7106122c),
              Color(0x0006122c)
            ],
            stops: [0, .26, .435, .535],
          ).createShader(Offset.zero & size));
  }

  @override
  bool shouldRepaint(_Lake old) =>
      old.phase != phase || old.inset != inset || old.logoSize != logoSize;
}
