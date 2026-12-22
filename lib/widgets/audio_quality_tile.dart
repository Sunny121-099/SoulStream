import 'package:flutter/material.dart';

import '../services/audio_sources.dart';

class AudioQualityTile extends StatelessWidget {
  const AudioQualityTile({super.key, this.forDownloads = false});

  final bool forDownloads;

  @override
  Widget build(BuildContext context) {
    final sources = AudioSources.instance;
    return ListenableBuilder(
      listenable: sources,
      builder: (context, _) {
        final value =
            forDownloads ? sources.downloadQuality : sources.streamQuality;
        final title = forDownloads ? 'Download quality' : 'Streaming quality';
        final description = switch ((forDownloads, value)) {
          (false, AudioQuality.high) => 'Prefer streams above 120 kbps',
          (false, AudioQuality.low) => 'Prefer streams below 120 kbps',
          (false, AudioQuality.lossless) => 'YouTube first, then lossless fallback',
          (true, AudioQuality.high) => 'Prefer high-quality audio',
          (true, AudioQuality.lossless) =>
            'Verified lossless format only; ask before saving lower quality',
          (true, AudioQuality.low) => 'Save smaller audio files',
        };
        return ListTile(
          leading: Icon(
            forDownloads
                ? Icons.download_outlined
                : Icons.high_quality_outlined,
            color: Colors.white,
          ),
          title:
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle:
              Text(description, style: const TextStyle(color: Colors.white54)),
          trailing: DropdownButton<AudioQuality>(
            value: value,
            underline: const SizedBox.shrink(),
            onChanged: (quality) async {
              if (quality != null) {
                try {
                  await sources.setQuality(quality, forDownloads: forDownloads);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Could not save audio quality. Please try again.')));
                  }
                }
              }
            },
            items: [
              for (final quality in [
                AudioQuality.low,
                AudioQuality.high,
                AudioQuality.lossless
              ])
                DropdownMenuItem(value: quality, child: Text(quality.label)),
            ],
          ),
        );
      },
    );
  }
}
