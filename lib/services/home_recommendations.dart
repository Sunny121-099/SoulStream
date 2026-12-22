import '../models/song.dart';
import 'ai_catalog_policy.dart';
import 'recommendation_filter.dart';
import 'session_discovery.dart' as music;
import 'youtube_api_service.dart';

enum HomeMood {
  picks('Quick Picks', '', '', ''),
  weather('Weather', '', '', ''),
  romance(
    'Romance',
    'romantic love songs',
    'Bollywood love songs',
    'acoustic love duets',
  ),
  feelGood(
    'Feel good',
    'feel good pop hits',
    'happy Indian songs',
    'upbeat indie pop songs',
  ),
  party(
    'Party',
    'party dance hits',
    'Bollywood party songs',
    'Punjabi dance hits',
  ),
  energize(
    'Energize',
    'energetic pop songs',
    'high energy dance songs',
    'upbeat pop rock anthems',
  ),
  commute(
    'Commute',
    'road trip songs',
    'Hindi driving songs',
    'indie travel songs',
  ),
  focus(
    'Focus',
    'instrumental focus music',
    'lofi study beats',
    'instrumental piano for studying',
  ),
  workout(
    'Workout',
    'gym workout songs',
    'Indian workout anthems',
    'cardio dance music',
  ),
  chill(
    'Chill',
    'chill acoustic songs',
    'Indian indie chill songs',
    'mellow unplugged songs',
  ),
  sleep(
    'Sleep',
    'calm sleep music',
    'soft instrumental lullabies',
    'peaceful ambient piano',
  );

  const HomeMood(this.label, this.query, this.alternate, this.discovery);
  final String label;
  final String query;
  final String alternate;
  final String discovery;

  // Retain one familiar search and change the other on every refresh.
  List<String> searches(int rotation, {required bool dataSaver}) {
    if (this == picks || this == weather) return const [];
    final pool = [query, alternate, discovery];
    return [
      pool[rotation % pool.length],
      if (!dataSaver) pool[(rotation + 1) % pool.length],
    ];
  }
}

/// Separate strong choices from mere starts. Values describe evidence,
/// not a predicted probability of a like.
class HomeEvidence {
  HomeEvidence({
    Iterable<Song> favorites = const [],
    Iterable<Song> searches = const [],
    Iterable<Song> history = const [],
    Iterable<YouTubeVideoItem> related = const [],
    Iterable<YouTubeVideoItem> personalized = const [],
  }) {
    for (final s in history.take(100)) {
      _remember(s, 1);
    }
    for (final s in searches.take(10)) {
      _remember(s, 4);
    }
    for (final s in favorites.take(100)) {
      _remember(s, 7);
    }
    for (final item in personalized) {
      _source[item.videoId] = 6;
    }
    for (final item in related) {
      _source[item.videoId] = 12;
    }
  }

  final _weights = <String, int>{};
  final _known = <String>{};
  final _source = <String, int>{};

  void _remember(Song s, int weight) {
    if (!s.isYouTubeMusic || !AiCatalogPolicy.allowsSong(s)) return;
    _known.add(s.youtubeVideoId);
    for (final artist in music.credits(s.artist)) {
      _weights[artist] = ((_weights[artist] ?? 0) + weight).clamp(0, 10);
    }
  }

  int score(YouTubeVideoItem item) {
    final names = music.credits(item.channelTitle);
    var strongest = 0;
    for (final name in names) {
      final weight = _weights[name] ?? 0;
      if (weight > strongest) strongest = weight;
    }
    // A new lead with a familiar collaborator is a bridge into a new catalog.
    final bridge = strongest >= 4 && !_weights.containsKey(names.first);
    return (_source[item.videoId] ?? 0) +
        strongest +
        (bridge ? 8 : 0) -
        (_known.contains(item.videoId) ? 24 : 0);
  }
}

/// Retain multiple taste directions even for people who play one artist often.
List<YouTubeVideoItem> distinctSeeds(
  Iterable<YouTubeVideoItem> seeds,
  int limit,
) {
  if (limit <= 0) return const [];
  final seen = <String>{};
  final artists = <String>{};
  final first = <YouTubeVideoItem>[];
  final rest = <YouTubeVideoItem>[];
  for (final item in seeds) {
    if (!RecommendationFilter.isEligibleVideo(item) || !seen.add(item.videoId)) {
      continue;
    }
    final artist =
        music.credits(item.channelTitle).firstOrNull ?? item.artistId;
    if (artists.add(artist)) {
      first.add(item);
      if (first.length == limit) return first;
    } else {
      rest.add(item);
    }
  }
  return [...first, ...rest.take(limit - first.length)];
}

typedef _Candidate = ({
  YouTubeVideoItem item,
  String artist,
  bool preferred,
  int freshness,
  int signal,
});

/// Interleave catalog sources, then rank globally so a shelf of recent plays
/// cannot crowd out new songs. Preference signals stay on the device.
List<Song> homeRecommendations(
  List<List<YouTubeVideoItem>> sources, {
  Iterable<String> preferredArtists = const [],
  Set<String> recentlyPlayed = const {},
  Iterable<Song> recentSongs = const [],
  Iterable<Song> previousPicks = const [],
  HomeEvidence? evidence,
  int rotation = 0,
}) {
  final artists = preferredArtists
      .map(music.artistName)
      .where((a) => a.isNotEmpty)
      .toSet();
  final played = {...recentlyPlayed};
  final shown = <String>{};
  final playedCredits = <(String, String)>{};
  final shownCredits = <(String, String)>{};
  void remember(
    Iterable<Song> songs,
    Set<String> ids,
    Set<(String, String)> credits,
  ) {
    for (final song in songs) {
      if (song.youtubeVideoId.isNotEmpty) ids.add(song.youtubeVideoId);
      final artist = music.artistName(song.artist);
      if (artist.isNotEmpty) {
        credits.add((artist, music.recordingTitle(song.title)));
      }
    }
  }

  remember(recentSongs, played, playedCredits);
  remember(previousPicks, shown, shownCredits);
  final candidates = <_Candidate>[];
  final ids = <String>{};
  final credits = <(String, String)>{};
  final groups = sources
      .map(RecommendationFilter.filterVideos)
      .where((group) => group.isNotEmpty)
      .toList();
  for (var i = 0; groups.any((group) => i < group.length); i++) {
    for (final group in groups) {
      if (i >= group.length) continue;
      final start = rotation * (group.length ~/ 3 + 1);
      final item = group[(start + i) % group.length];
      final id = item.videoId.trim();
      final title = music.recordingTitle(item.title);
      if (id.isEmpty || title.isEmpty || !ids.add(id)) continue;
      final artist = music.artistName(item.channelTitle);
      final credit = (artist, title);
      if (artist.isNotEmpty && !credits.add(credit)) continue;
      final recent = played.contains(id) || playedCredits.contains(credit);
      final seen = shown.contains(id) || shownCredits.contains(credit);
      candidates.add((
        item: item,
        artist: music.credits(artist).firstOrNull ?? artist,
        preferred:
            artists.contains(artist) ||
            music.credits(artist).any(artists.contains),
        signal: evidence?.score(item) ?? 0,
        freshness: recent ? 2 : (seen ? 1 : 0),
      ));
    }
  }

  // Prefer a familiar artist in one slot per row. At the same freshness
  // level, artist variety takes priority over these soft preferences.
  final songs = <Song>[];
  final onPage = <String>{};
  while (candidates.isNotEmpty && songs.length < 30) {
    if (songs.length % 9 == 0) onPage.clear();
    final familiarSlot = songs.length % 3 == 0;
    var best = 0;
    var lowest = 10000;
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      final cost =
          candidate.freshness * 200 +
          (onPage.contains(candidate.artist) ? 76 : 0) +
          (candidate.preferred == familiarSlot ? 0 : 14) -
          candidate.signal;
      if (cost < lowest) {
        best = i;
        lowest = cost;
        if (evidence == null && cost == 0) break;
      }
    }
    final next = candidates.removeAt(best);
    if (next.artist.isNotEmpty) onPage.add(next.artist);
    songs.add(next.item.toSong());
  }
  return songs;
}
