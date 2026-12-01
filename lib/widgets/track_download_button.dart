import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/song.dart';
import '../services/download_service.dart';

class TrackDownloadButton extends StatelessWidget {
  const TrackDownloadButton({super.key, required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    final downloads = DownloadService();
    if (!song.isYouTubeMusic &&
        !downloads.canDownload(song) &&
        !downloads.isDownloaded(song)) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) {
        final active = downloads.isDownloading(song);
        final saved = downloads.isDownloaded(song);
        return IconButton(
          tooltip: saved ? 'Saved offline' : 'Download',
          icon: active
              ? SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                      value: downloads.progress(song), strokeWidth: 2),
                )
              : Icon(saved ? Icons.download_done : Icons.download_outlined,
                  size: 21),
          onPressed: active || saved
              ? null
              : () async {
                  if (song.isYouTubeMusic) {
                    final open = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Download in YouTube Music'),
                        content: const Text(
                            'Open this song in YouTube Music and use its Download button if it’s available for your account.'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Cancel')),
                          FilledButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('Open YouTube Music')),
                        ],
                      ),
                    );
                    if (open != true || !context.mounted) return;
                    if (!await launchUrl(Uri.parse(song.audioUrl),
                            mode: LaunchMode.externalApplication) &&
                        context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('Could not open YouTube Music.')));
                    }
                  } else if (!await downloads.downloadSong(song) &&
                      context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Audio download failed.')));
                  }
                },
        );
      },
    );
  }
}
