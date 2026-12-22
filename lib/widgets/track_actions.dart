import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/download_service.dart';
import '../services/player_manager.dart';
import 'song_tile.dart';

/// One shared contextual action card for Search, Library and discovery rows.
class TrackActions extends StatelessWidget {
  const TrackActions({super.key, required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    final downloads = DownloadService();
    return ListenableBuilder(listenable: downloads, builder: (context, _) =>
      Builder(builder: (anchor) => IconButton(
        tooltip: 'More options for ${song.title}',
        icon: downloads.isDownloading(song)
            ? SizedBox.square(dimension: 18,
                child: CircularProgressIndicator(value: downloads.progress(song), strokeWidth: 2))
            : const Icon(Icons.more_vert_rounded),
        onPressed: () => SongTile.showMenu(context, anchor: anchor,
          song: song, playerManager: PlayerManager()),
      )),
    );
  }
}
