import 'package:youtube_explode_dart/solvers.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Result of resolving a YouTube video's best available audio-only stream.
class ExtractedYouTubeAudio {
  const ExtractedYouTubeAudio({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.duration,
    required this.streamUrl,
    required this.engine,
  });

  final String videoId;
  final String title;
  final String artist;
  final Duration? duration;
  final String streamUrl;
  final String engine;
}

/// Dart extraction engine using youtube_explode_dart and its Deno EJS solver.
///
/// Deno must be installed and available on PATH on the target device/runtime.
/// The official IFrame player remains the playback fallback when extraction fails.
class YouTubeExplodeEngine {
  YoutubeExplode? _client;
  bool _closed = false;

  Future<YoutubeExplode> _getClient() async {
    if (_closed) {
      throw StateError('YouTubeExplodeEngine has been closed.');
    }
    final existing = _client;
    if (existing != null) return existing;

    final solver = await DenoEJSSolver.init();
    final client = YoutubeExplode(jsSolver: solver);
    _client = client;
    return client;
  }

  Future<ExtractedYouTubeAudio> extractAudio(String videoId) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) {
      throw ArgumentError.value(videoId, 'videoId', 'Expected an 11-character YouTube ID.');
    }

    final client = await _getClient();
    final video = await client.videos.get(videoId);
    final manifest = await client.videos.streams.getManifest(videoId);
    final audio = manifest.audioOnly.withHigestBitrate();

    return ExtractedYouTubeAudio(
      videoId: videoId,
      title: video.title,
      artist: video.author,
      duration: video.duration,
      streamUrl: audio.url.toString(),
      engine: 'youtube_explode_dart',
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _client?.close();
    _client = null;
  }
}
