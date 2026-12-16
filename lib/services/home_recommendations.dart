import '../models/song.dart';
import 'recommendation_filter.dart';
import 'youtube_api_service.dart';

enum HomeMood {
  picks('Quick Picks', '', '', ''),
  romance('Romance', 'romantic love songs', 'Bollywood love songs',
      'acoustic love duets'),
  feelGood('Feel good', 'feel good pop hits', 'happy Indian songs',
      'upbeat indie pop songs'),
  party('Party', 'party dance hits', 'Bollywood party songs',
      'Punjabi dance hits'),
  energize('Energize', 'energetic pop songs', 'high energy dance songs',
      'upbeat pop rock anthems'),
  commute('Commute', 'road trip songs', 'Hindi driving songs',
      'indie travel songs'),
  focus('Focus', 'instrumental focus music', 'lofi study beats',
      'instrumental piano for studying'),
  workout('Workout', 'gym workout songs', 'Indian workout anthems',
      'cardio dance music'),
  chill('Chill', 'chill acoustic songs', 'Indian indie chill songs',
      'mellow unplugged songs'),
  sleep('Sleep', 'calm sleep music', 'soft instrumental lullabies',
      'peaceful ambient piano');

  const HomeMood(this.label, this.query, this.alternate, this.discovery);
  final String label;
  final String query;
  final String alternate;
  final String discovery;

  // Retain one familiar search and change the other on every refresh.
  List<String> searches(int rotation, {required bool dataSaver}) {
    if (this == picks) return const [];
    final pool = [query, alternate, discovery];
    return [
      pool[rotation % pool.length],
      if (!dataSaver) pool[(rotation + 1) % pool.length],
    ];
  }
}

final _spaces = RegExp(r'\s+');
final _topic = RegExp(r'\s*[-–—]\s*topic$');
final _uploadLabel = RegExp(
  r'\s*(?:[\[(]|[-–—|])\s*(?:(?:official|full)\s+)?'
  r'(?:music video|audio|video|lyric video|lyrics|lyrical video)\s*[\])]?\s*$',
);

String _clean(String value) => value.trim().toLowerCase().replaceAll(_spaces, ' ');

String _artistKey(String raw) {
  final artist = _clean(raw).replaceFirst(_topic, '').trim();
  return artist == 'youtube music' || artist == 'youtube' ? '' : artist;
}

String _titleKey(String raw) => _clean(raw).replaceFirst(_uploadLabel, '').trim();

typedef _Candidate = ({
  YouTubeVideoItem item,
  String artist,
  bool preferred,
  int freshness,
});

/// Interleave catalog sources, then rank globally so a shelf of recent plays
/// cannot crowd out new songs. Preference signals stay on the device.
List<Song> homeRecommendations(
  List<List<YouTubeVideoItem>> sources, {
  Iterable<String> preferredArtists = const [],
  Set<String> recentlyPlayed = const {},
  Iterable<Song> recentSongs = const [],
  Iterable<Song> previousPicks = const [],
  int rotation = 0,
}) {
  final artists = preferredArtists.map(_artistKey).where((a) => a.isNotEmpty).toSet();
  final played = {...recentlyPlayed};
  final shown = <String>{};
  final playedCredits = <(String, String)>{};
  final shownCredits = <(String, String)>{};
  void remember(Iterable<Song> songs, Set<String> ids, Set<(String, String)> credits) {
    for (final song in songs) {
      if (song.youtubeVideoId.isNotEmpty) ids.add(song.youtubeVideoId);
      final artist = _artistKey(song.artist);
      if (artist.isNotEmpty) credits.add((artist, _titleKey(song.title)));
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
      final title = _titleKey(item.title);
      if (id.isEmpty || title.isEmpty || !ids.add(id)) continue;
      final artist = _artistKey(item.channelTitle);
      final credit = (artist, title);
      if (artist.isNotEmpty && !credits.add(credit)) continue;
      final recent = played.contains(id) || playedCredits.contains(credit);
      final seen = shown.contains(id) || shownCredits.contains(credit);
      candidates.add((
        item: item,
        artist: artist.split(', ').first,
        preferred: artists.contains(artist) ||
            artist.split(', ').any(artists.contains),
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
    var lowest = 12;
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      final cost = candidate.freshness * 4 +
          (onPage.contains(candidate.artist) ? 2 : 0) +
          (candidate.preferred == familiarSlot ? 0 : 1);
      if (cost < lowest) {
        best = i;
        lowest = cost;
        if (cost == 0) break;
      }
    }
    final next = candidates.removeAt(best);
    if (next.artist.isNotEmpty) onPage.add(next.artist);
    songs.add(next.item.toSong());
  }
  return songs;
}
