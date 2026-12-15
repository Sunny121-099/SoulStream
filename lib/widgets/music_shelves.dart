import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/home_recommendations.dart';
import '../services/player_manager.dart';
import 'song_tile.dart';

class MusicShelves extends StatelessWidget {
  const MusicShelves({super.key, required this.tracks, required this.onMood});
  final List<Song> tracks;
  final ValueChanged<HomeMood> onMood;

  static const moods = [
    (HomeMood.energize, 'Energy', Icons.bolt_outlined, 0xff20c74c),
    (HomeMood.chill, 'Relax', Icons.spa_outlined, 0xff36b6ee),
    (HomeMood.focus, 'Focus', Icons.blur_circular, 0xff425cda),
    (HomeMood.romance, 'Romance', Icons.favorite_border, 0xffeb557f),
    (HomeMood.feelGood, 'Feel good', Icons.wb_sunny_outlined, 0xfff79425),
    (HomeMood.party, 'Party', Icons.celebration_outlined, 0xffbd52ed),
    (HomeMood.commute, 'Commute', Icons.directions_car_outlined, 0xff20b6ac),
    (HomeMood.workout, 'Workout', Icons.fitness_center, 0xffed5031),
    (HomeMood.sleep, 'Sleep', Icons.nightlight_outlined, 0xff6553bf),
  ];

  Widget tile(int i, VoidCallback tap) {
    final (_, name, icon, color) = moods[i];
    return Semantics(button: true, child: GestureDetector(
      onTap: tap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AspectRatio(aspectRatio: 1, child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color(color), Color.lerp(Color(color), Colors.black, .50)!])),
          child: Stack(children: [
            Center(child: FractionallySizedBox(widthFactor: .68, heightFactor: .68,
              child: FittedBox(child: Icon(icon, color: Colors.white60)))),
            const Positioned(top: 9, right: 10, child: Icon(Icons.waves, size: 18)),
          ]),
        )),
        const SizedBox(height: 6),
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    ));
  }

  void showAll(BuildContext context) async {
    final selection = await showModalBottomSheet<HomeMood>(
      context: context, useRootNavigator: true, showDragHandle: true,
      builder: (sheet) => GridView.builder(
        padding: const EdgeInsets.all(16), itemCount: moods.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2, crossAxisSpacing: 14, mainAxisSpacing: 12, childAspectRatio: .72),
        itemBuilder: (_, i) => tile(i, () => Navigator.pop(sheet, moods[i].$1)),
      ),
    );
    if (context.mounted && selection != null) onMood(selection);
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    final scale = MediaQuery.textScalerOf(context);
    const heading = TextStyle(fontSize: 18, fontWeight: FontWeight.w700);
    return LayoutBuilder(builder: (context, box) {
      final side = math.min(260.0, box.maxWidth * .68);
      final small = math.min(175.0, box.maxWidth * .46);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (tracks.isNotEmpty) SizedBox(height: side, child: ListView.separated(
          scrollDirection: Axis.horizontal, itemCount: math.min(tracks.length, 7),
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (_, i) {
            final song = tracks[i];
            final station = i == 1 && song.isYouTubeMusic;
            return GestureDetector(
              onTap: () => station ? player.playSong(song) :
                  player.playSong(song, queue: tracks, queueTitle: 'Featured'),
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
        ListenableBuilder(listenable: player, builder: (context, _) {
          final history = player.history.take(24).toList();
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
                      onTap: () => player.playSong(song, queue: history, queueTitle: 'Recents'),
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
                        IconButton(tooltip: 'Options for ${song.title}', icon: const Icon(Icons.more_vert),
                          onPressed: () => SongTile.showMenu(context, song: song, playerManager: player)),
                      ]),
                    )),
                ]),
              )),
          ]);
        }),
        const SizedBox(height: 18),
        Row(children: [
          const Expanded(child: Text('Find Your Mood', style: heading)),
          TextButton(onPressed: () => showAll(context), child: const Text('Show all')),
        ]),
        SizedBox(height: small + scale.scale(16) * 1.6 + 10, child: ListView.separated(
          scrollDirection: Axis.horizontal, itemCount: moods.length,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (_, i) => SizedBox(width: small,
            child: tile(i, () => onMood(moods[i].$1))),
        )),
        const SizedBox(height: 18),
      ]);
    });
  }
}
