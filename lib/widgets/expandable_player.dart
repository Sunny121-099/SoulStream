import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../screens/player_screen.dart';
import '../services/app_haptics.dart';
import '../services/download_service.dart';
import '../services/player_manager.dart';
import 'samsung_weather_canvas.dart';
import 'soulstream_logo.dart';
import 'sweet_buttons.dart';

/// Unified, continuously morphing Mini <-> Full-Screen music player overlay.
/// Expanding scales and transforms the mini capsule, artwork, background, and
/// controls synchronously into the full-screen player; collapsing reverses it
/// smoothly back into the mini capsule above the navigation dock.
class ExpandableMusicPlayer extends StatefulWidget {
  const ExpandableMusicPlayer({
    super.key,
    required this.playerManager,
    required this.controller,
    required this.onExpand,
    required this.onCollapse,
    this.bottomOffset = 80.0,
    this.hidden = false,
  });

  final PlayerManager playerManager;
  final AnimationController controller;
  final VoidCallback onExpand;
  final VoidCallback onCollapse;
  final double bottomOffset;
  final bool hidden;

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
      listenable: Listenable.merge([widget.playerManager, DownloadService()]),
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
        final isFav = widget.playerManager.isFavorite(song);
        final duration = widget.playerManager.duration;

        return LayoutBuilder(
          builder: (context, constraints) {
            final screenW = constraints.maxWidth;
            final screenH = constraints.maxHeight;
            final mediaPadding = MediaQuery.paddingOf(context);
            final topPad = mediaPadding.top;
            final bottomPad = mediaPadding.bottom;
            final dpr = MediaQuery.devicePixelRatioOf(context);

            const miniHeight = 64.0;
            final miniBottom = bottomPad + widget.bottomOffset;
            final miniTop =
                (screenH - miniBottom - miniHeight).clamp(0.0, screenH);
            final dragSpan = math.max(220.0, screenH - miniBottom - miniHeight);

            final miniTopColor = Color.alphaBlend(
              colors.primary.withValues(alpha: 0.18),
              const Color(0xDC16161D),
            );
            const miniBottomColor = Color(0xE2101016);
            final fullTopTint =
                Color.lerp(colors.primary, const Color(0xFF0D0D10), 0.72)!;
            final fullMidTint =
                Color.lerp(colors.secondary, Colors.black, 0.85)!;

            final heroArtWidget = RepaintBoundary(
              child: _MorphingArtwork(
                song: song,
                cacheMaxPx: (screenW * dpr).round().clamp(256, 1080),
              ),
            );

            final miniBarContent = RepaintBoundary(
              child: _MiniBarContent(
                song: song,
                playerManager: widget.playerManager,
                isPlaying: isPlaying,
                isFav: isFav,
                duration: duration,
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

            final hasHttpArt = song.imageUrl.startsWith('http');
            final headerH = topPad + 74.0;
            final controlsH = bottomPad + 292.0;
            final availH = math.max(120.0, screenH - headerH - controlsH);
            final fallbackTargetSize = math
                .min(236.0, math.min(screenW * 0.62, availH - 20.0))
                .clamp(96.0, 236.0);
            final fallbackTop = headerH + (availH - fallbackTargetSize) / 2;

            return AnimatedBuilder(
              animation: _morphListenable,
              builder: (context, _) {
                final t = widget.controller.value.clamp(0.0, 1.0);
                final radiusT = Curves.easeInCubic.transform(t);
                final artCurve = Curves.easeOutCubic.transform(t);
                final opaqueT = (t / 0.22).clamp(0.0, 1.0);
                final lyricsMode = _lyricsNotifier.value;

                final left = lerpDouble(16.0, 0.0, t)!;
                final top = lerpDouble(miniTop, 0.0, t)!;
                final width = lerpDouble(screenW - 32.0, screenW, t)!;
                final height = lerpDouble(miniHeight, screenH, t)!;
                final radius = lerpDouble(32.0, 0.0, radiusT)!;

                final surfaceTop = Color.lerp(miniTopColor, fullTopTint, opaqueT)!;
                final surfaceMid =
                    Color.lerp(miniBottomColor, fullMidTint, opaqueT)!;
                final surfaceBottom =
                    Color.lerp(miniBottomColor, Colors.black, opaqueT)!;

                final double artLeft;
                final double artTop;
                final double artW;
                final double artH;
                final double artRadius;
                if (hasHttpArt) {
                  artLeft = lerpDouble(11.0, 0.0, artCurve)!;
                  artTop = lerpDouble(11.0, 0.0, artCurve)!;
                  artW = lerpDouble(42.0, screenW, artCurve)!;
                  artH = lerpDouble(42.0, screenH * 0.54, artCurve)!;
                  artRadius = lerpDouble(10.0, 0.0, radiusT)!;
                } else {
                  artLeft = lerpDouble(
                      11.0, (screenW - fallbackTargetSize) / 2, artCurve)!;
                  artTop = lerpDouble(11.0, fallbackTop, artCurve)!;
                  artW = lerpDouble(42.0, fallbackTargetSize, artCurve)!;
                  artH = lerpDouble(42.0, fallbackTargetSize, artCurve)!;
                  artRadius = lerpDouble(10.0, 24.0, artCurve)!;
                }

                final artOpacity = lyricsMode
                    ? (1.0 - ((t - 0.35) / 0.35).clamp(0.0, 1.0))
                    : 1.0;
                final artMaskAlpha = ((t - 0.18) / 0.82).clamp(0.0, 1.0);
                final miniOpacity = (1.0 - t / 0.18).clamp(0.0, 1.0);
                final fullOpacity = ((t - 0.22) / 0.48).clamp(0.0, 1.0);
                final fullScale = lerpDouble(0.95, 1.0, artCurve)!;
                final fullShiftY = (1.0 - artCurve) * 22.0;
                final borderAlpha = 0.14 * (1.0 - opaqueT);
                final shadowAlpha = 0.45 * (1.0 - t);
                final frostStrength = (1.0 - t * 4.0).clamp(0.0, 1.0);

                // Invariant element hierarchy across all t in [0.0, 1.0] so
                // PlayerScreen and Artwork NEVER unmount or reset state mid-morph.
                return Stack(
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
                                // Glass blur only while settled in Mini mode
                                Positioned.fill(
                                  key: const ValueKey('mini_frost_bg'),
                                  child: Offstage(
                                    offstage: t >= 0.02,
                                    child: BackdropFilter(
                                      filter: ImageFilter.blur(
                                          sigmaX: 12, sigmaY: 12),
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                ),

                                // Adaptive gradient shell (ramps opaque by t=0.22)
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
                                        stops: const [0.0, 0.58, 1.0],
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

                                // Continuous Morphing Artwork (42x42 -> full hero / card)
                                Positioned(
                                  key: const ValueKey('morph_art'),
                                  left: artLeft,
                                  top: artTop,
                                  width: artW,
                                  height: artH,
                                  child: Offstage(
                                    offstage: artOpacity <= 0.01,
                                    child: Opacity(
                                      opacity: artOpacity,
                                      child: ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(artRadius),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            Transform.scale(
                                              scale: (!isPlaying && hasHttpArt)
                                                  ? lerpDouble(
                                                      1.0,
                                                      1.04,
                                                      ((t - 0.35) / 0.65)
                                                          .clamp(0.0, 1.0),
                                                    )!
                                                  : 1.0,
                                              child: heroArtWidget,
                                            ),
                                            if (hasHttpArt &&
                                                artMaskAlpha > 0.01)
                                              Opacity(
                                                opacity: artMaskAlpha,
                                                child: DecoratedBox(
                                                  decoration: BoxDecoration(
                                                    gradient: LinearGradient(
                                                      begin:
                                                          Alignment.topCenter,
                                                      end: Alignment
                                                          .bottomCenter,
                                                      colors: [
                                                        Colors.black
                                                            .withValues(
                                                                alpha: 0.42),
                                                        Colors.transparent,
                                                        Colors.transparent,
                                                        surfaceTop.withValues(
                                                            alpha: 0.45),
                                                        surfaceMid,
                                                      ],
                                                      stops: const [
                                                        0.0,
                                                        0.24,
                                                        0.44,
                                                        0.74,
                                                        1.0,
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                                // Mini Player row & hairline progress bar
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

                                // Full-Screen Player controls & lyrics (always mounted, gated via Offstage+TickerMode)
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

                                // Mini frost rim sibling (fades smoothly without reparenting shell)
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
    required this.cacheMaxPx,
  });

  final Song song;
  final int cacheMaxPx;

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

    final networkArtwork = song.imageUrl.startsWith('http')
        ? Image.network(
            song.imageUrl,
            cacheWidth: cacheMaxPx,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => fallback,
          )
        : fallback;

    if (song.localCoverUri.isEmpty) {
      return networkArtwork;
    }

    return FutureBuilder(
      future: DownloadService().artworkFor(song.localCoverUri),
      builder: (context, snapshot) {
        final cover = snapshot.data;
        if (cover == null) return networkArtwork;
        return Image.memory(
          cover,
          cacheWidth: cacheMaxPx,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => networkArtwork,
        );
      },
    );
  }
}

class _MiniBarContent extends StatelessWidget {
  const _MiniBarContent({
    required this.song,
    required this.playerManager,
    required this.isPlaying,
    required this.isFav,
    required this.duration,
  });

  final Song song;
  final PlayerManager playerManager;
  final bool isPlaying;
  final bool isFav;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(64, 7, 6, 5),
          child: Row(
            children: [
              Expanded(
                child: ShaderMask(
                  shaderCallback: (bounds) => const LinearGradient(
                    colors: [Colors.white, Colors.white, Colors.transparent],
                    stops: [0.0, 0.86, 1.0],
                  ).createShader(bounds),
                  blendMode: BlendMode.dstIn,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          letterSpacing: -0.2,
                        ),
                      ),
                      Text(
                        song.artist,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SweetHeartButton(
                compact: true,
                size: 20,
                isFavorite: isFav,
                inactiveColor: Colors.white60,
                onToggle: () => playerManager.toggleFavorite(song),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: playerManager.isLoadingTrack
                    ? 'Loading track'
                    : isPlaying
                        ? 'Pause'
                        : 'Play',
                icon: playerManager.isLoadingTrack
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        isPlaying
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
                icon: Icons.fast_forward_rounded,
                size: 24,
                color: Colors.white,
                tooltip: 'Next',
                onPressed:
                    playerManager.queue.length > 1 ? playerManager.playNext : null,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: ValueListenableBuilder<Duration>(
              valueListenable: playerManager.positionListenable,
              builder: (context, position, _) => LinearProgressIndicator(
                value: duration > Duration.zero
                    ? (position.inMilliseconds / duration.inMilliseconds)
                        .clamp(0.0, 1.0)
                    : 0,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white70),
                minHeight: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
