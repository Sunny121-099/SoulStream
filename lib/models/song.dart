/// Represents an audio track from a remote source or bundled asset.
class Song {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String imageUrl;
  final String audioUrl;
  final Duration duration;
  final String moodTag;
  final String sourceName;

  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.imageUrl,
    required this.audioUrl,
    required this.duration,
    this.moodTag = '',
    this.sourceName = '',
  });

  /// Returns true when [audioUrl] points to a bundled Flutter asset.
  bool get isAsset => audioUrl.startsWith('assets/');

  String get displaySource {
    if (sourceName.isNotEmpty) return sourceName;
    if (isAsset) return 'Offline Vibe Pack';
    if (audioUrl.contains('audius')) return 'Audius Stream';
    if (audioUrl.contains('apple.com')) return 'iTunes Preview';
    return 'Stream';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'imageUrl': imageUrl,
        'audioUrl': audioUrl,
        'duration': duration.inMilliseconds,
        'moodTag': moodTag,
        'sourceName': sourceName,
      };

  factory Song.fromJson(Map<String, dynamic> json) => Song(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? 'Unknown Title').toString(),
        artist: (json['artist'] ?? 'Unknown Artist').toString(),
        album: (json['album'] ?? '').toString(),
        imageUrl: (json['imageUrl'] ?? '').toString(),
        audioUrl: (json['audioUrl'] ?? '').toString(),
        duration: Duration(milliseconds: (json['duration'] as num?)?.toInt() ?? 0),
        moodTag: (json['moodTag'] ?? '').toString(),
        sourceName: (json['sourceName'] ?? '').toString(),
      );
}
