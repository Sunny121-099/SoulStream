import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/player_manager.dart';
import '../services/disliked_tracks.dart';
import 'song_tile.dart';

class MusicShelves extends StatelessWidget {
  const MusicShelves({super.key, required this.tracks, this.showFeatured = true,
    this.showRecents = true, this.hideVideos = false});
  final List<Song> tracks;
  final bool showFeatured;
  final bool showRecents;
  final bool hideVideos;

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    final scale = MediaQuery.textScalerOf(context);
    const heading = TextStyle(fontSize: 18, fontWeight: FontWeight.w700);
    return LayoutBuilder(builder: (context, box) {
      final side = math.min(260.0, box.maxWidth * .68);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (showFeatured && tracks.isNotEmpty) SizedBox(height: side, child: ListView.separated(
          scrollDirection: Axis.horizontal, itemCount: math.min(tracks.length, 7),
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (_, i) {
            final song = tracks[i];
            final station = i == 1 && song.isYouTubeMusic;
            return GestureDetector(
              onTap: () => player.playSong(song,
                  queueTitle: station ? null : 'Featured'),
              onLongPress: () => SongTile.showMenu(context, song: song, playerManager: player),
              child: ClipRRect(borderRadius: BorderRadius.circular(17),
                child: SizedBox.square(dimension: side, child: Stack(fit: StackFit.expand, children: [
                  ArtworkThumb(song: song, size: side, borderRadius: 0, iconSize: 64),
                  DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter,
                    colors: station ? const [Color(0x44ff8333), Color(0xd6a51258)]
                      : const [Colors.transparent, Color(0xeb08060b)],
                    stops: const [.26, 1]))),
                  Positioned(left: 15, right: 15, bottom: 15, child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(station ? 'Made for You' : song.artist, maxLines: 1,
                        overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70)),
                      Text(station ? '${song.artist} Radio' : song.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: heading),
                  ])),
                ]))),
            );
          },
        )),
        if (showRecents) ListenableBuilder(
          listenable: Listenable.merge([player, DislikedTracks.instance]),
          builder: (context, _) {
          final history = DislikedTracks.instance.visibleRecents(player.history)
              .where((song) => !hideVideos ||
              !PlayerManager.isLikelyMusicVideo(song)).take(24).toList();
          if (history.isEmpty) return const SizedBox.shrink();
          final row = math.max(62.0, scale.scale(31) * 1.35 + 14);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 26),
            const Text('Recents', style: heading),
            const SizedBox(height: 10),
            SizedBox(height: row * math.min(4, history.length),
              child: PageView.builder(
                padEnds: false,
                itemCount: (history.length / 4).ceil(),
                itemBuilder: (_, page) => Column(children: [
                  for (final song in history.skip(page * 4).take(4))
                    SizedBox(height: row, child: InkWell(
                      onTap: () => player.playSong(song, queueTitle: 'Recents'),
                      child: Row(children: [
                        Stack(alignment: Alignment.center, children: [
                          ArtworkThumb(song: song, size: 50),
                          if (player.currentSong?.id == song.id)
                            CircleAvatar(radius: 15, backgroundColor: Colors.black54,
                              child: Icon(player.isPlaying ? Icons.graphic_eq : Icons.pause, size: 18)),
                        ]),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                            Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white54)),
                          ])),
                        Builder(builder: (anchor) => IconButton(tooltip: 'Options for ${song.title}', icon: const Icon(Icons.more_vert),
                          onPressed: () => SongTile.showMenu(context, song: song, playerManager: player, anchor: anchor))),
                      ]),
                    )),
                ]),
              )),
          ]);
        }),
        if (showFeatured || showRecents) const SizedBox(height: 18),
      ]);
    });
  }
}
