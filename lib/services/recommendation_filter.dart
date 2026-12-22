import '../models/song.dart';
import 'ai_catalog_policy.dart';
import 'app_preferences.dart';
import 'original_recording_policy.dart';
import 'disliked_tracks.dart';
import 'youtube_api_service.dart';

/// Filters candidate recommendations at entry for Quick Picks,
/// recommendation mixes, and AutoPlay.
///
/// Never used to block manually searched, queued, saved, or directly played tracks.
class RecommendationFilter {
  RecommendationFilter._();

  static const Duration _minDuration = Duration(seconds: 30);
  static const Duration _extendedTrackThreshold = Duration(minutes: 12);
  static const Duration _maxDuration = Duration(minutes: 45);

  static final RegExp _vevoChannelRegex = RegExp(
    r'vevo$',
    caseSensitive: false,
  );

  static final RegExp _excludedCueRegex = RegExp(
    r'(?:'
    r'\b\d+\s*(?:h|hr|hrs|hour|hours)\b'
    r'|\bfull\s+album\b'
    r'|\bjukebox\b'
    r'|\bnon[\s-]*stop\b'
    r'|\bmegamix\b'
    r'|\bcompilation\b'
    r'|\bplaylist\b'
    r'|\bdj\s+set\b'
    r'|\bmashup\s+(?:mix|compilation|playlist|set|jukebox|non[\s-]*stop)\b'
    r'|\bextended\s+(?:mix|version|loop|edit)\b'
    r'|\bloops?\b'
    r'|\brelaxing\b'
    r'|\brelaxation\b'
    r'|\bsleep\s+(?:music|sounds?|mix|aid)\b'
    r'|\bdeep\s+sleep\b'
    r'|\bstudy\s+(?:music|beats|mix|session)\b'
    r'|\bmeditation\b'
    r'|\bambient\s+(?:music|sounds?|mix|loop|sleep)\b'
    r'|\bspa\s+(?:music|sounds?|relaxation)\b'
    r'|\b(?:white|pink|brown)\s+noise\b'
    r'|\brain\s+(?:sounds?|noise|ambience)\b'
    r'|\b(?:mixtape|continuous\s+mix|party\s+mix|workout\s+mix|chill\s+mix|lofi\s+mix|lo-fi\s+mix)\b'
    r')',
    caseSensitive: false,
  );

  static bool _allowsVersion(String title, String album) =>
      !AppPreferences.instance.preferOriginalRecordings ||
      !OriginalRecordingPolicy.isExplicitAlternate(title: title, album: album);

  /// Lightweight gate for automatic shelves that already have their own
  /// eligibility rules. Never apply to explicit search, queues or library.
  static bool allowsAutomaticSong(Song song) =>
      AiCatalogPolicy.allowsSong(song) && !DislikedTracks.instance.hides(song) &&
      _allowsVersion(song.title, song.album);

  static bool allowsAutomaticVideo(YouTubeVideoItem item) =>
      !item.isBlockedByCatalogPolicy &&
      !DislikedTracks.instance.hides(item.toSong()) &&
      _allowsVersion(item.title, item.album);

  static int _videoEvidence(YouTubeVideoItem item) =>
      OriginalRecordingPolicy.catalogEvidence(channel: item.channelTitle,
        artistId: item.artistId, albumId: item.albumId);

  static int _songEvidence(Song song) =>
      OriginalRecordingPolicy.catalogEvidence(channel: song.artist,
        artistId: song.artistId, albumId: song.albumId);

  static List<T> _preferEvidence<T>(Iterable<T> items, int Function(T) evidence) {
    final list = items.toList();
    if (!AppPreferences.instance.preferOriginalRecordings) return list;
    // Stable rank: strong catalog evidence first, retaining feed order among
    // equally supported tracks rather than guessing recording identity.
    return [
      for (final score in [2, 1, 0])
        ...list.where((item) => evidence(item) == score),
    ];
  }

  static List<YouTubeVideoItem> filterAutomaticVideos(Iterable<YouTubeVideoItem> items) =>
      _preferEvidence(items.where(allowsAutomaticVideo), _videoEvidence);

  static bool isEligibleVideo(YouTubeVideoItem item) {
    if (item.videoId.trim().isEmpty || item.title.trim().isEmpty ||
        !allowsAutomaticVideo(item)) {
      return false;
    }
    return _isEligibleCandidate(
      title: item.title,
      channelTitle: item.channelTitle,
      duration: item.duration,
      artistId: item.artistId,
      album: item.album,
      albumId: item.albumId,
    );
  }

  static List<YouTubeVideoItem> filterVideos(Iterable<YouTubeVideoItem> items) {
    return _preferEvidence(items.where(isEligibleVideo), _videoEvidence);
  }

  /// Fall back to the music catalog if a radio mix has no eligible new songs.
  static Future<List<YouTubeVideoItem>> autoPlayCandidates({
    Song? seed,
    bool keepRadioOrder = false,
    required Future<List<YouTubeVideoItem>> Function() mix,
    required Future<List<YouTubeVideoItem>> Function() fallback,
    required bool Function(YouTubeVideoItem) isQueued,
  }) async {
    Future<List<YouTubeVideoItem>> load(
      Future<List<YouTubeVideoItem>> Function() fetch, {
      bool catalogFallback = false,
    }) async {
      try {
        final seen = <String>{};
        final eligible = filterVideos(await fetch())
            .where((item) => !isQueued(item) && seen.add(item.videoId))
            .toList(growable: false);
        if (seed == null) return eligible;
        final seedLanguage = _languageHint('${seed.title} ${seed.album}');
        final ranked = <(int, int, YouTubeVideoItem)>[];
        for (var index = 0; index < eligible.length; index++) {
          final item = eligible[index];
          if (item.videoId == seed.youtubeVideoId) continue;
          final language = _languageHint('${item.title} ${item.album}');
          if (seedLanguage != null && language != null && seedLanguage != language) {
            continue;
          }
          final affinity = _seedAffinity(seed, item);
          // Search is not a related-music feed. Do not fill the queue with
          // loosely matching results when song radio returns no usable picks.
          if (catalogFallback && affinity == 0) continue;
          ranked.add((affinity * 2 + (seedLanguage != null && seedLanguage == language ? 1 : 0), index, item));
        }
        if (!keepRadioOrder || catalogFallback) {
          ranked.sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : b.$1.compareTo(a.$1));
        }
        return ranked.map((entry) => entry.$3).toList(growable: false);
      } catch (_) {
        return const [];
      }
    }

    // The store is normally loaded at app startup. Do not introduce an
    // async wait into the hot AutoPlay path once it is already ready.
    if (!DislikedTracks.instance.isReady) await DislikedTracks.instance.ready;
    final related = await load(mix);
    if (related.isNotEmpty) return related;
    return load(fallback, catalogFallback: true);
  }

  static int _seedAffinity(Song seed, YouTubeVideoItem item) {
    final sameArtist = (seed.artistId.isNotEmpty && seed.artistId == item.artistId) ||
        _artistCredits(seed.artist).intersection(_artistCredits(item.channelTitle)).isNotEmpty;
    final sameAlbumId = seed.albumId.isNotEmpty && seed.albumId == item.albumId;
    return (sameArtist ? 2 : 0) + (sameAlbumId ? 3 : 0);
  }

  static Set<String> _artistCredits(String label) => label.toLowerCase()
      .split(RegExp(r'\s*(?:[,;&]|\bfeat\.?\s+|\bft\.?\s+)\s*'))
      .map((name) => name.replaceFirst(RegExp(r'\s*[-–]\s*topic$'), '').trim())
      .where((name) => name.isNotEmpty &&
          !const {'unknown', 'unknown artist', 'youtube music', 'various artists'}.contains(name))
      .toSet();

  static final _explicitLanguage = RegExp(
    r'\b(bhojpuri|hindi|punjabi|malayalam|tamil|telugu|kannada|bengali|gujarati|marathi|spanish|korean|japanese|english)\b',
    caseSensitive: false,
  );
  static const _scriptHints = <(String, int, int)>[
    ('punjabi', 0x0a00, 0x0a7f),
    ('gujarati', 0x0a80, 0x0aff),
    ('tamil', 0x0b80, 0x0bff),
    ('telugu', 0x0c00, 0x0c7f),
    ('kannada', 0x0c80, 0x0cff),
    ('malayalam', 0x0d00, 0x0d7f),
    ('korean', 0xac00, 0xd7af),
  ];

  /// Only honor an unambiguous hint. Latin and Devanagari alone are not
  /// language identifiers; using them as such would exclude unrelated languages.
  static String? _languageHint(String metadata) {
    final named = _explicitLanguage.allMatches(metadata)
        .map((match) => match.group(1)!.toLowerCase()).toSet();
    if (named.isNotEmpty) return named.length == 1 ? named.single : null;
    final codes = metadata.runes.toList(growable: false);
    final hints = {
      for (final (language, from, to) in _scriptHints)
        if (codes.any((code) => code >= from && code <= to)) language,
    };
    return hints.length == 1 ? hints.single : null;
  }

  static bool isEligibleSong(Song song) {
    if (song.isLiveRadio || !allowsAutomaticSong(song)) {
      return false;
    }
    if (song.id.trim().isEmpty || song.title.trim().isEmpty) {
      return false;
    }
    return _isEligibleCandidate(
      title: song.title,
      channelTitle: song.artist,
      duration: song.duration,
      artistId: song.artistId,
      album: song.album,
      albumId: song.albumId,
    );
  }

  static List<Song> filterSongs(Iterable<Song> songs) {
    return _preferEvidence(songs.where(isEligibleSong), _songEvidence);
  }

  static bool _isEligibleCandidate({
    required String title,
    required String channelTitle,
    required Duration duration,
    required String artistId,
    required String album,
    required String albumId,
  }) {
    if (duration > Duration.zero && duration < _minDuration) {
      return false;
    }
    if (duration >= _maxDuration) {
      return false;
    }
    if (_excludedCueRegex.hasMatch(title) || _excludedCueRegex.hasMatch(channelTitle)) {
      return false;
    }

    final hasArtistId = artistId.trim().isNotEmpty;
    final hasAlbum = album.trim().isNotEmpty || albumId.trim().isNotEmpty;
    final hasOfficialChannel = _isOfficialTopicOrVevoChannel(channelTitle);

    if (duration > _extendedTrackThreshold) {
      return hasArtistId && hasAlbum;
    }

    return hasArtistId || hasAlbum || hasOfficialChannel;
  }

  static bool _isOfficialTopicOrVevoChannel(String channelTitle) {
    final trimmed = channelTitle.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (lower.endsWith(' - topic') ||
        lower.endsWith(' – topic') ||
        lower.endsWith(' — topic')) {
      return true;
    }
    return _vevoChannelRegex.hasMatch(trimmed);
  }
}
