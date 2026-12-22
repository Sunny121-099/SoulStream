import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/download_service.dart';

Future<void> downloadTrack(BuildContext context, Song song) async {
  final downloads = DownloadService();
  if (!downloads.canSaveTrack(song) ||
      downloads.isDownloading(song) ||
      downloads.isDownloaded(song)) {
    return;
  }
  final saved = await downloads.downloadSong(song);
  if (!context.mounted || downloads.isDownloading(song)) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(saved
        ? 'Saved to Downloads'
        : 'This track missed the download. Tap again to retry.'),
  ));
}

class TrackDownloadButton extends StatelessWidget {
  const TrackDownloadButton({super.key, required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    final downloads = DownloadService();
    if (!downloads.canSaveTrack(song) && !downloads.isDownloaded(song)) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) {
        final active = downloads.isDownloading(song);
        final saved = downloads.isDownloaded(song);
        final label =
            saved ? 'Downloaded' : (active ? downloads.downloadStatus(song) : 'Download');
        final color =
            saved ? Colors.greenAccent : Colors.white.withValues(alpha: 0.85);
        return Tooltip(
          message: label,
          child: InkWell(
            onTap: active || saved ? null : () => downloadTrack(context, song),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  active
                      ? SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            value: downloads.progress(song),
                            strokeWidth: 2,
                          ),
                        )
                      : Icon(
                          saved ? Icons.download_done : Icons.download_outlined,
                          color: color,
                          size: 20,
                        ),
                  const SizedBox(height: 2),
                  DefaultTextStyle(
                    style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: FontWeight.w500),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        const ExcludeSemantics(
                            child: Opacity(
                                opacity: 0, child: Text('Downloading'))),
                        Text(active ? label.replaceFirst('Downloading ', '') : label,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
