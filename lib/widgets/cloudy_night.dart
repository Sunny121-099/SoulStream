import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'soulstream_logo.dart';
import '../models/lake_sky.dart';

/// The short lake/logo clock and the much slower cloud drift share the banner's
/// visibility and reduced-motion policy.
class CloudyNightScene extends StatelessWidget {
  const CloudyNightScene(
      {super.key, required this.phase, required this.topInset,
      this.cloudDrift = const AlwaysStoppedAnimation(0.0),
      this.sky = LakeSky.preview, this.referenceMoon = false});
  final Animation<double> phase;
  final Animation<double> cloudDrift;
  final LakeSky sky;
  final bool referenceMoon;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (_, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final size = math.min(w * .264, (h - topInset) * .69);
          final foot = h - (h - topInset) * .131;
          return Stack(clipBehavior: Clip.hardEdge, children: [
            Positioned.fill(
              child: CustomPaint(painter: _Lake(phase, cloudDrift, sky,
                referenceMoon, topInset, size)),
            ),
            Positioned(
              left: w * .803 - size / 2,
              top: foot - size * .726,
              child: AnimatedBuilder(
                animation: phase,
                child: RepaintBoundary(
                  child: SizedBox.square(dimension: size,
                    child: Stack(fit: StackFit.expand, children: [
                      CustomPaint(painter: _MascotLimbs(sky.daylight)),
                      SoulStreamLogo(size: size, mood: SoulMascotMood.calm),
                    ]),
                  ),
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

class _Lake extends CustomPainter {
  _Lake(this.phase, this.cloudDrift, this.sky, this.referenceMoon,
      this.inset, this.logoSize) : super(repaint: Listenable.merge([phase, cloudDrift]));
  final Animation<double> phase;
  final Animation<double> cloudDrift;
  final LakeSky sky;
  final bool referenceMoon;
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
    final isSun = sky.sun != null;
    final moonVisibility = (1 - sky.daylight * 1.12).clamp(0.0, 1.0);
    final sunStrength = ((sky.sun?.altitude ?? 0) / 8).clamp(0.0, 1.0);
    final moonStrength = ((sky.moon?.altitude ?? 0) / 6).clamp(0.0, 1.0) * moonVisibility;
    Offset projected(SkyBody p) {
      final azimuth = p.azimuth * math.pi / 180;
      final altitude = p.altitude.clamp(0.0, 90.0);
      final east = math.sin(azimuth) * math.cos(altitude * math.pi / 180);
      return Offset(w * (.5 - .37 * east),
        inset + h * (.47 - .40 * math.sqrt(altitude / 90)));
    }
    final sunPoint = sky.sun == null ? null : projected(sky.sun!);
    final moonPoint = referenceMoon ? Offset(.556 * w, inset + .244 * h)
        : sky.moon == null ? null : projected(sky.moon!);
    final light = sunStrength >= moonStrength && sunPoint != null ? sunPoint : moonPoint;
    final bodyStrength = referenceMoon ? 1.0 : math.max(sunStrength, moonStrength);
    final day = sky.daylight;
    final warmth = sky.twilight;
    final ambient = sky.ambient;
    final starAlpha = (1 - day) * (1 - .75 * warmth);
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

    Color illuminated(Color night, Color daylight, [double amount = 1]) =>
        Color.lerp(night, daylight, math.max(day, ambient) * amount)!;
    const nightSky = [
      Color(0xff060e29), Color(0xff132958), Color(0xff315799), Color(0xff96b3da),
    ];
    const daySky = [
      Color(0xff1662a3), Color(0xff3d91c0), Color(0xff75bad6), Color(0xffcde5dc),
    ];
    const dawn = [
      Color(0xff242f62), Color(0xff54638f), Color(0xffd88791), Color(0xffffc58b),
    ];
    const dusk = [
      Color(0xff252446), Color(0xff504162), Color(0xffb96368), Color(0xfff0a063),
    ];
    fill(Rect.fromLTRB(0, 0, w, horizon + 1), [
      for (var i = 0; i < nightSky.length; i++)
        Color.lerp(illuminated(nightSky[i], daySky[i]),
          Color.lerp(dawn[i], dusk[i], sky.warmthTone), warmth)!,
    ]);
    if (starAlpha > .01) {
      for (final p in _points.take(58)) {
        final shimmer = .86 + .14 * math.sin(t * (2 + (p.z * 3).floor()) + p.x * 36);
        c.drawCircle(Offset(p.x * w, p.y * horizon * .8), .25 + p.z * .56,
            ink..color = Colors.white.withValues(alpha: starAlpha * shimmer * (.19 + p.z * .60)));
      }
    }
    void drawBody(Offset? point, double strength, {required bool warm}) {
      if (point == null || strength <= .01) return;
      final glow = warm
          ? const [Color(0xfffff1c6), Color(0x92ffca75), Color(0x36ffd39d), Color(0x00f7ac8e)]
          : const [Color(0xffd9faff), Color(0x7987c9ff), Color(0x252f86df), Color(0x002f86df)];
      c.drawCircle(point, radius * 6, Paint()..shader = RadialGradient(
        colors: [for (final color in glow) color.withValues(alpha: color.a * strength)],
        stops: const [0, .18, .6, 1],
      ).createShader(Rect.fromCircle(center: point, radius: radius * 6)));
      c.drawCircle(point, radius, ink..color =
        (warm ? const Color(0xfffff6d8) : const Color(0xffe5f9ff))
          .withValues(alpha: strength));
      if (!warm) {
        for (final p in _points.take(16)) {
          final d = Offset((p.x - .5) * 1.55, (p.y - .5) * 1.55);
          if (d.distance < .78) {
            c.drawCircle(point + d * radius, radius * (.05 + p.z * .13),
                ink..color = const Color(0x1683a9d6).withValues(alpha: .086 * strength));
          }
        }
      }
    }

    drawBody(moonPoint, referenceMoon ? 1 : moonStrength, warm: false);
    drawBody(sunPoint, sunStrength, warm: true);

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

    void driftingCloud(double x, double y, double width, double depth,
        int turns, Color rim, Color base) {
      final left = lakeCloudOffset(initial: x, width: width,
        turns: turns, elapsed: cloudDrift.value);
      if (left >= 1 || left + width <= 0) return;
      final cloudHighlight = Color.lerp(const Color(0xffe0edee),
        const Color(0xffffd5b7), warmth)!;
      cloud(w * left, inset + h * y, w * width, h * depth,
          Color.lerp(rim, cloudHighlight, (day + warmth * .32).clamp(0.0, 1.0))!,
          Color.lerp(base, const Color(0xff79a4bc), (day + warmth * .26).clamp(0.0, 1.0))!);
    }
    driftingCloud(.04, .145, .48, .21, 1,
        const Color(0xff7193cc), const Color(0xff304e89));
    driftingCloud(.59, .097, .60, .286, 1,
        const Color(0xff7193cb), const Color(0xff20396c));
    driftingCloud(.34, .309, .38, .073, 1,
        const Color(0xb3c8e8fe), const Color(0x94658dc1));
    driftingCloud(-.225, -.071, .63, .438, 2,
        const Color(0xff345088), const Color(0xff13285a));
    driftingCloud(.65, .23, .54, .218, 2,
        const Color(0xff5175aa), const Color(0xff1e3864));
    driftingCloud(.05, .331, .43, .131, 2,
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
            ..color = illuminated(const [
              Color(0xff496a9e), Color(0xff284977), Color(0xff152e56),
            ][layer], const [
              Color(0xff83b1bc), Color(0xff4f839b), Color(0xff335f70),
            ][layer]));
    }

    fill(Rect.fromLTRB(0, horizon, w, height), [
      illuminated(const Color(0xff578abd), const Color(0xff7fb9ca)),
      illuminated(const Color(0xff2c5892), const Color(0xff4b91ae)),
      illuminated(const Color(0xff142e5b), const Color(0xff286380)),
      illuminated(const Color(0xff0a1634), const Color(0xff15374e)),
    ]);
    ink
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < _points.length; i++) {
      final p = _points[i];
      final reflection = light != null && i < 45;
      final depth = reflection ? i / 45 : p.y;
      final wave = math.sin(4 * t - 22 * depth + p.x * 4);
      final x = reflection
          ? (light?.dx ?? .556 * w) + ((p.x - .5) * (.062 + .14 * depth) + wave * .009) * w
          : w * p.x + 3 * wave;
      final y = horizon + 1 + (height - horizon) * depth + wave * .48;
      final r = reflection
          ? (1 - depth * .61) * (1.7 + p.z * w * .044)
          : 1 + p.z * w * .027;
      final alpha =
          reflection ? (.55 + .16 * wave) * (1 - depth * .89) * bodyStrength : .044 + .13 * p.z;
      ink
        ..color = (isSun && reflection ? const Color(0xffffe8be)
            : const Color(0xffd6f6ff)).withValues(alpha: alpha)
        ..strokeWidth = reflection ? 1.17 + .7 * p.z : .45 + depth * .53;
      c.drawLine(Offset(x - r, y), Offset(x + r, y + .18 * wave), ink);
    }
    ink.style = PaintingStyle.fill;

    // Dark shore, moonlit grass shelf and a few reeds in silhouette.
    double bank(double x) =>
        height -
        h *
            (.110 +
                .087 * (2 / (1 + math.exp((.668 - x) * 22)) - 1) +
                .011 * math.sin(x * 28) +
                .083 * math.max(0, x - .84));
    final land = Path()..moveTo(.46 * w, height);
    for (var i = 46; i <= 100; i++) {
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
              Color(0xff629595),
              Color(0xff386d6f),
              Color(0xff1c3948),
              Color(0xff0b1727)
            ],
          ).createShader(land.getBounds()));
    for (final p in _points) {
      final x = .61 + .39 * p.x;
      final y = bank(x);
      final tall = (x - .803).abs() > .11;
      final length = (tall ? 12 : 4) * p.z + .6;
      final a = Offset(x * w, y + 1);
      final wind = math.sin(t * (tall ? 3 : 2) - x * 19 + p.y * 1.4);
      final b = a + Offset(((p.y - .5) + (tall ? .31 : .16) * wind) * length,
        -length * (1 - .08 * wind.abs()));
      final blade = Path()
        ..moveTo(a.dx - 1, a.dy)
        ..quadraticBezierTo(a.dx + (b.dx - a.dx) * .08, a.dy - length * .57, b.dx, b.dy)
        ..quadraticBezierTo(a.dx + (b.dx - a.dx) * .20, a.dy - length * .44, a.dx + .7, a.dy)
        ..close();
      c.drawPath(
          blade,
          ink
            ..color =
                p.y > .66 ? const Color(0xff77aaaa) : const Color(0xff305d69));
    }
    // Three rooted wildflowers, not sparkles over the weather text.
    const flowers = [(x: .68, hue: Color(0xffffcf88)),
      (x: .892, hue: Color(0xffeab7c5)), (x: .955, hue: Color(0xffffd792))];
    for (var i = 0; i < flowers.length; i++) {
      final flower = flowers[i];
      final root = Offset(flower.x * w, bank(flower.x));
      final height = math.min(13.0 + i * 1.5, h * .12);
      final petal = root + Offset(2.6 * math.sin(t * 3 + i * 1.3), -height);
      c.drawPath(Path()..moveTo(root.dx, root.dy)
        ..quadraticBezierTo(root.dx - 1, root.dy - height * .6, petal.dx, petal.dy),
        Paint()..color = const Color(0xff75a691)..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round..strokeWidth = 1.1);
      final petalColor = Color.lerp(flower.hue, Colors.white, .18 * day)!;
      for (var n = 0; n < 4; n++) {
        final angle = n * math.pi / 2;
        c.drawCircle(petal + Offset(math.cos(angle), math.sin(angle)) * 1.8,
            1.45, ink..color = petalColor.withValues(alpha: .80 + .20 * day));
      }
      c.drawCircle(petal, 1.15, ink..color = const Color(0xfff8dc9b));
    }

    if (starAlpha > .04) {
      // Individually staggered, slow looping paths above the right shore.
      for (var i = 0; i < 5; i++) {
        final seed = i * 1.81;
        final x = .66 + .072 * i + .018 * math.sin(t * (1 + i % 2) + seed);
        final ground = bank(x);
        final y = ground - h * (.12 + .032 * (i % 3)) +
            h * .026 * math.sin(t * 2 + seed + .38 * math.cos(t + seed));
        final pulse = .5 - .5 * math.cos(t * (3 + i % 3) + seed);
        final alpha = starAlpha * (.30 + .56 * pulse * pulse);
        final point = Offset(x * w, y);
        final glow = Rect.fromCircle(center: point, radius: 5 + 2 * pulse);
        c.drawCircle(point, glow.width / 2, Paint()..shader = RadialGradient(
          colors: [const Color(0xffffde9b).withValues(alpha: alpha * .50),
            const Color(0x00ffcb7a)],
        ).createShader(glow));
        c.drawCircle(point, .78 + .30 * pulse,
            ink..color = const Color(0xffffe9bb).withValues(alpha: alpha));
      }
    }
    final shade = Offset(w * .803, height - h * .131);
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
      old.phase != phase || old.cloudDrift != cloudDrift || old.sky != sky ||
      old.referenceMoon != referenceMoon || old.inset != inset || old.logoSize != logoSize;
}

class _MascotLimbs extends CustomPainter {
  const _MascotLimbs(this.daylight);
  final double daylight;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.shortestSide;
    final fill = Paint()..color = Color.lerp(const Color(0xffc7dbe7),
        const Color(0xfff5f4f0), daylight)!;
    final edge = Paint()..color = const Color(0x9a253d53)
      ..strokeCap = StrokeCap.round..strokeWidth = w * .10
      ..style = PaintingStyle.stroke;
    final arm = Paint()..color = fill.color..strokeCap = StrokeCap.round
      ..strokeWidth = w * .068..style = PaintingStyle.stroke;
    for (final direction in [-1, 1]) {
      double x(double inset) => w * (.5 + inset * direction);
      final path = Path()..moveTo(x(.167), w * .55)
        ..quadraticBezierTo(x(.26), w * .54, x(.258), w * .618)
        ..quadraticBezierTo(x(.265), w * .644, x(.24), w * .656);
      canvas.drawPath(path, edge);
      canvas.drawPath(path, arm);
      canvas.drawOval(Rect.fromCenter(center: Offset(x(.086), w * .72),
        width: w * .102, height: w * .070), fill);
    }
  }

  @override
  bool shouldRepaint(_MascotLimbs old) => old.daylight != daylight;
}
