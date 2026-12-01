import 'package:flutter/services.dart';
import '../models/song.dart';
import 'youtube_explode_engine.dart';

class YouTubeExtractionResult {
  const YouTubeExtractionResult({required this.song, required this.engine});
  final Song song;
  final String engine;
}

/// Tries Dart extraction first, then Android NewPipeExtractor, then InnerTubeX.
class YouTubeExtractionService {
  static const MethodChannel _channel = MethodChannel('com.soulstream.app/local_audio');
  final YouTubeExplodeEngine _dartEngine = YouTubeExplodeEngine();

  Future<YouTubeExtractionResult> extractAudio({
    required String videoId, required String title, required String artist,
    required String imageUrl,
  }) async {
    final errors = <String>[];
    try {
      final result = await _dartEngine.extractAudio(videoId).timeout(const Duration(seconds: 25));
      return YouTubeExtractionResult(
        engine: result.engine,
        song: Song(
          id: 'yt_extract_$videoId', title: result.title, artist: result.artist,
          album: 'YouTube', imageUrl: imageUrl, audioUrl: result.streamUrl,
          duration: result.duration ?? Duration.zero, sourceName: result.engine,
          isEphemeralStream: true,
        ),
      );
    } catch (error) { errors.add('youtube_explode_dart: $error'); }

    try {
      final data = await _channel.invokeMapMethod<String, dynamic>(
        'extractWithNewPipe', {'videoId': videoId},
      ).timeout(const Duration(seconds: 30));
      if (data != null && data['audioUrl'] is String) {
        return _fromNative(data, videoId, title, artist, imageUrl);
      }
    } catch (error) { errors.add('NewPipeExtractor: $error'); }

    try {
      final data = await _channel.invokeMapMethod<String, dynamic>(
        'extractWithInnerTube', {'videoId': videoId},
      ).timeout(const Duration(seconds: 35));
      if (data != null && data['audioUrl'] is String) {
        return _fromNative(data, videoId, title, artist, imageUrl);
      }
    } catch (error) { errors.add('InnerTubeX: $error'); }

    throw StateError('All YouTube extraction engines failed. ${errors.join(' | ')}');
  }

  YouTubeExtractionResult _fromNative(
    Map<String, dynamic> data, String videoId, String fallbackTitle,
    String fallbackArtist, String imageUrl,
  ) {
    final engine = (data['engine'] ?? 'Native extractor').toString();
    final headersRaw = data['headers'];
    final headers = headersRaw is Map
        ? headersRaw.map((key, value) => MapEntry(key.toString(), value.toString()))
        : const <String, String>{};
    final durationMs = (data['durationMs'] as num?)?.toInt() ?? 0;
    return YouTubeExtractionResult(
      engine: engine,
      song: Song(
        id: 'yt_extract_$videoId',
        title: (data['title'] ?? fallbackTitle).toString(),
        artist: (data['artist'] ?? fallbackArtist).toString(),
        album: 'YouTube', imageUrl: imageUrl,
        audioUrl: data['audioUrl'].toString(),
        duration: Duration(milliseconds: durationMs),
        sourceName: engine, streamHeaders: headers, isEphemeralStream: true,
      ),
    );
  }

  Future<void> dispose() => _dartEngine.close();
}