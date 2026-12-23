import 'original_recording_policy.dart';
import 'youtube_api_service.dart';

/// A request cache key, not a query rewrite. Punctuation and scripts stay intact.
String exactSongQueryKey(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String _words(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r"""[‐‑‒–—−\-_.,!?(){}\[\]:;|"'’‘“”/\\]+"""), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _artist(String value) => _words(value.replaceFirst(
    RegExp(r'(?:\s*[-–—]\s*topic|vevo)$', caseSensitive: false), ''));

String _recordingTitle(String value) => _words(value.replaceFirst(
    RegExp(r'\s*(?:\((?:official (?:audio|video)|audio|lyrics?)\)|\[(?:official (?:audio|video)|audio|lyrics?)\])\s*$',
        caseSensitive: false), ''));

bool _containsPhrase(String haystack, String needle) =>
    needle.isNotEmpty && (' $haystack ').contains(' $needle ');

bool _wantsAi(String query) => RegExp(
    r'\b(?:ai\s+(?:cover|song|music|voice|vocals?|version|remix|generated|audio)|(?:generated|made|created)\s+(?:by|with)\s+ai|suno\s+ai|udio\s+ai)\b',
).hasMatch(query);

bool _wantsAlternate(String query) =>
    RegExp(r'\b(?:cover|remix|nightcore|karaoke|sped up|slowed|acoustic cover|instrumental cover)(?:\s+version)?$')
        .hasMatch(query) ||
    OriginalRecordingPolicy.isExplicitAlternate(title: query);

int _affinity(String query, YouTubeVideoItem item) {
  if (query.isEmpty) return 0;
  final title = _recordingTitle(item.title);
  final artist = _artist(item.channelTitle);
  if (title.isNotEmpty && artist.isNotEmpty &&
      (query == '$title $artist' || query == '$artist $title')) {
    return 4;
  }
  if (title == query) return 3;
  // A complete title plus a named credited artist may include extra words.
  if (_containsPhrase(query, title) && _containsPhrase(query, artist)) return 4;
  if (_containsPhrase(title, query)) return 2;
  final searchable = '$title $artist ' + _words(item.album);
  final all = query.split(' ').every((word) => _containsPhrase(searchable, word));
  return all ? 1 : 0;
}

/// Rank only actual provider candidates in an intentional song search. A model
/// credit or version label is evidence, not proof of recording identity.
/// Keep explicit alternate/AI choices available; automatic shelves use their
/// existing stricter gates instead.
List<YouTubeVideoItem> rankExplicitSongSearch(
  String raw, Iterable<YouTubeVideoItem> items, {
  required bool preferOriginalRecordings,
}) {
  final query = _words(raw);
  final wantsAi = _wantsAi(query);
  final wantsAlternate = wantsAi || _wantsAlternate(query);
  final seen = <String>{};
  final scored = <(int, int, int, int, YouTubeVideoItem)>[];
  for (final item in items) {
    if (item.videoId.trim().isEmpty || item.title.trim().isEmpty ||
        !seen.add(item.videoId)) continue;
    final affinity = _affinity(query, item);
    final ai = item.isBlockedByCatalogPolicy;
    final alternate = OriginalRecordingPolicy.isExplicitAlternate(
        title: item.title, album: item.album);
    final evidence = OriginalRecordingPolicy.catalogEvidence(
      channel: item.channelTitle, artistId: item.artistId, albumId: item.albumId,
    );

    // Disclosed synthetic audio must not outrank a relevant genuine-looking
    // exact recording. An explicit AI query reverses this preference without
    // claiming the metadata is a definitive detector.
    final rank = wantsAi
        ? (affinity > 0 && ai ? 4 : affinity >= 2 ? 3 : affinity > 0 ? 2 : 1)
        : (affinity >= 2 && !ai ? 4 : affinity > 0 && !ai ? 3 :
            affinity > 0 && ai ? 2 : 1);
    final version = wantsAlternate
        ? (alternate || ai ? 1 : 0)
        : (affinity >= 2 || preferOriginalRecordings
            ? (alternate ? 0 : 1)
            : 0);
    final metadata = affinity >= 2 || preferOriginalRecordings ? evidence : 0;
    scored.add((rank, affinity, version, metadata, item));
  }
  // A stable comparator with the original index avoids provider duplicates
  // or equal-quality tracks jumping around on rebuild.
  final indexes = {for (var i = 0; i < scored.length; i++) scored[i].$5.videoId: i};
  scored.sort((a, b) {
    for (final value in [
      b.$1.compareTo(a.$1), b.$2.compareTo(a.$2),
      b.$3.compareTo(a.$3), b.$4.compareTo(a.$4),
    ]) {
      if (value != 0) return value;
    }
    return indexes[a.$5.videoId]!.compareTo(indexes[b.$5.videoId]!);
  });
  return scored.map((entry) => entry.$5).toList(growable: false);
}

/// A weak AI-only match must not stop an intentional immediate retry from
/// fetching the catalogue again. A credible non-AI exact result can be reused.
bool hasCredibleExactSongMatch(String query, Iterable<YouTubeVideoItem> items) {
  final normalized = _words(query);
  final wantsAi = _wantsAi(normalized);
  return items.any((item) =>
      _affinity(normalized, item) >= 2 &&
      (wantsAi ? item.isBlockedByCatalogPolicy : !item.isBlockedByCatalogPolicy));
}

/// A repeated explicit query can supplement an earlier result, but a weak or
/// incomplete provider reply must not erase an already visible recording.
/// Prefer the previous identity for duplicates, preserving selection and ties.
List<YouTubeVideoItem> mergeExactSongSearch(
  String query, Iterable<YouTubeVideoItem> previous,
  Iterable<YouTubeVideoItem> fresh, {
  required bool preferOriginalRecordings,
}) =>
    rankExplicitSongSearch(query, [...previous, ...fresh],
        preferOriginalRecordings: preferOriginalRecordings);
