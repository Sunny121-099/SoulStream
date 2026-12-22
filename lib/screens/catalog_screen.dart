import 'package:flutter/material.dart';
import '../widgets/glass_overlays.dart';

import '../models/song.dart';
import '../models/playback_origin.dart';
import '../services/app_preferences.dart';
import '../services/download_service.dart';
import '../widgets/page_cover_art.dart';
import '../services/player_manager.dart';
import '../services/youtube_api_service.dart';
import '../widgets/song_tile.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key, required this.entry, this.seed, this.initialPage});
  final CatalogPage? initialPage;
  final CatalogEntry entry;
  final Song? seed;

  static Future<void> open(BuildContext context, CatalogEntry entry, {Song? seed}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'soulstream/catalog'),
      builder: (_) => CatalogScreen(entry: entry, seed: seed),
    ));
  }

  static Future<void> forSong(BuildContext context, Song song, {required bool artist}) async {
    final names = song.artist.split(RegExp(r', | & | feat\.? ', caseSensitive: false))
        .map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().toList();
    String name = names.firstOrNull ?? song.artist;
    if (artist && names.length > 1) {
      final choice = await showSoulGlassSheet<String>(
        context: context, useRootNavigator: true, showDragHandle: true,
        builder: (sheet) => SafeArea(child: ListView(shrinkWrap: true, children: [
          for (final candidate in names)
            ListTile(leading: const Icon(Icons.person_outline), title: Text(candidate),
              onTap: () => Navigator.of(sheet).pop(candidate)),
        ])),
      );
      if (choice == null || !context.mounted) return;
      name = choice;
    }
    await open(context, CatalogEntry(
      kind: artist ? CatalogKind.artist : CatalogKind.album,
      name: artist ? name : song.album,
      artist: name,
      id: artist ? (names.firstOrNull == name ? song.artistId : '') : song.albumId,
      artwork: song.imageUrl,
    ), seed: song);
  }

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final player = PlayerManager();
  final api = YouTubeApiService();
  late Future<CatalogPage> page = widget.initialPage == null ? _load() : Future.value(widget.initialPage!);

  String normal(String s) => s.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');

  Future<CatalogPage> _load() async {
    var entry = widget.entry;
    final artist = entry.kind == CatalogKind.artist;
    final seed = widget.seed;
    final local = seed != null && (seed.isLocalDevice || seed.isAsset);
    if (!local) {
      try {
        if (entry.id.isEmpty) {
          final query = artist ? entry.name : '${entry.name} ${entry.artist}';
          final matches = await api.searchEntries(query, entry.kind);
          final exact = matches.where((e) => normal(e.name) == normal(entry.name) &&
              (artist || entry.artist.isEmpty || e.artist.isEmpty ||
              normal(e.artist).contains(normal(entry.artist))));
          if (artist && seed != null) {
            // Without a canonical artist ID we cannot resolve two artists
            // with the same name. Keep the in-app page seeded with this song.
            final byId = {for (final match in exact)
              if (match.id.isNotEmpty) match.id: match};
            entry = byId.length == 1 ? byId.values.single : entry;
          } else {
            entry = exact.firstOrNull ?? entry;
          }
        }
        if (entry.id.isNotEmpty) {
          final result = await api.loadPage(entry);
          if (result.tracks.isNotEmpty || result.albums.isNotEmpty) return result;
        }
      } catch (_) {
        // Keep known songs playable offline.
      }
    }
    final songs = <String, Song>{};
    for (final song in [if (seed != null) seed, ...player.queue, ...player.history,
        ...player.favorites, ...DownloadService().downloads]) {
      final names = song.artist.split(RegExp(r', | & | feat\.? ', caseSensitive: false)).map(normal);
      final matches = artist ? names.contains(normal(entry.name))
          : normal(song.album) == normal(entry.name) &&
            (entry.artist.isEmpty || names.contains(normal(entry.artist)));
      if (matches || song == seed) songs.putIfAbsent(song.id, () => song);
    }
    return (entry: entry, tracks: songs.values.toList(), albums: <CatalogEntry>[]);
  }

  void _retry() => setState(() => page = _load());

  @override
  Widget build(BuildContext context) {
    final artist = widget.entry.kind == CatalogKind.artist;
    return Scaffold(
      backgroundColor: const Color(0xff0c0c10),
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(artist ? 'Artist' : 'Album'),
        actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _retry)]),
      body: SafeArea(child: FutureBuilder<CatalogPage>(
        future: page, builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: TextButton(onPressed: _retry, child: const Text('Retry')));
          }
          final data = snapshot.data;
          if (data == null) return const Center(child: CircularProgressIndicator());
          final entry = data.entry;
          final tracks = data.tracks;
          void play(Song song, {bool wholeCollection = false}) {
            player.playSong(song, queue: wholeCollection ? tracks : null,
              queueTitle: entry.name,
              origin: PlaybackOrigin(artist ? OriginType.artist : OriginType.album,
                  entry.id, name: entry.name));
            Navigator.of(context).popUntil((route) => route.settings.name != 'soulstream/catalog');
          }
          final prefs = AppPreferences.instance;
          return ListenableBuilder(
            listenable: Listenable.merge([player, prefs]),
            builder: (context, _) {
              final wideCover = !artist && prefs.fullScreenPageArtwork;
              return ListView(
                padding: EdgeInsets.only(top: wideCover ? 0 : 12, bottom: 40),
                children: [
                  if (wideCover)
                    PageCoverArt(url: entry.artwork, seed: entry.name)
                  else
                    Center(child: CatalogArtwork(entry, size: 168)),
                  ...<Widget>[
                    const SizedBox(height: 16),
                    Text(entry.name, textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800)),
                    if (entry.subtitle.isNotEmpty || (!artist && entry.artist.isNotEmpty))
                      Padding(padding: const EdgeInsets.only(top: 6),
                        child: Text(entry.subtitle.isEmpty ? entry.artist : entry.subtitle,
                          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60))),
                    if (tracks.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Center(child: FilledButton.icon(onPressed: () => play(tracks.first, wholeCollection: true),
                        icon: const Icon(Icons.play_arrow_rounded), label: const Text('Play all'))),
                    ],
                    if (data.albums.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      const Text('Albums', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 10),
                      SizedBox(height: 158, child: ListView.separated(
                        scrollDirection: Axis.horizontal, itemCount: data.albums.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 14),
                        itemBuilder: (context, i) {
                          final album = data.albums[i];
                          return InkWell(onTap: () => CatalogScreen.open(context, album),
                            child: SizedBox(width: 116, child: Column(children: [
                              CatalogArtwork(album, size: 116),
                              const SizedBox(height: 6),
                              Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            ])));
                        })),
                    ],
                    const SizedBox(height: 16),
                    if (tracks.isEmpty) Center(child: TextButton(onPressed: _retry,
                      child: const Text('No tracks loaded · Retry'))),
                    for (final song in tracks)
                      SongTile(song: song, playerManager: player,
                        ownInkSurface: artist, onPlay: () => play(song)),
                  ].map((child) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: child,
                  )),
                ],
              );
            },
          );
        },
      )),
    );
  }
}

class CatalogArtwork extends StatelessWidget {
  const CatalogArtwork(this.entry, {super.key, this.size = 54});
  final CatalogEntry entry;
  final double size;

  @override
  Widget build(BuildContext context) {
    final artist = entry.kind == CatalogKind.artist;
    final fallback = ColoredBox(color: const Color(0xff272630),
      child: Icon(artist ? Icons.person : Icons.album, size: size * .5, color: Colors.white60));
    return SizedBox.square(dimension: size, child: ClipRRect(
      borderRadius: BorderRadius.circular(artist ? size / 2 : size * .1),
      child: entry.artwork.isEmpty ? fallback : Image.network(entry.artwork,
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback),
    ));
  }
}

class CatalogTile extends StatelessWidget {
  const CatalogTile(this.entry, {super.key});
  final CatalogEntry entry;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: CatalogArtwork(entry),
    title: Text(entry.name, style: const TextStyle(fontWeight: FontWeight.bold),
        maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(entry.subtitle.isNotEmpty ? entry.subtitle :
        entry.kind == CatalogKind.artist ? 'Artist' : 'Album',
        maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: const Icon(Icons.chevron_right, color: Colors.white60),
    onTap: () => CatalogScreen.open(context, entry),
  );
}
