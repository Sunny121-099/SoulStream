import '../models/song.dart';
import '../models/weather_mood.dart';
import 'soul_ai_service.dart';
import 'youtube_api_service.dart';

enum HomeMood {
  forYou('For You', '', ''),
  location('Location', '', ''),
  weather('Weather', '', ''),
  time('Time', '', ''),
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

// Use value equality so a clock tick doesn't reload an unchanged time slot.
typedef HomeScene = ({
  bool automatic,
  bool local,
  bool dataSaver,
  String period,
  String timeQuery,
  String? place,
  String? locationQuery,
  String? sky,
  String? weatherQuery,
});

HomeScene homeScene({
  required DateTime now,
  required bool automatic,
  required bool useLocation,
  required bool dataSaver,
  WeatherData? weather,
}) {
  final local = automatic && useLocation;
  final live = local && weather?.isFallback == false ? weather : null;
  // The shared Soul planner needs a weather object even for its clock-only
  // section. Never display or search a location/forecast from a fallback.
  final input = live ?? WeatherData.fromWmoCode(
    temperature: 22, code: 0, cityName: '', now: now, isFallback: true,
  );
  final plan = SoulAiService.instance.buildContextualPlan(
    weather: input,
    clock: now,
    effect: input.effectType(now),
    favoriteArtists: const [],
    topTrackTitles: const [],
  );
  return (
    automatic: automatic,
    local: local,
    dataSaver: dataSaver,
    period: WeatherData.fineTimeSlot(now),
    timeQuery: plan.timeSection.query,
    place: live?.placeType.label,
    locationQuery: live == null ? null : plan.locationSection.query,
    sky: live == null ? null : plan.weatherTimeSection.title,
    weatherQuery: live == null ? null : plan.weatherTimeSection.query,
  );
}

extension HomeSceneFilters on HomeScene {
  List<HomeMood> get sources => [
    if (automatic) HomeMood.time,
    if (!dataSaver && locationQuery != null) HomeMood.location,
    if (!dataSaver && weatherQuery != null) HomeMood.weather,
  ];

  String? queryFor(HomeMood mood) => switch (mood) {
    HomeMood.time => timeQuery,
    HomeMood.weather => weatherQuery,
    HomeMood.location => locationQuery,
    HomeMood.forYou || HomeMood.picks => null,
    _ => mood.query,
  };

  String? captionFor(HomeMood mood) => switch (mood) {
    HomeMood.forYou when automatic => [
      if (!dataSaver && sky != null) sky! else period,
      if (!dataSaver && place != null) place!,
    ].join(' • '),
    HomeMood.location => place,
    HomeMood.weather => sky,
    HomeMood.time => period,
    _ => null,
  };
}

/// Keep the existing Home feed available while individual searches load.
/// All groups are already ranked, so preserve their order within the mix.
List<Song> blendHomePicks(List<Song> picks, List<List<Song>> sections) {
  if (sections.every((songs) => songs.isEmpty)) return picks;
  return homeRecommendations([
    for (final group in [picks, ...sections])
      group.map(YouTubeVideoItem.fromSong).toList(),
  ]);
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
