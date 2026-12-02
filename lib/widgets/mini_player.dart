import 'dart:ui';
import 'package:flutter/material.dart';
import '../screens/player_screen.dart';
import '../services/app_haptics.dart';
import '../services/player_manager.dart';
import 'song_tile.dart';
import 'sweet_buttons.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final playerManager = PlayerManager();

    return ListenableBuilder(
      listenable: playerManager,
      builder: (context, _) {
        final currentSong = playerManager.currentSong;
        if (currentSong == null) {
          return const SizedBox.shrink();
        }

        final isPlaying = playerManager.isPlaying;
        final isFav = playerManager.isFavorite(currentSong);
        final position = playerManager.position;
        final duration = playerManager.duration;
        final colors = playerManager.artworkColors;

        double progress = 0.0;
        if (duration.inMilliseconds > 0) {
          progress = (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
        }

        return GestureDetector(
          onHorizontalDragEnd: (details) {
            final vx = details.primaryVelocity ?? 0;
            if (vx < -250) {
              AppHaptics().transport();
              playerManager.playNext();
            } else if (vx > 250) {
              AppHaptics().transport();
              playerManager.playPrevious();
            }
          },
          onTap: () {
            final reducedMotion =
                MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
            Navigator.of(context).push(
              PageRouteBuilder<void>(
                opaque: false,
                transitionDuration: Duration(milliseconds: reducedMotion ? 0 : 340),
                reverseTransitionDuration: Duration(milliseconds: reducedMotion ? 0 : 280),
                pageBuilder: (_, __, ___) => const PlayerScreen(),
                transitionsBuilder: (_, animation, __, child) => SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 1),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.easeOutExpo)).animate(animation),
                  child: child,
                ),
              ),
            );
          },
          child: RepaintBoundary(
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color.alphaBlend(
                          colors.primary.withValues(alpha: 0.14),
                          const Color(0xCC16161B),
                        ),
                        const Color(0xD4101014),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 7, 6, 6),
                        child: Row(
                          children: [
                            ArtworkThumb(song: currentSong, size: 40, borderRadius: 10),
                            const SizedBox(width: 11),
                            Expanded(
                              child: ShaderMask(
                                shaderCallback: (bounds) => const LinearGradient(
                                  colors: [Colors.white, Colors.white, Colors.transparent],
                                  stops: [0.0, 0.86, 1.0],
                                ).createShader(bounds),
                                blendMode: BlendMode.dstIn,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      currentSong.title,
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
                                      currentSong.artist,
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
                              onToggle: () => playerManager.toggleFavorite(currentSong),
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
                              onPressed: playerManager.queue.length > 1
                                  ? playerManager.playNext
                                  : null,
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: progress,
                            backgroundColor: Colors.white.withValues(alpha: 0.08),
                            valueColor: const AlwaysStoppedAnimation<Color>(Colors.white70),
                            minHeight: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            ),
          ),
        );
      },
    );
  }
}
