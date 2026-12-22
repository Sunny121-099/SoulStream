import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'glass_overlays.dart';
import 'dart:async';
import '../services/recommendation_copy.dart';
import '../services/analytics_events.dart';
import '../services/analytics_runtime.dart';

import '../models/weather_mood.dart';
import '../services/app_haptics.dart';
import '../services/weather_atmosphere.dart';
import 'cloudy_night.dart';
import '../models/lake_sky.dart';
import '../models/lake_weather.dart';

/// Formats the weather banner's clock only; scene time still uses DateTime.
String formatWeatherBannerClock(DateTime clock, {bool use24Hour = false}) {
  final minute = clock.minute.toString().padLeft(2, '0');
  if (use24Hour) return '${clock.hour.toString().padLeft(2, '0')}:$minute';
  final hour = clock.hour % 12;
  final suffix = clock.hour < 12 ? 'AM' : 'PM';
  return '${hour == 0 ? 12 : hour}:$minute $suffix';
}

/// Shared sky palette builder tuned to Samsung Weather time & conditions.
List<Color> weatherSkyColors(WeatherEffectType effect, DateTime clock) {
  final h = clock.hour;
  final isDawn = h >= 5 && h < 8;
  final isSunset = h >= 17 && h < 20;
  return switch (effect) {
    WeatherEffectType.snow => const [
        Color(0xFF1D4669),
        Color(0xFF12293F),
        Color(0xFF070E17),
        Color(0xFF000000),
      ],
    WeatherEffectType.thunderstorm => const [
        Color(0xFF211C3B),
        Color(0xFF121226),
        Color(0xFF070810),
        Color(0xFF000000),
      ],
    WeatherEffectType.rain => const [
        Color(0xFF1C3552),
        Color(0xFF102033),
        Color(0xFF060C14),
        Color(0xFF000000),
      ],
    WeatherEffectType.fog => const [
        Color(0xFF2B3E4D),
        Color(0xFF17222B),
        Color(0xFF090E12),
        Color(0xFF000000),
      ],
    WeatherEffectType.coldFrost => const [
        Color(0xFF174F7A),
        Color(0xFF0E2B44),
        Color(0xFF050F1A),
        Color(0xFF000000),
      ],
    WeatherEffectType.hotSun => const [
        Color(0xFF2689E6),
        Color(0xFF4298D8),
        Color(0xFF3A2411),
        Color(0xFF000000),
      ],
    WeatherEffectType.partlyCloudy => isSunset
        ? const [
            Color(0xFF3E3556),
            Color(0xFF2A263D),
            Color(0xFF0E0F17),
            Color(0xFF000000),
          ]
        : const [
            Color(0xFF1A4E85),
            Color(0xFF112A48),
            Color(0xFF060C14),
            Color(0xFF000000),
          ],
    WeatherEffectType.clearNight => const [
        Color(0xFF0C1838),
        Color(0xFF080F24),
        Color(0xFF03050D),
        Color(0xFF000000),
      ],
    WeatherEffectType.clearDay => isDawn
        ? const [
            Color(0xFF2A3B7A),
            Color(0xFF7B486A),
            Color(0xFF452421),
            Color(0xFF000000),
          ]
        : isSunset
            ? const [
                Color(0xFF262D64),
                Color(0xFF9C4735),
                Color(0xFF3B1B15),
                Color(0xFF000000),
              ]
            : const [
                Color(0xFF1465C0),
                Color(0xFF16437A),
                Color(0xFF071526),
                Color(0xFF000000),
              ],
  };
}

/// Top Home Hero styled like Samsung Weather, moving sun/moon with clock time.
class SamsungWeatherBanner extends StatefulWidget {
  const SamsungWeatherBanner({
    super.key,
    required this.onSearch,
    this.onTapForecast,
    this.compactHomeHeader = false,
    this.cloudyNightPreview = false,
    this.localLakeScene = false,
    this.sceneClock,
    this.sceneCoordinates,
    this.sceneCloudCover,
    this.skyContinuation,
    this.sceneWeather,
    this.homeEdgeColor,
  });

  final VoidCallback onSearch;
  final VoidCallback? onTapForecast;
  final bool compactHomeHeader;
  final bool cloudyNightPreview;
  final bool localLakeScene;
  /// Deterministic preview inputs; production uses the weather service clock/fix.
  final DateTime Function()? sceneClock;
  final SkyCoordinates? sceneCoordinates;
  final int? sceneCloudCover;
  final LakeSkyContinuation? skyContinuation;
  final WeatherData? sceneWeather;
  final Color? homeEdgeColor;

  @override
  State<SamsungWeatherBanner> createState() => _SamsungWeatherBannerState();
}

class _SamsungWeatherBannerState extends State<SamsungWeatherBanner>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  late final AnimationController _cloudController;
  bool get _lakeScene => widget.cloudyNightPreview || widget.localLakeScene;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    );
    _cloudController = AnimationController(vsync: this,
      duration: const Duration(minutes: 10));
    WidgetsBinding.instance.addObserver(this);
  }

  ScrollPosition? _scroll;
  ValueNotifier<Rect?>? _cutout;
  bool _active = true;
  bool _canMove = false;
  bool _onHome = false;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _scroll) {
      _scroll?.removeListener(_scheduleVisibility);
      _scroll = position?..addListener(_scheduleVisibility);
    }
    _cutout = context.findAncestorStateOfType<_WeatherAtmosphereOverlayState>()?._cutout;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active) {
      _controller.stop();
      _cloudController.stop();
    } else {
      if (widget.localLakeScene && mounted) setState(() {});
      _scheduleVisibility();
    }
  }

  void _scheduleVisibility() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      Rect? bounds;
      if (_onHome && box != null && box.attached && box.hasSize) {
        final viewport = Offset.zero & MediaQuery.sizeOf(context);
        final rect = box.localToGlobal(Offset.zero) & box.size;
        if (rect.overlaps(viewport)) bounds = rect.intersect(viewport);
      }
      if (_lakeScene) _cutout?.value = bounds;
      final animate = bounds != null && _active && _canMove;
      if (animate && !_controller.isAnimating) _controller.repeat();
      if (!animate && _controller.isAnimating) _controller.stop();
      if (animate && _lakeScene && !_cloudController.isAnimating) {
        _cloudController.repeat();
      }
      if ((!animate || !_lakeScene) && _cloudController.isAnimating) {
        _cloudController.stop();
      }
    });
  }

  @override
  void dispose() {
    _scroll?.removeListener(_scheduleVisibility);
    WidgetsBinding.instance.removeObserver(this);
    if (_lakeScene) _cutout?.value = null;
    _controller.dispose();
    _cloudController.dispose();
    super.dispose();
  }

  // Display data for this banner only. Never select a global weather preset.
  static const _cloudy = WeatherData(
    temperature: 19, apparentTemperature: 18, weatherCode: 3,
    conditionName: 'Cloudy night', cityName: '', placeType: WeatherPlaceType.lake,
    recommendedMood: '', searchQuery: '', accentColor: Color(0xff92cbff),
    isDay: false, cloudCover: 78,
  );

  @override
  Widget build(BuildContext context) {
    final atmosphere = WeatherAtmosphere.instance;
    final preview = widget.cloudyNightPreview;
    return ListenableBuilder(
      listenable: Listenable.merge([
        if (!preview) atmosphere,
        atmosphere.clockFormat,
        if (!preview) RecommendationCopy.instance,
        if (_lakeScene) atmosphere.surfaceFullNotifier,
        if (_lakeScene) atmosphere.pauseOverlayNotifier,
        AppHaptics(),
      ]),
      builder: (context, _) {
        final reduced = MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
        _onHome = TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true) &&
            (!_lakeScene || (atmosphere.onHomeTab && !atmosphere.pauseOverlayNotifier.value));
        _canMove = !reduced;
        _scheduleVisibility();
        final realNow = widget.sceneClock?.call();
        final clock = preview ? DateTime(2026, 1, 1, 22) : atmosphere.effectiveClock(realNow);
        final weather = preview ? _cloudy : widget.sceneWeather ?? atmosphere.effectiveWeather(realNow);
        final effect = preview ? WeatherEffectType.partlyCloudy
            : weather?.effectType(clock) ?? atmosphere.activeEffect(realNow);
        final lakeWeather = preview ? LakeWeather.neutral : LakeWeather.forReport(weather);
        final lakeSky = preview ? LakeSky.preview : _lakeScene ? LakeSky.at(
          clock,
          coordinates: widget.sceneCoordinates ?? atmosphere.sceneCoordinates,
          sunrise: weather?.sunrise,
          sunset: weather?.sunset,
        ) : null;
        final isDay = !preview && atmosphere.isDaytime(realNow);
        final progress = preview ? 0.4 : atmosphere.celestialProgress(realNow);
        final sky = weatherSkyColors(effect, clock);
        final topInset = MediaQuery.paddingOf(context).top;
        final isHot = effect == WeatherEffectType.hotSun;
        final searchButton = Container(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.34),
            shape: BoxShape.circle,
            border: Border.all(
                color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: IconButton(
            tooltip: 'Search songs or artists',
            onPressed: widget.onSearch,
            icon: const Icon(Icons.search_rounded,
                color: Colors.white),
          ),
        );
        const weatherTextShadow = [Shadow(color: Color(0xD0001427), blurRadius: 5)];
        final weatherSummary = Row(
          key: const ValueKey('weatherSummary'),
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (weather != null) ...[
              Text(
                '${weather.temperature.round()}°',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: widget.compactHomeHeader ? 46 : 54,
                  shadows: weatherTextShadow,
                  fontWeight: FontWeight.w200,
                  height: 0.95,
                  letterSpacing: -2.0,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        !isDay && weather.weatherCode <= 1
                            ? 'Clear Night'
                            : weather.conditionName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          shadows: weatherTextShadow,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Feels ${weather.apparentTemperature?.round() ?? weather.temperature.round()}°C',
                        style: TextStyle(
                          color:
                              Colors.white.withValues(alpha: 0.88),
                          fontSize: 12,
                          shadows: weatherTextShadow,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else ...[
              Icon(
                isDay
                    ? Icons.wb_sunny_outlined
                    : Icons.nights_stay_outlined,
                color: Colors.white.withValues(alpha: 0.92),
                size: 38,
                shadows: weatherTextShadow,
              ),
              const SizedBox(width: 10),
              Text(
                formatWeatherBannerClock(clock, use24Hour: atmosphere.use24HourClock),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: 34,
                  shadows: weatherTextShadow,
                  fontWeight: FontWeight.w200,
                  letterSpacing: -1.0,
                ),
              ),
            ],
          ],
        );

        return GestureDetector(
          onLongPress: () => showWeatherPreviewSheet(context),
          onTap: widget.onTapForecast,
          child: ClipRect(
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: sky,
                        stops: const [0.0, 0.42, 0.78, 1.0],
                      ),
                    ),
                  ),
                ),
                if (isHot)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(lerpDouble(-0.7, 0.7, progress)!, -0.65),
                          radius: 1.15,
                          colors: [
                            const Color(0xFFFFEEAA).withValues(alpha: 0.42),
                            const Color(0xFFFFB24A).withValues(alpha: 0.16),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                if (lakeSky != null)
                  Positioned.fill(
                    child: CloudyNightScene(
                      phase: reduced ? const AlwaysStoppedAnimation(0.0) : _controller,
                      cloudDrift: reduced ? const AlwaysStoppedAnimation(0.0) : _cloudController,
                      sky: lakeSky,
                      referenceMoon: preview,
                      weather: lakeWeather,
                      haze: widget.sceneCloudCover == null ? lakeWeather.haze
                          : lakeCloudHaze(cloudCover: widget.sceneCloudCover),
                      topInset: topInset,
                      homeEdgeColor: widget.homeEdgeColor,
                      skyContinuation: widget.skyContinuation,
                    ),
                  )
                else
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _controller,
                        builder: (context, _) => CustomPaint(
                          painter: _SamsungSkyPainter(
                            phase: _controller.value,
                            effect: effect,
                            isDay: isDay,
                            celestialProgress: progress,
                            cloudCover: weather?.cloudCover ?? 20,
                            celestialTopInset: widget.compactHomeHeader
                                ? topInset + 54 : 0,
                          ),
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    topInset + (widget.compactHomeHeader ? 4 : 10),
                    16,
                    widget.compactHomeHeader ? 14 : 18,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: searchButton,
                      ),
                      SizedBox(height: widget.compactHomeHeader ? 2 : 18),
                      weatherSummary,
                      SizedBox(height: widget.compactHomeHeader ? 7 : 14),
                      Text(
                        preview ? 'Night sounds' : RecommendationCopy.instance.headline(clock),
                        key: const ValueKey('weatherMoodHeadline'),
                        maxLines: widget.compactHomeHeader ? 1 : null,
                        overflow: widget.compactHomeHeader ? TextOverflow.ellipsis : null,
                        style: Theme.of(context).textTheme.displaySmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.9,
                              fontSize: widget.compactHomeHeader ? 20 : 32,
                              color: Colors.white,
                              shadows: const [
                                Shadow(
                                  color: Colors.black54,
                                  blurRadius: 14,
                                ),
                              ],
                            ),
                      ),
                      if (!widget.compactHomeHeader) ...[
                        const SizedBox(height: 4),
                        Text(
                          key: const ValueKey('weatherMoodSubtitle'),
                          RecommendationCopy.instance.greeting(
                            clock,
                            sky: weather == null ? null : effect,
                          ),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.84),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            shadows: const [
                              Shadow(color: Colors.black54, blurRadius: 10),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class WeatherAtmosphereOverlay extends StatefulWidget {
  const WeatherAtmosphereOverlay({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<WeatherAtmosphereOverlay> createState() =>
      _WeatherAtmosphereOverlayState();
}

// Keep the app-wide effects everywhere except the visible preview rectangle.
class _OutsideBanner extends CustomClipper<Path> {
  _OutsideBanner(this.area) : super(reclip: area);
  final ValueNotifier<Rect?> area;

  @override
  Path getClip(Size size) {
    final path = Path()..addRect(Offset.zero & size);
    if (area.value case final rect?) {
      path.fillType = PathFillType.evenOdd;
      path.addRect(rect);
    }
    return path;
  }

  @override
  bool shouldReclip(_OutsideBanner oldClipper) => area != oldClipper.area;
}

class _WeatherAtmosphereOverlayState extends State<WeatherAtmosphereOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final _cutout = ValueNotifier<Rect?>(null);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 20),
    )..repeat();
  }

  @override
  void dispose() {
    _cutout.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final atmosphere = WeatherAtmosphere.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        atmosphere,
        atmosphere.surfaceFullNotifier,
        atmosphere.pauseOverlayNotifier,
      ]),
      builder: (context, _) {
        final userIntensity = atmosphere.effectIntensity;
        final reducedMotion =
            MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
        final paused = reducedMotion ||
            userIntensity <= 0.01 ||
            atmosphere.pauseOverlayNotifier.value;
        if (paused && _controller.isAnimating) {
          _controller.stop();
        } else if (!paused && !_controller.isAnimating) {
          _controller.repeat();
        }
        if (userIntensity <= 0.01) return widget.child;
        final full = atmosphere.onHomeTab;
        final intensity = (full ? 1.0 : 0.4) * userIntensity;
        final effect = atmosphere.activeEffect();
        final clock = atmosphere.effectiveClock();
        final isDay = atmosphere.isDaytime();
        final progress = atmosphere.celestialProgress();
        final washTint = _atmosphericGlowTint(effect, clock);
        final washAlpha = effect == WeatherEffectType.hotSun
            ? (0.09 * intensity)
            : (0.055 * intensity);

        return Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            Positioned.fill(
              child: ClipPath(
                clipper: _OutsideBanner(_cutout),
                clipBehavior: Clip.hardEdge,
                child: Stack(fit: StackFit.expand, children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              washTint.withValues(alpha: washAlpha),
                              Colors.transparent,
                            ],
                            stops: const [0.0, 0.42],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!atmosphere.pauseOverlayNotifier.value)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: _controller,
                            builder: (context, _) => CustomPaint(
                              painter: _ForegroundWeatherPainter(
                                phase: _controller.value,
                                effect: effect,
                                intensity: intensity,
                                isDay: isDay,
                                celestialProgress: progress,
                                clock: clock,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ],
        );
      },
    );
  }
}

Color _atmosphericGlowTint(WeatherEffectType effect, DateTime clock) {
  return switch (effect) {
    WeatherEffectType.hotSun => const Color(0xFFFFBA52),
    WeatherEffectType.clearDay =>
      (clock.hour >= 17 || clock.hour < 8)
          ? const Color(0xFFFF8C52)
          : const Color(0xFF4CA8FF),
    WeatherEffectType.snow => const Color(0xFF9AD4FF),
    WeatherEffectType.coldFrost => const Color(0xFF6BC1FF),
    WeatherEffectType.rain => const Color(0xFF4A7BB8),
    WeatherEffectType.thunderstorm => const Color(0xFF7B6AFF),
    WeatherEffectType.fog => const Color(0xFFAAB8C5),
    WeatherEffectType.partlyCloudy => const Color(0xFF6C92B8),
    WeatherEffectType.clearNight => const Color(0xFF4D6CC8),
  };
}

/// Wraps UI cards / MiniPlayer / nav dock so snow accumulates or rain beads
/// appear directly on top edges for a tactile real-world effect.
class WeatherSurfaceFrost extends StatelessWidget {
  const WeatherSurfaceFrost({
    super.key,
    required this.child,
    this.borderRadius = 24,
    this.strength = 1.0,
  });

  final Widget child;
  final double borderRadius;
  final double strength;

  @override
  Widget build(BuildContext context) {
    final atmosphere = WeatherAtmosphere.instance;
    return ListenableBuilder(
      listenable: atmosphere,
      builder: (context, builtChild) {
        final effStrength = strength * atmosphere.effectIntensity;
        final effect = atmosphere.activeEffect();
        final showRim = effStrength > 0.01 &&
            (effect == WeatherEffectType.snow ||
                effect == WeatherEffectType.rain ||
                effect == WeatherEffectType.thunderstorm ||
                effect == WeatherEffectType.coldFrost ||
                effect == WeatherEffectType.fog ||
                effect == WeatherEffectType.hotSun);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            builtChild!,
            if (showRim)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _ElementWeatherRimPainter(
                      effect: effect,
                      borderRadius: borderRadius,
                      strength: effStrength,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
      child: child,
    );
  }
}

Future<void> showWeatherPreviewSheet(BuildContext context) {
  AnalyticsRuntime.instance.feature(AnalyticsFeature.weather, AnalyticsAction.open);
  final atmosphere = WeatherAtmosphere.instance;
  return showSoulGlassSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.78,
    ),
    backgroundColor: const Color(0xFF12121A),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => SafeArea(
      child: ListenableBuilder(
        listenable: atmosphere,
        builder: (_, __) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          children: [
            const Text(
              'Weather & Sky Effect',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF1B1C25),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.location_on_rounded,
                      size: 16, color: Colors.white70),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      atmosphere.statusBarSummary(),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Refresh location',
                    onPressed: () {
                      AnalyticsRuntime.instance.feature(AnalyticsFeature.weather, AnalyticsAction.use);
                      unawaited(atmosphere.refresh(promptPermission: true, force: true));
                    },
                    icon: const Icon(Icons.refresh_rounded,
                        size: 18, color: Colors.white70),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            for (final preset in WeatherScenePreset.values)
              ListTile(
                dense: true,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                leading: Icon(
                  switch (preset) {
                    WeatherScenePreset.live => Icons.my_location_rounded,
                    WeatherScenePreset.hotNoon => Icons.wb_sunny_rounded,
                    WeatherScenePreset.sunnyMorning => Icons.wb_twilight_rounded,
                    WeatherScenePreset.rainy => Icons.water_drop_rounded,
                    WeatherScenePreset.snowy => Icons.ac_unit_rounded,
                    WeatherScenePreset.thunderstorm => Icons.thunderstorm_rounded,
                    WeatherScenePreset.coldFog => Icons.foggy,
                    WeatherScenePreset.starryNight => Icons.nights_stay_rounded,
                  },
                  color: atmosphere.preset == preset
                      ? Colors.amberAccent
                      : Colors.white70,
                ),
                title: Text(
                  preset.label,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  preset.subtitle,
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
                trailing: atmosphere.preset == preset
                    ? const Icon(Icons.check_circle_rounded,
                        color: Colors.amberAccent)
                    : null,
                onTap: () {
                  AnalyticsRuntime.instance.feature(AnalyticsFeature.weather, AnalyticsAction.use);
                  atmosphere.setPreset(preset);
                  Navigator.pop(sheetContext);
                },
              ),
          ],
        ),
      ),
    ),
  );
}

class _SamsungSkyPainter extends CustomPainter {
  const _SamsungSkyPainter({
    required this.phase,
    required this.effect,
    required this.isDay,
    required this.celestialProgress,
    required this.cloudCover,
    this.celestialTopInset = 0,
  });

  final double phase;
  final WeatherEffectType effect;
  final bool isDay;
  final double celestialProgress;
  final int cloudCover;
  final double celestialTopInset;

  @override
  void paint(Canvas canvas, Size size) {
    if (!isDay) {
      _paintStars(canvas, size);
    }

    _paintCelestialArc(canvas, size);

    if (effect == WeatherEffectType.partlyCloudy ||
        effect == WeatherEffectType.rain ||
        effect == WeatherEffectType.thunderstorm ||
        effect == WeatherEffectType.snow ||
        cloudCover >= 45) {
      _paintClouds(canvas, size);
    }

    if (effect == WeatherEffectType.fog ||
        effect == WeatherEffectType.coldFrost) {
      _paintMist(canvas, size, cold: effect == WeatherEffectType.coldFrost);
    }

    if (effect == WeatherEffectType.thunderstorm) {
      _paintLightning(canvas, size);
    }
  }

  Offset _arcPoint(Size size, double t) {
    final height = max(0.0, size.height - celestialTopInset);
    final p0 = Offset(size.width * 0.42, celestialTopInset + height * 0.72);
    final p1 = Offset(size.width * 0.72, celestialTopInset + height * 0.14);
    final p2 = Offset(size.width * (celestialTopInset > 0 ? 0.90 : 0.96),
        celestialTopInset + height * 0.68);
    final u = 1.0 - t;
    return Offset(
      u * u * p0.dx + 2 * u * t * p1.dx + t * t * p2.dx,
      u * u * p0.dy + 2 * u * t * p1.dy + t * t * p2.dy,
    );
  }

  void _paintCelestialArc(Canvas canvas, Size size) {
    final trackPaint = Paint()
      ..color = Colors.white.withValues(alpha: isDay ? 0.14 : 0.1)
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke;

    const dashCount = 22;
    for (var i = 0; i < dashCount; i += 2) {
      final a = _arcPoint(size, i / dashCount);
      final b = _arcPoint(size, (i + 0.8) / dashCount);
      canvas.drawLine(a, b, trackPaint);
    }

    final body = _arcPoint(size, celestialProgress);
    final dimmed = effect == WeatherEffectType.rain ||
        effect == WeatherEffectType.thunderstorm ||
        effect == WeatherEffectType.fog;
    final bodyAlpha = dimmed ? 0.32 : 1.0;

    if (isDay) {
      final isHot = effect == WeatherEffectType.hotSun;
      final glowRadius = isHot ? 96.0 : 62.0;
      final haloPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            (isHot ? const Color(0xFFFFF4C2) : const Color(0xFFFFE599))
                .withValues(alpha: (isHot ? 0.78 : 0.48) * bodyAlpha),
            (isHot ? const Color(0xFFFF9800) : const Color(0xFFFFB74D))
                .withValues(alpha: 0.18 * bodyAlpha),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: body, radius: glowRadius));
      canvas.drawCircle(body, glowRadius, haloPaint);

      // Rotating soft solar rays.
      final rayCount = isHot ? 12 : 8;
      final rayPaint = Paint()
        ..color = Colors.white.withValues(alpha: (isHot ? 0.24 : 0.12) * bodyAlpha)
        ..strokeWidth = isHot ? 2.2 : 1.4
        ..strokeCap = StrokeCap.round;
      final rot = phase * pi * 2;
      for (var i = 0; i < rayCount; i++) {
        final angle = rot + (i * 2 * pi / rayCount);
        final inner = isHot ? 20.0 : 16.0;
        final outer = (isHot ? 44.0 : 28.0) + sin(phase * pi * 6 + i) * 4;
        canvas.drawLine(
          body + Offset(cos(angle) * inner, sin(angle) * inner),
          body + Offset(cos(angle) * outer, sin(angle) * outer),
          rayPaint,
        );
      }

      final coreRadius = isHot ? 17.0 : 13.5;
      canvas.drawCircle(
        body,
        coreRadius,
        Paint()
          ..color = const Color(0xFFFFF8DC).withValues(alpha: 0.96 * bodyAlpha),
      );
    } else {
      final moonHalo = Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF9EC5FF).withValues(alpha: 0.34 * bodyAlpha),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: body, radius: 52));
      canvas.drawCircle(body, 52, moonHalo);

      final outerMoon = Path()
        ..addOval(Rect.fromCircle(center: body, radius: 12.5));
      final cutout = Path()
        ..addOval(Rect.fromCircle(center: body + const Offset(5.2, -3.4), radius: 10.5));
      canvas.drawPath(
        Path.combine(PathOperation.difference, outerMoon, cutout),
        Paint()
          ..color = const Color(0xFFEAF2FF).withValues(alpha: 0.94 * bodyAlpha),
      );
    }
  }

  static final _starSeeds = List.generate(34, (i) {
    final rng = Random(42 + i * 17);
    return (x: rng.nextDouble(), y: rng.nextDouble(), r: 0.7 + (i % 3) * 0.45);
  }, growable: false);

  void _paintStars(Canvas canvas, Size size) {
    final starAlpha =
        effect == WeatherEffectType.clearNight ? 0.85 : 0.25;
    final starPaint = Paint();
    for (var i = 0; i < _starSeeds.length; i++) {
      final seed = _starSeeds[i];
      final x = seed.x * size.width;
      final y = seed.y * size.height * 0.72;
      final twinkle = 0.35 + 0.65 * sin(phase * pi * 4 + i * 1.7).abs();
      starPaint.color = Colors.white.withValues(alpha: twinkle * starAlpha);
      canvas.drawCircle(
        Offset(x, y),
        seed.r,
        starPaint,
      );
    }

    // Subtle shooting star once per animation loop.
    final meteorT = (phase * 3) % 1.0;
    if (effect == WeatherEffectType.clearNight && meteorT < 0.22) {
      final t = meteorT / 0.22;
      final start = Offset(
        lerpDouble(size.width * 0.25, size.width * 0.72, t)!,
        lerpDouble(size.height * 0.12, size.height * 0.38, t)!,
      );
      final tail = start - const Offset(36, 18);
      canvas.drawLine(
        tail,
        start,
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.transparent,
              Colors.white.withValues(alpha: (1 - t) * 0.7),
            ],
          ).createShader(Rect.fromPoints(tail, start))
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _paintClouds(Canvas canvas, Size size) {
    final dark = effect == WeatherEffectType.rain ||
        effect == WeatherEffectType.thunderstorm;
    final baseColor = dark
        ? const Color(0xFF475B73)
        : (isDay ? Colors.white : const Color(0xFF6B7F9E));
    final alpha = dark ? 0.22 : (isDay ? 0.16 : 0.12);
    final drift = phase * size.width * 0.45;

    for (var i = 0; i < 4; i++) {
      final cx = ((size.width * (0.28 * i)) + drift) % (size.width + 160) - 80;
      final cy = size.height * (0.18 + (i % 2) * 0.16);
      final r1 = Rect.fromCenter(center: Offset(cx, cy), width: 168, height: 64);
      canvas.drawOval(
        r1,
        Paint()
          ..shader = RadialGradient(
            colors: [
              baseColor.withValues(alpha: alpha),
              baseColor.withValues(alpha: 0),
            ],
          ).createShader(r1),
      );
      final r2 = Rect.fromCenter(
          center: Offset(cx + 38, cy - 10), width: 112, height: 52);
      canvas.drawOval(
        r2,
        Paint()
          ..shader = RadialGradient(
            colors: [
              baseColor.withValues(alpha: alpha * 0.9),
              baseColor.withValues(alpha: 0),
            ],
          ).createShader(r2),
      );
    }
  }

  void _paintMist(Canvas canvas, Size size, {required bool cold}) {
    final shift = sin(phase * pi * 2) * 32;
    final tint = cold ? const Color(0xFFAAD8FF) : Colors.white;
    final alpha = cold ? 0.09 : 0.12;
    for (var i = 0; i < 3; i++) {
      final rect = Rect.fromCenter(
        center: Offset(
          size.width * 0.5 + shift * (i.isEven ? 1 : -1),
          size.height * (0.38 + i * 0.22),
        ),
        width: size.width * 1.35,
        height: 76,
      );
      canvas.drawOval(
        rect,
        Paint()
          ..shader = RadialGradient(
            colors: [
              tint.withValues(alpha: alpha),
              tint.withValues(alpha: 0),
            ],
          ).createShader(rect),
      );
    }
  }

  void _paintLightning(Canvas canvas, Size size) {
    final pulse = (phase * 5) % 1.0;
    if (pulse > 0.08 && pulse < 0.14) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = const Color(0xFFCED8FF).withValues(alpha: 0.16),
      );
      final x0 = size.width * 0.72;
      final path = Path()
        ..moveTo(x0, 0)
        ..lineTo(x0 - 18, size.height * 0.28)
        ..lineTo(x0 + 4, size.height * 0.34)
        ..lineTo(x0 - 22, size.height * 0.66);
      canvas.drawPath(
        path,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.72)
          ..strokeWidth = 2.0
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SamsungSkyPainter old) =>
      old.phase != phase ||
      old.effect != effect ||
      old.isDay != isDay ||
      old.celestialProgress != celestialProgress ||
      old.celestialTopInset != celestialTopInset;
}

class _ForegroundWeatherPainter extends CustomPainter {
  const _ForegroundWeatherPainter({
    required this.phase,
    required this.effect,
    required this.intensity,
    required this.isDay,
    required this.celestialProgress,
    required this.clock,
  });

  final double phase;
  final WeatherEffectType effect;
  final double intensity;
  final bool isDay;
  final double celestialProgress;
  final DateTime clock;

  @override
  void paint(Canvas canvas, Size size) {
    switch (effect) {
      case WeatherEffectType.snow:
        _paintSnowfall(canvas, size);
      case WeatherEffectType.rain:
      case WeatherEffectType.thunderstorm:
        _paintRain(canvas, size, storm: effect == WeatherEffectType.thunderstorm);
      case WeatherEffectType.hotSun:
        _paintHotSunRays(canvas, size);
      case WeatherEffectType.coldFrost:
        _paintFrostCrystals(canvas, size);
      case WeatherEffectType.fog:
        _paintMistDrifts(canvas, size);
      case WeatherEffectType.clearDay:
        _paintSunnyMotes(canvas, size);
      case WeatherEffectType.clearNight:
        _paintNightSparkles(canvas, size);
      case WeatherEffectType.partlyCloudy:
        if (!isDay) _paintNightSparkles(canvas, size);
    }
  }

  static final _snowSeeds = List.generate(60, (i) {
    final rng = Random(107 + i * 13);
    return (
      x: rng.nextDouble(),
      y: rng.nextDouble(),
      r: 1.3 + rng.nextDouble() * 2.5,
      a: 0.35 + rng.nextDouble() * 0.5,
    );
  }, growable: false);

  static final _rainSeeds = List.generate(70, (i) {
    final rng = Random(311 + i * 19);
    return (
      x: rng.nextDouble(),
      y: rng.nextDouble(),
      a: 0.16 + rng.nextDouble() * 0.24,
      dx: rng.nextDouble(),
      dy: 0.08 + rng.nextDouble() * 0.85,
    );
  }, growable: false);

  static final _moteSeeds = List.generate(20, (i) {
    final rng = Random(77 + i * 23);
    return (x: rng.nextDouble(), y: rng.nextDouble());
  }, growable: false);

  static final _frostSeeds = List.generate(26, (i) {
    final rng = Random(512 + i * 29);
    return (x: rng.nextDouble(), y: rng.nextDouble());
  }, growable: false);

  static final _sunnySeeds = List.generate(14, (i) {
    final rng = Random(91 + i * 31);
    return (x: rng.nextDouble(), y: rng.nextDouble());
  }, growable: false);

  static final _nightSeeds = List.generate(18, (i) {
    final rng = Random(199 + i * 37);
    return (x: rng.nextDouble(), y: rng.nextDouble());
  }, growable: false);

  void _paintSnowfall(Canvas canvas, Size size) {
    final count = (52 * intensity).round().clamp(12, 60);
    final flakePaint = Paint();
    for (var i = 0; i < count; i++) {
      final seed = _snowSeeds[i];
      final speed = 1 + (i % 3);
      final radius = seed.r * (0.85 + 0.15 * intensity);
      final sway = sin(phase * pi * 2 * speed + i * 0.9) * 16;
      final x = (seed.x * size.width + sway + size.width) % size.width;
      final y = ((seed.y + phase * speed) % 1.0) * size.height;
      final alpha = (seed.a * (0.55 + 0.45 * intensity)).clamp(0.0, 0.9);
      if (i % 4 == 0) {
        canvas.drawCircle(
          Offset(x, y),
          radius * 1.75,
          flakePaint..color = Colors.white.withValues(alpha: alpha * 0.28),
        );
      }
      canvas.drawCircle(
        Offset(x, y),
        radius,
        flakePaint..color = Colors.white.withValues(alpha: alpha),
      );
    }
  }

  void _paintRain(Canvas canvas, Size size, {required bool storm}) {
    final count = ((storm ? 64 : 44) * intensity).round().clamp(12, 70);
    final streakPaint = Paint()..strokeCap = StrokeCap.round;

    for (var i = 0; i < count; i++) {
      final seed = _rainSeeds[i];
      final speed = 3 + (i % 3);
      final x0 = (seed.x * size.width + phase * 50 * speed) % size.width;
      final y0 = ((seed.y + phase * speed * 1.4) % 1.0) * size.height;
      final len = (14.0 + (i % 4) * 7.0) * (0.75 + 0.25 * intensity);
      final alpha = seed.a * (0.55 + 0.45 * intensity);
      streakPaint
        ..color = const Color(0xFFBBD9FF).withValues(alpha: alpha)
        ..strokeWidth = i.isEven ? 1.05 : 1.45;
      canvas.drawLine(Offset(x0, y0), Offset(x0 - 4.5, y0 + len), streakPaint);
    }

    // Subtle clinging water droplets near glass corners/bottom.
    final dropCount = (14 * intensity).round().clamp(4, 18);
    final dropPaint = Paint();
    for (var i = 0; i < dropCount; i++) {
      final seed = _rainSeeds[i];
      final dx = seed.dx * size.width;
      final dy = seed.dy * size.height;
      final r = 1.6 + (i % 3) * 0.8;
      canvas.drawCircle(
        Offset(dx, dy),
        r,
        dropPaint..color = Colors.white.withValues(alpha: 0.14 * intensity),
      );
      canvas.drawCircle(
        Offset(dx - 0.5, dy - 0.5),
        r * 0.45,
        dropPaint..color = Colors.white.withValues(alpha: 0.28 * intensity),
      );
    }

    if (storm) {
      final flash = (phase * 7) % 1.0;
      if (flash < 0.03) {
        canvas.drawRect(
          Offset.zero & size,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.09 * intensity),
        );
      }
    }
  }

  void _paintHotSunRays(Canvas canvas, Size size) {
    final origin = Offset(
      lerpDouble(size.width * 0.2, size.width * 0.85, celestialProgress)!,
      size.height * 0.04,
    );
    final pulse = 0.88 + 0.12 * sin(phase * pi * 4);
    final bloom = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFF3B8).withValues(alpha: 0.22 * intensity * pulse),
          const Color(0xFFFF9800).withValues(alpha: 0.08 * intensity * pulse),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(
          center: origin, radius: size.width * (0.72 + 0.2 * intensity)));
    canvas.drawCircle(
        origin, size.width * (0.72 + 0.2 * intensity), bloom);

    // Rising subtle heat shimmer motes.
    final count = (18 * intensity).round().clamp(5, 20);
    final motePaint = Paint()
      ..color = const Color(0xFFFFE599).withValues(alpha: 0.24 * intensity);
    for (var i = 0; i < count; i++) {
      final seed = _moteSeeds[i];
      final x = (seed.x * size.width + sin(phase * pi * 2 + i) * 14) %
          size.width;
      final y = (1.0 - ((seed.y + phase * 1.2) % 1.0)) * size.height * 0.7;
      canvas.drawCircle(
        Offset(x, y),
        1.5 + (i % 2),
        motePaint,
      );
    }
  }

  void _paintFrostCrystals(Canvas canvas, Size size) {
    final count = (24 * intensity).round().clamp(6, 26);
    final frostPaint = Paint();
    for (var i = 0; i < count; i++) {
      final seed = _frostSeeds[i];
      final x = seed.x * size.width;
      final y = ((seed.y + phase * 0.6) % 1.0) * size.height;
      final twinkle = 0.3 + 0.7 * sin(phase * pi * 4 + i).abs();
      canvas.drawCircle(
        Offset(x, y),
        1.4 + (i % 2) * 0.8,
        frostPaint
          ..color = const Color(0xFFBAE6FF)
              .withValues(alpha: 0.28 * twinkle * intensity),
      );
    }
  }

  void _paintMistDrifts(Canvas canvas, Size size) {
    final shift = sin(phase * pi * 2) * 40;
    for (var i = 0; i < (intensity > 0.6 ? 3 : 1); i++) {
      final rect = Rect.fromCenter(
        center: Offset(size.width * 0.5 + shift * (i.isEven ? 1 : -1),
            size.height * (0.18 + i * 0.3)),
        width: size.width * 1.4,
        height: 130,
      );
      canvas.drawOval(
        rect,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 0.055 * intensity),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(rect),
      );
    }
  }

  void _paintSunnyMotes(Canvas canvas, Size size) {
    final count = (12 * intensity).round().clamp(4, 14);
    final motePaint = Paint();
    for (var i = 0; i < count; i++) {
      final seed = _sunnySeeds[i];
      final x = (seed.x * size.width + phase * 30) % size.width;
      final y = seed.y * size.height * 0.55;
      final alpha = (0.12 + 0.14 * sin(phase * pi * 4 + i).abs()) * intensity;
      canvas.drawCircle(
        Offset(x, y),
        1.6,
        motePaint..color = const Color(0xFFFFE7A8).withValues(alpha: alpha),
      );
    }
  }

  void _paintNightSparkles(Canvas canvas, Size size) {
    final count = (16 * intensity).round().clamp(5, 18);
    final sparklePaint = Paint();
    for (var i = 0; i < count; i++) {
      final seed = _nightSeeds[i];
      final x = seed.x * size.width;
      final y = seed.y * size.height * 0.35;
      final twinkle = 0.2 + 0.8 * sin(phase * pi * 4 + i * 1.3).abs();
      canvas.drawCircle(
        Offset(x, y),
        1.0,
        sparklePaint..color = Colors.white.withValues(alpha: 0.32 * twinkle * intensity),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ForegroundWeatherPainter old) =>
      old.phase != phase ||
      old.effect != effect ||
      old.intensity != intensity ||
      old.isDay != isDay;
}

/// Lightweight overlay-only frost/rain rim that can sit as a Stack sibling
/// without wrapping or reparenting its target widget.
class WeatherRimOverlay extends StatelessWidget {
  const WeatherRimOverlay({
    super.key,
    this.borderRadius = 24,
    this.strength = 1.0,
  });

  final double borderRadius;
  final double strength;

  @override
  Widget build(BuildContext context) {
    final atmosphere = WeatherAtmosphere.instance;
    return ListenableBuilder(
      listenable: atmosphere,
      builder: (context, _) {
        final effStrength = strength * atmosphere.effectIntensity;
        final effect = atmosphere.activeEffect();
        final showRim = effStrength > 0.01 &&
            (effect == WeatherEffectType.snow ||
                effect == WeatherEffectType.rain ||
                effect == WeatherEffectType.thunderstorm ||
                effect == WeatherEffectType.coldFrost ||
                effect == WeatherEffectType.fog ||
                effect == WeatherEffectType.hotSun);
        if (!showRim) return const SizedBox.shrink();
        return IgnorePointer(
          child: CustomPaint(
            painter: _ElementWeatherRimPainter(
              effect: effect,
              borderRadius: borderRadius,
              strength: effStrength,
            ),
          ),
        );
      },
    );
  }
}

class _ElementWeatherRimPainter extends CustomPainter {
  const _ElementWeatherRimPainter({
    required this.effect,
    required this.borderRadius,
    required this.strength,
  });

  final WeatherEffectType effect;
  final double borderRadius;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    if (effect == WeatherEffectType.snow) {
      // Soft powdery snow mound resting cleanly along top border of card/player.
      final path = Path();
      final inset = min(borderRadius * 0.55, size.width * 0.15);
      final startX = inset;
      final endX = size.width - inset;
      path.moveTo(startX, 1.5);
      const bumps = 6;
      final segW = (endX - startX) / bumps;
      for (var i = 0; i < bumps; i++) {
        final mx = startX + segW * (i + 0.5);
        final peak = (i.isEven ? -3.4 : -2.1) * strength;
        path.quadraticBezierTo(mx, peak, startX + segW * (i + 1), 1.5);
      }
      path.lineTo(endX, 4.0);
      path.quadraticBezierTo(size.width * 0.5, 2.2, startX, 4.0);
      path.close();

      canvas.drawPath(
        path,
        Paint()..color = Colors.white.withValues(alpha: 0.86 * strength),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFFBBE6FF).withValues(alpha: 0.4 * strength)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    } else if (effect == WeatherEffectType.rain ||
        effect == WeatherEffectType.thunderstorm) {
      // Wet top sheen + multi-size glistening rain droplets & hanging beads.
      final inset = min(borderRadius * 0.6, size.width * 0.15);
      canvas.drawLine(
        Offset(inset, 1),
        Offset(size.width - inset, 1),
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.transparent,
              const Color(0xFF9AC9FF).withValues(alpha: 0.44 * strength),
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTWH(inset, 0, size.width - inset * 2, 2))
          ..strokeWidth = 1.8,
      );
      final dropXs = [0.16, 0.34, 0.52, 0.68, 0.84];
      for (var i = 0; i < dropXs.length; i++) {
        final x = size.width * dropXs[i];
        final r = (i.isEven ? 2.4 : 1.7) * (0.7 + 0.3 * strength);
        canvas.drawCircle(
          Offset(x, 2.2),
          r,
          Paint()..color = const Color(0xFFBFE0FF).withValues(alpha: 0.32 * strength),
        );
        canvas.drawCircle(
          Offset(x - 0.5, 1.8),
          r * 0.45,
          Paint()..color = Colors.white.withValues(alpha: 0.55 * strength),
        );
      }
    } else if (effect == WeatherEffectType.fog) {
      final inset = min(borderRadius * 0.6, size.width * 0.15);
      canvas.drawLine(
        Offset(inset, 1.5),
        Offset(size.width - inset, 1.5),
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.transparent,
              Colors.white.withValues(alpha: 0.2 * strength),
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTWH(inset, 0, size.width - inset * 2, 3))
          ..strokeWidth = 2.6,
      );
    } else if (effect == WeatherEffectType.coldFrost) {
      final inset = min(borderRadius * 0.6, size.width * 0.15);
      canvas.drawLine(
        Offset(inset, 1),
        Offset(size.width - inset, 1),
        Paint()
          ..color = const Color(0xFFBCE8FF).withValues(alpha: 0.28 * strength)
          ..strokeWidth = 1.2,
      );
    } else if (effect == WeatherEffectType.hotSun) {
      final inset = min(borderRadius * 0.6, size.width * 0.15);
      canvas.drawLine(
        Offset(inset, 1),
        Offset(size.width - inset, 1),
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.transparent,
              const Color(0xFFFFE082).withValues(alpha: 0.34 * strength),
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTWH(inset, 0, size.width - inset * 2, 2))
          ..strokeWidth = 1.4,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ElementWeatherRimPainter old) =>
      old.effect != effect ||
      old.borderRadius != borderRadius ||
      old.strength != strength;
}
