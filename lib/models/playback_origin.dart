enum OriginType { quickPicks, search, playlist, catalogPlaylist, catalogMix, album, artist, mix }

/// The source of the active queue. Display names never determine routing.
class PlaybackOrigin {
  const PlaybackOrigin(this.type, this.id, {this.name = '', this.mode = ''});

  final OriginType type;
  final String id;
  final String name;
  final String mode;

  String get label => switch (type) {
    OriginType.quickPicks => 'Back to Quick Picks',
    OriginType.search => 'Back to search results',
    OriginType.playlist || OriginType.catalogPlaylist => 'Open playlist',
    OriginType.album => 'Open album',
    OriginType.artist => 'Open artist',
    OriginType.mix || OriginType.catalogMix => 'Open mix',
  };

  bool get valid {
    if (id.trim().isEmpty) return false;
    return switch (type) {
      OriginType.album => id.startsWith('MPRE') && name.isNotEmpty,
      OriginType.artist => id.startsWith('UC') && name.isNotEmpty,
      OriginType.catalogPlaylist || OriginType.catalogMix => id.startsWith('VL') && name.isNotEmpty,
      OriginType.search => const {'song', 'activity', 'mood'}.contains(mode),
      _ => true,
    };
  }

  Map<String, String> toJson() => {
    'type': type.name, 'id': id, if (name.isNotEmpty) 'name': name,
    if (mode.isNotEmpty) 'mode': mode,
  };

  static PlaybackOrigin? read(Object? raw) {
    if (raw is! Map || raw['id'] is! String) return null;
    final kind = OriginType.values.asNameMap()[raw['type']];
    if (kind == null) return null;
    final result = PlaybackOrigin(kind, raw['id'] as String,
      name: raw['name'] is String ? raw['name'] as String : '',
      mode: raw['mode'] is String ? raw['mode'] as String : '');
    return result.valid ? result : null;
  }
}
