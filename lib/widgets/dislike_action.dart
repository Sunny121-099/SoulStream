import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/disliked_tracks.dart';
import '../services/player_manager.dart';

bool canDislikeRecording(Song song) => DislikedTracks.recordingKey(song) != null;

String dislikeActionLabel(Song song) => DislikedTracks.instance.hides(song)
    ? 'Recommend this song again'
    : 'Don’t recommend this song';

IconData dislikeActionIcon(Song song) => DislikedTracks.instance.hides(song)
    ? Icons.thumb_down_alt_rounded
    : Icons.thumb_down_alt_outlined;

Future<void> toggleDislikeRecording(BuildContext context, Song song) async {
  final hidden = await PlayerManager().toggleRecommendationDislike(song);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
    hidden == null ? 'Could not save choice. Try again.'
        : hidden ? 'Hidden from recommendations on this device'
        : 'Song can be recommended again',
  )));
}
