import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';
import 'ai_catalog_policy.dart';
import 'audio_sources.dart';
import 'catalog_audio_download.dart';
import 'diagnostics.dart';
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
  static const String _wifiOnlyPref = 'download_wifi_only_v1';
  static const String _downloadLikedPref = 'download_liked_songs_v1';
  bool _wifiOnly = false;
  bool _downloadLiked = false;
  bool get wifiOnly => _wifiOnly;
  bool get downloadLiked => _downloadLiked;

  final Map<String, Song> _downloads = {};
  final Map<String, String> _downloadIdsByVideo = {};
  final _coverReads = <String, Future<Uint8List?>>{};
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
        AiCatalogPolicy.allowsSong(song) &&
        !song.isLiveRadio &&
        !song.isYouTube &&
        _canDownloadUri(Uri.tryParse(song.audioUrl));
  }

  bool canSaveTrack(Song song) =>
      supported && AiCatalogPolicy.allowsSong(song) &&
      (song.isYouTubeMusic || canDownload(song));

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

  List<Song> get downloads => List.unmodifiable(_downloads.values.where(AiCatalogPolicy.allowsSong));

  /// Only exact IDs are used. Legacy downloads used yt_<videoId>, while
  /// newly saved files also retain the source identity independently.
  static final _exactVideoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
  static final _legacyVideoId = RegExp(r'^yt_([A-Za-z0-9_-]{11})$');

  String? _videoIdentity(Song song) {
    final explicit = song.downloadVideoId.isNotEmpty
        ? song.downloadVideoId
        : song.youtubeVideoId;
    if (_exactVideoId.hasMatch(explicit)) return explicit;
    return _legacyVideoId.firstMatch(song.id)?.group(1);
  }

  void _indexDownloadVideos() {
    _downloadIdsByVideo.clear();
    for (final entry in _downloads.entries) {
      final video = _videoIdentity(entry.value);
      if (video != null) _downloadIdsByVideo.putIfAbsent(video, () => entry.key);
    }
  }

  Song? downloadedSongFor(Song song) {
    final video = _videoIdentity(song);
    final exact = _downloads[song.id];
    if (exact != null) {
      final savedVideo = _videoIdentity(exact);
      if (video == null || savedVideo == null || video == savedVideo) return exact;
    }
    if (video == null) return null;
    return _downloads[_downloadIdsByVideo[video]];
  }

  bool isDownloaded(Song song) => downloadedSongFor(song) != null;
  bool isDownloading(Song song) => _inProgress.containsKey(song.id);

  String? resolveLocalPath(Song song) => downloadedSongFor(song)?.audioUrl;

  Future<void> setWifiOnly(bool value) async {
    if (_wifiOnly == value) return;
    _wifiOnly = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_wifiOnlyPref, value);
    } catch (_) {}
  }

  Future<void> setDownloadLiked(bool value) async {
    if (_downloadLiked == value) return;
    _downloadLiked = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_downloadLikedPref, value);
    } catch (_) {}
  }

  Future<bool> isOnWifi() async {
    if (!supported) return true;
    try {
      return await _channel.invokeMethod<bool>('isOnWifi') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _wifiOnly = prefs.getBool(_wifiOnlyPref) ?? false;
      _downloadLiked = prefs.getBool(_downloadLikedPref) ?? false;
      notifyListeners();
      final raw = prefs.getString(_downloadsPref);
      if (raw == null) return;
      final List list = jsonDecode(raw);
      for (final item in list) {
        final s = Song.fromJson(Map<String, dynamic>.from(item as Map));
        if (await _localFileExists(s.audioUrl)) {
          _downloads[s.id] = s;
        }
      }
      _indexDownloadVideos();
      notifyListeners();
      unawaited(_exportExistingDownloads());
    } catch (_) {}
  }

  Future<bool> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(
        _downloadsPref,
        jsonEncode(_downloads.values.map((s) => s.toJson()).toList()),
      );
    } catch (_) {
      return false;
    }
  }

  Future<bool> _localFileExists(String path) async {
    if (!path.startsWith('content://')) {
      return path.isNotEmpty && await File(path).exists();
    }
    try {
      return await _channel
              .invokeMethod<bool>('sharedDownloadExists', {'uri': path}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _exportExistingDownloads() async {
    for (final track in downloads) {
      if (track.audioUrl.startsWith('content://')) {
        if (track.localCoverUri.isEmpty) await _recoverCover(track);
        continue;
      }
      final exported = await _publish(track);
      if (exported == null) continue;
      if (!identical(_downloads[track.id], track)) {
        await _deletePublicFiles(exported);
        continue;
      }
      _downloads[track.id] = exported;
      if (await _save()) {
        await _deleteStagingFile(track.audioUrl);
        notifyListeners();
      } else if (identical(_downloads[track.id], exported)) {
        _downloads[track.id] = track;
        await _deletePublicFiles(exported);
      }
    }
  }

  String _fallbackArtwork(Song song) {
    final id = RegExp(r'^yt_([A-Za-z0-9_-]{11})$').firstMatch(song.id)?.group(1);
    return id == null ? '' : 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
  }

  Future<void> _recoverCover(Song song) async {
    try {
      final uri = await _channel.invokeMethod<String>('recoverDownloadCover', {
        'audio': song.audioUrl,
        'artwork': song.imageUrl,
        'fallback': _fallbackArtwork(song),
      });
      if (uri == null) return;
      if (!identical(_downloads[song.id], song)) {
        await _channel.invokeMethod<void>('deleteSharedDownload', {'uris': [uri]});
        return;
      }
      final updated = Song.fromJson({...song.toJson(), 'localCoverUri': uri});
      _downloads[song.id] = updated;
      if (await _save()) {
        notifyListeners();
      } else if (identical(_downloads[song.id], updated)) {
        _downloads[song.id] = song;
        await _channel.invokeMethod<void>('deleteSharedDownload', {'uris': [uri]});
      }
    } catch (_) {}
  }

  Future<Song?> _publish(Song song) async {
    try {
      final entries =
          await _channel.invokeMapMethod<String, String>('publishDownload', {
        'path': song.audioUrl,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'artwork': song.imageUrl,
        'fallback': _fallbackArtwork(song),
      });
      final uri = entries?['audio'];
      if (uri == null) return null;
      return Song.fromJson({
        ...song.toJson(),
        'audioUrl': uri,
        'localCoverUri': entries?['cover'],
        'localDetailsUri': entries?['details'],
        'localAudioFormat': song.localAudioFormat.isNotEmpty
            ? song.localAudioFormat
            : song.audioUrl.split('.').last.toUpperCase(),
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> _deleteStagingFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // The published copy is already available.
    }
  }

  List<String> _publicFiles(Song song) => [
        song.audioUrl,
        if (song.localCoverUri.isNotEmpty) song.localCoverUri,
        if (song.localDetailsUri.isNotEmpty) song.localDetailsUri,
      ];

  Future<void> _deletePublicFiles(Song song) async {
    _coverReads.remove(song.localCoverUri);
    try {
      await _channel.invokeMethod<void>(
          'deleteSharedDownload', {'uris': _publicFiles(song)});
    } catch (_) {}
  }

  Future<Uint8List?> artworkFor(String uri, {bool refresh = false}) {
    if (refresh) _coverReads.remove(uri);
    if (_coverReads.length >= 24 && !_coverReads.containsKey(uri)) {
      _coverReads.remove(_coverReads.keys.first);
    }
    return _coverReads.putIfAbsent(uri, () async {
      try {
        return await _channel
            .invokeMethod<Uint8List>('readSharedCover', {'uri': uri});
      } catch (_) {
        return null;
      }
    });
  }

  Future<bool> shareDownload(Song song) async {
    try {
      final saved = downloadedSongFor(song);
      if (saved == null || !saved.audioUrl.startsWith('content://')) {
        return false;
      }
      await _channel.invokeMethod<void>('shareDownload', {
        'uris': _publicFiles(saved),
        'title': saved.title,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Downloads [song] into app-private music storage and saves metadata.
  Future<bool> downloadSong(Song song) {
    if (song.isYouTubeMusic) return downloadMusicTrack(song);
    if (!canDownload(song)) return Future.value(false);
    return _download(
        song, (dir) => _saveAudio(song, Uri.parse(song.audioUrl), dir));
  }

  Future<bool> downloadMusicTrack(Song song) async {
    if (!supported || !song.isYouTubeMusic || !AiCatalogPolicy.allowsSong(song)) {
      return false;
    }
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
      if (await _saveDirectMusic(song, dir, lowQuality: lowQuality)) {
        return true;
      }
      final audio = readCatalogAac(song.youtubeVideoId, lowQuality: lowQuality);
      return _saveAudio(song, Uri(), dir,
          provider: (
            uri: Uri(),
            source: 'YouTube Music',
            codec: 'AAC',
            bitrate: null,
            bitDepth: null,
            sampleRate: null
          ),
          media: http.StreamedResponse(audio, 200,
              headers: {'content-type': 'audio/aac'}));
    });
  }

  Future<bool> _saveDirectMusic(Song song, String dir,
      {required bool lowQuality}) async {
    try {
      final audio = await resolveYouTubeFormat(song.youtubeVideoId,
          lowQuality: lowQuality);
      final uri = audio.uri;
      if (!isGoogleAudioUrl(uri)) return false;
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
    } catch (_) {
      return false;
    }
  }

  Future<bool> _download(
      Song song, Future<bool> Function(String) transfer) async {
    await _ready;
    if (isDownloading(song) || isDownloaded(song)) return false;
    if (_wifiOnly && !await isOnWifi()) return false;

    _inProgress[song.id] = null;
    _activeSongs[song.id] = song;
    notifyListeners();
    try {
      final dir = await _channel.invokeMethod<String>('getDownloadsDir');
      final saved = dir != null && dir.isNotEmpty && await transfer(dir);
      if (!saved) Diagnostics.record(DiagnosticEvent.download);
      return saved;
    } catch (_) {
      Diagnostics.record(DiagnosticEvent.download);
      return false;
    } finally {
      _inProgress.remove(song.id);
      _activeSongs.remove(song.id);
      notifyListeners();
    }
  }

  Future<bool> _saveAudio(Song song, Uri uri, String dirPath,
      {ProviderAudio? provider, http.StreamedResponse? media}) async {
    final client = http.Client();
    File? partial;
    try {
      const maximumBytes = 256 * 1024 * 1024;
      final response = media ??
          await client
              .send(
                http.Request('GET', uri)..followRedirects = false,
              )
              .timeout(const Duration(seconds: 15));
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

      final staged = Song(
        id: song.id,
        title: song.title,
        artist: song.artist,
        album: song.album,
        imageUrl: song.imageUrl,
        audioUrl: filePath,
        duration: song.duration,
        moodTag: song.moodTag,
        sourceName: provider?.source ?? 'Downloaded Offline',
        localAudioFormat: provider?.codec ?? extension.toUpperCase(),
        downloadVideoId: _videoIdentity(song) ?? '',
      );
      final exported = await _publish(staged);
      _downloads[song.id] = exported ?? staged;
      _indexDownloadVideos();
      if (await _save()) {
        if (exported != null) await _deleteStagingFile(filePath);
      } else {
        _downloads.remove(song.id);
        _indexDownloadVideos();
        if (exported != null) await _deletePublicFiles(exported);
        await _deleteStagingFile(filePath);
        return false;
      }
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
    final saved = downloadedSongFor(song);
    final existing = saved == null ? null : _downloads.remove(saved.id);
    _indexDownloadVideos();
    if (existing != null) {
      if (existing.audioUrl.startsWith('content://')) {
        await _deletePublicFiles(existing);
      } else {
        await _deleteStagingFile(existing.audioUrl);
      }
      await _save();
      notifyListeners();
    }
  }
}
