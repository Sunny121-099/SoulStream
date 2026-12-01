import 'package:flutter/material.dart';

import '../services/download_service.dart';
import '../services/player_manager.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = DownloadService();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloads'),
      ),
      body: ListenableBuilder(
        listenable: service,
        builder: (context, _) {
          final songs = service.downloads;
          if (songs.isEmpty && service.active.isEmpty) {
            return Center(
              child: Text(service.supported
                  ? 'Download eligible tracks from the player or search.'
                  : 'Offline downloads are available on Android'),
            );
          }
          return ListView(
            children: [
              for (final song in service.active)
                ListTile(
                  leading: const Icon(Icons.downloading),
                  title: Text(song.title),
                  subtitle: LinearProgressIndicator(
                    value: service.progress(song),
                    semanticsLabel: 'Download progress',
                  ),
                ),
              for (final song in songs)
                ListTile(
                  leading: const Icon(Icons.play_circle_outline),
                  title: Text(song.title),
                  subtitle: song.artist.isEmpty ? null : Text(song.artist),
                  onTap: () {
                    Navigator.of(context).pop();
                    PlayerManager().playSong(song, queue: songs);
                  },
                  trailing: IconButton(
                    tooltip: 'Remove download',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      final remove = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Remove offline audio?'),
                          content: Text(song.title),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Cancel')),
                            TextButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: const Text('Remove')),
                          ],
                        ),
                      );
                      if (remove == true) await service.removeDownload(song);
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
