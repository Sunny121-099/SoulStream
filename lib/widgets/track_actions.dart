import 'package:flutter/material.dart';

import '../models/song.dart';
import '../screens/catalog_screen.dart';
import '../services/download_service.dart';
import '../services/player_manager.dart';
import 'playlist_picker.dart';
import 'track_download_button.dart';
import 'dislike_action.dart';

enum _TrackAction { download, favorite, dislike, playlist, queue, mix, artist, album }

class TrackActions extends StatelessWidget {
  const TrackActions({super.key, required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    final downloads = DownloadService();
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) {
        final active = downloads.isDownloading(song);
        final saved = downloads.isDownloaded(song);
        return PopupMenuButton<_TrackAction>(
          tooltip: 'More options for ${song.title}',
          icon: active
              ? SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                      value: downloads.progress(song), strokeWidth: 2),
                )
              : const Icon(Icons.more_vert_rounded),
          itemBuilder: (context) => [
            if (downloads.canSaveTrack(song) || saved)
              PopupMenuItem(
                value: _TrackAction.download,
                enabled: !active && !saved,
                child: Text(saved
                    ? 'Saved offline'
                    : active
                        ? 'Downloading…'
                        : 'Download'),
              ),
            PopupMenuItem(
              value: _TrackAction.favorite,
              child: Text(player.isFavorite(song)
                  ? 'Remove from Favorites'
                  : 'Add to Favorites'),
            ),
            if (canDislikeRecording(song))
              PopupMenuItem(value: _TrackAction.dislike, child: Text(dislikeActionLabel(song))),
            const PopupMenuItem(
                value: _TrackAction.playlist, child: Text('Add to playlist')),
            const PopupMenuItem(
                value: _TrackAction.queue, child: Text('Add to queue')),
            if (!song.isLiveRadio && song.artist.isNotEmpty)
              const PopupMenuItem(value: _TrackAction.artist, child: Text('Open artist')),
            if (!song.isLiveRadio && song.album.isNotEmpty)
              const PopupMenuItem(value: _TrackAction.album, child: Text('Open album')),
            if (song.isYouTubeMusic)
              const PopupMenuItem(
                  value: _TrackAction.mix, child: Text('Start song mix')),
          ],
          onSelected: (action) {
            switch (action) {
              case _TrackAction.artist:
                CatalogScreen.forSong(context, song, artist: true);
              case _TrackAction.album:
                CatalogScreen.forSong(context, song, artist: false);
              case _TrackAction.download:
                downloadTrack(context, song);
              case _TrackAction.favorite:
                player.toggleFavorite(song);
              case _TrackAction.dislike:
                toggleDislikeRecording(context, song);
              case _TrackAction.playlist:
                showPlaylistPicker(context, player, song);
              case _TrackAction.queue:
                player.addToQueue(song);
              case _TrackAction.mix:
                player.playSong(song);
            }
          },
        );
      },
    );
  }
}
