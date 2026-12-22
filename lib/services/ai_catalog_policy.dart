import '../models/song.dart';

/// Always-on policy for automatically offered published music, not a detector.
/// Explicitly selected song-search results can play, but never bypass [allowsSong].
class AiCatalogPolicy {
  AiCatalogPolicy._();

  static const _reviewedRecordingIds = {'PkMkRsfTH2k', 'BH9IOx6xPgE'};
  static final _disclosedRecordingIds = <String>{};
  static final _reviewedArtist = RegExp(r'\bragal[\s_-]+ironbull\b',
      caseSensitive: false);
  static final _explicitAudio = RegExp(
    r'\bai[\s-]*(?:generated(?![\s-]*(?:visuals?|videos?|artwork|images?|thumbnails?|animation)\b)'
    r'|cover|vocals?|voice|song|music|audio|remix|version|rendition|remake|mix|track)\b'
    r'|\bgenerative[\s-]*ai\b'
    r'|\b(?:generated|made|created|composed|sung)\s+(?:by|with|using)\s+(?:ai|suno|udio)\b'
    r'|\b(?:suno|udio)[\s-]*ai\b'
    r'|\b(?:artificial intelligence|machine)[\s-]+generated[\s-]+(?:song|music|audio|vocals?)\b'
    r'|\[\s*ai\s*\]|\(\s*ai\s*\)',
    caseSensitive: false,
  );
  static final _disclosureLabel = RegExp(
    r'^(?:ai[\s-]*(?:generated|created)(?:\s+(?:content|music|audio|track|song|vocals?))?'
    r'|generative[\s-]*ai|made with ai|ai[\s-]*(?:vocals?|cover|music|audio|song|track|version)'
    r'|synthetic[\s-]+(?:audio|vocals?|music)|(?:suno|udio)[\s-]*ai)$',
    caseSensitive: false,
  );
  static String _normalized(String value) => value
      .replaceAll(RegExp(r'[‐‑‒–—−]'), '-')
      .replaceAll(RegExp(r'\bA\.I\.?', caseSensitive: false), 'AI');
  static bool _isExplicitAudio(String value) => _explicitAudio.hasMatch(_normalized(value));
  // A provider name by itself is ambiguous (e.g. Hindi title "Suno Na").
  // Require the channel's generation-service branding AND a generation label.
  static final _generatorArtist = RegExp(r'^(?:suno|udio)[\s-]+(?:beats|music|studio)$',
      caseSensitive: false);
  static final _generatedAlbum = RegExp(r'^(?:ai[\s-]*)?generated(?:\s+(?:music|songs?|tracks?))?$',
      caseSensitive: false);

  static bool blocksId(String id) =>
      _reviewedRecordingIds.contains(id) || _disclosedRecordingIds.contains(id);

  static bool blocksCredit(String credit) =>
      _reviewedArtist.hasMatch(credit) || _isExplicitAudio(credit);

  static bool blocksPublishedTrack({
    required String id,
    required String title,
    required String artist,
    String album = '',
    bool disclosed = false,
  }) {
    if (blocksId(id)) return true;
    final blocked = disclosed || _isExplicitAudio(title) || blocksCredit(artist) ||
        _isExplicitAudio(album) ||
        (_generatorArtist.hasMatch(_normalized(artist.trim())) &&
            _generatedAlbum.hasMatch(_normalized(album.trim())));
    if (blocked && id.isNotEmpty) _disclosedRecordingIds.add(id);
    return blocked;
  }

  /// Inspect only explicit disclosure fields/labels on this track, not generic
  /// descriptions, covers, channel size, or an ambiguous synthetic-video label.
  static bool recordDisclosure(String id, Map<dynamic, dynamic> item) {
    bool match(Object? value) {
      if (value is String) return _disclosureLabel.hasMatch(_normalized(value.trim()));
      if (value is List) return value.any(match);
      if (value is Map) return value.values.any(match);
      return false;
    }

    bool disclosed(Map<dynamic, dynamic> fields) {
      for (final entry in fields.entries) {
        final key = entry.key.toString().toLowerCase().replaceAll('_', '');
        switch (key) {
          case 'badges':
          case 'musicitemrendererbadges':
          case 'aidisclosure':
          case 'syntheticcontentlabel':
          case 'syntheticaudiolabel':
          case 'aigeneratedlabel':
            if (match(entry.value)) return true;
            if (key == 'aidisclosure' && entry.value is Map &&
                disclosed(entry.value as Map)) return true;
            break;
          case 'isaigenerated':
          case 'aigenerated':
          case 'isaigeneratedmusic':
          case 'isaigeneratedaudio':
          case 'issyntheticaudio':
          case 'containssyntheticaudio':
            if (entry.value == true) return true;
            break;
          case 'metadata':
          case 'musicmetadata':
          case 'audiometadata':
          case 'renderermetadata':
            if (entry.value is Map && disclosed(entry.value as Map)) return true;
            break;
        }
      }
      return false;
    }

    final blocked = disclosed(item);
    if (blocked && id.isNotEmpty) _disclosedRecordingIds.add(id);
    return blocked;
  }

  /// No user setting can disable this automatic gate. Personal local files
  /// are left alone; app-managed downloads retain optional catalog identity.
  static bool allowsSong(Song song) {
    if (song.isAsset || (song.isLocalDevice && !song.isYouTube &&
        song.downloadVideoId.isEmpty)) return true;
    return !blocksPublishedTrack(
      id: song.youtubeVideoId.isNotEmpty ? song.youtubeVideoId : song.downloadVideoId,
      title: song.title,
      artist: song.artist,
      album: song.album,
      disclosed: song.catalogAiDisclosed,
    );
  }

  /// A manual search selection is valid only in explicit playback/queue paths.
  /// History/favorites/recommendation callers must still use [allowsSong].
  static bool allowsPlayback(Song song, {bool automatic = false}) {
    return allowsSong(song) ||
        (!automatic && song.isYouTube && song.explicitSearchSelection);
  }
}
