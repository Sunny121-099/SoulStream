import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'soulstream_logo.dart';
import '../services/app_logo_service.dart' show SoulFace;
import '../models/lake_sky.dart';
import '../models/lake_weather.dart';
import 'lake_weather_detail.dart';

/// The pull-to-refresh strip and banner sample the exact same sky palette.
List<Color> lakeSceneSkyColors(LakeSky sky, LakeWeather weather, double haze) {
  final day = sky.daylight;
  final warmth = sky.twilight;
  final ambient = sky.ambient;
  final weatherShade = _lakeSkyWeatherShade(weather);
  final atmosphericTint = weather.thunder ? const Color(0xff202739)
      : weather.raining ? const Color(0xff5a7390)
      : weather.snowing ? const Color(0xffc8dbe6) : const Color(0xff819dac);
  Color illuminated(Color night, Color daylight) =>
      Color.lerp(night, daylight, math.max(day, ambient))!;
  const nightSky = [
    Color(0xff060e29), Color(0xff132958), Color(0xff315799), Color(0xff96b3da),
  ];
  const daySky = [
    Color(0xff3897da), Color(0xff6fc6ec), Color(0xffa2e0f3), Color(0xffecf6df),
  ];
  const overcastSky = [
    Color(0xff7199b5), Color(0xff9abacf), Color(0xffc6dbe6), Color(0xffe7eee9),
  ];
  const dawn = [
    Color(0xff4a719f), Color(0xff8898c2), Color(0xffefd3d0), Color(0xffffe1ad),
  ];
  const dusk = [
    Color(0xff28294f), Color(0xff625584), Color(0xffc2768f), Color(0xfff3934d),
  ];
  return [
      for (var i = 0; i < nightSky.length; i++)
        Color.lerp(Color.lerp(illuminated(nightSky[i],
          Color.lerp(daySky[i], overcastSky[i], haze)!),
          Color.lerp(dawn[i], dusk[i], sky.warmthTone), warmth),
          atmosphericTint, (weatherShade * (i < 2 ? 1 : .72) * (.35 + .65 * day))
            .clamp(0.0, 1.0))!,
  ];

}

double _lakeSkyWeatherShade(LakeWeather weather) => weather.thunder ? .82
    : weather.raining ? .51 : weather.snowing ? .31
    : weather.conditions == LakeConditions.wind ? .19 : 0.0;

/// Shares the banner's exact paint geometry and animation phase with the
/// exposed Home pull strip, without changing the size of the original lake.
class LakeSkyContinuation extends ChangeNotifier {
  _Lake? _source;
  Size? _heroSize;
  bool _closed = false;

  void _update(_Lake painter, Size size) {
    if (_closed || (size == _heroSize && _source != null &&
        !painter.shouldRepaint(_source!))) {
      return;
    }
    _source?.phase.removeListener(notifyListeners);
    _source?.cloudDrift.removeListener(notifyListeners);
    _source = painter;
    _heroSize = size;
    painter.phase.addListener(notifyListeners);
    painter.cloudDrift.addListener(notifyListeners);
    notifyListeners();
  }

  void paint(Canvas canvas, Size stripSize) {
    final source = _source;
    final heroSize = _heroSize;
    if (source == null || heroSize == null || heroSize.width != stripSize.width) return;
    canvas.save();
    canvas.clipRect(Offset.zero & stripSize);
    canvas.translate(0, stripSize.height);
    source.paintSkyContinuation(canvas, heroSize, stripSize.height);
    canvas.restore();
  }

  @override
  void dispose() {
    _closed = true;
    _source?.phase.removeListener(notifyListeners);
    _source?.cloudDrift.removeListener(notifyListeners);
    super.dispose();
  }
}

/// The short lake/logo clock and the much slower cloud drift share the banner's
/// visibility and reduced-motion policy.
class CloudyNightScene extends StatelessWidget {
  const CloudyNightScene(
      {super.key, required this.phase, required this.topInset,
      this.cloudDrift = const AlwaysStoppedAnimation(0.0),
      this.sky = LakeSky.preview, this.referenceMoon = false, this.haze = 0,
      this.weather = LakeWeather.neutral, this.homeEdgeColor, this.skyContinuation});
  final Animation<double> phase;
  final Animation<double> cloudDrift;
  final LakeSky sky;
  final bool referenceMoon;
  final double haze;
  final LakeWeather weather;
  final Color? homeEdgeColor;
  final double topInset;
  final LakeSkyContinuation? skyContinuation;

  SoulFace get expression => switch (weather.conditions) {
    LakeConditions.thunder || LakeConditions.wind => SoulFace.squint,
    LakeConditions.rain => SoulFace.sheltered,
    LakeConditions.cold || LakeConditions.snow => SoulFace.chilly,
    LakeConditions.clear when sky.daylight > .32 => SoulFace.sunny,
    _ => SoulFace.original,
  };

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (_, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final size = math.min(w * .264, (h - topInset) * .69);
          final foot = h - (h - topInset) * .131;
          final landscape = _Lake(phase, cloudDrift, sky,
            referenceMoon, haze, weather, topInset, size, homeEdgeColor);
          if (skyContinuation case final continuation?) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) continuation._update(landscape, Size(w, h));
            });
          }
          return Stack(clipBehavior: Clip.hardEdge, children: [
            Positioned.fill(child: CustomPaint(painter: landscape)),
            Positioned(
              left: w * .803 - size / 2,
              top: foot - size * .726,
              child: AnimatedBuilder(
                animation: phase,
                child: RepaintBoundary(
                  child: SoulStreamLogo(size: size, mood: SoulMascotMood.calm,
                    face: expression),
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
                      child: weather.umbrella || weather.sweater
                          ? SizedBox.square(dimension: size, child: Stack(
                              fit: StackFit.expand, clipBehavior: Clip.none,
                              children: [child!, CustomPaint(
                                painter: LakeMascotGear(weather, angle, sky.daylight))],
                            ))
                          : child,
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
      this.haze, this.weather, this.inset, this.logoSize, this.homeEdgeColor) : super(repaint: Listenable.merge([phase, cloudDrift]));
  final Animation<double> phase;
  final Animation<double> cloudDrift;
  final LakeSky sky;
  final bool referenceMoon;
  final double haze;
  final LakeWeather weather;
  final double inset;
  final double logoSize;
  final Color? homeEdgeColor;

  // Fixed points prevent flicker. Time is periodic for every moving layer.
  static final _points = List.generate(168, (i) {
    final r = math.Random(i * 571 + 57);
    return (x: r.nextDouble(), y: r.nextDouble(), z: r.nextDouble());
  });

  @override
  void paint(Canvas c, Size size) => _paint(c, size);

  void paintSkyContinuation(Canvas c, Size heroSize, double above) =>
      _paint(c, heroSize, above: above);

  void _paint(Canvas c, Size size, {double above = 0}) {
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
    final starsAndFireflies = sky.nightVisibility * (1 - .92 * haze) *
        (weather.raining || weather.snowing ? .18 : 1);
    final directLight = lakeDirectLight(haze);
    final visibleDay = day * (weather.thunder ? .07 : weather.raining ? .44 : 1.0);
    final weatherShade = _lakeSkyWeatherShade(weather);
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
    Color twilight(Color sunrise, Color sunset) =>
        Color.lerp(sunrise, sunset, sky.warmthTone)!;
    Color surface(Color night, Color daylight, Color dawn, Color dusk, double shade) =>
        Color.lerp(
          Color.lerp(illuminated(night, daylight), twilight(dawn, dusk), warmth * shade),
          weather.thunder ? const Color(0xff283247) : const Color(0xff54677d),
          weather.thunder ? .57 : weather.raining ? .23 : 0,
        )!;
    final skyBounds = Rect.fromLTRB(0, 0, w, horizon + 1);
    c.drawRect(Rect.fromLTRB(0, -above, w, horizon + 1), Paint()..shader =
      LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: lakeSceneSkyColors(sky, weather, haze),
      ).createShader(skyBounds));
    final dawnDusk = warmth * (1 - weatherShade) * (1 - haze * .56);
    if (dawnDusk > .01) {
      // Diffuse first/last light appears before the body clears the skyline.
      // Both axes are normalized, so this remains a wide horizon glow on phones.
      final side = .23 + .54 * sky.warmthTone;
      final distant = Rect.fromCenter(
        center: Offset(w * side, horizon - h * .083),
        width: w * .97, height: h * .46,
      );
      final warmLight = twilight(const Color(0xffffd7b3), const Color(0xffed9d87));
      c.drawOval(distant, Paint()..shader = RadialGradient(colors: [
        warmLight.withValues(alpha: .35 * dawnDusk),
        warmLight.withValues(alpha: 0),
      ]).createShader(distant));
    }
    if (sunPoint != null && day > .08 && directLight > .08) {
      final source = Rect.fromCenter(center: sunPoint, width: w * 1.18, height: h * .93);
      c.drawOval(source, Paint()..shader = RadialGradient(colors: [
        const Color(0xfffff3c8).withValues(alpha: day * directLight * .27),
        const Color(0x00fff3c8),
      ]).createShader(source));
    }
    if (starsAndFireflies > .01) {
      for (final p in _points.take(58)) {
        final shimmer = .86 + .14 * math.sin(t * (2 + (p.z * 3).floor()) + p.x * 36);
        c.drawCircle(Offset(p.x * w, p.y * horizon * .8), .25 + p.z * .56,
            ink..color = Colors.white.withValues(alpha: starsAndFireflies * shimmer * (.19 + p.z * .60)));
      }
    }
    void drawBody(Offset? point, double strength, {required bool warm}) {
      if (point == null || strength <= .01) return;
      final glow = warm
          ? const [Color(0xfffff1c6), Color(0x92ffca75), Color(0x36ffd39d), Color(0x00f7ac8e)]
          : const [Color(0xffd9faff), Color(0x7987c9ff), Color(0x252f86df), Color(0x002f86df)];
      final diffuseRadius = radius * (6 + 2 * haze);
      final peak = strength * (.44 + .56 * directLight);
      c.drawCircle(point, diffuseRadius, Paint()..shader = RadialGradient(
        colors: [
          for (final color in glow)
            Color.lerp(color, const Color(0xffe4f0f5), haze * .6)!
              .withValues(alpha: color.a * peak),
        ],
        stops: const [0, .18, .6, 1],
      ).createShader(Rect.fromCircle(center: point, radius: diffuseRadius)));
      final disc = strength * directLight;
      if (disc > .055) {
        c.drawCircle(point, radius, ink..color =
          (warm ? const Color(0xfffff6d8) : const Color(0xffe5f9ff))
            .withValues(alpha: disc));
      }
      if (!warm && disc > .10) {
        for (final p in _points.take(16)) {
          final d = Offset((p.x - .5) * 1.55, (p.y - .5) * 1.55);
          if (d.distance < .78) {
            c.drawCircle(point + d * radius, radius * (.05 + p.z * .13),
                ink..color = const Color(0x1683a9d6).withValues(alpha: .086 * disc));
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
      if (day > .17 || weather.thunder) {
        final crease = Path()..moveTo(21, 39)
          ..cubicTo(38, 30, 48, 33, 60, 29)
          ..cubicTo(74, 25, 81, 16, 93, 21)
          ..cubicTo(99, 14, 122, 8, 137, 25)
          ..cubicTo(153, 20, 169, 31, 179, 38)
          ..cubicTo(153, 35, 134, 34, 119, 33)
          ..cubicTo(72, 37, 47, 41, 21, 39)..close();
        c.drawPath(crease, Paint()..shader = LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [rim.withValues(alpha: .09 + .20 * day),
            base.withValues(alpha: 0)],
        ).createShader(const Rect.fromLTWH(0, 0, 200, 48)));
      }
      c.restore();
    }

    void driftingCloud(double x, double y, double width, double depth,
        int turns, Color rim, Color base, {double opacity = 1}) {
      final left = lakeCloudOffset(initial: x, width: width,
        turns: turns, elapsed: cloudDrift.value);
      if (left >= 1 || left + width <= 0) return;
      final litRim = surface(rim,
        Color.lerp(const Color(0xfff5fcff), const Color(0xffdceaf2), haze)!,
        const Color(0xffffe3d7), const Color(0xffffba89), .80);
      final litBase = surface(base,
        Color.lerp(const Color(0xffb4deed), const Color(0xff9cb3c5), haze)!,
        const Color(0xffa999c4), const Color(0xff7b638d), .65);
      cloud(w * left, inset + h * y, w * width, h * depth,
        litRim.withValues(alpha: litRim.a * opacity),
        litBase.withValues(alpha: litBase.a * opacity));
    }
    // A thin high wisp crosses the original viewport's top naturally. Its
    // shape belongs to the same coordinates, not to the pulled strip; in
    // clear weather it stays translucent and off the center of the sun.
    if (day > .17 || haze > .45) {
      driftingCloud(.018, -.205, .62, .238, 1,
        const Color(0xff7590b1), const Color(0xff486381),
        opacity: .43 + .17 * haze);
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

    // Sky-only pass: never draw a second lake, bank, mascot or weather label.
    if (above > 0) return;

    LakeWeatherDetail.distantStorm(c, size, inset, horizon, weather, t);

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
            ..color = surface(const [
              Color(0xff496a9e), Color(0xff284977), Color(0xff152e56),
            ][layer], const [
              Color(0xffaad8cf), Color(0xff72a6a1), Color(0xff467d81),
            ][layer], const [
              Color(0xffaeb0ce), Color(0xff848da9), Color(0xff5e718d),
            ][layer], const [
              Color(0xffac7e9c), Color(0xff7e6180), Color(0xff4c435f),
            ][layer], .70));
    }

    fill(Rect.fromLTRB(0, horizon, w, height), [
      surface(const Color(0xff578abd), const Color(0xff8edced),
        const Color(0xffb7bdde), const Color(0xffdb8c86), .75),
      surface(const Color(0xff2c5892), const Color(0xff4bb4d8),
        const Color(0xff828fba), const Color(0xffa16889), .68),
      surface(const Color(0xff142e5b), const Color(0xff278bb7),
        const Color(0xff546f9f), const Color(0xff674b77), .56),
      surface(const Color(0xff0a1634), const Color(0xff23688f),
        const Color(0xff395783), const Color(0xff453957), .46),
    ]);
    if (dawnDusk > .01) {
      final reflection = Rect.fromCenter(
        center: Offset(w * (.23 + .54 * sky.warmthTone), horizon + h * .079),
        width: w * .89, height: h * .41,
      );
      final reflected = twilight(const Color(0xffffdbc1), const Color(0xffdd8a87));
      c.drawOval(reflection, Paint()..shader = RadialGradient(colors: [
        reflected.withValues(alpha: .25 * dawnDusk),
        reflected.withValues(alpha: 0),
      ]).createShader(reflection));
    }
    ink
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < _points.length; i++) {
      final p = _points[i];
      final reflection = light != null && i < 45;
      final depth = reflection ? i / 45 : p.y;
      final wave = math.sin(4 * t - 22 * depth + p.x * 4);
      final x = reflection
          ? light.dx + ((p.x - .5) * (.062 + .14 * depth) + wave * .009) * w
          : w * p.x + 3 * wave;
      final y = horizon + 1 + (height - horizon) * depth + wave * .48;
      final r = reflection
          ? (1 - depth * .61) * (1.7 + p.z * w * (.044 + warmth * .018))
          : 1 + p.z * w * (.027 + day * .015);
      final alpha = reflection
          ? (.55 + .16 * wave) * (1 - depth * .89) * bodyStrength * (.35 + .65 * directLight)
          : .044 + (.13 + .17 * day + .07 * warmth) * p.z;
      final gleam = isSun && reflection ? const Color(0xfffff4c9)
          : Color.lerp(const Color(0xffd6f6ff),
            twilight(const Color(0xffffe1c9), const Color(0xffffa777)), warmth)!;
      ink
        ..color = gleam.withValues(alpha: alpha)
        ..strokeWidth = reflection ? 1.17 + .7 * p.z : .45 + depth * .53;
      c.drawLine(Offset(x - r, y), Offset(x + r, y + .18 * wave), ink);
    }
    ink.style = PaintingStyle.fill;

    // Dark shore, moonlit grass shelf and a few reeds in silhouette.
    // The bank wraps around the lake: a closer shelf at left, a lower bay
    // through the middle, and an elevated patch at the mascot's right.
    double bank(double x) {
      final near = .153 * math.exp(-math.pow((x + .02) / .33, 2));
      final right = .086 / (1 + math.exp((.666 - x) * 18));
      return height - h * (.106 + near + right +
        .013 * math.sin(x * 24 + .6) + .042 * math.max(0, x - .82));
    }
    LakeWeatherDetail.atmosphericDepth(c, size, inset, horizon, weather, t, day);
    final land = Path()..moveTo(0, height);
    for (var i = 0; i <= 100; i++) {
      land.lineTo(w * i / 100, bank(i / 100));
    }
    land
      ..lineTo(w, height)
      ..close();
    c.drawPath(
        land,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              weather.snowing ? illuminated(const Color(0xff677d94),
                  const Color(0xffd4e5eb))
                : surface(const Color(0xff629595), const Color(0xffb0cc76),
                    const Color(0xff7aa59b), const Color(0xff918658), .55),
              weather.snowing ? illuminated(const Color(0xff3d566e),
                    const Color(0xffabc5d1))
                : surface(const Color(0xff386d6f), const Color(0xff77a152),
                    const Color(0xff5f827c), const Color(0xff686747), .40),
              surface(const Color(0xff1c3948), const Color(0xff60934b),
                const Color(0xff375966), const Color(0xff4b4b45), .30),
              surface(const Color(0xff0b1727), const Color(0xff42673b),
                const Color(0xff233b4f), const Color(0xff363745), .25),
            ],
          ).createShader(land.getBounds()));
    // Irregular near-face highlight. It is brightest on the shored-up left,
    // not a flat stripe; blended highlights get darker toward the bay.
    final nearFace = Path();
    for (var i = 0; i <= 84; i++) {
      final x = i / 100;
      final y = bank(x);
      if (i == 0) {
        nearFace.moveTo(0, y);
      } else {
        nearFace.lineTo(x * w, y);
      }
    }
    for (var i = 84; i >= 0; i--) {
      final x = i / 100;
      final contour = (.056 + .022 * math.sin(x * 18 + 1) +
          .032 * math.exp(-math.pow((x - .17) / .2, 2))) * (1 - x / .86);
      nearFace.lineTo(x * w, bank(x) + h * contour);
    }
    nearFace.close();
    c.drawPath(nearFace, Paint()..shader = LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [
        surface(const Color(0x8d749da1), const Color(0x9acbdf84),
          const Color(0x8da9c4ac), const Color(0x8db49b6f), .60),
        const Color(0x002b554e),
      ],
    ).createShader(nearFace.getBounds()));
    if (day + warmth > .12) {
      // Low light makes longer bank shadows; display lighting shortens them
      // as the sun rises, without changing the foreground geometry.
      final slope = (sky.east ? 1.0 : -1.0);
      final shadow = Paint()
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xff1c3833).withValues(alpha: .14 + warmth * .18);
      for (final p in _points.take(22)) {
        final x = .64 + .32 * p.x;
        final point = Offset(x * w, bank(x));
        final length = 4 + 14 * warmth + p.z * 4;
        c.drawLine(point, point + Offset(slope * length, 3), shadow);
      }
    }
    LakeWeatherDetail.bankRocks(c, size, h, bank, weather, day, warmth);
    for (final p in _points) {
      final x = .014 + .972 * p.x;
      final y = bank(x);
      final tall = (x - .803).abs() > .11 && (x > .56 || p.y > .74);
      final length = (tall ? (x > .56 ? 12 : 8) : 4) * p.z + .6;
      final a = Offset(x * w, y + 1);
      if (weather.snowing && p.z < .65) continue;
      final gust = math.sin(t * (tall ? 3 : 2) - x * 19 + p.y * 1.4);
      final leaning = (p.y - .5) + (tall ? .31 : .16) * gust +
          weather.wind * (.43 + .35 * math.sin(t * 4 - x * 17));
      final b = a + Offset(leaning * length,
        -length * (1 - .12 * leaning.abs().clamp(0.0, 1.0)));
      final blade = Path()
        ..moveTo(a.dx - 1, a.dy)
        ..quadraticBezierTo(a.dx + (b.dx - a.dx) * .08, a.dy - length * .57, b.dx, b.dy)
        ..quadraticBezierTo(a.dx + (b.dx - a.dx) * .20, a.dy - length * .44, a.dx + .7, a.dy)
        ..close();
      c.drawPath(
          blade,
          ink
            ..color =
                p.y > .66 ? illuminated(const Color(0xff77aaaa), const Color(0xffd8de8d))
                    : illuminated(const Color(0xff305d69), const Color(0xff507d42)));
    }
    // Three rooted wildflowers, not sparkles over the weather text.
    const flowers = [(x: .68, hue: Color(0xffffcf88)),
      (x: .892, hue: Color(0xffeab7c5)), (x: .955, hue: Color(0xffffd792))];
    for (var i = 0; i < flowers.length; i++) {
      if (weather.snowing) break;
      final flower = flowers[i];
      final root = Offset(flower.x * w, bank(flower.x));
      final height = math.min(13.0 + i * 1.5, h * .12);
      final bend = 2.6 * math.sin(t * 3 + i * 1.3) +
          weather.wind * (4 + 2.4 * math.sin(t * 4 + i * 1.3));
      final petal = root + Offset(bend, -height);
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

    if (starsAndFireflies > .04) {
      // Individually staggered, slow looping paths above the right shore.
      for (var i = 0; i < 5; i++) {
        final seed = i * 1.81;
        final x = .66 + .072 * i + .018 * math.sin(t * (1 + i % 2) + seed);
        final ground = bank(x);
        final y = ground - h * (.12 + .032 * (i % 3)) +
            h * .026 * math.sin(t * 2 + seed + .38 * math.cos(t + seed));
        final pulse = .5 - .5 * math.cos(t * (3 + i % 3) + seed);
        final alpha = starsAndFireflies * (.30 + .56 * pulse * pulse);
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

    LakeWeatherDetail.weatherMotion(c, size, inset, weather, phase.value, day);

    // Preserve the land and blend only its final pixels into the Home feed.
    final fadeHeight = math.min(18.0 - 9 * visibleDay, h * .145);
    final edge = Rect.fromLTRB(0, height - fadeHeight, w, height);
    final homeTone = homeEdgeColor ?? Colors.black;
    c.drawRect(edge, Paint()..shader = LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      colors: [
        Colors.transparent,
        homeTone.withValues(alpha: .30 - .18 * visibleDay),
        homeTone,
      ],
      stops: const [0, .78, 1],
    ).createShader(edge));

    // Keep the scrim centered on the readout, not over the full lower left.
    // By the time it reaches the near shore, its opacity has almost faded out.
    final openScene = (day * 1.45 + warmth * .82).clamp(0.0, 1.0);
    const core = Color(0xff0b2139);
    c.save();
    c.translate(w * .13, inset + h * .58);
    c.scale(w * .65, h * .45);
    c.drawCircle(Offset.zero, 1, Paint()..shader = RadialGradient(
      colors: [
        core.withValues(alpha: .66 + .11 * (1 - openScene)),
        core.withValues(alpha: .42 + .09 * (1 - openScene)),
        core.withValues(alpha: .16 + .06 * (1 - openScene)),
        core.withValues(alpha: 0),
      ],
      stops: const [0, .45, .72, 1],
    ).createShader(const Rect.fromLTRB(-1, -1, 1, 1)));
    c.restore();
  }

  @override
  bool shouldRepaint(_Lake old) =>
      old.phase != phase || old.cloudDrift != cloudDrift || old.sky != sky ||
      old.referenceMoon != referenceMoon || old.haze != haze || old.weather != weather ||
      old.homeEdgeColor != homeEdgeColor || old.inset != inset || old.logoSize != logoSize;
}

