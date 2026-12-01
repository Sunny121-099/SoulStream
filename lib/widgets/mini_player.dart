import 'dart:ui';
import 'package:flutter/material.dart';
import '../screens/player_screen.dart';
import '../services/player_manager.dart';
import 'song_tile.dart';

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
              playerManager.playNext();
            } else if (vx > 250) {
              playerManager.playPrevious();
            }
          },
          onTap: () {
            final reducedMotion = MediaQuery.disableAnimationsOf(context);
            Navigator.of(context).push(
              PageRouteBuilder<void>(
                transitionDuration: Duration(milliseconds: reducedMotion ? 0 : 360),
                reverseTransitionDuration: Duration(milliseconds: reducedMotion ? 0 : 280),
                pageBuilder: (_, __, ___) => const PlayerScreen(),
                transitionsBuilder: (_, animation, __, child) => SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 1),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
                  child: child,
                ),
              ),
            );
          },
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: colors.primary.withValues(alpha: 0.22),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        colors.primary.withValues(alpha: 0.28),
                        const Color(0xFF14141E).withValues(alpha: 0.85),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Row(
                          children: [
                            ArtworkThumb(song: currentSong, size: 46, borderRadius: 10),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    currentSong.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    currentSong.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.grey[300],
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                isFav ? Icons.favorite : Icons.favorite_border,
                                color: isFav ? Colors.redAccent : Colors.white70,
                              ),
                              onPressed: () {
                                playerManager.toggleFavorite(currentSong);
                              },
                            ),
                            IconButton(
                              tooltip: playerManager.isLoadingTrack
                                  ? 'Loading track'
                                  : isPlaying ? 'Pause' : 'Play',
                              icon: playerManager.isLoadingTrack
                                  ? const SizedBox.square(
                                      dimension: 24,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : Icon(
                                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 32,
                              ),
                              onPressed: playerManager.isLoadingTrack
                                  ? null
                                  : playerManager.togglePlayPause,
                            ),
                          ],
                        ),
                      ),
                      LinearProgressIndicator(
                        value: progress,
                        backgroundColor: Colors.white.withValues(alpha: 0.12),
                        valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
                        minHeight: 2.5,
                      ),
                    ],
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
