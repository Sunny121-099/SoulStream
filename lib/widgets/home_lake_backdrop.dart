import 'package:flutter/material.dart';

import '../models/lake_sky.dart';
import '../models/lake_weather.dart';

typedef _Tones = ({Color edge, Color bridge, Color feed, Color surface});

/// A Home-only color continuation of the live lake scene. The lake edge
/// matches [edge] exactly; the feed keeps independent, dark readable colors.
class HomeLakePalette {
  const HomeLakePalette(this.edge, this.bridge, this.feed, this.surface);
  final Color edge;
  final Color bridge;
  final Color feed;
  final Color surface;

  factory HomeLakePalette.fromScene(LakeSky sky, LakeWeather weather) {
    const _Tones night = (
      edge: Color(0xff1e3538), bridge: Color(0xff152533),
      feed: Color(0xff101b29), surface: Color(0xff253849),
    );
    const _Tones day = (
      edge: Color(0xff3e5b48), bridge: Color(0xff314b3d),
      feed: Color(0xff243b35), surface: Color(0xff43624f),
    );
    const _Tones sunrise = (
      edge: Color(0xff433c32), bridge: Color(0xff332c31),
      feed: Color(0xff392d35), surface: Color(0xff534042),
    );
    const _Tones sunset = (
      edge: Color(0xff413437), bridge: Color(0xff352a39),
      feed: Color(0xff281f30), surface: Color(0xff48384c),
    );
    const _Tones wet = (
      edge: Color(0xff29383d), bridge: Color(0xff202c39),
      feed: Color(0xff17212c), surface: Color(0xff304052),
    );
    const _Tones frost = (
      edge: Color(0xff354650), bridge: Color(0xff273644),
      feed: Color(0xff1c2b37), surface: Color(0xff394d5d),
    );
    Color mix(Color a, Color b, Color dawn, Color dusk, Color rain, Color cold) {
      final lit = Color.lerp(a, b, sky.daylight)!;
      final twilight = Color.lerp(dawn, dusk, sky.warmthTone);
      final timed = Color.lerp(lit, twilight, sky.twilight * .64)!;
      if (weather.thunder) return Color.lerp(timed, rain, .78)!;
      if (weather.raining) return Color.lerp(timed, rain, .73)!;
      if (weather.snowing || weather.cold || weather.mist) {
        return Color.lerp(timed, cold, weather.snowing ? .60 : .37)!;
      }
      return Color.lerp(timed, rain, weather.haze * .24)!;
    }

    return HomeLakePalette(
      mix(night.edge, day.edge, sunrise.edge, sunset.edge, wet.edge, frost.edge),
      mix(night.bridge, day.bridge, sunrise.bridge, sunset.bridge, wet.bridge, frost.bridge),
      mix(night.feed, day.feed, sunrise.feed, sunset.feed, wet.feed, frost.feed),
      mix(night.surface, day.surface, sunrise.surface, sunset.surface, wet.surface, frost.surface),
    );
  }

  LinearGradient get feedGradient => LinearGradient(
    begin: Alignment.topCenter, end: Alignment.bottomCenter,
    colors: [edge, bridge, feed],
    stops: const [0, .18, 1],
  );
}

class HomeLakeFeedView extends StatelessWidget {
  const HomeLakeFeedView({
    super.key,
    required this.banner,
    required this.feed,
    this.palette,
    this.controller,
  });

  final Widget banner;
  final Widget feed;
  final HomeLakePalette? palette;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: palette?.feed ?? Colors.black,
    child: ListView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        banner,
        DecoratedBox(
          key: const ValueKey('home-weather-feed'),
          decoration: BoxDecoration(gradient: palette?.feedGradient),
          child: feed,
        ),
      ],
    ),
  );
}

/// A quiet tint behind a section, without changing layout, artwork,
/// text styles, hit targets or the Material theme outside Home.
class HomeLakeSection extends StatelessWidget {
  const HomeLakeSection({super.key, required this.palette, required this.child});
  final HomeLakePalette? palette;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = palette?.surface;
    if (color == null) return child;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [color.withValues(alpha: .33), color.withValues(alpha: .13)],
        ),
      ),
      child: child,
    );
  }
}
