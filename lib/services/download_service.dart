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
    if (supported) {
      _ready = _load();
    }
  }

  late final Future<void> _ready;

  static const MethodChannel _channel =
      MethodChannel('com.soulstream.app/local_audio');
  static const String _downloadsPref = 'downloaded_songs_v1';

  final Map<String, Song> _downloads = {};
  final Map<String, double?> _inProgress = {};
  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  List<Song> get active => List.unmodifiable(_activeSongs.values);
  final Map<String, Song> _activeSongs = {};
  double? progress(Song song) => _inProgress[song.id];

  static const _extensions = {
    'audio/mpeg': 'mp3',
    'audio/mp4': 'm4a',
    'audio/aac': 'aac',
    'audio/flac': 'flac',
    'audio/x-flac': 'flac',
    'audio/ogg': 'ogg',
    'audio/opus': 'opus',
    'audio/webm': 'webm',
    'audio/wav': 'wav',
    'audio/x-wav': 'wav',
  };

  bool canDownload(Song song) {
    final uri = Uri.tryParse(song.audioUrl);
    final host = uri?.host.toLowerCase() ?? '';
    return supported &&
        !song.isLiveRadio &&
        !song.isYouTube &&
        uri?.scheme == 'https' &&
        uri!.userInfo.isEmpty &&
        host.isNotEmpty &&
        !['youtube.com', 'youtu.be', 'googlevideo.com'].any(
          (domain) => host == domain || host.endsWith('.$domain'),
        );
  }

  List<Song> get downloads => List.unmodifiable(_downloads.values);

  bool isDownloaded(Song song) => _downloads.containsKey(song.id);
  bool isDownloading(Song song) => _inProgress.containsKey(song.id);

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
    if (!canDownload(song)) return false;
    await _ready;
    if (isDownloading(song) || isDownloaded(song)) return false;

    _inProgress[song.id] = null;
    _activeSongs[song.id] = song;
    notifyListeners();
    final client = http.Client();
    File? partial;
    try {
      const maximumBytes = 256 * 1024 * 1024;
      final dirPath = await _channel.invokeMethod<String>('getDownloadsDir');
      if (dirPath == null || dirPath.isEmpty) return false;
      final uri = Uri.parse(song.audioUrl);
      final request = http.Request('GET', uri)..followRedirects = false;
      final response =
          await client.send(request).timeout(const Duration(seconds: 15));
      final type = response.headers['content-type']
          ?.split(';')
          .first
          .trim()
          .toLowerCase();
      final length = response.contentLength;
      final suffix = uri.pathSegments.lastOrNull?.split('.').last.toLowerCase();
      final extension = _extensions[type] ??
          (type == 'application/octet-stream' &&
                  _extensions.containsValue(suffix)
              ? suffix
              : null);
      if (response.statusCode != 200 ||
          extension == null ||
          (length != null && length > maximumBytes)) {
        return false;
      }

      final filename = DateTime.now().microsecondsSinceEpoch;
      final filePath = '$dirPath${Platform.pathSeparator}$filename.$extension';
      partial = File('$filePath.part');
      final output = await partial.open(mode: FileMode.write);
      var total = 0;
      try {
        var nextUpdate = 0;
        await for (final bytes
            in response.stream.timeout(const Duration(seconds: 25))) {
          total += bytes.length;
          if (total > maximumBytes) return false;
          await output.writeFrom(bytes);
          if (length != null && length > 0 && total >= nextUpdate) {
            _inProgress[song.id] = (total / length).clamp(0, 1);
            nextUpdate = total + 262144;
            notifyListeners();
          }
        }
      } finally {
        await output.close();
      }
      if (total == 0 || (length != null && total != length)) return false;
      await partial.rename(filePath);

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
      client.close();
      if (partial != null) {
        try {
          if (await partial.exists()) await partial.delete();
        } on FileSystemException {
          // An interrupted download is never listed as playable.
        }
      }
      _inProgress.remove(song.id);
      _activeSongs.remove(song.id);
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
