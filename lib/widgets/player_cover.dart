import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/playback_artwork.dart';

class PlayerCover extends StatelessWidget {
  const PlayerCover(
      {super.key,
      required this.artwork,
      required this.song,
      required this.placeholder});
  final PlaybackArtwork artwork;
  final Song song;
  final Widget placeholder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: artwork,
        builder: (context, _) {
          final provider = artwork.forSong(song);
          if (provider == null) return placeholder;
          return Image(
            key: ObjectKey(song),
            image: provider,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            // The resolver publishes only successfully decoded frames.
            errorBuilder: (_, __, ___) => placeholder,
          );
        },
      );
}
