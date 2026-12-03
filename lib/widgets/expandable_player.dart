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
  });

  final PlayerManager playerManager;
  final AnimationController controller;
  final VoidCallback onExpand;
  final VoidCallback onCollapse;

  @override
  State<ExpandableMusicPlayer> createState() => _ExpandableMusicPlayerState();
}

class _ExpandableMusicPlayerState extends State<ExpandableMusicPlayer> {
  bool _lyricsMode = false;
  double _dragStartValue = 0.0;
  double _dragDeltaY = 0.0;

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
      if (vy < -360 || v > 0.24) {
        AppHaptics().tabTap();
        widget.onExpand();
      } else {
        widget.onCollapse();
      }
    } else {
      if (vy > 420 || v < 0.74) {
        AppHaptics().tabTap();
        widget.onCollapse();
      } else {
        widget.onExpand();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.playerManager, DownloadService()]),
      builder: (context, _) {
        final song = widget.playerManager.currentSong;
        if (song == null) {
          if (widget.controller.value > 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && widget.playerManager.currentSong == null) {
                widget.controller.value = 0.0;
              }
            });
          }
          return const SizedBox.shrink();
        }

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
            final miniBottom = bottomPad + 80.0;
            final miniTop = (screenH - miniBottom - miniHeight).clamp(0.0, screenH);
            final dragSpan = math.max(220.0, screenH - miniBottom - miniHeight);

            final miniTopColor = Color.alphaBlend(
              colors.primary.withValues(alpha: 0.16),
              const Color(0xD416161C),
            );
            const miniBottomColor = Color(0xDC101015);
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

            final miniBarContent = _MiniBarContent(
              song: song,
              playerManager: widget.playerManager,
              isPlaying: isPlaying,
              isFav: isFav,
              duration: duration,
            );

            final fullBodyContent = RepaintBoundary(
              child: PlayerScreen(
                embedded: true,
                onCollapse: widget.onCollapse,
                onLyricsModeChanged: (value) {
                  if (_lyricsMode != value) {
                    setState(() => _lyricsMode = value);
                  }
                },
                onHeaderDragStart: _onDragStart,
                onHeaderDragUpdate: (d) => _onDragUpdate(d, dragSpan),
                onHeaderDragEnd: _onDragEnd,
              ),
            );

            final hasHttpArt = song.imageUrl.startsWith('http');
            final fallbackTargetSize = math.min(236.0, screenW * 0.62);

            return AnimatedBuilder(
              animation: widget.controller,
              builder: (context, _) {
                final t = widget.controller.value.clamp(0.0, 1.0);
                final radiusT = Curves.easeInCubic.transform(t);

                final left = lerpDouble(16.0, 0.0, t)!;
                final top = lerpDouble(miniTop, 0.0, t)!;
                final width = lerpDouble(screenW - 32.0, screenW, t)!;
                final height = lerpDouble(miniHeight, screenH, t)!;
                final radius = lerpDouble(32.0, 0.0, radiusT)!;

                final surfaceTop = Color.lerp(miniTopColor, fullTopTint, t)!;
                final surfaceMid = Color.lerp(miniBottomColor, fullMidTint, t)!;
                final surfaceBottom =
                    Color.lerp(miniBottomColor, Colors.black, t)!;

                final double artLeft;
                final double artTop;
                final double artW;
                final double artH;
                final double artRadius;
                if (hasHttpArt) {
                  artLeft = lerpDouble(11.0, 0.0, t)!;
                  artTop = lerpDouble(11.0, 0.0, t)!;
                  artW = lerpDouble(42.0, screenW, t)!;
                  artH = lerpDouble(42.0, screenH * 0.54, t)!;
                  artRadius = lerpDouble(10.0, 0.0, radiusT)!;
                } else {
                  artLeft = lerpDouble(
                      11.0, (screenW - fallbackTargetSize) / 2, t)!;
                  artTop = lerpDouble(11.0, topPad + 96.0, t)!;
                  artW = lerpDouble(42.0, fallbackTargetSize, t)!;
                  artH = lerpDouble(42.0, fallbackTargetSize, t)!;
                  artRadius = lerpDouble(10.0, 24.0, t)!;
                }

                final artOpacity = _lyricsMode
                    ? (1.0 - ((t - 0.35) / 0.35).clamp(0.0, 1.0))
                    : 1.0;
                final artMaskAlpha = ((t - 0.22) / 0.78).clamp(0.0, 1.0);
                final miniOpacity = (1.0 - t / 0.28).clamp(0.0, 1.0);
                final fullOpacity = ((t - 0.16) / 0.56).clamp(0.0, 1.0);
                final fullScale =
                    lerpDouble(0.92, 1.0, Curves.easeOutCubic.transform(t))!;
                final fullShiftY = (1.0 - t) * 44.0;
                final borderAlpha = 0.14 * (1.0 - t);
                final shadowAlpha = 0.45 * (1.0 - t);
                final frostStrength = (1.0 - t * 4.0).clamp(0.0, 1.0);

                Widget shell = Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [surfaceTop, surfaceMid, surfaceBottom],
                      stops: const [0.0, 0.58, 1.0],
                    ),
                    borderRadius: BorderRadius.circular(radius),
                    border: borderAlpha > 0.005
                        ? Border.all(
                            color: Colors.white.withValues(alpha: borderAlpha),
                          )
                        : null,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Morphing Artwork (continuous 42x42 -> full hero / card)
                      if (artOpacity > 0.01)
                        Positioned(
                          left: artLeft,
                          top: artTop,
                          width: artW,
                          height: artH,
                          child: Opacity(
                            opacity: artOpacity,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(artRadius),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Transform.scale(
                                    scale: (!isPlaying && t > 0.5 && hasHttpArt)
                                        ? 1.04
                                        : 1.0,
                                    child: heroArtWidget,
                                  ),
                                  if (hasHttpArt && artMaskAlpha > 0.01)
                                    Opacity(
                                      opacity: artMaskAlpha,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Colors.transparent,
                                              surfaceTop.withValues(alpha: 0.45),
                                              surfaceMid,
                                            ],
                                            stops: const [0.42, 0.74, 1.0],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),

                      // Mini Player row & hairline progress bar
                      if (miniOpacity > 0.01)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          height: miniHeight,
                          child: IgnorePointer(
                            ignoring: t > 0.15,
                            child: Opacity(
                              opacity: miniOpacity,
                              child: Transform.translate(
                                offset: Offset(0, -t * 16.0),
                                child: miniBarContent,
                              ),
                            ),
                          ),
                        ),

                      // Full-Screen Player controls & lyrics
                      if (t > 0.02)
                        Positioned.fill(
                          child: IgnorePointer(
                            ignoring: t < 0.82,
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
                    ],
                  ),
                );

                // Apply real glass blur only while settled in Mini mode
                // to keep the 120fps morph completely stall-free.
                if (t < 0.02) {
                  shell = ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                      child: shell,
                    ),
                  );
                } else {
                  shell = ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: shell,
                  );
                }

                if (shadowAlpha > 0.01) {
                  shell = DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: shadowAlpha),
                          blurRadius: 20 * (1.0 - t),
                          offset: Offset(0, 8 * (1.0 - t)),
                        ),
                      ],
                    ),
                    child: shell,
                  );
                }

                if (frostStrength > 0.02) {
                  shell = WeatherSurfaceFrost(
                    borderRadius: radius,
                    strength: frostStrength,
                    child: shell,
                  );
                }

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
                            (t >= 0.5 && _lyricsMode) ? null : _onDragStart,
                        onVerticalDragUpdate: (t >= 0.5 && _lyricsMode)
                            ? null
                            : (d) => _onDragUpdate(d, dragSpan),
                        onVerticalDragEnd:
                            (t >= 0.5 && _lyricsMode) ? null : _onDragEnd,
                        child: shell,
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
