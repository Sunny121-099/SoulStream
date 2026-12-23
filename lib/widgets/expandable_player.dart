import 'soulmate_entry.dart';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import '../services/soul_color_mode.dart';

import '../models/song.dart';
import '../screens/player_screen.dart';
import '../services/app_haptics.dart';
import '../services/app_preferences.dart';
import '../services/download_service.dart';
import '../services/player_manager.dart';
import 'samsung_weather_canvas.dart';
import 'liquid_glass.dart';
import 'full_player_volume_keys.dart';
import 'soulstream_logo.dart';
import 'player_cover.dart';
import 'sweet_buttons.dart';

/// Unified, continuously morphing Mini <-> Full-Screen music player overlay.
/// Expanding smoothly transforms the circular thumbnail and layered wave
/// capsule into the centered rounded-square album card & wave full player.
class ExpandableMusicPlayer extends StatefulWidget {
  const ExpandableMusicPlayer({
    super.key,
    required this.playerManager,
    required this.controller,
    required this.onExpand,
    required this.onCollapse,
    this.bottomOffset = 80.0,
    this.hidden = false,
    this.lightFrostedHome = false,
  });

  final PlayerManager playerManager;
  final AnimationController controller;
  final VoidCallback onExpand;
  final VoidCallback onCollapse;
  final double bottomOffset;
  final bool hidden;
  final bool lightFrostedHome;

  @override
  State<ExpandableMusicPlayer> createState() => _ExpandableMusicPlayerState();
}

class _ExpandableMusicPlayerState extends State<ExpandableMusicPlayer> {
  final ValueNotifier<bool> _lyricsNotifier = ValueNotifier<bool>(false);
  late final Listenable _morphListenable =
      Listenable.merge([widget.controller, _lyricsNotifier]);
  String? _lastSongId;
  double _dragStartValue = 0.0;
  double _dragDeltaY = 0.0;

  @override
  void initState() {
    super.initState();
    widget.controller.addStatusListener(_onControllerStatus);
  }

  @override
  void didUpdateWidget(covariant ExpandableMusicPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeStatusListener(_onControllerStatus);
      widget.controller.addStatusListener(_onControllerStatus);
    }
  }

  void _onControllerStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _lyricsNotifier.value) {
      _lyricsNotifier.value = false;
    }
  }

  @override
  void dispose() {
    widget.controller.removeStatusListener(_onControllerStatus);
    _lyricsNotifier.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    widget.controller.stop();
    _dragStartValue = widget.controller.value;
    _dragDeltaY = 0.0;
  }

  void _onDragUpdate(DragUpdateDetails details, double span) {
    if (span <= 1) return;
    _dragDeltaY += details.delta.dy;
    final next = (_dragStartValue - _dragDeltaY / span).clamp(0.0, 1.0);
    widget.controller.value = next;
  }

  void _onDragEnd(DragEndDetails details) {
    final vy = details.primaryVelocity ?? 0.0;
    final v = widget.controller.value;
    if (_dragStartValue < 0.5) {
      if (vy < -320 || v > 0.24) {
        AppHaptics().tabTap();
        widget.onExpand();
      } else {
        widget.onCollapse();
      }
    } else {
      if (vy > 360 || v < 0.74) {
        AppHaptics().tabTap();
        widget.onCollapse();
      } else {
        widget.onExpand();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hidden && widget.controller.value < 0.02) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.playerManager, DownloadService(), AppPreferences.instance,
      ]),
      builder: (context, _) {
        final song = widget.playerManager.currentSong;
        if (song == null) {
          _lastSongId = null;
          if (_lyricsNotifier.value) {
            _lyricsNotifier.value = false;
          }
          if (widget.controller.value > 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && widget.playerManager.currentSong == null) {
                widget.controller.value = 0.0;
              }
            });
          }
          return const SizedBox.shrink();
        }

        if (_lastSongId != null && _lastSongId != song.id) {
          if (_lyricsNotifier.value) _lyricsNotifier.value = false;
        }
        _lastSongId = song.id;

        final colors = widget.playerManager.artworkColors;
        final isPlaying = widget.playerManager.isPlaying;
        final edgeToEdgeCover = AppPreferences.instance.fullScreenCoverArt;
        final isFav = widget.playerManager.isFavorite(song);
        final duration = widget.playerManager.duration;

        return LayoutBuilder(
          builder: (context, constraints) {
            final screenW = constraints.maxWidth;
            final screenH = constraints.maxHeight;
            final mediaPadding = MediaQuery.paddingOf(context);

            final bottomPad = mediaPadding.bottom;

            const miniHeight = 70.0;
            final miniBottom = bottomPad + widget.bottomOffset;
            final miniTop =
                (screenH - miniBottom - miniHeight).clamp(0.0, screenH);
            final dragSpan = math.max(220.0, screenH - miniBottom - miniHeight);

            final rawHsl = HSLColor.fromColor(colors.primary);
            final waveAccent = rawHsl.saturation < 0.2
                ? const Color(0xFFFF5E7E)
                : rawHsl
                    .withSaturation(rawHsl.saturation.clamp(0.55, 0.92))
                    .withLightness(rawHsl.lightness.clamp(0.56, 0.68))
                    .toColor();

            final miniTopColor = Color.alphaBlend(
              colors.primary.withValues(alpha: 0.28),
              SoulPalette.tone(context, const Color(0xDE1B1316), const Color(0xF01F253D)),
            );
            final miniBottomColor = Color.alphaBlend(
              colors.primary.withValues(alpha: 0.14),
              SoulPalette.tone(context, const Color(0xE8130D10), const Color(0xF015192D)),
            );
            final fullTopTint =
                Color.lerp(colors.primary, SoulPalette.tone(context, const Color(0xFF0A090C), SoulPalette.elevated), 0.54)!;
            final fullMidTint =
                Color.lerp(colors.secondary, SoulPalette.tone(context, const Color(0xFF070709), SoulPalette.background), 0.72)!;
            final fullBottomTint =
                Color.lerp(colors.primary, SoulPalette.page(context), 0.86)!;

            final heroArtWidget = RepaintBoundary(
              child: _MorphingArtwork(song: song),
            );

            final miniBarContent = RepaintBoundary(
              child: _MiniBarContent(
                song: song,
                playerManager: widget.playerManager,
                isPlaying: isPlaying,
                isFav: isFav,
                duration: duration,
                waveAccent: waveAccent,
              ),
            );

            final fullBodyContent = RepaintBoundary(
              child: PlayerScreen(
                key: const ValueKey('embedded_player_screen'),
                embedded: true,
                lyricsNotifier: _lyricsNotifier,
                onCollapse: widget.onCollapse,
                onHeaderDragStart: _onDragStart,
                onHeaderDragUpdate: (d) => _onDragUpdate(d, dragSpan),
                onHeaderDragEnd: _onDragEnd,
              ),
            );

            final cardHeight = math.min(screenW * 1.16, screenH * .59);

            return AnimatedBuilder(
              animation: _morphListenable,
              builder: (context, _) {
                final t = widget.controller.value.clamp(0.0, 1.0);
                final radiusT = Curves.easeInCubic.transform(t);
                final artCurve = Curves.easeOutCubic.transform(t);
                final opaqueT = (t / 0.25).clamp(0.0, 1.0);
                final lyricsMode = _lyricsNotifier.value;

                final left = lerpDouble(16.0, 0.0, t)!;
                final top = lerpDouble(miniTop, 0.0, t)!;
                final width = lerpDouble(screenW - 32.0, screenW, t)!;
                final height = lerpDouble(miniHeight, screenH, t)!;
                final radius = lerpDouble(35.0, 0.0, radiusT)!;

                final glass = LiquidGlassTreatment.of(context);
                final glassPrefs = AppPreferences.instance;
                final progressiveGlass = glassPrefs.glassProgressiveBlur;
                final fastGlass = glassPrefs.effectiveGlassPerformance;
                final lightFrost = widget.lightFrostedHome &&
                    glass == LiquidGlassTreatment.glass;
                final miniTopTint = switch (glass) {
                  LiquidGlassTreatment.glass => Color.alphaBlend(
                    miniTopColor.withValues(alpha: lightFrost ? .08 : .16),
                    const Color(0xFF18191D).withValues(
                      alpha: lightFrost ? (fastGlass ? .39 : .23) : (fastGlass ? .69 : .51),
                    ),
                  ),
                  LiquidGlassTreatment.opaque => miniTopColor.withValues(alpha: 1),
                  LiquidGlassTreatment.original => miniTopColor,
                };
                final miniBottomTint = switch (glass) {
                  LiquidGlassTreatment.glass => Color.alphaBlend(
                    miniBottomColor.withValues(alpha: lightFrost ? .07 : .14),
                    const Color(0xFF141518).withValues(
                      alpha: lightFrost ? (fastGlass ? .48 : .33) : (fastGlass ? .78 : .68),
                    ),
                  ),
                  LiquidGlassTreatment.opaque => miniBottomColor.withValues(alpha: 1),
                  LiquidGlassTreatment.original => miniBottomColor,
                };
                final surfaceTop = Color.lerp(miniTopTint, fullTopTint, opaqueT)!;
                final surfaceMid = Color.lerp(miniBottomTint, fullMidTint, opaqueT)!;
                final surfaceBottom = Color.lerp(miniBottomTint, fullBottomTint, opaqueT)!;

                final artLeft = lerpDouble(13.0, 0.0, artCurve)!;
                final artTop = lerpDouble(13.0, 0.0, artCurve)!;
                final artW = lerpDouble(44.0, edgeToEdgeCover ? screenW : 44.0, artCurve)!;
                final artH = lerpDouble(44.0, edgeToEdgeCover ? cardHeight : 44.0, artCurve)!;
                final artRadius = lerpDouble(12.0, 0.0, artCurve)!;

                final artOpacity = lyricsMode
                    ? (1.0 - ((t - 0.35) / 0.35).clamp(0.0, 1.0))
                    : 1.0;
                final artMaskAlpha = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
                final miniOpacity = (1.0 - t / 0.18).clamp(0.0, 1.0);
                final fullOpacity = ((t - 0.22) / 0.48).clamp(0.0, 1.0);
                final fullScale = lerpDouble(0.95, 1.0, artCurve)!;
                final fullShiftY = (1.0 - artCurve) * 20.0;
                final borderAlpha = (glass == LiquidGlassTreatment.glass
                    ? 0.08 : 0.14) * (1.0 - opaqueT);
                final shadowAlpha =
                    (lightFrost ? 0.22 : 0.45) * (1.0 - t);
                final frostStrength = (1.0 - t * 4.0).clamp(0.0, 1.0);

                // Invariant element hierarchy across all t in [0.0, 1.0] so
                // PlayerScreen and Artwork NEVER unmount or reset state mid-morph.
                return FullPlayerVolumeKeys(
                  active: t >= .999 && !widget.hidden,
                  child: Stack(
                  fit: StackFit.expand,
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: left,
                      top: top,
                      width: width,
                      height: height,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: t < 0.5 ? widget.onExpand : null,
                        onHorizontalDragEnd: t < 0.35
                            ? (details) {
                                final vx = details.primaryVelocity ?? 0;
                                if (vx < -250) {
                                  AppHaptics().transport();
                                  widget.playerManager.playNext();
                                } else if (vx > 250) {
                                  AppHaptics().transport();
                                  widget.playerManager.playPrevious();
                                }
                              }
                            : null,
                        onVerticalDragStart:
                            (t >= 0.5 && lyricsMode) ? null : _onDragStart,
                        onVerticalDragUpdate: (t >= 0.5 && lyricsMode)
                            ? null
                            : (d) => _onDragUpdate(d, dragSpan),
                        onVerticalDragEnd:
                            (t >= 0.5 && lyricsMode) ? null : _onDragEnd,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(radius),
                            boxShadow: shadowAlpha > 0.005
                                ? [
                                    BoxShadow(
                                      color: Colors.black
                                          .withValues(alpha: shadowAlpha),
                                      blurRadius: 20 * (1.0 - t),
                                      offset: Offset(0, 8 * (1.0 - t)),
                                    ),
                                  ]
                                : const [],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(radius),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                // Glass blur while settled in Mini mode
                                Positioned.fill(
                                  key: const ValueKey('mini_frost_bg'),
                                  child: Offstage(
                                    offstage: t >= 0.02,
                                    child: LiquidGlassBackdrop(
                                      treatment: glass,
                                      progressive: progressiveGlass,
                                      performance: fastGlass,
                                      lens: lightFrost,
                                      sigma: lightFrost ? 3 : 7,
                                      originalSigma: 14,
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                ),

                                // Adaptive gradient shell (rich radial/vertical wash matching cover art)
                                Positioned.fill(
                                  key: const ValueKey('player_bg_fill'),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          surfaceTop,
                                          surfaceMid,
                                          surfaceBottom,
                                        ],
                                        stops: const [0.0, 0.55, 1.0],
                                      ),
                                      borderRadius:
                                          BorderRadius.circular(radius),
                                      border: borderAlpha > 0.005
                                          ? Border.all(
                                              color: Colors.white
                                                  .withValues(alpha: borderAlpha),
                                            )
                                          : null,
                                    ),
                                  ),
                                ),

                                // Protect only the control area. The ends and
                                // gaps still let the Home scene show through.
                                if (lightFrost && opaqueT < 1)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              Colors.transparent,
                                              Colors.black.withValues(alpha: .18 * (1 - opaqueT)),
                                              Colors.black.withValues(alpha: .18 * (1 - opaqueT)),
                                              Colors.transparent,
                                            ],
                                            stops: const [0, .26, .79, 1],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),

                                if (edgeToEdgeCover && t > .3)
                                  Positioned.fill(child: IgnorePointer(child: Opacity(
                                    opacity: .42 * artMaskAlpha,
                                    child: ImageFiltered(
                                      imageFilter: ImageFilter.blur(sigmaX: 38, sigmaY: 38),
                                      child: _MorphingArtwork(song: song),
                                    ),
                                  ))),
                                Positioned(
                                  key: const ValueKey('morph_art'),
                                  left: artLeft,
                                  top: artTop,
                                  width: artW,
                                  height: artH,
                                  child: AnimatedOpacity(
                                    duration: t >= 0.999 &&
                                            !MediaQuery.disableAnimationsOf(context)
                                        ? const Duration(milliseconds: 220)
                                        : Duration.zero,
                                    opacity: edgeToEdgeCover ? artOpacity : miniOpacity,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(artRadius),
                                          boxShadow: t > 0.25
                                              ? [
                                                  BoxShadow(
                                                    color: colors.primary
                                                        .withValues(
                                                            alpha: 0.34 * t),
                                                    blurRadius: 32 * t,
                                                    offset: Offset(0, 14 * t),
                                                  ),
                                                ]
                                              : const [],
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(artRadius),
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              ShaderMask(
                                                blendMode: BlendMode.dstIn,
                                                shaderCallback: (bounds) => LinearGradient(
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                  colors: [Colors.white, Colors.white,
                                                    Colors.white.withValues(alpha: 1 - artMaskAlpha)],
                                                  stops: const [0, .55, 1],
                                                ).createShader(bounds),
                                                child: heroArtWidget,
                                              ),
                                              if (artMaskAlpha > 0)
                                                Opacity(opacity: artMaskAlpha,
                                                  child: const DecoratedBox(decoration: BoxDecoration(
                                                    gradient: LinearGradient(
                                                      begin: Alignment.topCenter, end: Alignment.bottomCenter,
                                                      colors: [Colors.black54, Colors.transparent, Colors.transparent],
                                                      stops: [0, .35, 1])))),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ),
                                ),

                                // Mini Player row & Samsung layered bottom wave ribbon
                                Positioned(
                                  key: const ValueKey('morph_mini'),
                                  left: 0,
                                  right: 0,
                                  top: 0,
                                  height: miniHeight,
                                  child: Offstage(
                                    offstage: miniOpacity <= 0.01,
                                    child: IgnorePointer(
                                      ignoring: t > 0.12,
                                      child: Opacity(
                                        opacity: miniOpacity,
                                        child: Transform.translate(
                                          offset: Offset(0, -t * 14.0),
                                          child: miniBarContent,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                                // Full-Screen Player controls & lyrics (invariant tree)
                                Positioned.fill(
                                  key: const ValueKey('morph_full'),
                                  child: Offstage(
                                    offstage: t <= 0.002,
                                    child: TickerMode(
                                      enabled: t > 0.002,
                                      child: IgnorePointer(
                                        ignoring: t < 0.80,
                                        child: OverflowBox(
                                          minWidth: screenW,
                                          maxWidth: screenW,
                                          minHeight: screenH,
                                          maxHeight: screenH,
                                          alignment: Alignment.topCenter,
                                          child: Opacity(
                                            opacity: fullOpacity,
                                            child: Transform.translate(
                                              offset: Offset(0, fullShiftY),
                                              child: Transform.scale(
                                                scale: fullScale,
                                                alignment: Alignment.center,
                                                child: fullBodyContent,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                                if (glass == LiquidGlassTreatment.glass && opaqueT < 1)
                                  Positioned.fill(
                                    child: LiquidGlassRim(
                                      radius: radius,
                                      strength: (1 - opaqueT) *
                                          (lightFrost && LiquidGlassBackdrop.lensSupported && !fastGlass
                                              ? 1.13 : 1),
                                    ),
                                  ),

                                // Mini frost rim sibling
                                Positioned.fill(
                                  key: const ValueKey('mini_weather_rim'),
                                  child: Offstage(
                                    offstage: frostStrength <= 0.01,
                                    child: WeatherRimOverlay(
                                      borderRadius: radius,
                                      strength: frostStrength,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _MorphingArtwork extends StatelessWidget {
  const _MorphingArtwork({
    required this.song,
  });

  final Song song;

  @override
  Widget build(BuildContext context) {
    final fallback = song.isAsset
        ? const Center(child: SoulStreamLogo(size: 120))
        : Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: song.isLiveRadio
                    ? const [Color(0xFF4ECDC4), Color(0xFF556270)]
                    : [Colors.grey.shade800, Colors.grey.shade900],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Center(
              child: Icon(
                song.isLiveRadio ? Icons.radio : Icons.music_note_rounded,
                color: Colors.white,
                size: 40,
              ),
            ),
          );

    return PlayerCover(artwork: PlayerManager().artwork, song: song, placeholder: fallback);
  }
}

class _MiniBarContent extends StatelessWidget {
  const _MiniBarContent({
    required this.song,
    required this.playerManager,
    required this.isPlaying,
    required this.isFav,
    required this.duration,
    required this.waveAccent,
  });

  final Song song;
  final PlayerManager playerManager;
  final bool isPlaying;
  final bool isFav;
  final Duration duration;
  final Color waveAccent;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Bottom glowing mountain-ribbon audio wave (matching reference UI)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 15,
          child: IgnorePointer(
            child: RepaintBoundary(
              child: ValueListenableBuilder<Duration>(
                valueListenable: playerManager.positionListenable,
                builder: (_, position, __) {
                  final prog = duration > Duration.zero
                      ? (position.inMilliseconds / duration.inMilliseconds)
                          .clamp(0.0, 1.0)
                      : 0.0;
                  return _MiniSamsungWaveRibbon(
                    progress: prog,
                    playing: isPlaying,
                    accentColor: waveAccent,
                    readPulse: () => playerManager.beatWaveLevel,
                  );
                },
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(66, 4, 10, 5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              LayoutBuilder(builder: (context, constraints) => Row(children:[
                Expanded(child: ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [Colors.white, Colors.white, Colors.transparent],
                  stops: [0.0, 0.88, 1.0],
                ).createShader(bounds),
                blendMode: BlendMode.dstIn,
                child: Text(
                  DownloadService().isDownloading(song)
                      ? '${DownloadService().downloadStatus(song)} • ${song.title}'
                      : song.artist.isNotEmpty
                          ? '${song.title} • ${song.artist}'
                          : song.title,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    height: 1.12,
                    letterSpacing: -0.1,
                  ),
                ),
              )),
                SoulmateMiniBadge(maxWidth: constraints.maxWidth * .60),
              ])),
              const SizedBox(height: 1),
              SizedBox(
                height: 34,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                  const SizedBox(width: 24),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        BounceTransportButton(
                          compact: true,
                          direction: -1,
                          icon: Icons.skip_previous_rounded,
                          size: 25,
                          color: Colors.white,
                          tooltip: 'Previous',
                          onPressed: playerManager.playPrevious,
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                              width: 34, height: 34),
                          tooltip: playerManager.isWaitingToRetry
                              ? 'Cancel retry'
                              : playerManager.isLoadingTrack
                              ? 'Loading track'
                              : isPlaying
                                  ? 'Pause'
                                  : 'Play',
                          icon: playerManager.isLoadingTrack
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  isPlaying || playerManager.isWaitingToRetry
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 28,
                                ),
                          onPressed: playerManager.isLoadingTrack
                              ? null
                              : () {
                                  AppHaptics().transport();
                                  playerManager.togglePlayPause();
                                },
                        ),
                        BounceTransportButton(
                          compact: true,
                          direction: 1,
                          icon: Icons.skip_next_rounded,
                          size: 25,
                          color: Colors.white,
                          tooltip: 'Next',
                          onPressed: playerManager.queue.length > 1
                              ? playerManager.playNext
                              : null,
                        ),
                      ],
                    ),
                  ),
                  SweetHeartButton(
                    compact: true,
                    size: 18,
                    isFavorite: isFav,
                    inactiveColor: Colors.white60,
                    onToggle: () => playerManager.toggleFavorite(song),
                  ),
                ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MiniSamsungWaveRibbon extends StatefulWidget {
  const _MiniSamsungWaveRibbon({
    required this.progress,
    required this.playing,
    required this.accentColor,
    required this.readPulse,
  });

  final double progress;
  final bool playing;
  final Color accentColor;
  final double Function() readPulse;

  @override
  State<_MiniSamsungWaveRibbon> createState() => _MiniSamsungWaveRibbonState();
}

class _MiniSamsungWaveRibbonState extends State<_MiniSamsungWaveRibbon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  );

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.playing && !MediaQuery.disableAnimationsOf(context);
    if (active && !_phase.isAnimating) {
      _phase.repeat();
    } else if (!active && _phase.isAnimating) {
      _phase.stop();
    }
    return CustomPaint(
      painter: _MiniWaveRibbonPainter(
        progress: widget.progress,
        playing: active,
        accent: widget.accentColor,
        phase: _phase,
        readPulse: widget.readPulse,
      ),
    );
  }
}

class _MiniWaveRibbonPainter extends CustomPainter {
  _MiniWaveRibbonPainter({
    required this.progress,
    required this.playing,
    required this.accent,
    required this.phase,
    required this.readPulse,
  }) : super(repaint: phase);

  final double progress;
  final bool playing;
  final Color accent;
  final Animation<double> phase;
  final double Function() readPulse;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final bottom = size.height;
    final soft = Color.lerp(accent, const Color(0xFFFFD8E0), 0.52)!;
    final warm = Color.lerp(accent, const Color(0xFFFFA5B8), 0.32)!;
    final amp = playing ? 0.86 + readPulse() * 0.67 : 0.45;
    final layers = [
      (wl: 112.0, sp: 1.0, height: 11.5 * amp, off: 0.4, color: soft.withValues(alpha: 0.38)),
      (wl: 82.0, sp: 2.0, height: 9.2 * amp, off: 2.1, color: warm.withValues(alpha: 0.56)),
      (wl: 64.0, sp: 3.0, height: 7.4 * amp, off: 3.9, color: accent.withValues(alpha: 0.78)),
    ];

    for (final l in layers) {
      final path = Path()..moveTo(0, bottom);
      for (double x = 0; x <= size.width; x += 6.0) {
        final edgeEnv = math.sin((x / size.width).clamp(0.0, 1.0) * math.pi);
        final angle = (x / l.wl - phase.value * l.sp) * math.pi * 2 + l.off;
        final ridge = 0.45 + 0.55 * math.sin(angle).abs();
        path.lineTo(x, bottom - edgeEnv * l.height * ridge);
      }
      path
        ..lineTo(size.width, bottom)
        ..close();
      canvas.drawPath(path, Paint()..color = l.color);
    }

    if (progress > 0.005) {
      final endX = size.width * progress.clamp(0.0, 1.0);
      canvas.drawLine(
        Offset(20, bottom - 0.8),
        Offset(endX.clamp(20.0, size.width - 20.0), bottom - 0.8),
        Paint()
          ..color = accent.withValues(alpha: 0.92)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniWaveRibbonPainter old) =>
      old.progress != progress ||
      old.playing != playing ||
      old.accent != accent;
}
