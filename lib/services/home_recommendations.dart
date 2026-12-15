import '../models/song.dart';
import 'youtube_api_service.dart';

enum HomeMood {
  picks('Quick Picks', '', ''),
  romance('Romance', 'romantic love songs', 'Bollywood love songs'),
  feelGood('Feel good', 'feel good pop hits', 'happy Indian songs'),
  party('Party', 'party dance hits', 'Bollywood party songs'),
  energize('Energize', 'energetic pop songs', 'high energy dance songs'),
  commute('Commute', 'road trip songs', 'Hindi driving songs'),
  focus('Focus', 'instrumental focus music', 'lofi study beats'),
  workout('Workout', 'gym workout songs', 'Indian workout anthems'),
  chill('Chill', 'chill acoustic songs', 'Indian indie chill songs'),
  sleep('Sleep', 'calm sleep music', 'soft instrumental lullabies');

  const HomeMood(this.label, this.query, this.alternate);
  final String label;
  final String query;
  final String alternate;
}

/// Rotate within each source so a large history cannot crowd out discovery.
/// Personal signals affect ordering on device and are never added to searches.
List<Song> homeRecommendations(
  List<List<YouTubeVideoItem>> sources, {
  Iterable<String> preferredArtists = const [],
  Set<String> recentlyPlayed = const {},
  int rotation = 0,
}) {
  String normalize(String text) => text.trim().toLowerCase();
  final artists = preferredArtists.map(normalize).toSet();
  final candidates = <YouTubeVideoItem>[];
  final ids = <String>{};
  final credits = <(String, String)>{};
  final groups = <List<YouTubeVideoItem>>[];

  for (final source in sources) {
    if (source.isEmpty) continue;
    final start = (rotation * (source.length ~/ 3 + 1)) % source.length;
    final ordered = [...source.skip(start), ...source.take(start)];
    int priority(YouTubeVideoItem item) {
      if (recentlyPlayed.contains(item.videoId)) return 2;
      return artists.contains(normalize(item.channelTitle)) ? 0 : 1;
    }

    groups.add([
      for (var level = 0; level <= 2; level++)
        for (final item in ordered)
          if (priority(item) == level) item,
    ]);
  }

  for (var i = 0; groups.any((group) => i < group.length); i++) {
    for (final group in groups) {
      if (i >= group.length) continue;
      final item = group[i];
      final title = normalize(item.title);
      final artist = normalize(item.channelTitle);
      if (item.videoId.isEmpty || title.isEmpty || !ids.add(item.videoId)) continue;
      if (artist.isNotEmpty && !credits.add((artist, title))) continue;
      candidates.add(item);
    }
  }

  final songs = <Song>[];
  // Prefer a different artist for every square. Small catalogs still fill up.
  while (candidates.isNotEmpty && songs.length < 30) {
    final onPage = <String>{};
    final end = songs.length + 9;
    while (candidates.isNotEmpty && songs.length < end && songs.length < 30) {
      final index = candidates.indexWhere((item) {
        final artist = normalize(item.channelTitle);
        return artist.isEmpty || artist == 'youtube music' || !onPage.contains(artist);
      });
      final item = candidates.removeAt(index < 0 ? 0 : index);
      onPage.add(normalize(item.channelTitle));
      songs.add(item.toSong());
    }
  }
  return songs;
}
