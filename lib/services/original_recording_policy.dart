/// Conservative metadata hints for the opt-in original-recording preference.
/// This is not an audio/identity detector: unlabeled edits may still appear.
/// Do not use these hints to deny intentional search, playback or downloads.
class OriginalRecordingPolicy {
  OriginalRecordingPolicy._();

  static final _bracketed = RegExp(r'[\[(]([^\[\]()]+)[\])]');
  static final _separator = RegExp(r'\s+(?:[-–—|]|:)\s*');
  static final _versionLabel = RegExp(
    r'^(?:'
    r'(?:[^\n]+\s+)?remix(?:es|ed)?(?:\s+version)?'
    r'|remix(?:ed)?\s+by\s+.+|cover\s+by\s+.+|cover\s+of\s+.+'
    r'|(?:acoustic|guitar|piano|vocal|instrumental|unplugged)\s+cover'
    r'|cover(?:\s+(?:song|version|album))?'
    r'|(?:super\s+|ultra\s+)?slowed(?:\s*(?:\+|&|and|x)?\s*reverb)?'
    r'|(?:sped|speed)\s*up(?:\s+version)?|nightcore(?:\s+version)?'
    r'|reverb\s+version|karaoke(?:\s+version)?'
    r')$', caseSensitive: false,
  );
  // The explicit phrases below are conventional upload/version disclosures,
  // not just the occurrence of words such as "cover" in a song title.
  static final _strongPhrase = RegExp(
    r'\b(?:slowed\s*(?:\+|&|and|x)\s*reverb|'
    r'(?:acoustic|guitar|piano|vocal|instrumental)\s+cover|'
    r'(?:cover|remix)\s+(?:by|version)\b)\b', caseSensitive: false,
  );
  static final _terminalVersion = RegExp(
    r'\S+\s+(?:remix|slowed(?:\s+version)?|sped\s*up|nightcore)\s*$',
    caseSensitive: false,
  );
  static final _officialChannel = RegExp(r'(?:\s*[-–—]\s*topic|vevo)$',
      caseSensitive: false);

  static bool _disclosed(String raw, {bool album = false}) {
    final value = raw.trim();
    if (value.isEmpty) return false;
    if (_strongPhrase.hasMatch(value) || _terminalVersion.hasMatch(value)) {
      return true;
    }
    for (final match in _bracketed.allMatches(value)) {
      final label = match.group(1)!.trim();
      if (_versionLabel.hasMatch(label)) return true;
    }
    final parts = value.split(_separator);
    if (parts.length > 1 && parts.skip(1).any((label) =>
        _versionLabel.hasMatch(label.trim()))) {
      return true;
    }
    // An album explicitly labeled a remix/cover version is meaningful, but
    // an ordinary track titled simply "Cover" or "Remix" is ambiguous.
    return album && _versionLabel.hasMatch(value);
  }

  static bool isExplicitAlternate({required String title, String album = ''}) =>
      _disclosed(title) || _disclosed(album, album: true);

  /// Stable ranking evidence only. Even an official artist can release a
  /// remix; explicit version labels are screened separately. A channel's
  /// size, artwork or a claim of "official" alone is not proof of identity.
  static int catalogEvidence({required String channel, required String artistId,
    required String albumId}) {
    final artist = artistId.trim().isNotEmpty;
    final album = albumId.trim().isNotEmpty;
    if (artist && album) return 2;
    return artist || album || _officialChannel.hasMatch(channel.trim()) ? 1 : 0;
  }
}
