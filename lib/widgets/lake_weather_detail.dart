import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/lake_weather.dart';

/// Original vector accents for the weather landscape. No platform imagery is
/// used, and all animated coordinates also make sense when the clock is held.
class LakeWeatherDetail {
  static final _seeds = List.generate(72, (i) {
    final rng = math.Random(2719 + i * 1621);
    return (x: rng.nextDouble(), y: rng.nextDouble(), s: rng.nextDouble());
  });

  static void atmosphericDepth(
    Canvas canvas, Size size, double inset, double horizon,
    LakeWeather weather, double angle, double daylight,
  ) {
    if (!weather.mist && !weather.raining && !weather.snowing &&
        weather.conditions != LakeConditions.wind) return;
    final w = size.width;
    final h = size.height - inset;
    final moisture = weather.mist ? .56 : weather.snowing ? .48 : weather.thunder ? .15 : .24;
    final tint = weather.thunder ? const Color(0xff75819a)
        : Color.lerp(const Color(0xff738da9), const Color(0xffe8f1f6), daylight)!;
    for (var i = 0; i < 3; i++) {
      final center = Offset(w * (.28 + i * .25 + .028 * math.sin(angle + i * 1.7)),
        horizon - h * (.04 + i * .045));
      final rect = Rect.fromCenter(center: center, width: w * (.76 + .10 * i),
        height: h * (.12 + i * .04));
      canvas.drawOval(rect, Paint()..shader = RadialGradient(colors: [
        tint.withValues(alpha: moisture * (1 - i * .14)),
        tint.withValues(alpha: 0),
      ]).createShader(rect));
    }
  }

  static void distantStorm(
    Canvas canvas, Size size, double inset, double horizon,
    LakeWeather weather, double angle,
  ) {
    if (!weather.thunder) return;
    final w = size.width;
    final h = size.height - inset;
    final mass = Path()..moveTo(w * .46, inset - 1)
      ..cubicTo(w * .53, inset + h * .24, w * .61, inset + h * .07, w * .67, inset + h * .30)
      ..cubicTo(w * .77, inset + h * .18, w * .86, inset + h * .43, w, inset + h * .21)
      ..lineTo(w, 0)..close();
    canvas.drawPath(mass, Paint()..shader = const LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      colors: [Color(0xa4182238), Color(0x83424c67), Color(0x004f567f)],
    ).createShader(Rect.fromLTRB(w * .46, inset, w, horizon)));

    // A quiet distant trace, not a strobe: bounded variation over the whole
    // short motion cycle, with a stable silhouette when reduced motion is on.
    final glow = .12 + .035 * math.sin(angle);
    final start = Offset(w * .76, inset + h * .26);
    final bolt = Path()..moveTo(start.dx, start.dy)
      ..lineTo(w * .735, inset + h * .366)
      ..lineTo(w * .766, inset + h * .368)
      ..lineTo(w * .743, horizon - h * .014)
      ..moveTo(w * .750, inset + h * .445)
      ..lineTo(w * .781, inset + h * .459)
      ..lineTo(w * .789, inset + h * .515);
    canvas.drawPath(bolt, Paint()..color = const Color(0xffb1b7ed).withValues(alpha: glow * .50)
      ..style = PaintingStyle.stroke..strokeWidth = 3..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
    canvas.drawPath(bolt, Paint()..color = const Color(0xffdce2ff).withValues(alpha: glow)
      ..style = PaintingStyle.stroke..strokeWidth = .70..strokeCap = StrokeCap.round);
  }

  static void weatherMotion(
    Canvas canvas, Size size, double inset, LakeWeather weather,
    double cycle, double day,
  ) {
    final air = weather.conditions == LakeConditions.wind;
    if (!weather.raining && !weather.snowing && !air) return;
    final w = size.width;
    final h = size.height - inset;
    final rain = weather.raining;
    final snow = weather.snowing;
    final count = rain ? (28 + (44 * weather.precipitation).round())
        : snow ? (24 + (36 * weather.precipitation).round()) : 12;
    final speed = rain ? 15 + (weather.precipitation * 8).round()
        : snow ? 2 : 4;
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < count; i++) {
      final p = _seeds[i];
      final fall = (p.y + cycle * (speed + i % (rain ? 6 : 2))) % 1;
      final sway = math.sin(2 * math.pi * (cycle * (2 + i % 2) + p.y));
      final xFraction = (p.x + (air ? cycle * 3 : 0) +
          (snow ? .023 : .009) * sway + weather.wind * (air ? p.y : fall) * .20) % 1;
      final y = inset + h * (air ? .22 + .40 * p.y + .024 * sway : fall);
      final p0 = Offset(w * xFraction, y);
      if (xFraction < .60 && y > inset + h * .26) continue;
      if (xFraction > .80 && y < inset + h * .31) continue;
      final margin = air ? (math.sin(math.pi * xFraction)).clamp(0.0, 1.0)
          : (math.sin(math.pi * fall) * 2).clamp(0.0, 1.0);
      if (rain) {
        final length = (3.6 + 10 * p.s) * (.70 + .40 * weather.precipitation);
        final color = Color.lerp(const Color(0xffa9c4eb), const Color(0xffe7f3ff), day)!;
        final slant = .16 + .78 * weather.wind;
        paint..color = color.withValues(alpha: margin * (.16 + .23 * p.s))
          ..strokeWidth = .45 + .55 * p.s;
        canvas.drawLine(p0, p0 + Offset(length * slant, length), paint);
      } else if (snow) {
        paint.color = const Color(0xfff5faff).withValues(alpha: margin * (.36 + .42 * p.s));
        canvas.drawCircle(p0, .63 + 1.18 * p.s, paint);
      } else {
        paint..color = const Color(0xffd9eee8).withValues(alpha: margin * (.13 + .14 * p.s))
          ..strokeWidth = .60 + .35 * p.s;
        final arc = Path()..moveTo(p0.dx, p0.dy)
          ..quadraticBezierTo(p0.dx + 7, p0.dy - 3,
              p0.dx + 12 + 9 * p.s, p0.dy - 1.2);
        paint.style = PaintingStyle.stroke;
        canvas.drawPath(arc, paint);
        paint.style = PaintingStyle.fill;
      }
    }
  }

  static void bankRocks(Canvas canvas, Size size, double h,
      double Function(double) bank, LakeWeather weather, double day, double warmth) {
    const rocks = [(.055, .066, 6.6), (.128, .038, 3.6), (.248, .041, 5.2),
      (.313, .066, 4.2), (.511, .035, 4.2), (.604, .045, 5.3),
      (.747, .061, 3.8), (.872, .035, 5.9), (.959, .059, 4.5)];
    final w = size.width;
    final fill = Paint();
    for (var i = 0; i < rocks.length; i++) {
      final (x, depth, radius) = rocks[i];
      final y = bank(x) + h * depth;
      final center = Offset(w * x, y);
      final r = radius * math.min(1.28, w / 325 + .12);
      final shadow = Rect.fromCenter(center: center + Offset(1, r * .35),
        width: r * 2.4, height: r * .83);
      canvas.drawOval(shadow, fill..color = const Color(0x7e142823));
      final silhouette = Path()..moveTo(center.dx - r, center.dy + r * .25)
        ..lineTo(center.dx - r * .58, center.dy - r * .38)
        ..lineTo(center.dx + r * .08, center.dy - r * .58)
        ..lineTo(center.dx + r * .72, center.dy - r * .31)
        ..lineTo(center.dx + r, center.dy + r * .22)
        ..quadraticBezierTo(center.dx, center.dy + r * .69,
            center.dx - r, center.dy + r * .25)..close();
      final top = Color.lerp(const Color(0xff5a7077),
          const Color(0xffa9aa8e), day * .86 + warmth * .10)!;
      final lower = Color.lerp(const Color(0xff344b55),
          const Color(0xff657364), day)!;
      canvas.drawPath(silhouette, Paint()..shader = LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [weather.snowing ? const Color(0xffd1e2e8) : top, top, lower],
      ).createShader(silhouette.getBounds()));
      canvas.drawLine(center + Offset(-r * .50, r * .02),
        center + Offset(r * .03, -r * .21), Paint()
          ..color = const Color(0xffced7c2).withValues(alpha: .19 + .11 * day)
          ..strokeWidth = .50..strokeCap = StrokeCap.round);
    }
  }
}

/// Layer over the existing logo without adding, hiding or redrawing limbs,
/// headphones, face or the wave mark.
class LakeMascotGear extends CustomPainter {
  const LakeMascotGear(this.weather, this.angle, this.day);
  final LakeWeather weather;
  final double angle;
  final double day;

  @override
  void paint(Canvas c, Size size) {
    final w = size.shortestSide;
    c.save();
    c.scale(w);
    if (weather.umbrella) {
      final bend = .13 + weather.wind * (.24 + .10 * math.sin(3 * angle));
      final metal = Paint()..color = const Color(0xff526e78)
        ..strokeCap = StrokeCap.round..style = PaintingStyle.stroke
        ..strokeWidth = .024;
      c.drawPath(Path()..moveTo(.72, .65)
        ..quadraticBezierTo(.78, .70, .815, .60)
        ..quadraticBezierTo(.87, .38, .78 + bend * .51, .13), metal);
      c.save();
      c.translate(.74, .17);
      c.rotate(bend);
      final canopy = Path()..moveTo(-.27, -.014)
        ..cubicTo(-.19, -.13, -.09, -.19, .04, -.16)
        ..cubicTo(.16, -.15, .24, -.065, .29, .045)
        ..quadraticBezierTo(.18, .007, .13, .046)
        ..quadraticBezierTo(.06, -.006, -.015, .032)
        ..quadraticBezierTo(-.11, -.018, -.164, .015)
        ..quadraticBezierTo(-.228, -.031, -.27, -.014)..close();
      c.drawPath(canopy, Paint()..color = const Color(0x73342734)
        ..style = PaintingStyle.stroke..strokeWidth = .021);
      c.drawPath(canopy, Paint()..shader = LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Color.lerp(const Color(0xffcb7f61), const Color(0xffefaf74), day)!,
          const Color(0xffa55953)],
      ).createShader(canopy.getBounds()));
      c.drawPath(Path()..moveTo(.04, -.16)
        ..quadraticBezierTo(-.072, -.126, -.11, -.005)
        ..moveTo(.04, -.16)..quadraticBezierTo(.13, -.08, .13, .03),
        Paint()..color = const Color(0x7df5c58f)
          ..style = PaintingStyle.stroke..strokeWidth = .013..strokeCap = StrokeCap.round);
      c.restore();
    } else if (weather.sweater) {
      final knit = Path()..moveTo(.323, .535)..quadraticBezierTo(.50, .58, .677, .535)
        ..lineTo(.695, .668)..quadraticBezierTo(.50, .721, .305, .668)..close();
      c.drawPath(knit, Paint()..shader = const LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Color(0xff6a9aaf), Color(0xff356880)],
      ).createShader(knit.getBounds()));
      final stitch = Paint()..color = const Color(0x9ee0efef)
        ..strokeWidth = .011..strokeCap = StrokeCap.round;
      for (var i = 1; i <= 8; i++) {
        final x = .327 + .039 * i;
        c.drawLine(Offset(x, .613), Offset(x + .016, .628), stitch);
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(LakeMascotGear oldDelegate) =>
      oldDelegate.weather != weather || oldDelegate.angle != angle ||
      oldDelegate.day != day;
}
