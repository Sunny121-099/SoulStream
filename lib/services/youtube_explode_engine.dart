import 'package:youtube_explode_dart/solvers.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class ExtractedYouTubeAudio {
  const ExtractedYouTubeAudio({
    required this.videoId, required this.title, required this.artist,
    required this.duration, required this.streamUrl, required this.engine,
  });
  final String videoId;
  final String title;
  final String artist;
  final Duration? duration;
  final String streamUrl;
  final String engine;
}

class YouTubeExplodeEngine {
  YoutubeExplode? _client;
  bool _closed = false;
  String _engineLabel = 'youtube_explode_dart';

  Future<YoutubeExplode> _getClient() async {
    if (_closed) throw StateError('YouTubeExplodeEngine has been closed.');
    if (_client != null) return _client!;
    try {
      final solver = await DenoEJSSolver.init();
      _client = YoutubeExplode(jsSolver: solver);
      _engineLabel = 'youtube_explode_dart + Deno EJS';
    } catch (_) {
      // Android builds normally do not ship a Deno executable. The plain client
      // still resolves formats that do not require an EJS challenge.
      _client = YoutubeExplode();
      _engineLabel = 'youtube_explode_dart (without Deno EJS)';
    }
    return _client!;
  }

  Future<ExtractedYouTubeAudio> extractAudio(String videoId) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) {
      throw ArgumentError.value(videoId, 'videoId', 'Expected an 11-character YouTube ID.');
    }
    final client = await _getClient();
    final video = await client.videos.get(videoId);
    final manifest = await client.videos.streams.getManifest(videoId);
    final audio = manifest.audioOnly.withHighestBitrate();
    return ExtractedYouTubeAudio(
      videoId: videoId, title: video.title, artist: video.author,
      duration: video.duration, streamUrl: audio.url.toString(), engine: _engineLabel,
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _client?.close();
    _client = null;
  }
}