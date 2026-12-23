import 'package:flutter/material.dart';
import '../widgets/glass_overlays.dart';

import '../services/download_service.dart';
import '../services/player_manager.dart';
import '../widgets/song_tile.dart';
import 'audio_converter_screen.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = DownloadService();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloads'),
        actions: [
          IconButton(
            tooltip: 'Audio Converter',
            icon: const Icon(Icons.swap_horiz_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AudioConverterScreen(),
              ),
            ),
          ),
        ],        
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
              if (songs.length > 1)
                ListTile(
                  leading: const Icon(Icons.play_arrow_rounded),
                  title: const Text('Play all downloads'),
                  onTap: () {
                    Navigator.of(context).pop();
                    PlayerManager().playSong(songs.first,
                        queue: songs, queueTitle: 'Downloads');
                  },
                ),
              for (final song in service.active)
                ListTile(
                  leading: const Icon(Icons.downloading),
                  title: Text(song.title),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text([service.downloadStatus(song),
                        if (service.downloadRateLabel(song) case final rate?) rate,
                      ].join(' · ')),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: service.progress(song),
                        semanticsLabel: 'Download progress',
                      ),
                    ],
                  ),
                ),
              for (final song in songs)
                ListTile(
                  leading: ArtworkThumb(song: song),
                  title: Text(song.title),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (song.artist.isNotEmpty) Text(song.artist),
                      Text(song.localAudioQualityLabel.isEmpty
                          ? 'Audio quality not verified'
                          : song.localAudioQualityLabel),
                      if (song.localAudioQualityWarning.isNotEmpty)
                        Text(song.localAudioQualityWarning,
                          style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    PlayerManager()
                        .playSong(song, queue: songs, queueTitle: 'Downloads');
                  },
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (song.audioUrl.startsWith('content://'))
                      IconButton(
                        tooltip: 'Share download',
                        icon: const Icon(Icons.share_outlined),
                        onPressed: () async {
                          final shared = await service.shareDownload(song);
                          if (!shared && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content:
                                      Text('Could not open Android sharing.')),
                            );
                          }
                        },
                      ),
                    IconButton(
                      tooltip: 'Remove download',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        final remove = await showDialog<bool>(
                          context: context,
                          builder: (context) => SoulGlassAlertDialog(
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
                  ]),
                ),
            ],
          );
        },
      ),
    );
  }
}
