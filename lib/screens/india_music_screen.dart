import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/player_manager.dart';
import '../services/youtube_api_service.dart';
import '../widgets/soulstream_logo.dart';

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

class IndiaMusicScreen extends StatefulWidget {
  const IndiaMusicScreen({super.key, required this.onSettings});

  final VoidCallback onSettings;

  @override
  State<IndiaMusicScreen> createState() => _IndiaMusicScreenState();
}

class _IndiaMusicScreenState extends State<IndiaMusicScreen> {
  final _catalog = YouTubeApiService();
  final _player = PlayerManager();
  late Future<List<YouTubeSearchResult>> _shelves;
  List<String> _artists = const [];

  @override
  void initState() {
    super.initState();
    _artists = _recommendationArtists();
    _shelves = _loadShelves();
    _player.addListener(_updateRecommendations);
  }

  @override
  void dispose() {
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

  Future<List<YouTubeSearchResult>> _loadShelves() => Future.wait([
        if (_artists.isNotEmpty)
          for (final artist in _artists)
            _catalog.searchCatalog('$artist songs'),
        _catalog.searchCatalog('Arijit Singh Shreya Ghoshal best songs'),
        _catalog.searchCatalog('Diljit Dosanjh Anirudh Sid Sriram hits'),
      ]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const Center(child: SoulStreamLogo(size: 32)),
        title: const Text('SoulStream'),
        actions: [
          IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: widget.onSettings),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          setState(() => _shelves = _loadShelves());
          await _shelves;
        },
        child: FutureBuilder<List<YouTubeSearchResult>>(
          future: _shelves,
          builder: (context, snapshot) {
            final shelves = snapshot.connectionState == ConnectionState.done
                ? snapshot.data
                : null;
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
              children: [
                Text('Made for you',
                    style: Theme.of(context)
                        .textTheme
                        .displaySmall
                        ?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 20),
                if (snapshot.connectionState == ConnectionState.waiting)
                  const LinearProgressIndicator()
                else if (shelves == null ||
                    shelves.every((shelf) => shelf.items.isEmpty))
                  ListTile(
                    title: const Text(
                        'YouTube Music recommendations are unavailable'),
                    trailing: const Icon(Icons.refresh),
                    onTap: () => setState(() => _shelves = _loadShelves()),
                  )
                else ...[
                  if (_artists.isNotEmpty)
                    _shelf(
                        context,
                        'Based on your listening',
                        shelves
                            .take(_artists.length)
                            .expand((shelf) => shelf.items)
                            .toList(),
                        featured: true),
                  _shelf(context, 'Recommended songs',
                      shelves[_artists.length].items,
                      featured: _artists.isEmpty),
                  _shelf(context, 'More to discover', shelves.last.items),
                ],
              ],
            );
          },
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

class IndiaExploreScreen extends StatelessWidget {
  const IndiaExploreScreen({super.key, required this.onExplore});

  final ValueChanged<String> onExplore;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const Center(child: SoulStreamLogo(size: 32)),
        title: const Text('SoulStream'),
      ),
      body: ListView(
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
                    onTap: () => onExplore(mood.$2),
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
                  onTap: () => onExplore(collection.query),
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
    );
  }
}
