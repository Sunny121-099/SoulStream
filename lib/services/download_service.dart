import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';

/// Downloads permitted audio streams locally for offline playback with metadata.
class DownloadService extends ChangeNotifier {
  static final DownloadService _instance = DownloadService._internal();
  factory DownloadService() => _instance;

  DownloadService._internal() {
    _load();
  }

  static const MethodChannel _channel = MethodChannel('com.soulstream.app/local_audio');
  static const String _downloadsPref = 'downloaded_songs_v1';

  final Map<String, Song> _downloads = {};
  final Set<String> _inProgress = {};

  List<Song> get downloads => List.unmodifiable(_downloads.values);

  bool isDownloaded(Song song) => _downloads.containsKey(song.id);
  bool isDownloading(Song song) => _inProgress.contains(song.id);

  String? resolveLocalPath(Song song) => _downloads[song.id]?.audioUrl;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_downloadsPref);
      if (raw == null) return;
      final List list = jsonDecode(raw);
      for (final item in list) {
        final s = Song.fromJson(Map<String, dynamic>.from(item as Map));
        if (s.audioUrl.isNotEmpty && File(s.audioUrl).existsSync()) {
          _downloads[s.id] = s;
        }
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _downloadsPref,
        jsonEncode(_downloads.values.map((s) => s.toJson()).toList()),
      );
    } catch (_) {}
  }

  /// Downloads [song] into app-private music storage and saves metadata.
  Future<bool> downloadSong(Song song) async {
    if (song.isAsset || song.isLiveRadio || song.isYouTube || song.isLocalDevice) {
      return false;
    }
    if (_inProgress.contains(song.id) || _downloads.containsKey(song.id)) {
      return true;
    }

    _inProgress.add(song.id);
    notifyListeners();

    try {
      final dirPath = await _channel.invokeMethod<String>('getDownloadsDir');
      if (dirPath == null || dirPath.isEmpty) {
        return false;
      }

      final resp = await http
          .get(Uri.parse(song.audioUrl), headers: {'User-Agent': 'SoulStream/1.0'})
          .timeout(const Duration(seconds: 45));
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
        return false;
      }

      final safeId = song.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final filePath = '$dirPath${Platform.pathSeparator}$safeId.mp3';
      await File(filePath).writeAsBytes(resp.bodyBytes, flush: true);

      _downloads[song.id] = Song(
        id: song.id,
        title: song.title,
        artist: song.artist,
        album: song.album,
        imageUrl: song.imageUrl,
        audioUrl: filePath,
        duration: song.duration,
        moodTag: song.moodTag,
        sourceName: 'Downloaded Offline',
      );
      await _save();
      return true;
    } catch (_) {
      return false;
    } finally {
      _inProgress.remove(song.id);
      notifyListeners();
    }
  }

  Future<void> removeDownload(Song song) async {
    final existing = _downloads.remove(song.id);
    if (existing != null) {
      try {
        final file = File(existing.audioUrl);
        if (file.existsSync()) {
          await file.delete();
        }
      } catch (_) {}
      await _save();
      notifyListeners();
    }
  }
}
