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
          final frame = artwork.frameForSong(song);
          if (frame == null) return placeholder;
          // RenderImage holds its own image clone. The service owns only the
          // active validated frame and releases it when the recording changes.
          return RawImage(
            key: ObjectKey(song),
            image: frame.image,
            scale: frame.scale,
            fit: BoxFit.cover,
          );
        },
      );
}
