import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/player_manager.dart';
import '../services/youtube_api_service.dart';
import 'explore_playlists_screen.dart';

const indiaCollections = [
  (
    title: 'Bollywood',
    query: 'Bollywood Hindi hits',
    color: Color(0xFF762B41),
    icon: Icons.movie_outlined
  ),
  (
    title: 'Punjabi',
    query: 'Punjabi hits Diljit Dosanjh',
    color: Color(0xFF544099),
    icon: Icons.bolt_outlined
  ),
  (
    title: 'Tamil',
    query: 'Tamil hits Anirudh Ravichander',
    color: Color(0xFF284C81),
    icon: Icons.graphic_eq
  ),
  (
    title: 'Telugu',
    query: 'Telugu cinema hits',
    color: Color(0xFF875125),
    icon: Icons.theaters_outlined
  ),
  (
    title: 'Malayalam',
    query: 'Malayalam film songs',
    color: Color(0xFF176357),
    icon: Icons.audiotrack_outlined
  ),
  (
    title: 'Bengali',
    query: 'Bengali film songs',
    color: Color(0xFF63376F),
    icon: Icons.album_outlined
  ),
  (
    title: 'Marathi',
    query: 'Marathi film songs',
    color: Color(0xFF7B3F35),
    icon: Icons.music_note_outlined
  ),
  (
    title: 'Indian Indie',
    query: 'Indian indie Prateek Kuhad The Local Train',
    color: Color(0xFF32576B),
    icon: Icons.headphones
  ),
];

enum _ListeningTime {
  morning('Good morning'),
  afternoon('Good afternoon'),
  evening('Good evening'),
  night('Good night');

  const _ListeningTime(this.greeting);
  final String greeting;

  static _ListeningTime now() => switch (DateTime.now().hour) {
        >= 5 && < 12 => morning,
        >= 12 && < 17 => afternoon,
        >= 17 && < 22 => evening,
        _ => night,
      };
}

class IndiaMusicScreen extends StatefulWidget {
  const IndiaMusicScreen({super.key, required this.onSearch});

  final VoidCallback onSearch;

  @override
  State<IndiaMusicScreen> createState() => _IndiaMusicScreenState();
}

class _IndiaMusicScreenState extends State<IndiaMusicScreen> {
  final _catalog = YouTubeApiService();
  final _player = PlayerManager();
  late Future<
      ({
        List<YouTubeVideoItem> trending,
        List<YouTubeVideoItem> artists,
        List<YouTubeVideoItem> personal
      })> _shelves;
  List<String> _artists = const [];
  var _time = _ListeningTime.now();
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _artists = _recommendationArtists();
    _shelves = _loadShelves();
    _player.addListener(_updateRecommendations);
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      final time = _ListeningTime.now();
      if (time == _time) return;
      setState(() {
        _time = time;
      });
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    _player.removeListener(_updateRecommendations);
    super.dispose();
  }

  List<String> _recommendationArtists() {
    if (!_player.personalizedRecommendations) return const [];
    final scores = <String, int>{};
    for (final song in _player.history.take(15).followedBy(_player.favorites)) {
      final artist = song.artist.trim();
      if (!song.isYouTubeMusic || artist.isEmpty || artist == 'YouTube Music') {
        continue;
      }
      scores.update(artist, (score) => score + 1, ifAbsent: () => 1);
    }
    final artists = scores.keys.toList()
      ..sort((a, b) {
        final score = scores[b]!.compareTo(scores[a]!);
        return score == 0 ? a.compareTo(b) : score;
      });
    return artists.take(2).toList();
  }

  void _updateRecommendations() {
    final artists = _recommendationArtists();
    if (listEquals(artists, _artists)) return;
    setState(() {
      _artists = artists;
      _shelves = _loadShelves();
    });
  }

  Future<
      ({
        List<YouTubeVideoItem> trending,
        List<YouTubeVideoItem> artists,
        List<YouTubeVideoItem> personal
      })> _loadShelves() async {
    // YouTube Charts' daily and trending playlists for India.
    final results = await Future.wait([
      _catalog.playlistTracks('VLPL4fGSI1pDJn5oibdgJt8Hy0-dr2B7kSs2'),
      _catalog.playlistTracks('VLOLAK5uy_lSTp1DIuzZBUyee3kDsXwPgP25WdfwB40'),
      for (final artist in _artists) _catalog.searchCatalog('$artist songs'),
    ]);
    final daily = results[0].items;
    final trending = daily.isEmpty ? results[1].items : daily;
    final used = trending.take(10).map((track) => track.videoId).toSet();
    final chartArtists = <String>{};
    final artists = results[1]
        .items
        .followedBy(daily.skip(10))
        .where((track) {
          final artist = track.channelTitle.toLowerCase();
          return !used.contains(track.videoId) && chartArtists.add(artist);
        })
        .take(10)
        .toList();
    final heard = _player.history.map((song) => song.youtubeVideoId).toSet();
    final personal = <YouTubeVideoItem>[];
    final recommendations =
        results.skip(2).map((shelf) => shelf.items).toList();
    final seen = <String>{
      ...heard,
      ...used,
      ...artists.map((track) => track.videoId)
    };
    for (var index = 0; index < 10; index++) {
      for (final tracks in recommendations) {
        if (index < tracks.length && seen.add(tracks[index].videoId)) {
          personal.add(tracks[index]);
        }
      }
    }
    return (trending: trending, artists: artists, personal: personal);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            setState(() => _shelves = _loadShelves());
            await _shelves;
          },
          child: FutureBuilder(
            future: _shelves,
            builder: (context, snapshot) {
              final shelves = snapshot.connectionState == ConnectionState.done
                  ? snapshot.data
                  : null;
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _time.greeting,
                          style: Theme.of(context)
                              .textTheme
                              .displaySmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Search songs or artists',
                        onPressed: widget.onSearch,
                        icon: const Icon(Icons.search_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const LinearProgressIndicator()
                  else if (shelves == null ||
                      (shelves.trending.isEmpty &&
                          shelves.artists.isEmpty &&
                          shelves.personal.isEmpty))
                    ListTile(
                      title: const Text(
                          'YouTube Music recommendations are unavailable'),
                      trailing: const Icon(Icons.refresh),
                      onTap: () => setState(() => _shelves = _loadShelves()),
                    )
                  else ...[
                    _shelf(context, 'Trending in India', shelves.trending,
                        featured: true),
                    _shelf(context, 'Popular artists on the charts',
                        shelves.artists),
                    _shelf(context, 'Made for you', shelves.personal),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _shelf(
      BuildContext context, String title, List<YouTubeVideoItem> tracks,
      {bool featured = false}) {
    if (tracks.isEmpty) return const SizedBox.shrink();
    final size = featured ? 205.0 : 140.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          SizedBox(
            height: size + 58,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tracks.length.clamp(0, 10),
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final track = tracks[index];
                return SizedBox(
                  width: size,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => PlayerManager().playSong(
                      track.toSong(),
                      queue:
                          tracks.take(10).map((item) => item.toSong()).toList(),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.network(
                            track.defaultThumbnail,
                            width: size,
                            height: size,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              width: size,
                              height: size,
                              color: const Color(0xFF242037),
                              child: const Icon(Icons.album_outlined, size: 42),
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        Text(track.channelTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white60)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class IndiaExploreScreen extends StatefulWidget {
  const IndiaExploreScreen({super.key});

  @override
  State<IndiaExploreScreen> createState() => _IndiaExploreScreenState();
}

class _IndiaExploreScreenState extends State<IndiaExploreScreen> {
  final _catalog = YouTubeApiService();

  void _open(BuildContext context, String title, String query) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) =>
          ExplorePlaylistsScreen(catalog: _catalog, title: title, query: query),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
          children: [
            Text('Explore',
                style: Theme.of(context)
                    .textTheme
                    .displaySmall
                    ?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            Text('Moods & moments',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            GridView.extent(
              maxCrossAxisExtent: 190,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.0,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final mood in const [
                  (
                    'Chill',
                    'chill Hindi acoustic',
                    Icons.nights_stay_outlined,
                    Color(0xFF31516F)
                  ),
                  (
                    'Romance',
                    'Bollywood romantic songs',
                    Icons.favorite_border,
                    Color(0xFF793954)
                  ),
                  (
                    'Party',
                    'Punjabi Bollywood dance hits',
                    Icons.celebration_outlined,
                    Color(0xFF634192)
                  ),
                  (
                    'Workout',
                    'high energy Hindi workout songs',
                    Icons.fitness_center,
                    Color(0xFF93602B)
                  ),
                  (
                    'Focus',
                    'Indian instrumental focus music',
                    Icons.center_focus_strong,
                    Color(0xFF235D55)
                  ),
                  (
                    'Commute',
                    'Hindi feel good road trip songs',
                    Icons.directions_car_outlined,
                    Color(0xFF394880)
                  ),
                  (
                    'Feel good',
                    'feel good Hindi pop songs',
                    Icons.wb_sunny_outlined,
                    Color(0xFF93452B)
                  ),
                  (
                    'Sleep',
                    'soft Indian instrumental sleeping music',
                    Icons.bedtime_outlined,
                    Color(0xFF464068)
                  ),
                ])
                  Material(
                    color: mood.$4,
                    borderRadius: BorderRadius.circular(16),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _open(context, mood.$1, mood.$2),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          Expanded(
                              child: Text(mood.$1,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700))),
                          Icon(mood.$3, color: Colors.white70),
                        ]),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            Text('Languages & genres',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220,
                mainAxisExtent: 108,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
              ),
              itemCount: indiaCollections.length,
              itemBuilder: (context, index) {
                final collection = indiaCollections[index];
                return Material(
                  color: collection.color,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () =>
                        _open(context, collection.title, collection.query),
                    child: Stack(
                      children: [
                        Positioned(
                            right: 4,
                            bottom: 2,
                            child: Icon(collection.icon,
                                color: Colors.white24, size: 55)),
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Text(collection.title,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
