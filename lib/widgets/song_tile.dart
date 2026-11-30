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
                colors: song.isLiveRadio
                    ? [const Color(0xFF4ECDC4), const Color(0xFF556270)]
                    : [Colors.grey.shade800, Colors.grey.shade900],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Icon(
              song.isLiveRadio ? Icons.radio : Icons.music_note,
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

/// Reusable dark-themed track row with queue & playlist actions.
class SongTile extends StatelessWidget {
  final Song song;
  final List<Song> queue;
  final PlayerManager playerManager;
  final bool showPlayingIndicator;
  final VoidCallback? onRemove;

  const SongTile({
    super.key,
    required this.song,
    required this.queue,
    required this.playerManager,
    this.showPlayingIndicator = true,
    this.onRemove,
  });

  void _showSongMenu(BuildContext context) {
    final isFav = playerManager.isFavorite(song);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: ArtworkThumb(song: song, size: 42),
                title: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${song.artist} • ${song.displaySource}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.grey[400], fontSize: 12),
                ),
              ),
              const Divider(color: Colors.white12, height: 1),
              ListTile(
                leading: const Icon(Icons.playlist_play, color: Colors.white),
                title: const Text('Play Next', style: TextStyle(color: Colors.white)),
                onTap: () {
                  playerManager.playNextInQueue(song);
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Playing "${song.title}" next')),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.queue_music, color: Colors.white),
                title: const Text('Add to Queue', style: TextStyle(color: Colors.white)),
                onTap: () {
                  playerManager.addToQueue(song);
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Added "${song.title}" to queue')),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add, color: Colors.white),
                title: const Text('Add to Playlist', style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(context);
                  _showPlaylistPicker(context);
                },
              ),
              ListTile(
                leading: Icon(
                  isFav ? Icons.favorite : Icons.favorite_border,
                  color: isFav ? Colors.redAccent : Colors.white,
                ),
                title: Text(
                  isFav ? 'Remove from Favorites' : 'Save to Favorites',
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () {
                  playerManager.toggleFavorite(song);
                  Navigator.pop(context);
                },
              ),
              if (onRemove != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  title: const Text(
                    'Remove from Playlist',
                    style: TextStyle(color: Colors.redAccent),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    onRemove!();
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  void _showPlaylistPicker(BuildContext context) {
    final controller = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Add to Playlist',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: controller,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'New playlist name...',
                          hintStyle: TextStyle(color: Colors.grey[500]),
                          filled: true,
                          fillColor: Colors.grey[900],
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        final pl = playerManager.createPlaylist(controller.text);
                        playerManager.addSongToPlaylist(pl.id, song);
                        Navigator.pop(sheetCtx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Added to "${pl.name}"')),
                        );
                      },
                      child: const Text('Create'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ...playerManager.playlists.map(
                  (pl) => ListTile(
                    leading: const Icon(Icons.queue_music, color: Colors.white70),
                    title: Text(pl.name, style: const TextStyle(color: Colors.white)),
                    subtitle: Text(
                      '${pl.songs.length} tracks',
                      style: TextStyle(color: Colors.grey[400], fontSize: 12),
                    ),
                    onTap: () {
                      playerManager.addSongToPlaylist(pl.id, song);
                      Navigator.pop(sheetCtx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Added to "${pl.name}"')),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(controller.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final isCurrent = playerManager.isCurrentSong(song);
    final isFav = playerManager.isFavorite(song);
    final accent = playerManager.artworkColors.primary;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isCurrent
            ? accent.withValues(alpha: 0.22)
            : Colors.grey.shade900.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(14),
        border: isCurrent
            ? Border.all(
                color: accent.withValues(alpha: 0.55),
                width: 1,
              )
            : null,
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: ArtworkThumb(song: song),
        title: Row(
          children: [
            Expanded(
              child: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isCurrent ? accent : Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (song.isLiveRadio) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'LIVE',
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
        subtitle: Text(
          '${song.artist} • ${song.displaySource}',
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
                size: 20,
              ),
              onPressed: () => playerManager.toggleFavorite(song),
            ),
            if (showPlayingIndicator && isCurrent && playerManager.isPlaying)
              Icon(Icons.volume_up, color: accent, size: 20),
            IconButton(
              icon: Icon(Icons.more_vert, color: Colors.grey[400], size: 20),
              onPressed: () => _showSongMenu(context),
            ),
          ],
        ),
        onLongPress: () => _showSongMenu(context),
        onTap: () => playerManager.playSong(song, queue: queue),
      ),
    );
  }
}
