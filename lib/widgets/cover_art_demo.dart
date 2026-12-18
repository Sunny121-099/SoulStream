import 'package:flutter/material.dart';

import '../services/music_service.dart';
import 'animated_cover_art.dart';
import 'soulstream_logo.dart';

/// Test-build preview using real bundled song metadata. Never touches the queue.
class CoverArtDemo extends StatefulWidget {
  const CoverArtDemo({super.key});

  @override
  State<CoverArtDemo> createState() => _CoverArtDemoState();
}

class _CoverArtDemoState extends State<CoverArtDemo> {
  final _songs = MusicService().getOfflineSongs();
  bool _fallback = false;

  @override
  Widget build(BuildContext context) {
    final song = _songs.firstWhere((s) => s.id ==
        (_fallback ? 'offline_lofi_mist' : 'offline_sunny_horizon'));
    return AlertDialog(
      title: Text(song.title),
      scrollable: true,
      content: SizedBox.square(
        dimension: 220,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AnimatedCoverArt(
            song: song,
            visible: true,
            still: const Center(child: SoulStreamLogo(size: 120)),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _fallback = !_fallback),
          child: Text(_fallback ? 'Sunny Horizon' : 'Lo-Fi Mist'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
