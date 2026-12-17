import '../models/song.dart';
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

  // Reported recordings should not enter automatic recommendations.
  // The same title by a different performer remains eligible.
  static const _excludedRecordingIds = {'PkMkRsfTH2k', 'BH9IOx6xPgE'};
  static final _excludedArtistCredit = RegExp(
    r'\bragal\s+ironbull\b',
    caseSensitive: false,
  );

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
    r'|\bai[\s-]*(?:generated|cover|music|song|version|mix|track|remix|vocals?)\b'
    r'|\b(?:generated|made|created)\s+(?:by|with)\s+ai\b'
    r'|\[\s*ai\s*\]'
    r'|\(\s*ai\s*\)'
    r'|\bgenerative[\s-]*ai\b'
    r'|\bsuno\b'
    r'|\budio\b'
    r')',
    caseSensitive: false,
  );

  static bool isEligibleVideo(YouTubeVideoItem item) {
    if (item.videoId.trim().isEmpty || item.title.trim().isEmpty ||
        _excludedRecordingIds.contains(item.videoId)) {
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
    return items.where(isEligibleVideo).toList();
  }

  /// Fall back to the music catalog if a radio mix has no eligible new songs.
  static Future<List<YouTubeVideoItem>> autoPlayCandidates({
    required Future<List<YouTubeVideoItem>> Function() mix,
    required Future<List<YouTubeVideoItem>> Function() fallback,
    required bool Function(YouTubeVideoItem) isQueued,
  }) async {
    Future<List<YouTubeVideoItem>> load(
      Future<List<YouTubeVideoItem>> Function() fetch,
    ) async {
      try {
        final seen = <String>{};
        return filterVideos(await fetch())
            .where((item) => !isQueued(item) && seen.add(item.videoId))
            .toList(growable: false);
      } catch (_) {
        return const [];
      }
    }

    final related = await load(mix);
    if (related.isNotEmpty) return related;
    return load(fallback);
  }

  static bool isEligibleSong(Song song) {
    if (song.isLiveRadio || _excludedRecordingIds.contains(song.youtubeVideoId)) {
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
    return songs.where(isEligibleSong).toList();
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
    if (_excludedArtistCredit.hasMatch(channelTitle) ||
        _excludedCueRegex.hasMatch(title) || _excludedCueRegex.hasMatch(channelTitle)) {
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
