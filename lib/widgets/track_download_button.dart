import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/download_service.dart';
import '../services/audio_sources.dart';
import 'glass_overlays.dart';

Future<void> downloadTrack(BuildContext context, Song song) async {
  final downloads = DownloadService();
  if (!downloads.canSaveTrack(song) ||
      downloads.isDownloading(song) ||
      downloads.isDownloaded(song)) {
    return;
  }
  var cancelled = false;
  final saved = await downloads.downloadSong(song, confirmLowerQuality: (offer) async {
    if (!context.mounted) {
      cancelled = true;
      return false;
    }
    final confirmed = await showDownloadFallbackDialog(context, offer);
    cancelled = !confirmed;
    return confirmed;
  });
  if (!context.mounted || downloads.isDownloading(song) || cancelled) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(saved
        ? 'Saved to Downloads'
        : AudioSources.instance.downloadQuality == AudioQuality.lossless
            ? 'Lossless download unavailable. No lower quality was saved.'
            : 'This track missed the download. Tap again to retry.'),
  ));
}

/// Prompt for one particular available lower-quality file. No preference is
/// mutated here, and dismissing the dialog is the same as cancelling.
Future<bool> showDownloadFallbackDialog(
    BuildContext context, DownloadFallbackOffer offer) async {
  return await showDialog<bool>(
    context: context,
    builder: (dialog) => SoulGlassAlertDialog(
      title: const Text('Not available in lossless'),
      content: Text('${offer.staged ? 'Available file' : 'Available lower quality'}: '
          '${offer.description}. Your preferred download quality stays Lossless.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(dialog, true),
          child: Text('${offer.staged ? 'Save' : 'Download'} ${offer.quality}')),
      ],
    ),
  ) == true;
}

/// Transfer completion is not offline availability until saving succeeds.
String downloadMenuStatus(DownloadService downloads, Song song) {
  if (downloads.progress(song) == 1.0) return 'Saving…';
  return downloads.downloadStatus(song);
}

class DownloadMenuProgress extends StatelessWidget {
  const DownloadMenuProgress({super.key, required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 22,
    child: CircularProgressIndicator(
      value: DownloadService().progress(song),
      strokeWidth: 2,
    ),
  );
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
        final saved = downloads.isDownloaded(song) && !active;
        final label =
            saved ? 'Downloaded · 100%' : (active ? downloads.downloadStatus(song) : 'Download');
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
                        Text(saved ? '100%' : active ? label.replaceFirst('Downloading ', '') : label,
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
