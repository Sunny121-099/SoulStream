import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'browser_audio_files_stub.dart'
    if (dart.library.js_interop) 'browser_audio_files_web.dart';
import '../models/song.dart';

class LocalAudioScanResult {
  final List<Song> songs;
  final bool permissionDenied;

  const LocalAudioScanResult({
    this.songs = const [],
    this.permissionDenied = false,
  });
}

/// Scans audio tracks stored on the Android device via MediaStore MethodChannel.
class LocalAudioService {
  static const MethodChannel _channel = MethodChannel('com.soulstream.app/local_audio');

  Future<LocalAudioScanResult> scanDeviceMusic({bool requestAgain = false}) async {
    if (kIsWeb) {
      return LocalAudioScanResult(songs: requestAgain
          ? await chooseBrowserAudioFiles() : currentBrowserAudioFiles());
    }
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('scanLocalAudio', {
        'localMusic': true,
        'requestAgain': requestAgain,
      });
      if (raw == null) return const LocalAudioScanResult();

      final List<Song> songs = [];
      for (final item in raw) {
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString();
        final audioUrl = (item['audioUrl'] ?? '').toString();
        if (id.isEmpty || audioUrl.isEmpty) continue;

        songs.add(Song(
          id: id,
          title: (item['title'] ?? 'Unknown Track').toString(),
          artist: (item['artist'] ?? 'Unknown Artist').toString(),
          album: (item['album'] ?? 'Device Music').toString(),
          imageUrl: (item['imageUrl'] ?? '').toString(),
          audioUrl: audioUrl,
          duration: Duration(
            milliseconds: (item['durationMs'] as num?)?.toInt() ?? 0,
          ),
          sourceName: 'Device Music',
        ));
      }
      return LocalAudioScanResult(songs: songs);
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        return const LocalAudioScanResult(permissionDenied: true);
      }
      return const LocalAudioScanResult();
    } catch (_) {
      return const LocalAudioScanResult();
    }
  }
}
