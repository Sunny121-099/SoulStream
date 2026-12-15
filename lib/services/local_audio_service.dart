import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';

class LocalAudioScanResult {
  final List<Song> songs;
  final List<Song> allSongs;
  final Map<String, int> folders;
  final bool permissionDenied;

  const LocalAudioScanResult({
    this.songs = const [],
    this.allSongs = const [],
    this.folders = const {},
    this.permissionDenied = false,
  });
}

/// Scans audio tracks stored on the Android device via MediaStore MethodChannel.
class LocalAudioService {
  static const MethodChannel _channel = MethodChannel('com.soulstream.app/local_audio');
  static const String _excludedFoldersKey = 'local_music_excluded_folders_v1';

  Future<Set<String>> getExcludedFolders() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_excludedFoldersKey) ?? const [];
    return list.where((e) => e.trim().isNotEmpty).toSet();
  }

  /// Hides [folder] from SoulStream's library view without deleting any files on disk.
  Future<void> excludeFolder(String folder) async {
    final normalized = folder.trim();
    if (normalized.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final current = (prefs.getStringList(_excludedFoldersKey) ?? const []).toSet();
    if (current.add(normalized)) {
      await prefs.setStringList(_excludedFoldersKey, current.toList()..sort());
    }
  }

  Future<void> restoreFolder(String folder) async {
    final normalized = folder.trim();
    if (normalized.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final current = (prefs.getStringList(_excludedFoldersKey) ?? const []).toSet();
    if (current.remove(normalized)) {
      await prefs.setStringList(_excludedFoldersKey, current.toList()..sort());
    }
  }

  Future<LocalAudioScanResult> scanDeviceMusic() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('scanLocalAudio');
      if (raw == null) return const LocalAudioScanResult();

      final excluded = await getExcludedFolders();
      final List<Song> allSongs = [];
      final List<Song> songs = [];
      final Map<String, int> folders = {};

      for (final item in raw) {
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString();
        final audioUrl = (item['audioUrl'] ?? '').toString();
        if (id.isEmpty || audioUrl.isEmpty) continue;

        final folderPath = (item['folderPath'] ?? '').toString().trim();
        if (folderPath.isNotEmpty) {
          folders[folderPath] = (folders[folderPath] ?? 0) + 1;
        }

        final song = Song(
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
        );
        allSongs.add(song);

        if (folderPath.isEmpty || !excluded.contains(folderPath)) {
          songs.add(song);
        }
      }
      return LocalAudioScanResult(
        songs: songs,
        allSongs: allSongs,
        folders: folders,
      );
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
