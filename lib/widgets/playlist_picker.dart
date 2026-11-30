import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/player_manager.dart';

/// Shared bottom sheet for adding any song or YouTube track into a Library playlist.
void showPlaylistPicker(
  BuildContext context,
  PlayerManager playerManager,
  Song song,
) {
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
