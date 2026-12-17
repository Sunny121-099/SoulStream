import '../models/song.dart';

/// Applies to SoulStream’s catalog, not to unrelated recommendations heuristics.
/// These signals are disclosures and reviewed reports, not a detector.
class AiCatalogPolicy {
  AiCatalogPolicy._();

  static const _reviewedRecordingIds = {'PkMkRsfTH2k', 'BH9IOx6xPgE'};
  static final _disclosedRecordingIds = <String>{};
  static final _reviewedArtist = RegExp(r'\bragal[\s_-]+ironbull\b',
      caseSensitive: false);
  static final _explicitAudio = RegExp(
    r'\bai[\s-]*(?:generated|cover|vocals?|voice|song|music|remix)\b'
    r'|\bgenerative[\s-]*ai\b'
    r'|\b(?:generated|made|created)\s+(?:by|with|using)\s+(?:ai|suno|udio)\b'
    r'|\[\s*ai\s*\]|\(\s*ai\s*\)',
    caseSensitive: false,
  );
  static final _disclosureLabel = RegExp(
    r'^(?:ai[\s-]*generated(?:\s+(?:content|music|audio|track|song))?'
    r'|generative[\s-]*ai|made with ai|ai vocals)$',
    caseSensitive: false,
  );

  static bool blocksId(String id) =>
      _reviewedRecordingIds.contains(id) || _disclosedRecordingIds.contains(id);

  static bool blocksCredit(String credit) =>
      _reviewedArtist.hasMatch(credit) || _explicitAudio.hasMatch(credit);

  static bool blocksPublishedTrack({
    required String id,
    required String title,
    required String artist,
    String album = '',
  }) {
    if (blocksId(id)) return true;
    final blocked = _explicitAudio.hasMatch(title) || blocksCredit(artist) ||
        _explicitAudio.hasMatch(album);
    if (blocked && id.isNotEmpty) _disclosedRecordingIds.add(id);
    return blocked;
  }

  /// Inspect only badge and disclosure fields, never covers, genre, or channel size.
  static bool recordDisclosure(String id, Map<dynamic, dynamic> item) {
    bool match(Object? value) {
      if (value is String) return _disclosureLabel.hasMatch(value.trim());
      if (value is List) return value.any(match);
      if (value is Map) return value.values.any(match);
      return false;
    }

    final blocked = match(item['badges']) || match(item['musicItemRendererBadges']) ||
        match(item['aiDisclosure']) || match(item['syntheticContentLabel']);
    if (blocked && id.isNotEmpty) _disclosedRecordingIds.add(id);
    return blocked;
  }

  static bool allowsSong(Song song) {
    if (song.isAsset || (song.isLocalDevice && !song.isYouTube)) return true;
    // Do not store opaque app identifiers as provider video IDs.
    return !blocksPublishedTrack(
      id: song.youtubeVideoId,
      title: song.title,
      artist: song.artist,
      album: song.album,
    );
  }
}
