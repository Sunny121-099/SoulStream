import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/player_manager.dart';
import '../services/youtube_api_service.dart';
import '../services/youtube_music_auth.dart';
import 'explore_playlists_screen.dart';
import 'youtube_music_signin_screen.dart';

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
  final _auth = YouTubeMusicAuth();
  late Future<
      ({
        List<YouTubeHomeShelf> ytmHome,
        List<YouTubeVideoItem> trendingForYou,
        List<YouTubeVideoItem> forgottenFavorites,
        List<YouTubePlaylist> songMixes,
        List<YouTubeVideoItem> quickPicks,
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
    _auth.addListener(_onAuthChanged);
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
    _auth.removeListener(_onAuthChanged);
    _player.removeListener(_updateRecommendations);
    super.dispose();
  }

  void _onAuthChanged() {
    if (!mounted) return;
    setState(() {
      _shelves = _loadShelves();
    });
  }

  Future<void> _openSignIn() async {
    final signedIn = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const YouTubeMusicSignInScreen()),
    );
    if (signedIn == true && mounted) {
      setState(() {
        _shelves = _loadShelves();
      });
    }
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
        List<YouTubeHomeShelf> ytmHome,
        List<YouTubeVideoItem> trendingForYou,
        List<YouTubeVideoItem> forgottenFavorites,
        List<YouTubePlaylist> songMixes,
        List<YouTubeVideoItem> quickPicks,
        List<YouTubeVideoItem> personal
      })> _loadShelves() async {
    // YouTube Music signed-in home feed + YouTube Music mixes, trending & forgotten favorites.
    final ytmHomeFuture = _auth.isSignedIn
        ? _catalog.fetchSignedInHomeShelves()
        : Future.value(const <YouTubeHomeShelf>[]);
    final mixesFuture = _catalog.explorePlaylists(
      'Song mixes',
      'YouTube Music song mix',
    );
    final forgottenQuery = _artists.isNotEmpty
        ? '${_artists.last} classic hits'
        : 'evergreen Bollywood Hindi hits';
    final results = await Future.wait([
      _catalog.playlistTracks('VLPL4fGSI1pDJn5oibdgJt8Hy0-dr2B7kSs2'),
      _catalog.searchCatalog(forgottenQuery),
      _catalog.searchCatalog('YouTube Music quick picks India'),
      for (final artist in _artists) _catalog.searchCatalog('$artist songs'),
    ]);
    final ytmHome = await ytmHomeFuture;
    final songMixes = await mixesFuture;
    final trendingForYou = results[0].items;
    final used =
        trendingForYou.take(10).map((track) => track.videoId).toSet();

    // Forgotten favorites: older history tracks + classic YouTube Music search fallback.
    final olderHistory = _player.history
        .where((song) => song.isYouTubeMusic)
        .skip(4)
        .map(YouTubeVideoItem.fromSong);
    final forgottenSeen = <String>{...used};
    final forgottenFavorites = <YouTubeVideoItem>[
      for (final track in olderHistory.followedBy(results[1].items))
        if (forgottenSeen.add(track.videoId)) track,
    ].take(10).toList();

    final quickPicks = results[2]
        .items
        .where((track) =>
            !used.contains(track.videoId) &&
            !forgottenSeen.contains(track.videoId))
        .take(10)
        .toList();

    final heard = _player.history.map((song) => song.youtubeVideoId).toSet();
    final personal = <YouTubeVideoItem>[];
    final recommendations =
        results.skip(3).map((shelf) => shelf.items).toList();
    final seen = <String>{
      ...heard,
      ...used,
      ...forgottenFavorites.map((track) => track.videoId),
    };
    for (var index = 0; index < 10; index++) {
      for (final tracks in recommendations) {
        if (index < tracks.length && seen.add(tracks[index].videoId)) {
          personal.add(tracks[index]);
        }
      }
    }
    return (
      ytmHome: ytmHome,
      trendingForYou: trendingForYou,
      forgottenFavorites: forgottenFavorites,
      songMixes: songMixes,
      quickPicks: quickPicks,
      personal: personal
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: Colors.white,
          backgroundColor: const Color(0xFF18181D),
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
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _time.greeting,
                          style: Theme.of(context)
                              .textTheme
                              .displaySmall
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                                color: Colors.white,
                              ),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF18181D),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white12),
                        ),
                        child: IconButton(
                          tooltip: 'Search songs or artists',
                          onPressed: widget.onSearch,
                          icon: const Icon(Icons.search_rounded, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (!_auth.isSignedIn) ...[
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF471B8A), Color(0xFFA02B4F)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Sign in to YouTube Music',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 20,
                              letterSpacing: -0.4,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Get personalized recommendations for you',
                            style: TextStyle(color: Colors.white70, fontSize: 13.5),
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 10),
                            ),
                            onPressed: _openSignIn,
                            child: const Text(
                              'Sign in',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                  ],
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const LinearProgressIndicator()
                  else if (shelves == null ||
                      (shelves.ytmHome.isEmpty &&
                          shelves.trendingForYou.isEmpty &&
                          shelves.forgottenFavorites.isEmpty &&
                          shelves.songMixes.isEmpty &&
                          shelves.quickPicks.isEmpty &&
                          shelves.personal.isEmpty))
                    ListTile(
                      title: const Text(
                          'YouTube Music recommendations are unavailable'),
                      trailing: const Icon(Icons.refresh),
                      onTap: () => setState(() => _shelves = _loadShelves()),
                    )
                  else ...[
                    for (var i = 0; i < shelves.ytmHome.length; i++)
                      _shelf(
                        context,
                        shelves.ytmHome[i].title,
                        shelves.ytmHome[i].items,
                        featured: i == 0,
                      ),
                    _shelf(
                      context,
                      'Trending for you',
                      shelves.trendingForYou,
                      featured: shelves.ytmHome.isEmpty,
                    ),
                    _shelf(
                      context,
                      'Forgotten favorites',
                      shelves.forgottenFavorites,
                    ),
                    _mixShelf(context, 'Song mixes', shelves.songMixes),
                    _shelf(context, 'Quick picks', shelves.quickPicks),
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
    final width = featured ? 200.0 : 146.0;
    final height = featured ? 248.0 : 146.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: Colors.white,
                ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: featured ? height : height + 50,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tracks.length.clamp(0, 10),
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final track = tracks[index];
                if (featured) {
                  return SizedBox(
                    width: width,
                    height: height,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => PlayerManager().playSong(track.toSong()),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.network(
                              track.defaultThumbnail,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: const Color(0xFF18181D),
                                child: const Icon(Icons.album_outlined,
                                    size: 48, color: Colors.white38),
                              ),
                            ),
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.1)),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.2),
                                    Colors.black.withValues(alpha: 0.88),
                                  ],
                                  stops: const [0.42, 0.68, 1.0],
                                ),
                              ),
                            ),
                            Positioned(
                              left: 14,
                              right: 14,
                              bottom: 14,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    track.channelTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }
                return SizedBox(
                  width: width,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => PlayerManager().playSong(track.toSong()),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: width,
                          height: height,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: 0.08)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.network(
                            track.defaultThumbnail,
                            width: width,
                            height: height,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: const Color(0xFF18181D),
                              child: const Icon(Icons.album_outlined,
                                  size: 40, color: Colors.white38),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            letterSpacing: -0.1,
                          ),
                        ),
                        Text(
                          track.channelTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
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

  Widget _mixShelf(
      BuildContext context, String title, List<YouTubePlaylist> mixes) {
    if (mixes.isEmpty) return const SizedBox.shrink();
    const size = 150.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: Colors.white,
                ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: size + 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: mixes.length.clamp(0, 10),
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final mix = mixes[index];
                return SizedBox(
                  width: size,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PlaylistTracksScreen(
                          catalog: _catalog,
                          playlist: mix,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: size,
                          height: size,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: 0.08)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: mix.artwork.isEmpty
                              ? Container(
                                  color: const Color(0xFF18181D),
                                  child: const Icon(Icons.queue_music_rounded,
                                      size: 40, color: Colors.white38),
                                )
                              : Image.network(
                                  mix.artwork,
                                  width: size,
                                  height: size,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    color: const Color(0xFF18181D),
                                    child: const Icon(Icons.queue_music_rounded,
                                        size: 40, color: Colors.white38),
                                  ),
                                ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          mix.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            letterSpacing: -0.1,
                          ),
                        ),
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
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
          children: [
            Text(
              'Explore',
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                    color: Colors.white,
                  ),
            ),
            const SizedBox(height: 18),
            const Text(
              'MOODS & MOMENTS',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 10),
            GridView.extent(
              maxCrossAxisExtent: 190,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.75,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final mood in const [
                  (
                    'Chill',
                    'chill Hindi acoustic',
                    Icons.nights_stay_outlined,
                    Color(0xFF4F78B8)
                  ),
                  (
                    'Romance',
                    'Bollywood romantic songs',
                    Icons.favorite_border,
                    Color(0xFFAD2B38)
                  ),
                  (
                    'Party',
                    'Punjabi Bollywood dance hits',
                    Icons.celebration_outlined,
                    Color(0xFF8C5AD6)
                  ),
                  (
                    'Workout',
                    'high energy Hindi workout songs',
                    Icons.fitness_center,
                    Color(0xFFC47B1B)
                  ),
                  (
                    'Focus',
                    'Indian instrumental focus music',
                    Icons.center_focus_strong,
                    Color(0xFF4B6B65)
                  ),
                  (
                    'Commute',
                    'Hindi feel good road trip songs',
                    Icons.directions_car_outlined,
                    Color(0xFFC68A12)
                  ),
                  (
                    'Feel good',
                    'feel good Hindi pop songs',
                    Icons.wb_sunny_outlined,
                    Color(0xFF4CA85D)
                  ),
                  (
                    'Sleep',
                    'soft Indian instrumental sleeping music',
                    Icons.bedtime_outlined,
                    Color(0xFF4D4380)
                  ),
                ])
                  _SplitToneCard(
                    label: mood.$1,
                    color: mood.$4,
                    icon: mood.$3,
                    onTap: () => _open(context, mood.$1, mood.$2),
                  ),
              ],
            ),
            const SizedBox(height: 26),
            const Text(
              'LANGUAGES & GENRES',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220,
                mainAxisExtent: 104,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: indiaCollections.length,
              itemBuilder: (context, index) {
                final collection = indiaCollections[index];
                return _SplitToneCard(
                  label: collection.title,
                  color: collection.color,
                  icon: collection.icon,
                  onTap: () =>
                      _open(context, collection.title, collection.query),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SplitToneCard extends StatelessWidget {
  const _SplitToneCard({
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final deeper = Color.lerp(color, Colors.black, 0.45)!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Material(
        color: deeper,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned.fill(
                child: Row(
                  children: [
                    Expanded(
                      flex: 38,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              color,
                              Color.lerp(color, Colors.black, 0.18)!,
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 62,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color.lerp(color, Colors.black, 0.35)!,
                              Color.lerp(color, Colors.black, 0.65)!,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 8,
                bottom: 6,
                child: Icon(
                  icon,
                  color: Colors.white.withValues(alpha: 0.16),
                  size: 46,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(13),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
