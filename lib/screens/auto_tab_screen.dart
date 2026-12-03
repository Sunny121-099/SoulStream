import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../models/weather_mood.dart';
import '../services/app_haptics.dart';
import '../services/listening_context.dart';
import '../services/player_manager.dart';
import '../services/soul_ai_service.dart';
import '../services/weather_atmosphere.dart';
import '../services/youtube_api_service.dart';
import '../widgets/design_effects.dart';
import '../widgets/samsung_weather_canvas.dart';
import '../widgets/track_actions.dart';

/// Backward-compatible alias for tests referencing the previous tab name.
typedef AutoTabScreen = SoulTabScreen;

/// Personalized Soul tab powered by real-time Time, Location, Weather x Time,
/// and a unified 3-factor Soul AI Mix. Requests permissions only when entered.
class SoulTabScreen extends StatefulWidget {
  const SoulTabScreen({
    super.key,
    this.activationTrigger,
  });

  final ValueListenable<int>? activationTrigger;

  @override
  State<SoulTabScreen> createState() => _SoulTabScreenState();
}

class _SoulTabScreenState extends State<SoulTabScreen> {
  final _catalog = YouTubeApiService();
  final _player = PlayerManager();
  final _atmosphere = WeatherAtmosphere.instance;
  final _soulAi = SoulAiService.instance;
  final _listening = ListeningContext.instance;

  bool _loading = true;
  bool _permissionMissing = false;
  String? _loadError;
  SoulAiRecommendationPlan? _plan;
  final Map<String, List<YouTubeVideoItem>> _sections = {};
  int _lastActivationCount = -1;

  @override
  void initState() {
    super.initState();
    _atmosphere.addListener(_onEnvironmentChanged);
    _soulAi.addListener(_onEnvironmentChanged);
    widget.activationTrigger?.addListener(_onActivated);
    unawaited(_curateAll(promptPermission: false));
  }

  @override
  void didUpdateWidget(covariant SoulTabScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activationTrigger != widget.activationTrigger) {
      oldWidget.activationTrigger?.removeListener(_onActivated);
      widget.activationTrigger?.addListener(_onActivated);
    }
  }

  @override
  void dispose() {
    widget.activationTrigger?.removeListener(_onActivated);
    _atmosphere.removeListener(_onEnvironmentChanged);
    _soulAi.removeListener(_onEnvironmentChanged);
    super.dispose();
  }

  void _onActivated() {
    final value = widget.activationTrigger?.value ?? 0;
    if (value == _lastActivationCount) return;
    _lastActivationCount = value;
    unawaited(_curateAll(promptPermission: true));
  }

  void _onEnvironmentChanged() {
    if (!mounted) return;
    setState(() {});
  }

  WeatherData _resolvedWeather() {
    final clock = _atmosphere.effectiveClock();
    return _atmosphere.effectiveWeather() ??
        WeatherData.fromWmoCode(
          temperature: 23,
          code: 1,
          cityName: 'Local Area',
          now: clock,
          isFallback: true,
        );
  }

  Future<void> _requestLocationIfNeeded({required bool promptPermission}) async {
    if (kIsWeb) return;
    try {
      final serviceOn = await Geolocator.isLocationServiceEnabled();
      if (!serviceOn) {
        if (mounted) setState(() => _permissionMissing = true);
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && promptPermission) {
        permission = await Geolocator.requestPermission();
      }
      final granted = permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
      if (mounted) setState(() => _permissionMissing = !granted);
      if (granted) {
        await _atmosphere.refresh(promptPermission: promptPermission);
      }
    } catch (_) {
      // Safe fallback in unit tests or headless environments.
    }
  }

  Future<void> _curateAll({required bool promptPermission}) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });

    try {
      await _atmosphere.ready;
      await _soulAi.ready;
      await _listening.ready;
      await _requestLocationIfNeeded(promptPermission: promptPermission);

      final clock = _atmosphere.effectiveClock();
      final weather = _resolvedWeather();
      final effect = weather.effectType(clock);

      final personalized = _player.personalizedRecommendations;
      final favArtists = personalized ? <String>{
        ..._listening.preferredArtists,
        ..._player.mostPlayedLovedSongs.map((s) => s.artist),
        ..._player.favorites.map((s) => s.artist),
        ..._player.history.map((s) => s.artist),
      }.where((a) => a.trim().isNotEmpty).take(5).toList(growable: false)
          : const <String>[];

      final topTracks = personalized ? <String>{
        ..._player.mostPlayedLovedSongs.map((s) => s.title),
        ..._player.favorites.map((s) => s.title),
      }.where((t) => t.trim().isNotEmpty).take(5).toList(growable: false)
          : const <String>[];

      final plan = _soulAi.buildContextualPlan(
        weather: weather,
        clock: clock,
        effect: effect,
        favoriteArtists: favArtists,
        topTrackTitles: topTracks,
      );

      if (!mounted) return;
      setState(() => _plan = plan);

      final weatherHint = WeatherMetric.listeningHint(weather.metrics);
      final queries = <String, String>{
        'mix': plan.blendedMix.query,
        'time': plan.timeSection.query,
        'location': plan.locationSection.query,
        'weather': weatherHint == null
            ? plan.weatherTimeSection.query
            : '${favArtists.firstOrNull ?? 'Indian'} $weatherHint songs',
      };

      final results = await Future.wait(
        queries.entries.map((entry) async {
          try {
            final res = await _catalog.searchCatalog(entry.value);
            return MapEntry(entry.key, res.items.take(10).toList(growable: false));
          } catch (_) {
            return MapEntry(entry.key, const <YouTubeVideoItem>[]);
          }
        }),
      );

      if (!mounted) return;
      setState(() {
        _sections
          ..clear()
          ..addEntries(results);
        _loading = false;
        final totalCount =
            results.fold<int>(0, (sum, entry) => sum + entry.value.length);
        if (totalCount == 0) {
          _loadError = ErrorHumor.nextFeedLine();
        }
      });
      if (_listening.enabled && personalized && favArtists.isNotEmpty) {
        final situation = await _listening.readSituation();
        if (!mounted ||
            !identical(_plan, plan) ||
            situation == null ||
            !_player.personalizedRecommendations) {
          return;
        }
        final ranked = await _listening.recommend(
          [...?_sections['mix'], ...?_sections['weather']],
          favArtists,
          situation: situation,
        );
        if (mounted && identical(_plan, plan) && ranked != null &&
            _listening.enabled && _player.personalizedRecommendations) {
          setState(() => _sections['mix'] = ranked.items);
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = ErrorHumor.nextFeedLine();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final clock = _atmosphere.effectiveClock();
    final weather = _resolvedWeather();
    final effect = weather.effectType(clock);
    final plan = _plan ??
        _soulAi.buildContextualPlan(
          weather: weather,
          clock: clock,
          effect: effect,
          favoriteArtists: const [],
          topTrackTitles: const [],
        );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: Colors.white,
          backgroundColor: const Color(0xFF1A1A20),
          onRefresh: () => _curateAll(promptPermission: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 178),
            children: [
              _SoulHeroHeader(
                weather: weather,
                clock: clock,
                plan: plan,
                permissionMissing: _permissionMissing,
                loading: _loading,
                onRefresh: () {
                  AppHaptics().tabTap();
                  unawaited(_curateAll(promptPermission: true));
                },
              ),
              if (weather.metrics.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final metric in WeatherMetric.values)
                      if (weather.metrics[metric] case final value?)
                        Chip(label: Text('${metric.label} · ${metric.format(value)}')),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('Weather by Open-Meteo. Air quality by CAMS.'),
                ),
              ],
              const SizedBox(height: 16),
              if (_loadError != null && _sections.values.every((v) => v.isEmpty))
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SoulStreamErrorState(
                    message: _loadError!,
                    onRetry: () => _curateAll(promptPermission: true),
                  ),
                )
              else ...[
                _SoulSectionCard(
                  sectionKey: 'mix',
                  badge: 'AI BLEND • 3 IN 1',
                  icon: Icons.auto_awesome_rounded,
                  accent: Colors.purpleAccent,
                  plan: plan.blendedMix,
                  tracks: _sections['mix'] ?? const [],
                  loading: _loading && (_sections['mix']?.isEmpty ?? true),
                  player: _player,
                  onRetry: () => _curateAll(promptPermission: true),
                ),
                const SizedBox(height: 16),
                _SoulSectionCard(
                  sectionKey: 'time',
                  badge: 'TIME • ${WeatherData.fineTimeSlot(clock).toUpperCase()}',
                  icon: weather.isDaytimeAt(clock)
                      ? Icons.wb_sunny_rounded
                      : Icons.nightlight_round,
                  accent: Colors.amberAccent,
                  plan: plan.timeSection,
                  tracks: _sections['time'] ?? const [],
                  loading: _loading && (_sections['time']?.isEmpty ?? true),
                  player: _player,
                  onRetry: () => _curateAll(promptPermission: true),
                ),
                const SizedBox(height: 16),
                _SoulSectionCard(
                  sectionKey: 'location',
                  badge: 'LOCATION • ${weather.placeType.label.toUpperCase()}',
                  icon: Icons.place_rounded,
                  accent: Colors.tealAccent,
                  plan: plan.locationSection,
                  tracks: _sections['location'] ?? const [],
                  loading: _loading && (_sections['location']?.isEmpty ?? true),
                  player: _player,
                  onRetry: () => _curateAll(promptPermission: true),
                ),
                const SizedBox(height: 16),
                _SoulSectionCard(
                  sectionKey: 'weather',
                  badge:
                      'WEATHER × ${weather.isDaytimeAt(clock) ? 'DAY' : 'NIGHT'}',
                  icon: Icons.cloud_queue_rounded,
                  accent: weather.accentColor,
                  plan: plan.weatherTimeSection,
                  tracks: _sections['weather'] ?? const [],
                  loading: _loading && (_sections['weather']?.isEmpty ?? true),
                  player: _player,
                  onRetry: () => _curateAll(promptPermission: true),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SoulHeroHeader extends StatelessWidget {
  const _SoulHeroHeader({
    required this.weather,
    required this.clock,
    required this.plan,
    required this.permissionMissing,
    required this.loading,
    required this.onRefresh,
  });

  final WeatherData weather;
  final DateTime clock;
  final SoulAiRecommendationPlan plan;
  final bool permissionMissing;
  final bool loading;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final slot = WeatherData.fineTimeSlot(clock);
    final city = weather.cityName.isNotEmpty && weather.cityName != 'Local Area'
        ? weather.cityName
        : 'Current area';
    return WeatherSurfaceFrost(
      borderRadius: 24,
      strength: 0.9,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              weather.accentColor.withValues(alpha: 0.22),
              const Color(0xC814141A),
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const RelaxSoulIcon(size: 30, active: true),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Soul',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.9,
                    ),
                  ),
                ),
                if (loading)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: ClassicLoadingRing(size: 20),
                  ),
                IconButton(
                  tooltip: permissionMissing
                      ? 'Allow location for Soul'
                      : 'Refresh Soul AI context',
                  onPressed: onRefresh,
                  style: IconButton.styleFrom(
                    backgroundColor: permissionMissing
                        ? Colors.amber.withValues(alpha: 0.18)
                        : Colors.white.withValues(alpha: 0.10),
                  ),
                  icon: Icon(
                    permissionMissing
                        ? Icons.location_off_rounded
                        : Icons.my_location_rounded,
                    size: 18,
                    color: permissionMissing
                        ? Colors.amberAccent
                        : Colors.white,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.34),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              ),
              child: Text(
                '${plan.aiSource} • $slot • ${weather.placeType.label} in $city',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              plan.promptSummary,
              style: const TextStyle(
                color: Colors.white60,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
            if (permissionMissing) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
                onPressed: onRefresh,
                icon: const Icon(Icons.my_location_rounded, size: 17),
                label: const Text(
                  'Grant location & weather permission',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SoulSectionCard extends StatelessWidget {
  const _SoulSectionCard({
    required this.sectionKey,
    required this.badge,
    required this.icon,
    required this.accent,
    required this.plan,
    required this.tracks,
    required this.loading,
    required this.player,
    required this.onRetry,
  });

  final String sectionKey;
  final String badge;
  final IconData icon;
  final Color accent;
  final SoulSectionPlan plan;
  final List<YouTubeVideoItem> tracks;
  final bool loading;
  final PlayerManager player;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final queue = tracks.map((t) => t.toSong()).toList(growable: false);
    return WeatherSurfaceFrost(
      borderRadius: 22,
      strength: 0.85,
      child: Container(
        key: Key('soul_section_$sectionKey'),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        decoration: BoxDecoration(
          color: const Color(0xBC131318),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: accent.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 13, color: accent),
                      const SizedBox(width: 5),
                      Text(
                        badge,
                        style: TextStyle(
                          color: accent,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (tracks.isNotEmpty)
                  TextButton(
                    onPressed: () {
                      AppHaptics().tabTap();
                      player.playSong(queue.first, queue: queue);
                    },
                    child: const Text(
                      'Play all',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              plan.title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              plan.subtitle,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              plan.reason,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
            if (loading)
              const _SoulHorizontalSkeleton()
            else if (tracks.isEmpty)
              Center(
                child: TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Ask Soul AI again'),
                ),
              )
            else
              SizedBox(
                height: 172,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: tracks.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    final song = queue[index];
                    return SizedBox(
                      width: 124,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => player.playSong(song, queue: queue),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            WeatherSurfaceFrost(
                              borderRadius: 14,
                              strength: 0.75,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: Stack(
                                  children: [
                                    ProgressiveArtworkImage(
                                      url: track.defaultThumbnail,
                                      width: 124,
                                      height: 118,
                                      seed: track.title,
                                    ),
                                    Positioned(
                                      right: 4,
                                      bottom: 4,
                                      child: Container(
                                        width: 30,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          color: Colors.black
                                              .withValues(alpha: 0.62),
                                          shape: BoxShape.circle,
                                        ),
                                        child: FittedBox(
                                          child: TrackActions(song: song),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                            Text(
                              track.channelTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SoulHorizontalSkeleton extends StatelessWidget {
  const _SoulHorizontalSkeleton();

  @override
  Widget build(BuildContext context) {
    return ShimmerSkeleton(
      child: SizedBox(
        height: 162,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 4,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, __) => const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBox(width: 124, height: 118, radius: 14),
              SizedBox(height: 8),
              SkeletonBox(width: 96, height: 11, radius: 6),
              SizedBox(height: 5),
              SkeletonBox(width: 68, height: 10, radius: 6),
            ],
          ),
        ),
      ),
    );
  }
}
