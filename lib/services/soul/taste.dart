import 'dart:math' as math;

import '../../models/song.dart';
import '../ai_catalog_policy.dart';
import '../disliked_tracks.dart';
import '../recommendation_filter.dart';
import '../youtube_api_service.dart';
import 'listening_memory.dart';

import '../session_discovery.dart';
export '../session_discovery.dart' show credits, artistName, recordingKey, recordingTitle, texture;

final _contributors = RegExp(r'\s*(?:[,;]|\bfeat\.?\s+|\bft\.?\s+|\s+&\s+)\s*');
final validVideo = RegExp(r'^[\w-]{11}$');
final _language = RegExp(
  r'\b(assamese|bengali|sylheti|hindi|english|punjabi|marathi|tamil|malayalam|telugu|gujarati|odia|kannada|bhojpuri|urdu|spanish|korean|japanese|french|german|portuguese|mandarin|arabic|nepali)\b',
);
final _notMusic = RegExp(
  r'\b(reaction|interview|tutorial|trailer|podcast|(?:daily|weekly|monthly) (?:picks|mix|charts?|hits)|explained|fan edit|lyrics meaning|movie clips?|shorts|news|review|behind the scenes)\b',
  caseSensitive: false,
);

// Use explicit catalog language labels. Script, address and the UI locale do
// not tell us which language someone likes to listen to.
String? languageOf(Song s) {
  final matches = _language
      .allMatches(('${s.title} ${s.album}').toLowerCase())
      .map((m) => m[0]!)
      .toSet();
  return matches.length == 1 ? matches.single : null;
}

String leadName(String credit) => credit
    .split(_contributors)
    .first
    .replaceFirst(RegExp(r'\s*[-–—]\s*topic$', caseSensitive: false), '')
    .trim();
String songId(Song s) => s.youtubeVideoId.isNotEmpty ? s.youtubeVideoId : s.downloadVideoId;
String hideKey(String artist, String title) =>
    '${artistName(artist)}\u0000${recordingTitle(title)}';
Set<String> hiddenVersions() => {
  for (final h in DislikedTracks.instance.entries) hideKey(h.artist, h.title),
};

bool usable(YouTubeVideoItem v, Set<String> blocked) =>
    validVideo.hasMatch(v.videoId) &&
    credits(v.channelTitle).isNotEmpty &&
    v.title.trim().toLowerCase() != 'unknown title' &&
    !_notMusic.hasMatch(v.title) &&
    !blocked.contains(hideKey(v.channelTitle, v.title)) &&
    RecommendationFilter.isEligibleVideo(v);

class TasteSeed {
  const TasteSeed(this.item, this.weight, this.inPeriod, this.liked);
  final YouTubeVideoItem item;
  final int weight, inPeriod;
  final bool liked;
}

class SoulTaste {
  SoulTaste({
    required this.enabled,
    required DayPart part,
    required ListeningMemory memory,
    Iterable<Song> history = const [],
    Iterable<Song> favorites = const [],
    Iterable<Song> searches = const [],
    Iterable<String> artists = const [],
    int Function(Song)? count,
  }) {
    if (!enabled) return;
    final blocked = hiddenVersions();
    for (final value in artists.take(12)) {
      final clean = value.trim();
      if (clean.isEmpty || clean.length > 90 || AiCatalogPolicy.blocksCredit(clean)) continue;
      if (artistName(clean).isNotEmpty) {
        preferred.add(clean);
        byName[artistName(clean)] = 16;
      }
    }
    final tracks = <String, Song>{};
    final liked = <String>{}, chosen = <String>{}, played = <String>{};
    void collect(Iterable<Song> source, Set<String> ids) {
      for (final s in source) {
        final id = songId(s);
        if (!validVideo.hasMatch(id) ||
            s.isLiveRadio ||
            !RecommendationFilter.allowsAutomaticSong(s) ||
            blocked.contains(recordingKey(s)) ||
            credits(s.artist).isEmpty) {
          continue;
        }
        ids.add(id);
        tracks.putIfAbsent(id, () => s);
      }
    }

    collect(history.take(160), played);
    collect(favorites.take(160), liked);
    collect(searches.take(10), chosen);
    recent.addAll(played.take(12));
    for (final row in tracks.entries) {
      final id = row.key, s = row.value;
      heard.add(recordingKey(s));
      known.add(id);
      final completed = played.contains(id) ? memory.completed(id) : 0;
      final skipped = played.contains(id) ? memory.skipped(id) : 0;
      final inPeriod = played.contains(id) ? memory.completed(id, part) : 0;
      final repeats = played.contains(id) ? ((count?.call(s) ?? 1) - 1).clamp(0, 4) : 0;
      final weight =
          (liked.contains(id) ? 12 : 0) +
          (chosen.contains(id) ? 4 : 0) +
          (played.contains(id) ? 1 : 0) +
          2 * repeats +
          6 * math.min<int>(3, completed) -
          6 * skipped;
      final keys = credits(s.artist);
      if (skipped > 0) {
        skipKeys.add(recordingKey(s));
        skipIds.add(id);
        penalties.update(keys.first, (v) => v + skipped, ifAbsent: () => skipped);
      }
      if (weight <= 0) continue;
      if (s.artistId.isNotEmpty) {
        artistIds.putIfAbsent(keys.first, () => {}).add(s.artistId);
        _add(byId, s.artistId, weight);
      }
      for (final name in keys) {
        _add(byName, name, name == keys.first ? weight : (weight + 1) ~/ 2);
      }
      if (s.albumId.isNotEmpty) _add(byAlbum, s.albumId, weight);
      if (inPeriod > 0) _add(habits, keys.first, inPeriod);
      final language = languageOf(s);
      if (language != null) _add(languages, language, weight);
      if (skipped > 0) continue;
      final v = YouTubeVideoItem(
        videoId: id,
        title: s.title,
        channelTitle: s.artist,
        album: s.album,
        albumId: s.albumId,
        artistId: s.artistId,
        duration: s.duration,
        thumbnailUrl: s.imageUrl.startsWith('https://') ? s.imageUrl : '',
        catalogAiDisclosed: s.catalogAiDisclosed,
      );
      if (usable(v, blocked)) {
        seeds.add(TasteSeed(v, weight, inPeriod, liked.contains(id)));
      }
    }
    seeds.sort(
      (a, b) => (b.weight + math.min<int>(5, b.inPeriod * 2)).compareTo(
        a.weight + math.min<int>(5, a.inPeriod * 2),
      ),
    );
  }
  final bool enabled;
  final preferred = <String>[];
  final seeds = <TasteSeed>[];
  final byId = <String, int>{}, byName = <String, int>{}, byAlbum = <String, int>{};
  final artistIds = <String, Set<String>>{};
  final languages = <String, int>{}, habits = <String, int>{}, penalties = <String, int>{};
  final known = <String>{}, heard = <String>{}, recent = <String>{};
  final skipIds = <String>{}, skipKeys = <String>{};

  void _add(Map<String, int> map, String key, int value) {
    map[key] = math.min<int>(32, (map[key] ?? 0) + value);
  }

  int affinity(Song song, List<String> names) {
    var result = byId[song.artistId] ?? 0;
    for (final name in names) {
      final ids = artistIds[name];
      if (name == names.first &&
          song.artistId.isNotEmpty &&
          ids != null &&
          !ids.contains(song.artistId)) {
        continue;
      }
      result = math.max<int>(result, byName[name] ?? 0);
    }
    return result;
  }

  List<TasteSeed> get anchors {
    final seen = <String>{};
    return [
      for (final s in seeds)
        if (seen.add(credits(s.item.channelTitle).first)) s,
    ];
  }

  bool get cold => preferred.isEmpty && seeds.isEmpty;
}
