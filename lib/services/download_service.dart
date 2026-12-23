import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';
import 'ai_catalog_policy.dart';
import 'analytics_events.dart';
import 'analytics_runtime.dart';
import 'audio_sources.dart';
import 'catalog_audio_download.dart';
import 'diagnostics.dart';
import 'download_lyrics_store.dart';
import 'download_audio_inspection.dart';
import 'youtube_public_client.dart';

/// An available lower-quality file, not a prediction of what might exist.
/// A provider-reported bitrate is not a local measurement.
class DownloadFallbackOffer {
  const DownloadFallbackOffer(this.codec, {this.reportedBitrate, this.staged = false});
  final String codec;
  final int? reportedBitrate;
  final bool staged;
  String get quality => reportedBitrate == null
      ? codec
      : reportedBitrate! > 120000 ? 'High' : 'Low';
  String get description => [
    if (quality != codec) quality,
    codec,
    if (reportedBitrate != null) '${(reportedBitrate! / 1000).round()} kbps (source reported)',
  ].join(' · ');
}

typedef ConfirmDownloadFallback = Future<bool> Function(DownloadFallbackOffer);

/// Downloads permitted audio streams locally for offline playback with metadata.
class DownloadService extends ChangeNotifier {
  static final DownloadService _instance = DownloadService._internal();
  factory DownloadService() => _instance;

  DownloadService._internal() {
    if (supported) _ready = _load();
  }

  @visibleForTesting
  DownloadService.forTesting() : this._internal();

  Future<void> _ready = Future.value();
  Future<void> get ready => _ready;

  static const MethodChannel _channel =
      MethodChannel('com.soulstream.app/local_audio');
  static const String _downloadsPref = 'downloaded_songs_v1';
  static const String _wifiOnlyPref = 'download_wifi_only_v1';
  static const String _downloadLikedPref = 'download_liked_songs_v1';
  static const String _saveToStoragePref = 'download_save_to_storage_device_v1';
  bool _wifiOnly = false;
  bool _downloadLiked = false;
  bool _saveToStorageDevice = false;
  bool _storageChoiceSaving = false;
  int _storageChoiceRevision = 0;
  bool get wifiOnly => _wifiOnly;
  bool get downloadLiked => _downloadLiked;
  bool get saveToStorageDevice => _saveToStorageDevice;
  bool get storageChoiceSaving => _storageChoiceSaving;

  final Map<String, Song> _downloads = {};
  final Map<String, String> _downloadIdsByVideo = {};
  final _coverReads = <String, Future<Uint8List?>>{};
  final Map<String, double?> _inProgress = {};
  final Map<String, int> _downloadBytes = {};
  final Map<String, int> _downloadRate = {};
  final Set<String> _saving = {};
  final Set<String> _awaitingQuality = {};
  // Capture this choice when a download starts. Toggling it affects new
  // downloads only, not transfers already underway or saved recordings.
  final Set<String> _publishOnCompletion = {};
  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  List<Song> get active => List.unmodifiable(_activeSongs.values);
  final Map<String, Song> _activeSongs = {};
  double? progress(Song song) => _inProgress[song.id];
  String downloadStatus(Song song) {
    if (isDownloaded(song) && !isDownloading(song)) return 'Downloaded · 100%';
    if (_awaitingQuality.contains(song.id)) return 'Choose audio quality…';
    if (_saving.contains(song.id)) return 'Saving…';
    final fraction = progress(song);
    if (fraction != null) return 'Downloading ${(fraction * 100).floor()}%';
    final bytes = _downloadBytes[song.id] ?? 0;
    if (bytes >= 1024 * 1024) {
      return 'Downloading ${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
    }
    if (bytes >= 1024) return 'Downloading ${bytes ~/ 1024} KiB';
    if (bytes > 0) return 'Downloading $bytes B';
    return 'Preparing…';
  }

  String? downloadRateLabel(Song song) {
    final rate = _downloadRate[song.id];
    if (rate == null || _saving.contains(song.id)) return null;
    if (rate >= 1024 * 1024) return '${(rate / (1024 * 1024)).toStringAsFixed(1)} MiB/s';
    return '${(rate / 1024).toStringAsFixed(1)} KiB/s';
  }

  void _resetTransferProgress(Song song) {
    _inProgress[song.id] = null;
    _downloadBytes.remove(song.id);
    _downloadRate.remove(song.id);
    _saving.remove(song.id);
    notifyListeners();
  }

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

  Song? downloadedSongForLyrics(Song song) => downloadedSongFor(song);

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

  Future<void> setSaveToStorageDevice(bool value) async {
    // This setting must not wait for a potentially long offline-library scan.
    // Disable repeat taps while the small preference write is in progress.
    if (_storageChoiceSaving || _saveToStorageDevice == value) return;
    _storageChoiceSaving = true;
    _storageChoiceRevision++;
    if (!value) _saveToStorageDevice = false; // Stop new public saves promptly.
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool(_saveToStoragePref, value)) {
        throw StateError('Could not save download storage preference');
      }
      _saveToStorageDevice = value;
    } catch (_) {
      _saveToStorageDevice = false;
      rethrow;
    } finally {
      _storageChoiceSaving = false;
      notifyListeners();
    }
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
    final storageRevision = _storageChoiceRevision;
    try {
      final prefs = await SharedPreferences.getInstance();
      _wifiOnly = prefs.getBool(_wifiOnlyPref) ?? false;
      _downloadLiked = prefs.getBool(_downloadLikedPref) ?? false;
      // A late library initialization must not overwrite a newer explicit
      // storage choice made while its preferences were loading.
      if (_storageChoiceRevision == storageRevision) {
        _saveToStorageDevice = prefs.getBool(_saveToStoragePref) ?? false;
      }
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
      unawaited(_recoverPublishedCovers());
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

  Future<void> _recoverPublishedCovers() async {
    // Never move or export existing downloads automatically. An older public
    // download can still recover its missing private cover as before.
    for (final track in downloads) {
      if (track.audioUrl.startsWith('content://') && track.localCoverUri.isEmpty) {
        await _recoverCover(track);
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

  Future<Song> _withPrivateCover(Song song) async {
    final fallback = _fallbackArtwork(song);
    if (song.imageUrl.isEmpty && fallback.isEmpty) return song;
    try {
      final uri = await _channel.invokeMethod<String>('recoverDownloadCover', {
        'audio': song.audioUrl,
        'artwork': song.imageUrl,
        'fallback': fallback,
      });
      if (uri != null) {
        return Song.fromJson({...song.toJson(), 'localCoverUri': uri});
      }
    } catch (_) {
      // A failed optional artwork lookup does not invalidate saved audio.
    }
    return song;
  }

  Future<void> _deletePrivateCover(Song song) async {
    if (song.localCoverUri.isEmpty) return;
    _coverReads.remove(song.localCoverUri);
    try {
      await _channel.invokeMethod<void>('deleteSharedDownload', {
        'uris': [song.localCoverUri],
      });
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
        'quality': song.localAudioQualityLabel,
        'qualityWarning': song.localAudioQualityWarning,
        'source': song.sourceName,
        'recordingVideoId': song.downloadVideoId,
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
  Future<bool> downloadSong(Song song,
      {ConfirmDownloadFallback? confirmLowerQuality}) {
    if (song.isYouTubeMusic) {
      return downloadMusicTrack(song, confirmLowerQuality: confirmLowerQuality);
    }
    if (!canDownload(song)) return Future.value(false);
    return _download(song, (dir) async {
      final sources = AudioSources.instance;
      await sources.ready;
      return _saveAudio(song, Uri.parse(song.audioUrl), dir,
          losslessOnly: sources.downloadQuality == AudioQuality.lossless,
          confirmLowerQuality: confirmLowerQuality);
    });
  }

  Future<bool> downloadMusicTrack(Song song,
      {ConfirmDownloadFallback? confirmLowerQuality}) async {
    if (!supported || !song.isYouTubeMusic || !AiCatalogPolicy.allowsSong(song)) {
      return false;
    }
    return _download(song, (dir) async {
      final sources = AudioSources.instance;
      await sources.ready;
      final quality = sources.downloadQuality;
      await for (final audio in sources.candidates(song, quality,
          lookupBudget: const Duration(seconds: 6), strictRecording: true)) {
        if (!_canDownloadUri(audio.uri)) continue;
        if (await _saveAudio(song, audio.uri, dir, provider: audio,
            losslessOnly: quality == AudioQuality.lossless)) {
          return true;
        }
      }
      if (quality == AudioQuality.lossless) {
        // Automatic liked-song downloads have no UI confirmation and must
        // never silently select a lower quality.
        if (confirmLowerQuality == null) return false;
        _resetTransferProgress(song);
        return _offerMusicFallback(song, dir, confirmLowerQuality);
      }
      final lowQuality = quality == AudioQuality.low;
      _resetTransferProgress(song);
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

  Future<bool> _confirmFallback(Song song, DownloadFallbackOffer offer,
      ConfirmDownloadFallback? callback) async {
    if (callback == null) return false;
    _awaitingQuality.add(song.id);
    _inProgress[song.id] = null;
    notifyListeners();
    try {
      return await callback(offer);
    } finally {
      _awaitingQuality.remove(song.id);
      notifyListeners();
    }
  }

  String _directCodec(ResolvedAudio audio) {
    final codec = audio.codec?.toLowerCase() ?? '';
    return switch (codec) {
      'opus' => 'Opus',
      'vorbis' => 'Vorbis',
      _ when codec.startsWith('mp4a') || codec == 'aac' => 'AAC',
      _ => '',
    };
  }

  // Resolve a concrete available lower-quality result *before* asking. A
  // confirmed transfer attempts that candidate once, never silently reselects
  // a different format or rewrites the saved Lossless preference.
  Future<bool> _offerMusicFallback(Song song, String dir,
      ConfirmDownloadFallback callback) async {
    ResolvedAudio? direct;
    try {
      direct = await resolveYouTubeFormat(song.youtubeVideoId);
    } catch (_) {}
    if (direct != null && isGoogleAudioUrl(direct.uri)) {
      final codec = _directCodec(direct);
      if (codec.isNotEmpty) {
        if (!await _confirmFallback(song,
            DownloadFallbackOffer(codec, reportedBitrate: direct.bitrate), callback)) {
          return false;
        }
        return _saveAudio(song, direct.uri, dir, provider: (
          uri: direct.uri, source: 'YouTube Music', codec: codec,
          bitrate: direct.bitrate, bitDepth: null, sampleRate: null,
        ));
      }
    }
    // The existing unencrypted catalog AAC path is a separate availability
    // check. Resolve the actual playlist, not a guessed High/Low label.
    try {
      final catalog = await resolveCatalogAudio(song.youtubeVideoId);
      if (!isGoogleAudioUrl(catalog.uri) || _directCodec(catalog) != 'AAC') return false;
      final client = http.Client();
      final List<Uri> segments;
      try {
        segments = (await readCatalogPlaylist(client, catalog.uri)).segments;
      } finally {
        client.close();
      }
      if (!await _confirmFallback(song,
          DownloadFallbackOffer('AAC', reportedBitrate: catalog.bitrate), callback)) {
        return false;
      }
      return await _saveAudio(song, Uri(), dir,
          provider: (uri: Uri(), source: 'YouTube Music', codec: 'AAC',
            bitrate: catalog.bitrate, bitDepth: null, sampleRate: null),
          media: http.StreamedResponse(
            _readConfirmedSegments(segments), 200,
            headers: {'content-type': 'audio/aac'}));
    } catch (_) {
      return false;
    }
  }

  Stream<List<int>> _readConfirmedSegments(List<Uri> segments) async* {
    final client = http.Client();
    try {
      await for (final bytes in readCatalogSegments(client, segments)) {
        yield stripPackedAacMetadata(bytes);
      }
    } finally {
      client.close();
    }
  }

  Future<bool> _saveDirectMusic(Song song, String dir,
      {required bool lowQuality}) async {
    try {
      final audio = await resolveYouTubeFormat(song.youtubeVideoId,
          lowQuality: lowQuality);
      final uri = audio.uri;
      if (!isGoogleAudioUrl(uri)) return false;
      final format = _directCodec(audio);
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
    if (isDownloading(song) || isDownloaded(song)) return false;
    _inProgress[song.id] = null;
    _activeSongs[song.id] = song;
    notifyListeners();
    final analytics = AnalyticsRuntime.instance.start(AnalyticsOperation.download);
    var success = false;
    try {
      await _ready;
      if (isDownloaded(song) || (_wifiOnly && !await isOnWifi())) return false;
      final publish = _saveToStorageDevice;
      if (publish) _publishOnCompletion.add(song.id);
      final dir = await _channel.invokeMethod<String>('getDownloadsDir',
          {'appOnly': !publish});
      final saved = dir != null && dir.isNotEmpty && await transfer(dir);
      if (!saved) Diagnostics.record(DiagnosticEvent.download);
      if (saved) {
        final downloaded = _downloads[song.id];
        if (downloaded != null) {
          unawaited(DownloadLyricsStore.instance.prefetch(downloaded,
              stillDownloaded: () => _downloads[song.id]?.id == downloaded.id));
        }
      }
      success = saved;
      return saved;
    } catch (_) {
      Diagnostics.record(DiagnosticEvent.download);
      return false;
    } finally {
      analytics?.finish(success: success, failure: success ? null : AnalyticsFailure.unknown);
      _inProgress.remove(song.id);
      _downloadBytes.remove(song.id);
      _downloadRate.remove(song.id);
      _saving.remove(song.id);
      _awaitingQuality.remove(song.id);
      _activeSongs.remove(song.id);
      _publishOnCompletion.remove(song.id);
      notifyListeners();
    }
  }

  Future<bool> _saveAudio(Song song, Uri uri, String dirPath,
      {ProviderAudio? provider, http.StreamedResponse? media,
       bool losslessOnly = false, ConfirmDownloadFallback? confirmLowerQuality}) async {
    _resetTransferProgress(song);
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

      var lowerConfirmed = false;
      // For an explicit direct URL, a known lossy response type can prompt
      // before the transfer. Ambiguous M4A must be inspected before publishing.
      if (losslessOnly && !const {'flac', 'wav', 'm4a'}.contains(extension)) {
        lowerConfirmed = await _confirmFallback(song,
            DownloadFallbackOffer(extension.toUpperCase()), confirmLowerQuality);
        if (!lowerConfirmed) return false;
      }
      final filename = DateTime.now().microsecondsSinceEpoch;
      final filePath = '$dirPath${Platform.pathSeparator}$filename.$extension';
      partial = File('$filePath.part');
      final output = await partial.open(mode: FileMode.write);
      var total = 0;
      try {
        final pending = BytesBuilder(copy: false);
        final updates = Stopwatch()..start();
        final transferClock = Stopwatch()..start();
        if (length != null && length > 0) {
          _inProgress[song.id] = 0;
          notifyListeners();
        }
        await for (final bytes
            in response.stream.timeout(const Duration(seconds: 25))) {
          total += bytes.length;
          if (total > maximumBytes ||
              (length != null && total > length)) {
            return false;
          }
          pending.add(bytes);
          if (pending.length >= 128 * 1024) {
            await output.writeFrom(pending.takeBytes());
          }
          if ((_downloadBytes[song.id] ?? 0) == 0 ||
              updates.elapsedMilliseconds >= 250) {
            _downloadBytes[song.id] = total;
            if (transferClock.elapsedMilliseconds >= 250) {
              _downloadRate[song.id] =
                  (total * 1000 / transferClock.elapsedMilliseconds).round();
            }
            if (length != null && length > 0) {
              _inProgress[song.id] = (total / length).clamp(0.0, .99);
            }
            updates.reset();
            notifyListeners();
          }
        }
        if (pending.isNotEmpty) await output.writeFrom(pending.takeBytes());
      } finally {
        await output.close();
      }
      if (total == 0 || (length != null && total != length)) return false;
      _saving.add(song.id);
      _inProgress[song.id] = null;
      notifyListeners();
      final inspection = await inspectDownloadedAudio(partial, extension);
      if (inspection == null) return false;
      if (provider != null &&
          const {'FLAC', 'ALAC', 'WAV'}.contains(provider.codec)) {
        if (inspection.codec != provider.codec ||
            (provider.bitDepth != null && inspection.bitDepth != null &&
                provider.bitDepth != inspection.bitDepth) ||
            (provider.sampleRate != null && inspection.sampleRate != null &&
                provider.sampleRate != inspection.sampleRate) ||
            (inspection.duration != null && song.duration > Duration.zero &&
             (inspection.duration! - song.duration).inMilliseconds.abs() > 2000)) {
          return false;
        }
      }
      if (losslessOnly && !inspection.lossless && !lowerConfirmed) {
        if (!await _confirmFallback(song,
            DownloadFallbackOffer(inspection.codec, staged: true),
            confirmLowerQuality)) return false;
      }
      _downloadBytes[song.id] = total;
      _saving.add(song.id);
      _inProgress[song.id] = null;
      notifyListeners();
      await partial.rename(filePath);

      final staged = Song(
        id: song.id,
        title: song.title,
        artist: song.artist,
        album: song.album,
        albumId: song.albumId,
        artistId: song.artistId,
        imageUrl: song.imageUrl,
        audioUrl: filePath,
        duration: song.duration,
        moodTag: song.moodTag,
        sourceName: provider?.source ?? 'Downloaded Offline',
        localAudioFormat: inspection.codec,
        localAudioBitDepth: inspection.bitDepth,
        localAudioBitrate: inspection.bitrate,
        localAudioSampleRate: inspection.sampleRate,
        localAudioQualityLabel: inspection.label,
        localAudioQualityWarning: inspection.warning,
        downloadVideoId: _videoIdentity(song) ?? '',
      );
      final exported = _publishOnCompletion.contains(song.id)
          ? await _publish(staged)
          : null;
      final saved = exported ?? await _withPrivateCover(staged);
      _downloads[song.id] = saved;
      _indexDownloadVideos();
      if (await _save()) {
        if (exported != null) await _deleteStagingFile(filePath);
      } else {
        _downloads.remove(song.id);
        _indexDownloadVideos();
        if (exported != null) {
          await _deletePublicFiles(exported);
        } else {
          await _deletePrivateCover(saved);
        }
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

  Future<void> removeDownload(Song song) async {
    final saved = downloadedSongFor(song);
    final existing = saved == null ? null : _downloads.remove(saved.id);
    _indexDownloadVideos();
    if (existing != null) {
      unawaited(DownloadLyricsStore.instance.remove(existing));
      if (existing.audioUrl.startsWith('content://')) {
        await _deletePublicFiles(existing);
      } else {
        await _deleteStagingFile(existing.audioUrl);
        await _deletePrivateCover(existing);
      }
      await _save();
      notifyListeners();
    }
  }
}
