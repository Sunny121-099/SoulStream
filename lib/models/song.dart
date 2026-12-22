/// Represents an audio track, live radio stream, YouTube video, or bundled asset.
class Song {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String albumId;
  final String artistId;
  final String imageUrl;
  final String audioUrl;
  final Duration duration;
  final String moodTag;
  final String sourceName;
  final bool isLiveRadio;
  final String youtubeVideoId;
  final String localCoverUri;
  final String localDetailsUri;
  final String localAudioFormat;
  /// Measured file metadata for new downloads, not provider quality claims.
  final int? localAudioBitDepth;
  final int? localAudioBitrate;
  final int? localAudioSampleRate;
  final String localAudioQualityLabel;
  final String localAudioQualityWarning;
  /// Exact source video identity for offline files; does not change playback type.
  final String downloadVideoId;
  /// Provider disclosure retained independently of metadata and process cache.
  final bool catalogAiDisclosed;
  /// Only set by the explicit song-search UI, never automatic catalog picks.
  final bool explicitSearchSelection;

  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    this.albumId = '',
    this.artistId = '',
    required this.imageUrl,
    required this.audioUrl,
    required this.duration,
    this.moodTag = '',
    this.sourceName = '',
    this.isLiveRadio = false,
    this.youtubeVideoId = '',
    this.localCoverUri = '',
    this.localDetailsUri = '',
    this.localAudioFormat = '',
    this.localAudioBitDepth,
    this.localAudioBitrate,
    this.localAudioSampleRate,
    this.localAudioQualityLabel = '',
    this.localAudioQualityWarning = '',
    this.downloadVideoId = '',
    this.catalogAiDisclosed = false,
    this.explicitSearchSelection = false,
  });

  /// Returns true when [audioUrl] points to a bundled Flutter asset.
  bool get isAsset => audioUrl.startsWith('assets/');

  /// Returns true when [audioUrl] points to an Android MediaStore content URI.
  bool get isLocalDevice =>
      audioUrl.startsWith('content://') || audioUrl.startsWith('/');

  /// Returns true when this track plays via the Official YouTube IFrame Player.
  bool get isYouTube => youtubeVideoId.isNotEmpty;

  bool get isYouTubeMusic =>
      isYouTube && Uri.tryParse(audioUrl)?.host == 'music.youtube.com';

  String get displaySource {
    if (sourceName.isNotEmpty) return sourceName;
    if (isYouTube) return 'YouTube Official';
    if (isLocalDevice) return 'Device Music';
    if (isLiveRadio) return 'Live Radio';
    if (isAsset) return 'Offline Vibe Pack';
    if (audioUrl.contains('audius')) return 'Audius Full Stream';
    if (audioUrl.contains('apple.com')) return 'iTunes Preview';
    return 'Stream';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        if (albumId.isNotEmpty) 'albumId': albumId,
        if (artistId.isNotEmpty) 'artistId': artistId,
        'imageUrl': imageUrl,
        'audioUrl': audioUrl,
        'duration': duration.inMilliseconds,
        'moodTag': moodTag,
        'sourceName': sourceName,
        'isLiveRadio': isLiveRadio,
        'youtubeVideoId': youtubeVideoId,
        if (downloadVideoId.isNotEmpty) 'downloadVideoId': downloadVideoId,
        if (catalogAiDisclosed) 'catalogAiDisclosed': true,
        if (explicitSearchSelection) 'explicitSearchSelection': true,
        if (localCoverUri.isNotEmpty) 'localCoverUri': localCoverUri,
        if (localDetailsUri.isNotEmpty) 'localDetailsUri': localDetailsUri,
        if (localAudioFormat.isNotEmpty) 'localAudioFormat': localAudioFormat,
        if (localAudioBitDepth != null) 'localAudioBitDepth': localAudioBitDepth,
        if (localAudioBitrate != null) 'localAudioBitrate': localAudioBitrate,
        if (localAudioSampleRate != null) 'localAudioSampleRate': localAudioSampleRate,
        if (localAudioQualityLabel.isNotEmpty) 'localAudioQualityLabel': localAudioQualityLabel,
        if (localAudioQualityWarning.isNotEmpty) 'localAudioQualityWarning': localAudioQualityWarning,
      };

  factory Song.fromJson(Map<String, dynamic> json) => Song(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? 'Unknown Title').toString(),
        artist: (json['artist'] ?? 'Unknown Artist').toString(),
        album: (json['album'] ?? '').toString(),
        albumId: (json['albumId'] ?? '').toString(),
        artistId: (json['artistId'] ?? '').toString(),
        imageUrl: (json['imageUrl'] ?? '').toString(),
        audioUrl: (json['audioUrl'] ?? '').toString(),
        duration:
            Duration(milliseconds: (json['duration'] as num?)?.toInt() ?? 0),
        moodTag: (json['moodTag'] ?? '').toString(),
        sourceName: (json['sourceName'] ?? '').toString(),
        isLiveRadio: json['isLiveRadio'] == true,
        youtubeVideoId: (json['youtubeVideoId'] ?? '').toString(),
        localCoverUri: (json['localCoverUri'] ?? '').toString(),
        localDetailsUri: (json['localDetailsUri'] ?? '').toString(),
        localAudioFormat: (json['localAudioFormat'] ?? '').toString(),
        localAudioBitDepth: json['localAudioBitDepth'] is int ? json['localAudioBitDepth'] as int : null,
        localAudioBitrate: json['localAudioBitrate'] is int ? json['localAudioBitrate'] as int : null,
        localAudioSampleRate: json['localAudioSampleRate'] is int ? json['localAudioSampleRate'] as int : null,
        localAudioQualityLabel: (json['localAudioQualityLabel'] ?? '').toString(),
        localAudioQualityWarning: (json['localAudioQualityWarning'] ?? '').toString(),
        downloadVideoId: (json['downloadVideoId'] ?? '').toString(),
        catalogAiDisclosed: json['catalogAiDisclosed'] == true,
        explicitSearchSelection: json['explicitSearchSelection'] == true,
      );
}
