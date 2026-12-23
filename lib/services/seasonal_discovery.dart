import '../models/song.dart';
import 'app_preferences.dart';
import 'original_recording_policy.dart';
import 'recommendation_filter.dart';
import 'seasonal_experience.dart';
import 'session_discovery.dart' as music;
import 'weak_network_budget.dart';
import 'youtube_api_service.dart';

typedef SeasonalCatalogSearch = Future<List<YouTubeVideoItem>> Function(
    String query);

/// Deliberately limited to explicit metadata evidence. Never fill a sparse
/// seasonal shelf with generic recommendations, guessed URLs, or mock songs.
class SeasonalDiscovery {
  const SeasonalDiscovery({required this.search});
  final SeasonalCatalogSearch search;

  static final _christmas = RegExp(
    r"\b(?:christmas|x[- ]?mas|no[eë]l|jingle bells?|jingle bell rock|santa claus|santa tell me|silent night|deck the halls|winter wonderland|let it snow|feliz navidad|rudolph|o holy night|carol of the bells)\b|क्रिसमस|ख्रिसमस|বড়দিন",
    caseSensitive: false,
  );
  static final _newYear = RegExp(
    r"\b(?:new year(?:'s)?|auld lang syne|celebration|countdown|party|dance party)\b|नया साल|नव वर्ष|নতুন বছর|নববর্ষ",
    caseSensitive: false,
  );
  static final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

  static bool matches(SeasonalShelfKind kind, YouTubeVideoItem item) {
    // Title/album, never artist-name alone or query membership alone.
    final metadata = "${item.title} ${item.album}";
    return (kind == SeasonalShelfKind.christmas ? _christmas : _newYear)
        .hasMatch(metadata);
  }

  static String? languageLabel(String code) => const {
    'as': 'Assamese', 'bn': 'Bengali', 'en': 'English', 'gu': 'Gujarati',
    'hi': 'Hindi', 'kn': 'Kannada', 'ml': 'Malayalam', 'mr': 'Marathi',
    'or': 'Odia', 'pa': 'Punjabi', 'ta': 'Tamil', 'te': 'Telugu',
    'ur': 'Urdu', 'es': 'Spanish', 'fr': 'French', 'de': 'German',
    'ko': 'Korean', 'ja': 'Japanese',
  }[code.toLowerCase()];

  /// Only general public-catalog queries and the already available UI locale.
  /// No name, account, listening history or location is sent in search text.
  static List<String> queries(SeasonalShelfKind kind, {
    required String languageCode,
    required bool dataSaver,
  }) {
    final root = kind == SeasonalShelfKind.christmas
        ? 'Christmas songs carols' : 'New Year celebration party songs';
    final language = languageLabel(languageCode);
    final preferred = language == null ? root : '$language $root';
    return [
      preferred,
      if (!dataSaver && preferred != root) root,
      if (!dataSaver && preferred == root)
        kind == SeasonalShelfKind.christmas
            ? 'classic Christmas songs' : 'New Year party dance hits',
    ];
  }

  /// Bounded, explicit chip-open operation. Call only for an in-season shelf,
  /// never on startup, tab animation, or while building a Home feed.
  Future<List<Song>> load({
    required SeasonalShelfKind kind,
    required bool personalized,
    required String languageCode,
    required bool dataSaver,
    Iterable<Song> favorites = const [],
    Iterable<Song> history = const [],
    Iterable<Song> searches = const [],
    Iterable<String> preferredArtists = const [],
    Iterable<YouTubeVideoItem> knownCatalog = const [],
    bool Function(Song)? allowsDisplay,
  }) async {
    final result = await Future.wait([
      for (final query in queries(kind, languageCode: languageCode,
          dataSaver: dataSaver))
        boundedHomePart(Future.sync(() => search(query)),
            const <YouTubeVideoItem>[],
            budget: const Duration(milliseconds: 3600)),
    ]);
    // Personal catalog/taste is used only locally, when enabled. A failure
    // may produce no shelf contents, not a generic or synthesized substitute.
    return rank(kind, [
      for (final group in result) ...group,
      if (personalized) ...knownCatalog,
      if (personalized)
        for (final song in [...favorites, ...searches, ...history])
          if (song.isYouTubeMusic) YouTubeVideoItem.fromSong(song),
    ], personalized: personalized, languageCode: languageCode,
      favorites: favorites, history: history, searches: searches,
      preferredArtists: preferredArtists, allowsDisplay: allowsDisplay,
    );
  }

  static List<Song> rank(
    SeasonalShelfKind kind, Iterable<YouTubeVideoItem> items, {
    required bool personalized,
    required String languageCode,
    Iterable<Song> favorites = const [],
    Iterable<Song> history = const [],
    Iterable<Song> searches = const [],
    Iterable<String> preferredArtists = const [],
    bool Function(Song)? allowsDisplay,
    int limit = 18,
  }) {
    if (limit <= 0) return const [];
    final artistWeights = <String, int>{};
    final trackWeights = <String, int>{};
    void remember(Song song, int weight) {
      if (!song.isYouTubeMusic || !RecommendationFilter.allowsAutomaticSong(song)) return;
      trackWeights[song.youtubeVideoId] =
          ((trackWeights[song.youtubeVideoId] ?? 0) + weight).clamp(0, 18).toInt();
      for (final artist in music.credits(song.artist)) {
        artistWeights[artist] = ((artistWeights[artist] ?? 0) + weight).clamp(0, 12).toInt();
      }
    }
    if (personalized) {
      for (final artist in preferredArtists.take(10)) {
        for (final name in music.credits(artist)) {
          artistWeights[name] = 9;
        }
      }
      for (final song in favorites.take(80)) { remember(song, 7); }
      for (final song in searches.take(10)) { remember(song, 4); }
      for (final song in history.take(50)) { remember(song, 1); }
    }
    final language = languageLabel(languageCode)?.toLowerCase();
    final seenIds = <String>{};
    final seenRecordings = <(String, String)>{};
    final ranked = <({Song song, int score, int index})>[];
    final preferOriginal = AppPreferences.instance.preferOriginalRecordings;
    for (final item in RecommendationFilter.filterVideos(items)) {
      if (!_videoId.hasMatch(item.videoId) || !matches(kind, item)) continue;
      final song = item.toSong();
      if (allowsDisplay != null && !allowsDisplay(song)) continue;
      final recording = (music.artistName(item.channelTitle),
          music.recordingTitle(item.title));
      if (!seenIds.add(item.videoId) || !seenRecordings.add(recording)) continue;
      var score = trackWeights[item.videoId] ?? 0;
      for (final artist in music.credits(item.channelTitle)) {
        score += artistWeights[artist] ?? 0;
      }
      // Language is a soft signal only. Metadata often has no explicit
      // language tag, and Latin script alone is not proof of English.
      if (language != null &&
          RegExp('\\b${RegExp.escape(language)}\\b',
            caseSensitive: false).hasMatch("${item.title} ${item.album}")) {
        score += 4;
      }
      // Keep original-recording evidence primary when the existing user
      // preference is on; the normal filter has already excluded alternates.
      if (preferOriginal) {
        score += 1000 * OriginalRecordingPolicy.catalogEvidence(
          channel: item.channelTitle, artistId: item.artistId, albumId: item.albumId,
        );
      }
      ranked.add((song: song, score: score, index: ranked.length));
    }
    ranked.sort((a, b) => a.score == b.score
        ? a.index.compareTo(b.index) : b.score.compareTo(a.score));
    return List.unmodifiable(ranked.take(limit).map((r) => r.song));
  }
}
