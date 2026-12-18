import '../models/song.dart';

/// A closed allowlist of locally bundled, rights-cleared motion artwork.
/// The source scopes identifiers to avoid collisions between music providers.
class AnimatedCoverClip {
  const AnimatedCoverClip({
    required this.asset,
    required this.source,
    this.trackId = '',
    this.albumId = '',
    this.title = '',
    this.artist = '',
    this.album = '',
  });

  final String asset;
  final String source;
  final String trackId;
  final String albumId;
  final String title;
  final String artist;
  final String album;
}

class AnimatedCoverCatalog {
  const AnimatedCoverCatalog(this.clips);

  final List<AnimatedCoverClip> clips;

  // Original, purpose-made sample artwork for SoulStream's bundled audio.
  // No third-party song or album artwork is downloaded or inferred.
  static const bundled = AnimatedCoverCatalog([
    AnimatedCoverClip(
      asset: 'assets/animated_covers/sunny_horizon.webp',
      source: 'Offline Vibe Pack',
      trackId: 'offline_sunny_horizon',
      title: 'Sunny Horizon',
      artist: 'SoulStream Synth',
      album: 'Offline Vibe Pack',
    ),
    AnimatedCoverClip(
      asset: 'assets/animated_covers/rainy_window.webp',
      source: 'Offline Vibe Pack',
      trackId: 'offline_rainy_window',
      title: 'Rainy Window',
      artist: 'SoulStream Acoustic',
      album: 'Offline Vibe Pack',
    ),
    AnimatedCoverClip(
      asset: 'assets/animated_covers/cloud_drift.webp',
      source: 'Offline Vibe Pack',
      trackId: 'offline_cloud_drift',
      title: 'Cloud Drift',
      artist: 'SoulStream Chill',
      album: 'Offline Vibe Pack',
    ),
  ]);

  static String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  AnimatedCoverClip? match(Song song) {
    if (song.isLiveRadio) return null;
    final candidates = clips.where(
      (clip) =>
          clip.source == song.displaySource &&
          // Bundled samples may only match actual bundled audio.
          (clip.source != 'Offline Vibe Pack' || song.isAsset),
    );

    final tracks = candidates
        .where((clip) => clip.trackId.isNotEmpty && clip.trackId == song.id)
        .toList();
    if (tracks.isNotEmpty) return tracks.length == 1 ? tracks.single : null;

    final albums = candidates
        .where(
          (clip) => clip.albumId.isNotEmpty && clip.albumId == song.albumId,
        )
        .toList();
    if (albums.isNotEmpty) return albums.length == 1 ? albums.single : null;

    final title = _normalize(song.title);
    final artist = _normalize(song.artist);
    final album = _normalize(song.album);
    if ([title, artist, album].any(
      (value) =>
          value.isEmpty || value == 'unknown' || value.startsWith('unknown '),
    )) {
      return null;
    }
    final matches = candidates
        .where(
          (clip) =>
              _normalize(clip.title) == title &&
              _normalize(clip.artist) == artist &&
              _normalize(clip.album) == album,
        )
        .toList();
    return matches.length == 1 ? matches.single : null;
  }
}
