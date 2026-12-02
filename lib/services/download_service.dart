import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';
import 'audio_sources.dart';
import 'youtube_public_client.dart';

/// Downloads permitted audio streams locally for offline playback with metadata.
class DownloadService extends ChangeNotifier {
  static final DownloadService _instance = DownloadService._internal();
  factory DownloadService() => _instance;

  DownloadService._internal() {
    if (supported) _ready = _load();
  }

  Future<void> _ready = Future.value();
  Future<void> get ready => _ready;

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
    'audio/x-m4a': 'm4a',
    'audio/alac': 'm4a',
    'audio/aac': 'aac',
    'audio/flac': 'flac',
    'audio/x-flac': 'flac',
    'audio/ogg': 'ogg',
    'audio/opus': 'opus',
    'audio/webm': 'webm',
    'audio/wav': 'wav',
    'audio/x-wav': 'wav',
    'audio/vnd.wave': 'wav',
  };

  bool canDownload(Song song) {
    return supported &&
        !song.isLiveRadio &&
        !song.isYouTube &&
        _canDownloadUri(Uri.tryParse(song.audioUrl));
  }

  bool canSaveTrack(Song song) =>
      supported && (song.isYouTubeMusic || canDownload(song));

  bool _canDownloadUri(Uri? uri) {
    final host = uri?.host.toLowerCase() ?? '';
    return uri?.scheme == 'https' &&
        uri!.userInfo.isEmpty &&
        host.isNotEmpty &&
        !['youtube.com', 'youtube-nocookie.com', 'youtu.be', 'googlevideo.com']
            .any(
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
  Future<bool> downloadSong(Song song) {
    if (song.isYouTubeMusic) return downloadMusicTrack(song);
    if (!canDownload(song)) return Future.value(false);
    return _download(
        song, (dir) => _saveAudio(song, Uri.parse(song.audioUrl), dir));
  }

  Future<bool> downloadMusicTrack(Song song) async {
    if (!supported || !song.isYouTubeMusic) return false;
    final sources = AudioSources.instance;
    await sources.ready;
    return _download(song, (dir) async {
      final quality = sources.downloadQuality;
      await for (final audio in sources.candidates(song, quality,
          lookupBudget: const Duration(seconds: 6))) {
        if (!_canDownloadUri(audio.uri)) continue;
        _inProgress[song.id] = null;
        notifyListeners();
        if (await _saveAudio(song, audio.uri, dir, provider: audio)) {
          return true;
        }
      }
      final lowQuality = quality == AudioQuality.low;
      final audio = await resolveYouTubeFormat(song.youtubeVideoId,
          lowQuality: lowQuality);
      final uri = audio.uri;
      if (uri.scheme != 'https' ||
          !uri.host.endsWith('.googlevideo.com') ||
          uri.userInfo.isNotEmpty ||
          uri.hasPort) {
        return false;
      }
      final codec = audio.codec?.toLowerCase() ?? '';
      final format = switch (codec) {
        'opus' => 'Opus',
        'vorbis' => 'Vorbis',
        _ when codec.startsWith('mp4a') || codec == 'aac' => 'AAC',
        _ => '',
      };
      if (format.isEmpty) return false;
      final saved = await _saveAudio(song, uri, dir, provider: (
        uri: uri,
        source: 'YouTube Music',
        codec: format,
        bitrate: audio.bitrate,
        bitDepth: null,
        sampleRate: null,
      ));
      if (!saved) {
        forgetYouTubeFormat(song.youtubeVideoId, lowQuality: lowQuality);
      }
      return saved;
    });
  }

  Future<bool> _download(
      Song song, Future<bool> Function(String) transfer) async {
    await _ready;
    if (isDownloading(song) || isDownloaded(song)) return false;

    _inProgress[song.id] = null;
    _activeSongs[song.id] = song;
    notifyListeners();
    try {
      final dir = await _channel.invokeMethod<String>('getDownloadsDir');
      return dir != null && dir.isNotEmpty && await transfer(dir);
    } catch (_) {
      return false;
    } finally {
      _inProgress.remove(song.id);
      _activeSongs.remove(song.id);
      notifyListeners();
    }
  }

  Future<bool> _saveAudio(Song song, Uri uri, String dirPath,
      {ProviderAudio? provider}) async {
    final client = http.Client();
    File? partial;
    try {
      const maximumBytes = 256 * 1024 * 1024;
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
      final expected = switch (provider?.codec) {
        'FLAC' => const ['flac'],
        'ALAC' => const ['m4a'],
        'WAV' => const ['wav'],
        'AAC' => const ['m4a', 'aac'],
        'MP3' => const ['mp3'],
        'Opus' => const ['webm', 'ogg', 'opus', 'm4a'],
        'Vorbis' => const ['webm', 'ogg'],
        _ => const <String>[],
      };
      final extension = _extensions[type] ??
          (type == 'application/octet-stream'
              ? (expected.firstOrNull ??
                  (_extensions.containsValue(suffix) ? suffix : null))
              : null);
      if (response.statusCode != 200 ||
          extension == null ||
          (expected.isNotEmpty && !expected.contains(extension)) ||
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
      if (provider != null) {
        final sample = await partial.open();
        try {
          if (!_validAudioHeader(extension, await sample.read(12))) {
            return false;
          }
        } finally {
          await sample.close();
        }
      }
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
        sourceName: provider?.source ?? 'Downloaded Offline',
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
    }
  }

  bool _validAudioHeader(String extension, List<int> header) {
    bool has(List<int> bytes, [int offset = 0]) =>
        header.length >= offset + bytes.length &&
        listEquals(header.sublist(offset, offset + bytes.length), bytes);
    return switch (extension) {
      'flac' => has('fLaC'.codeUnits),
      'wav' => has('RIFF'.codeUnits) && has('WAVE'.codeUnits, 8),
      'm4a' => has('ftyp'.codeUnits, 4),
      'webm' => has(const [0x1a, 0x45, 0xdf, 0xa3]),
      'ogg' || 'opus' => has('OggS'.codeUnits),
      'aac' || 'mp3' => has('ID3'.codeUnits) ||
          (header.length >= 2 && header[0] == 0xff && header[1] & 0xe0 == 0xe0),
      _ => false,
    };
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
