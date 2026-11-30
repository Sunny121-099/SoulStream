import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/player_manager.dart';
import 'soulstream_logo.dart';

/// Shared album art thumbnail with clean fallback for offline or missing artwork.
class ArtworkThumb extends StatelessWidget {
  final Song song;
  final double size;
  final double borderRadius;
  final double iconSize;

  const ArtworkThumb({
    super.key,
    required this.song,
    this.size = 48,
    this.borderRadius = 8,
    this.iconSize = 24,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = song.isAsset
        ? SoulStreamLogo(size: size)
        : Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.grey.shade800, Colors.grey.shade900],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Icon(
              Icons.music_note,
              color: Colors.white,
              size: iconSize,
            ),
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: song.imageUrl.isNotEmpty
          ? Image.network(
              song.imageUrl,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => fallback,
            )
          : fallback,
    );
  }
}

/// Reusable dark-themed track row shared across Discover and Favorites screens.
class SongTile extends StatelessWidget {
  final Song song;
  final List<Song> queue;
  final PlayerManager playerManager;
  final bool showPlayingIndicator;

  const SongTile({
    super.key,
    required this.song,
    required this.queue,
    required this.playerManager,
    this.showPlayingIndicator = true,
  });

  @override
  Widget build(BuildContext context) {
    final isCurrent = playerManager.isCurrentSong(song);
    final isFav = playerManager.isFavorite(song);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isCurrent
            ? Colors.deepPurple.withValues(alpha: 0.24)
            : Colors.grey.shade900.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
        border: isCurrent
            ? Border.all(
                color: Colors.deepPurpleAccent.withValues(alpha: 0.5),
                width: 1,
              )
            : null,
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: ArtworkThumb(song: song),
        title: Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: isCurrent ? Colors.deepPurpleAccent : Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(
          song.isAsset ? '${song.artist} • Offline Pack' : song.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.grey[400],
            fontSize: 12,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(
                isFav ? Icons.favorite : Icons.favorite_border,
                color: isFav ? Colors.redAccent : Colors.grey[500],
              ),
              onPressed: () => playerManager.toggleFavorite(song),
            ),
            if (showPlayingIndicator && isCurrent && playerManager.isPlaying)
              const Icon(Icons.volume_up, color: Colors.deepPurpleAccent),
          ],
        ),
        onTap: () => playerManager.playSong(song, queue: queue),
      ),
    );
  }
}
