import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../models/weather_mood.dart';
import '../services/app_haptics.dart';
import '../services/weather_atmosphere.dart';
import 'home_refresh_music.dart';
import 'cloudy_night.dart' show LakeSkyContinuation;
import 'soulstream_logo.dart';

/// Shared state controller connecting an expandable [SoulRefreshWrapper]
/// with docked header mascots (such as [HomeSoulMascot] on Home).
class SoulRefreshController extends ChangeNotifier {
  double _pullOffset = 0.0;
  bool _isRefreshing = false;
  bool _justCompleted = false;
  int _caughtCount = 0;
  int _comboCount = 0;
  String _statusText = '';

  static const double triggerDistance = 136.0;
  static const double stageExpandedHeight = 136.0;
  static const double maxPullDistance = 176.0;

  double get pullOffset => _pullOffset;
  double get pullProgress =>
      (_pullOffset / triggerDistance).clamp(0.0, 1.4).toDouble();
  bool get isRefreshing => _isRefreshing;
  bool get justCompleted => _justCompleted;
  bool get isActive =>
      _pullOffset > 0.5 || _isRefreshing || _justCompleted;
  int get caughtCount => _caughtCount;
  int get comboCount => _comboCount;
  String get statusText => _statusText;

  /// True while the docked top-left Soul has lifted off toward the center stage.
  bool get hideDockedMascot =>
      pullProgress > 0.05 || _isRefreshing || _justCompleted;

  void _update({
    double? pullOffset,
    bool? isRefreshing,
    bool? justCompleted,
    int? caughtCount,
    int? comboCount,
    String? statusText,
  }) {
    var changed = false;
    if (pullOffset != null && (pullOffset - _pullOffset).abs() > 0.01) {
      _pullOffset = pullOffset;
      changed = true;
    }
    if (isRefreshing != null && isRefreshing != _isRefreshing) {
      _isRefreshing = isRefreshing;
      changed = true;
    }
    if (justCompleted != null && justCompleted != _justCompleted) {
      _justCompleted = justCompleted;
      changed = true;
    }
    if (caughtCount != null && caughtCount != _caughtCount) {
      _caughtCount = caughtCount;
      changed = true;
    }
    if (comboCount != null && comboCount != _comboCount) {
      _comboCount = comboCount;
      changed = true;
    }
    if (statusText != null && statusText != _statusText) {
      _statusText = statusText;
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }
}

class _ContextOrb {
  _ContextOrb({
    required this.id,
    required this.xFrac,
    required this.yFrac,
    required this.vx,
    required this.phase,
    required this.radius,
  });

  final int id;
  double xFrac;
  double yFrac;
  double vx;
  double phase;
  double radius;
}

class _OrbBurst {
  _OrbBurst({
    required this.position,
    required this.color,
    required this.createdAtMs,
  });

  final Offset position;
  final Color color;
  final int createdAtMs;
}

/// Interactive Story & Character Pull-to-Refresh replacing [RefreshIndicator]:
/// 1. Elastic rubber-band drag + spring settle physics
/// 2. Live weather/story Soul mascot reactions (including Home dock-to-center flight)
/// 3. Contextual tappable Vibe Orbs mini-game while gathering fresh content
class SoulRefreshWrapper extends StatefulWidget {
  const SoulRefreshWrapper({
    super.key,
    required this.onRefresh,
    required this.child,
    this.controller,
    this.dockMascotOnStart = false,
    this.storySubject = 'vibes',
    this.nonScrollableDrag = false,
    this.musicNotes = false,
    this.homeSkyEdgeColor,
    this.homeSkyContinuation,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final SoulRefreshController? controller;

  /// When true (Home screen), Soul launches smoothly out of its top-left dock
  /// inside [SamsungWeatherBanner] to the top-center refreshing stage.
  final bool dockMascotOnStart;

  /// Context phrase used in the animated gathering captions.
  final String storySubject;

  /// Enable direct vertical pointer drag when wrapping a non-scrollable child.
  final bool nonScrollableDrag;

  /// Gather music notes around Soul instead of showing the orb mini-game.
  final bool musicNotes;

  /// Only Home supplies its hero's actual top-of-sky color.
  final Color? homeSkyEdgeColor;
  final LakeSkyContinuation? homeSkyContinuation;

  @override
  State<SoulRefreshWrapper> createState() => _SoulRefreshWrapperState();
}

class _SoulRefreshWrapperState extends State<SoulRefreshWrapper>
    with TickerProviderStateMixin {
  late SoulRefreshController _controller;
  late bool _ownsController;

  late final AnimationController _springController;
  late final AnimationController _ambientController;
  late final AnimationController _musicReveal;

  final WeatherAtmosphere _atmosphere = WeatherAtmosphere.instance;
  final math.Random _rng = math.Random();
  final List<_ContextOrb> _orbs = [];
  final List<_OrbBurst> _bursts = [];

  double _pullOffset = 0.0;
  bool _isRefreshing = false;
  bool _justCompleted = false;
  bool _reachedThreshold = false;
  bool _mascotHop = false;
  int _storyIndex = 0;
  int _caughtCount = 0;
  int _comboCount = 0;
  double _lastTickSec = 0.0;
  double? _pointerDragLastY;
  Timer? _completeTimer;
  Timer? _storyTimer;
  Timer? _hopTimer;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SoulRefreshController();

    _springController = AnimationController.unbounded(vsync: this)
      ..addListener(_onSpringTick);

    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..addListener(_onAmbientTick);

    _musicReveal = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() => setState(() {}));

    if (!widget.musicNotes) _seedOrbs();
  }

  @override
  void didUpdateWidget(covariant SoulRefreshWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (_ownsController) {
        _controller.dispose();
      }
      _ownsController = widget.controller == null;
      _controller = widget.controller ?? SoulRefreshController();
      _syncController();
    }
  }

  @override
  void dispose() {
    _completeTimer?.cancel();
    _storyTimer?.cancel();
    _hopTimer?.cancel();
    _springController.dispose();
    _ambientController.dispose();
    _musicReveal.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _seedOrbs() {
    _orbs.clear();
    const xs = [0.14, 0.26, 0.74, 0.86];
    const ys = [0.30, 0.56, 0.56, 0.30];
    for (var i = 0; i < 4; i++) {
      _orbs.add(
        _ContextOrb(
          id: i,
          xFrac: xs[i] + _rng.nextDouble() * 0.03,
          yFrac: ys[i],
          vx: (i.isEven ? 1 : -1) * (0.04 + _rng.nextDouble() * 0.025),
          phase: _rng.nextDouble() * math.pi * 2,
          radius: 13.0 + (i % 2) * 2.5,
        ),
      );
    }
  }

  void _onSpringTick() {
    if (!mounted) return;
    setState(() {
      _pullOffset =
          _springController.value.clamp(0.0, SoulRefreshController.maxPullDistance);
      _updateAmbientLoop();
      _syncController();
    });
  }

  void _onAmbientTick() {
    if (!mounted) return;
    if (widget.musicNotes) {
      setState(() {});
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final sec = nowMs / 1000.0;
    final dt = _lastTickSec == 0.0 ? 0.016 : (sec - _lastTickSec).clamp(0.0, 0.05);
    _lastTickSec = sec;

    for (final orb in _orbs) {
      final isLeftWing = orb.id < 2;
      final minX = isLeftWing ? 0.08 : 0.69;
      final maxX = isLeftWing ? 0.31 : 0.92;
      orb.xFrac += orb.vx * dt;
      if (orb.xFrac < minX) {
        orb.xFrac = minX;
        orb.vx = orb.vx.abs();
      } else if (orb.xFrac > maxX) {
        orb.xFrac = maxX;
        orb.vx = -orb.vx.abs();
      }
    }
    _bursts.removeWhere((b) => nowMs - b.createdAtMs > 520);
    setState(() {});
  }

  void _updateAmbientLoop() {
    final active = widget.musicNotes
        ? _isRefreshing && !MediaQuery.disableAnimationsOf(context)
        : _pullOffset > 0.5 || _isRefreshing || _justCompleted;
    if (active && !_ambientController.isAnimating) {
      _lastTickSec = 0.0;
      _ambientController.repeat();
    } else if (!active && _ambientController.isAnimating) {
      _ambientController.stop();
    }
  }

  void _syncController() {
    _controller._update(
      pullOffset: _pullOffset,
      isRefreshing: _isRefreshing,
      justCompleted: _justCompleted,
      caughtCount: _caughtCount,
      comboCount: _comboCount,
      statusText: _currentStoryLine(),
    );
  }

  double _dampedDelta(double rawDelta) {
    final ratio = (_pullOffset / SoulRefreshController.maxPullDistance)
        .clamp(0.0, 1.0);
    final resistance = (1.0 - ratio * 0.72).clamp(0.22, 1.0);
    return rawDelta * resistance;
  }

  void _applyDragDelta(double dy) {
    if (_isRefreshing || (widget.musicNotes && _justCompleted)) return;
    if (_justCompleted) {
      _completeTimer?.cancel();
      _justCompleted = false;
    }
    _springController.stop();

    final next = (_pullOffset + _dampedDelta(dy))
        .clamp(0.0, SoulRefreshController.maxPullDistance)
        .toDouble();
    final crossed = next >= SoulRefreshController.triggerDistance;
    if (crossed && !_reachedThreshold) {
      _reachedThreshold = true;
      AppHaptics().tabTap();
    } else if (!crossed && _reachedThreshold) {
      _reachedThreshold = false;
    }

    setState(() {
      _pullOffset = next;
      _updateAmbientLoop();
      _syncController();
    });
  }

  void _animateSpringTo(double target, {double velocity = 0.0}) {
    _springController.value = _pullOffset;
    final spring = const SpringDescription(
      mass: 1.0,
      stiffness: 220.0,
      damping: 20.0,
    );
    _springController.animateWith(
      SpringSimulation(spring, _pullOffset, target, velocity),
    );
  }

  void _handleRelease() {
    if (widget.musicNotes && _justCompleted) return;
    if (_isRefreshing || _pullOffset <= 0.5) {
      if (!_isRefreshing && _pullOffset > 0.0) {
        _animateSpringTo(0.0);
      }
      return;
    }

    if (_pullOffset >= SoulRefreshController.triggerDistance) {
      unawaited(_startRefresh());
    } else {
      _reachedThreshold = false;
      _animateSpringTo(0.0);
    }
  }

  Future<void> _startRefresh() async {
    if (_isRefreshing) return;
    AppHaptics().transport();
    setState(() {
      _isRefreshing = true;
      _justCompleted = false;
      _caughtCount = 0;
      _comboCount = 0;
      _storyIndex = 0;
      _updateAmbientLoop();
      _syncController();
    });

    _animateSpringTo(SoulRefreshController.stageExpandedHeight);

    _storyTimer?.cancel();
    if (widget.musicNotes) {
      await _finishMusicRefresh();
      return;
    }
    _storyTimer = Timer.periodic(const Duration(milliseconds: 1150), (_) {
      if (!mounted || !_isRefreshing) return;
      setState(() {
        _storyIndex = (_storyIndex + 1) % 4;
        _syncController();
      });
    });

    try {
      await widget.onRefresh();
    } catch (_) {
      // Upstream refresh callers handle their own snackbars/state.
    } finally {
      _storyTimer?.cancel();
      if (mounted) {
        setState(() {
          _isRefreshing = false;
          _justCompleted = true;
          _reachedThreshold = false;
          _syncController();
        });
        _completeTimer?.cancel();
        _completeTimer = Timer(const Duration(milliseconds: 360), () {
          if (!mounted) return;
          setState(() {
            _justCompleted = false;
            _syncController();
          });
          _animateSpringTo(0.0);
        });
      }
    }
  }

  Future<void> _finishMusicRefresh() async {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    var success = false;
    try {
      await widget.onRefresh();
      success = true;
    } catch (_) {
      // A failed or empty refresh should settle without a success animation.
    }
    if (!mounted) return;
    _musicReveal.reset();
    setState(() {
      _isRefreshing = false;
      _justCompleted = success && !reduceMotion;
      _reachedThreshold = false;
      _updateAmbientLoop();
      _syncController();
    });
    _springController.stop();
    if (reduceMotion) {
      _springController.value = 0;
    } else {
      unawaited(_springController.animateTo(0,
        duration: const Duration(milliseconds: 200), curve: Curves.easeOutCubic));
    }
    if (!_justCompleted) return;
    try {
      await _musicReveal.forward().orCancel;
    } on TickerCanceled {
      return;
    }
    if (!mounted) return;
    setState(() {
      _justCompleted = false;
      _syncController();
    });
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }

    if (notification is OverscrollNotification) {
      if (notification.dragDetails != null && notification.overscroll < 0) {
        _applyDragDelta(-notification.overscroll);
      }
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      if (notification.dragDetails == null) {
        if (_pullOffset > 0.5 && !_isRefreshing && !_springController.isAnimating) {
          _handleRelease();
        }
        return false;
      }

      if (notification.metrics.pixels < 0) {
        final desired = (-notification.metrics.pixels * 0.9)
            .clamp(0.0, SoulRefreshController.maxPullDistance)
            .toDouble();
        if ((desired - _pullOffset).abs() > 0.5 && !_isRefreshing) {
          setState(() {
            _pullOffset = desired;
            _reachedThreshold =
                _pullOffset >= SoulRefreshController.triggerDistance;
            _updateAmbientLoop();
            _syncController();
          });
        }
      } else if (_pullOffset > 0.0 &&
          notification.scrollDelta != null &&
          notification.scrollDelta! > 0) {
        _applyDragDelta(-notification.scrollDelta!);
      }
      return false;
    }

    if (notification is ScrollEndNotification) {
      _handleRelease();
      return false;
    }

    return false;
  }

  void _triggerMascotHop() {
    AppHaptics().tabTap();
    _hopTimer?.cancel();
    setState(() {
      _mascotHop = true;
    });
    _hopTimer = Timer(const Duration(milliseconds: 320), () {
      if (!mounted) return;
      setState(() => _mascotHop = false);
    });
  }

  void _handleOrbTap(Offset localTap, Size stageSize) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final t = _ambientController.value * math.pi * 2;
    _ContextOrb? hit;
    Offset? hitCenter;

    for (final orb in _orbs) {
      final bob = math.sin(t + orb.phase) * 7.0;
      final cx = orb.xFrac * stageSize.width;
      final cy =
          (stageSize.height * 0.24) + (orb.yFrac * stageSize.height * 0.62) + bob;
      final center = Offset(cx, cy);
      if ((center - localTap).distance <= orb.radius + 18.0) {
        hit = orb;
        hitCenter = center;
        break;
      }
    }

    if (hit == null || hitCenter == null) {
      _triggerMascotHop();
      return;
    }

    AppHaptics().tabTap();
    setState(() {
      _caughtCount += 1;
      _comboCount += 1;
      _mascotHop = true;
      _bursts.add(
        _OrbBurst(
          position: hitCenter!,
          color: _accentForWeather(_atmosphere.activeEffect()),
          createdAtMs: nowMs,
        ),
      );
      // Respawn orb at the far edge with fresh trajectory.
      hit!.xFrac = hit.vx > 0 ? 0.1 : 0.9;
      hit.yFrac = 0.2 + _rng.nextDouble() * 0.55;
      hit.phase = _rng.nextDouble() * math.pi * 2;
      _syncController();
    });
    _hopTimer?.cancel();
    _hopTimer = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      setState(() => _mascotHop = false);
    });
  }

  Color _accentForWeather(WeatherEffectType effect) {
    switch (effect) {
      case WeatherEffectType.hotSun:
      case WeatherEffectType.clearDay:
        return const Color(0xFFFFB74D);
      case WeatherEffectType.rain:
      case WeatherEffectType.thunderstorm:
        return const Color(0xFF4CC9F0);
      case WeatherEffectType.snow:
      case WeatherEffectType.coldFrost:
        return const Color(0xFF90E0EF);
      case WeatherEffectType.fog:
      case WeatherEffectType.partlyCloudy:
        return const Color(0xFFA8C5DA);
      case WeatherEffectType.clearNight:
        return const Color(0xFFB388FF);
    }
  }

  SoulMascotMood _moodForState(WeatherEffectType effect) {
    if (_justCompleted || _mascotHop) return SoulMascotMood.excited;
    if (_isRefreshing) return SoulMascotMood.gathering;
    switch (effect) {
      case WeatherEffectType.rain:
      case WeatherEffectType.thunderstorm:
        return SoulMascotMood.rainy;
      case WeatherEffectType.snow:
      case WeatherEffectType.coldFrost:
        return SoulMascotMood.cold;
      case WeatherEffectType.hotSun:
      case WeatherEffectType.clearDay:
        return SoulMascotMood.sunny;
      case WeatherEffectType.clearNight:
      case WeatherEffectType.fog:
      case WeatherEffectType.partlyCloudy:
        return SoulMascotMood.listening;
    }
  }

  String _currentStoryLine() {
    if (_justCompleted) {
      if (_caughtCount > 0) {
        return 'Caught $_caughtCount notes • Fresh mix ready!';
      }
      return 'Fresh ${widget.storySubject} ready!';
    }
    if (_isRefreshing) {
      final weather = _atmosphere.activeEffect();
      final weatherWord = switch (weather) {
        WeatherEffectType.rain ||
        WeatherEffectType.thunderstorm =>
          'raindrop acoustics',
        WeatherEffectType.snow ||
        WeatherEffectType.coldFrost =>
          'cozy frost tracks',
        WeatherEffectType.hotSun || WeatherEffectType.clearDay => 'sunlit grooves',
        WeatherEffectType.clearNight => 'midnight frequencies',
        WeatherEffectType.fog ||
        WeatherEffectType.partlyCloudy =>
          'misty melodies',
      };
      final lines = [
        'Soul is gathering $weatherWord...',
        'Tuning ${widget.storySubject} radar...',
        'Tap floating orbs while Soul mixes...',
        'Almost synced — locking the vibe...',
      ];
      return lines[_storyIndex % lines.length];
    }
    if (_pullOffset >= SoulRefreshController.triggerDistance) {
      return 'Release so Soul can gather ${widget.storySubject}!';
    }
    if (_pullOffset > 28) {
      return 'Pull a little further to launch Soul...';
    }
    return 'Waking Soul up...';
  }

  @override
  Widget build(BuildContext context) {
    final effect = _atmosphere.activeEffect();
    final accent = _accentForWeather(effect);
    final topInset = MediaQuery.paddingOf(context).top;
    final progress = (_pullOffset / SoulRefreshController.triggerDistance)
        .clamp(0.0, 1.3)
        .toDouble();
    final stageHeight = _pullOffset > 0.5 ? _pullOffset : 0.0;

    // During dockMascotOnStart pull (0.05..0.72), Soul arcs smoothly from
    // the top-left corner dock inside SamsungWeatherBanner up into center stage.
    final flightT = widget.dockMascotOnStart && !_isRefreshing && !_justCompleted
        ? ((progress - 0.05) / 0.67).clamp(0.0, 1.0)
        : 1.0;
    final showFlyingMascot = !widget.musicNotes &&
        widget.dockMascotOnStart &&
        progress > 0.05 &&
        !_isRefreshing &&
        !_justCompleted &&
        flightT < 0.99;

    Widget content = NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: widget.child,
    );

    if (widget.nonScrollableDrag) {
      content = Listener(
        onPointerDown: (e) => _pointerDragLastY = e.position.dy,
        onPointerMove: (e) {
          final last = _pointerDragLastY;
          _pointerDragLastY = e.position.dy;
          if (last == null) return;
          final dy = e.position.dy - last;
          if (dy > 0 || _pullOffset > 0) {
            _applyDragDelta(dy);
          }
        },
        onPointerUp: (_) {
          _pointerDragLastY = null;
          _handleRelease();
        },
        onPointerCancel: (_) {
          _pointerDragLastY = null;
          _handleRelease();
        },
        child: content,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final stageCenter = Offset(
          width / 2,
          math.max(topInset + 32.0, stageHeight * 0.44 + topInset * 0.28),
        );
        final dockCenter = Offset(
          38.0,
          stageHeight + topInset + 32.0,
        );
        final curvedU = Curves.easeOutCubic.transform(flightT);
        final arcLift = math.sin(curvedU * math.pi) * 26.0;
        final flyingCenter = Offset(
          dockCenter.dx + (stageCenter.dx - dockCenter.dx) * curvedU,
          dockCenter.dy + (stageCenter.dy - dockCenter.dy) * curvedU - arcLift,
        );
        final flyingSize = 42.0 + (54.0 - 42.0) * curvedU;
        final mood = _moodForState(effect);
        final phase = _ambientController.value;

        return Stack(
          children: [
            Column(
              children: [
                if (stageHeight > 0.5 && widget.musicNotes)
                  HomeMusicRefreshStage(
                    height: stageHeight,
                    topInset: topInset,
                    accent: accent,
                    phase: phase,
                    pullProgress: progress,
                    gathering: _isRefreshing,
                    releasing: _justCompleted,
                    skyEdgeColor: widget.homeSkyEdgeColor,
                    skyContinuation: widget.homeSkyContinuation,
                  )
                else if (stageHeight > 0.5)
                  _RefreshStageCanvas(
                    key: const ValueKey('soul-refresh-stage'),
                    width: width,
                    height: stageHeight + (_isRefreshing ? topInset * 0.35 : 0),
                    topInset: topInset,
                    accent: accent,
                    effect: effect,
                    mood: mood,
                    phase: phase,
                    storyText: _currentStoryLine(),
                    orbs: _orbs,
                    bursts: _bursts,
                    caughtCount: _caughtCount,
                    mascotHop: _mascotHop,
                    pullProgress: progress.clamp(0.0, 1.0),
                    hideStageMascot: showFlyingMascot,
                    reachedThreshold:
                        progress >= 1.0 || _isRefreshing || _justCompleted,
                    onTapStage: (pos, size) => _handleOrbTap(pos, size),
                    onTapMascot: _triggerMascotHop,
                  ),
                Expanded(child: content),
              ],
            ),
            if (widget.musicNotes && _justCompleted)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: stageHeight + 330,
                child: HomeMusicRefreshReveal(
                  stageHeight: stageHeight,
                  topInset: topInset,
                  progress: _musicReveal.value,
                  accent: accent,
                ),
              ),
            if (showFlyingMascot)
              Positioned(
                left: flyingCenter.dx - flyingSize / 2,
                top: flyingCenter.dy - flyingSize / 2,
                child: IgnorePointer(
                  child: SoulStreamLogo(
                    size: flyingSize,
                    mood: flightT > 0.5 ? SoulMascotMood.gathering : mood,
                    phase: phase,
                    showBackdrop: false,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _RefreshStageCanvas extends StatelessWidget {
  const _RefreshStageCanvas({
    super.key,
    required this.width,
    required this.height,
    required this.topInset,
    required this.accent,
    required this.effect,
    required this.mood,
    required this.phase,
    required this.storyText,
    required this.orbs,
    required this.bursts,
    required this.caughtCount,
    required this.mascotHop,
    required this.pullProgress,
    required this.hideStageMascot,
    required this.reachedThreshold,
    required this.onTapStage,
    required this.onTapMascot,
  });

  final double width;
  final double height;
  final double topInset;
  final Color accent;
  final WeatherEffectType effect;
  final SoulMascotMood mood;
  final double phase;
  final String storyText;
  final List<_ContextOrb> orbs;
  final List<_OrbBurst> bursts;
  final int caughtCount;
  final bool mascotHop;
  final double pullProgress;
  final bool hideStageMascot;
  final bool reachedThreshold;
  final void Function(Offset localPosition, Size stageSize) onTapStage;
  final VoidCallback onTapMascot;

  @override
  Widget build(BuildContext context) {
    final stageSize = Size(width, height);
    final showCaption = height >= 68.0;
    final showOrbs = height >= 76.0;
    final mascotSize = (height * 0.42).clamp(30.0, 56.0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) => onTapStage(details.localPosition, stageSize),
      child: ClipPath(
        clipper: _RefreshBend(math.min(height * 0.28, 28 * pullProgress)),
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(const Color(0xFF0A0D1D), accent, 0.24)!,
                const Color(0xFF0A0B12),
              ],
            ),
            border: Border(
              bottom: BorderSide(
                color: accent.withValues(alpha: reachedThreshold ? 0.35 : 0.14),
              ),
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (showOrbs)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _OrbMiniGamePainter(
                      orbs: orbs,
                      bursts: bursts,
                      phase: phase,
                      accent: accent,
                      effect: effect,
                    ),
                  ),
                ),
              if (caughtCount > 0 && height >= 84)
                Positioned(
                  right: 16,
                  top: math.max(10.0, topInset * 0.45 + 6.0),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      '♪ +$caughtCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.only(
                  top: math.min(topInset * 0.45, 18.0) + 18 * pullProgress,
                ),
                child: OverflowBox(
                  minHeight: 0,
                  maxHeight: double.infinity,
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 120),
                        opacity: hideStageMascot ? 0.0 : 1.0,
                        child: GestureDetector(
                          onTap: onTapMascot,
                          child: AnimatedScale(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.elasticOut,
                            scale: mascotHop
                                ? 1.18
                                : (reachedThreshold ? 1.06 : 0.94),
                            child: SoulStreamLogo(
                              size: mascotSize,
                              mood: mood,
                              phase: phase,
                              showBackdrop: false,
                            ),
                          ),
                        ),
                      ),
                      if (showCaption) ...[
                        const SizedBox(height: 6),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: Text(
                              storyText,
                              key: ValueKey(storyText),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: reachedThreshold
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.8),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.15,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RefreshBend extends CustomClipper<Path> {
  const _RefreshBend(this.depth);

  final double depth;

  @override
  Path getClip(Size size) => Path()
    ..lineTo(0, size.height - depth)
    ..quadraticBezierTo(size.width / 2, size.height + depth,
        size.width, size.height - depth)
    ..lineTo(size.width, 0)
    ..close();

  @override
  bool shouldReclip(_RefreshBend oldClipper) => oldClipper.depth != depth;
}

class _OrbMiniGamePainter extends CustomPainter {
  _OrbMiniGamePainter({
    required this.orbs,
    required this.bursts,
    required this.phase,
    required this.accent,
    required this.effect,
  });

  final List<_ContextOrb> orbs;
  final List<_OrbBurst> bursts;
  final double phase;
  final Color accent;
  final WeatherEffectType effect;

  @override
  void paint(Canvas canvas, Size size) {
    final t = phase * math.pi * 2;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Gentle aurora ribbon behind the gathering mascot.
    final ribbonPaint = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.transparent,
          accent.withValues(alpha: 0.18),
          const Color(0xFFFF6B9D).withValues(alpha: 0.16),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    final path = Path()..moveTo(0, size.height * 0.72);
    for (double x = 0; x <= size.width; x += 24) {
      final y = size.height * 0.65 +
          math.sin(x * 0.018 + t) * 9.0 +
          math.cos(x * 0.032 - t) * 5.0;
      path.lineTo(x, y);
    }
    path
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, ribbonPaint);

    // Drifting contextual collectible orbs.
    final orbGlow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    final orbFill = Paint();
    final orbRing = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.72);

    for (final orb in orbs) {
      final bob = math.sin(t + orb.phase) * 7.0;
      final cx = orb.xFrac * size.width;
      final cy = (size.height * 0.24) + (orb.yFrac * size.height * 0.62) + bob;
      final center = Offset(cx, cy);

      orbGlow.color = accent.withValues(alpha: 0.45);
      canvas.drawCircle(center, orb.radius * 1.15, orbGlow);

      orbFill.color = accent.withValues(alpha: 0.28);
      canvas.drawCircle(center, orb.radius, orbFill);
      canvas.drawCircle(center, orb.radius, orbRing);

      // Minimal weather/music glyph inside the orb.
      _drawGlyph(canvas, center, orb.radius * 0.48);
    }

    // Burst ripples when user catches an orb.
    final burstPaint = Paint()..style = PaintingStyle.stroke;
    for (final burst in bursts) {
      final age = ((nowMs - burst.createdAtMs) / 520.0).clamp(0.0, 1.0);
      final alpha = (1.0 - age).clamp(0.0, 1.0);
      burstPaint
        ..color = burst.color.withValues(alpha: alpha * 0.85)
        ..strokeWidth = 2.4 * (1.0 - age * 0.5);
      canvas.drawCircle(burst.position, 10 + age * 28, burstPaint);

      final dotPaint = Paint()..color = Colors.white.withValues(alpha: alpha);
      for (var k = 0; k < 6; k++) {
        final angle = k * (math.pi / 3) + age * 1.4;
        final p = burst.position +
            Offset(math.cos(angle), math.sin(angle)) * (8 + age * 24);
        canvas.drawCircle(p, 2.2 * (1.0 - age * 0.4), dotPaint);
      }
    }
  }

  void _drawGlyph(Canvas canvas, Offset c, double r) {
    final stroke = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    switch (effect) {
      case WeatherEffectType.rain:
      case WeatherEffectType.thunderstorm:
        final drop = Path()
          ..moveTo(c.dx, c.dy - r)
          ..quadraticBezierTo(c.dx + r * 0.8, c.dy + r * 0.2, c.dx, c.dy + r)
          ..quadraticBezierTo(c.dx - r * 0.8, c.dy + r * 0.2, c.dx, c.dy - r);
        canvas.drawPath(drop, stroke);
        break;
      case WeatherEffectType.snow:
      case WeatherEffectType.coldFrost:
        canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), stroke);
        canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), stroke);
        canvas.drawLine(
          Offset(c.dx - r * 0.7, c.dy - r * 0.7),
          Offset(c.dx + r * 0.7, c.dy + r * 0.7),
          stroke,
        );
        break;
      case WeatherEffectType.hotSun:
      case WeatherEffectType.clearDay:
        canvas.drawCircle(c, r * 0.52, stroke);
        break;
      case WeatherEffectType.clearNight:
      case WeatherEffectType.fog:
      case WeatherEffectType.partlyCloudy:
        // Note stem & head.
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(c.dx - r * 0.2, c.dy + r * 0.45),
            width: r * 0.9,
            height: r * 0.65,
          ),
          Paint()..color = Colors.white,
        );
        canvas.drawLine(
          Offset(c.dx + r * 0.2, c.dy + r * 0.4),
          Offset(c.dx + r * 0.2, c.dy - r * 0.85),
          stroke,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _OrbMiniGamePainter oldDelegate) => true;
}
