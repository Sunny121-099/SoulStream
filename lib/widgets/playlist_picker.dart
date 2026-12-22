import 'package:flutter/material.dart';
import 'glass_overlays.dart';
import '../models/song.dart';
import '../services/player_manager.dart';
import '../services/youtube_music_auth.dart';

/// Shared bottom sheet for adding any song or YouTube track into a Library playlist.
void showPlaylistPicker(
  BuildContext context,
  PlayerManager playerManager,
  Song song,
) {
  final controller = TextEditingController();
  showSoulGlassSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: const Color(0xFF12121A),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) {
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(sheetCtx).bottom),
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
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final pl in playerManager.playlists)
                      ListTile(
                        leading: Icon(
                          pl.youtubePlaylistId.isNotEmpty
                              ? Icons.cloud_done_outlined
                              : Icons.queue_music,
                          color: Colors.white70,
                        ),
                        title: Text(pl.name,
                            style: const TextStyle(color: Colors.white)),
                        subtitle: Text(
                          pl.youtubePlaylistId.isNotEmpty
                              ? '${pl.songs.length} tracks • Synced'
                              : '${pl.songs.length} tracks',
                          style:
                              TextStyle(color: Colors.grey[400], fontSize: 12),
                        ),
                        onTap: () {
                          playerManager.addSongToPlaylist(pl.id, song);
                          Navigator.pop(sheetCtx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Added to "${pl.name}"')),
                          );
                        },
                      ),
                    if (YouTubeMusicAuth().isSignedIn)
                      for (final ytPl in playerManager.ytmPlaylists.where(
                        (yt) => !playerManager.playlists.any(
                          (local) =>
                              local.youtubePlaylistId == yt.id ||
                              'VL${local.youtubePlaylistId}' == yt.id,
                        ),
                      ))
                        ListTile(
                          leading: const Icon(Icons.playlist_add_check,
                              color: Colors.white70),
                          title: Text(ytPl.title,
                              style: const TextStyle(color: Colors.white)),
                          subtitle: Text(
                            'YouTube Music playlist',
                            style: TextStyle(
                                color: Colors.grey[400], fontSize: 12),
                          ),
                          onTap: () async {
                            Navigator.pop(sheetCtx);
                            final ok = await playerManager
                                .addSongToYouTubePlaylist(ytPl.id, song);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    ok
                                        ? 'Added to "${ytPl.title}" on YouTube Music'
                                        : 'Could not add to "${ytPl.title}"',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  ).whenComplete(controller.dispose);
}
