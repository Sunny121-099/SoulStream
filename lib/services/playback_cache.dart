import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import 'audio_sources.dart';
import 'catalog_audio_download.dart';

/// Private, automatically evicted copies of tracks that have played.
class PlaybackCache extends ChangeNotifier {
  PlaybackCache() {
    ready = _load();
  }

  static final instance = PlaybackCache();
  static const limitsMb = [0, 128, 256, 512, 1024, 2048];
  static const _limitKey = 'audio_cache_limit_mb';
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  static final _entryName = RegExp(r'^[0-9a-f]{64}(\.part)?$');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  late final Future<void> ready;
  Directory? _directory;
  int _limitMb = 512;
  int get limitMb => _limitMb;
  int get usedBytes => _entries.values.fold(0, (sum, entry) => sum + entry.bytes);
  int get cachedCount => _entries.length;
  int get _limitBytes => _limitMb * 1024 * 1024;
  final _entries = <String, _CacheEntry>{};
  final _queued = <String>{};
  Future<void> _writes = Future.value();
  Uri? _inUse;

  Future<void> _load() async {
    if (!supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_limitKey);
      if (saved != null && limitsMb.contains(saved)) _limitMb = saved;
      final path = await _channel.invokeMethod<String>('getPlaybackCacheDir');
      if (path == null || path.isEmpty) return;
      final directory = await Directory(path).create(recursive: true);
      _directory = directory;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final name =
            entity.uri.pathSegments.where((part) => part.isNotEmpty).last;
        if (!_entryName.hasMatch(name)) continue;
        final entry = name.endsWith('.part') ? null : await _readEntry(entity);
        if (entry == null) {
          await _delete(entity);
        } else {
          _entries[name] = entry;
        }
      }
      await _makeRoom(0);
    } catch (_) {
      // Playback can continue from the original source if storage is unavailable.
    } finally {
      notifyListeners();
    }
  }

  Future<void> setLimitMb(int value) async {
    await ready;
    if (_limitMb == value || !limitsMb.contains(value)) return;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setInt(_limitKey, value)) return;
    _limitMb = value;
    notifyListeners();
    await _enqueue(() async => _makeRoom(0));
  }

  Future<int> clearAll() async {
    await ready;
    var freed = 0;
    await _enqueue(() async {
      final keys = _entries.keys.toList();
      for (final key in keys) {
        final entry = _entries[key];
        if (entry == null || entry.audio.uri == _inUse) continue;
        if (await _delete(entry.directory)) {
          freed += entry.bytes;
          _entries.remove(key);
        }
      }
    });
    notifyListeners();
    return freed;
  }

  Future<ProviderAudio?> find(Song song, String variant) async {
    if (song.isLiveRadio) return null;
    final entry = await _findComplete(_key(song, variant));
    if (entry == null) return null;
    entry.lastUsed = DateTime.now();
    unawaited(_touch(entry));
    return entry.audio;
  }

  /// The warmer must not resolve a remote URL for audio already on disk.
  /// Unlike [find], this probe does not change eviction order.
  Future<bool> hasCompleteVideo(String videoId, String variant) async {
    if (videoId.isEmpty) return false;
    return await _findComplete(_keyForId(videoId, variant)) != null;
  }

  Future<_CacheEntry?> _findComplete(String key) async {
    await ready;
    if (_limitMb == 0) return null;
    final entry = _entries[key];
    if (entry == null) return null;
    final complete = await _isComplete(entry);
    if (!identical(_entries[key], entry) || _limitMb == 0) return null;
    if (!complete) {
      discard(entry.audio.uri);
      return null;
    }
    return entry;
  }

  Future<bool> _isComplete(_CacheEntry entry) async {
    try {
      final audio = File.fromUri(entry.audio.uri);
      final audioBytes = await audio.length();
      if (audioBytes <= 0) return false;
      if (!entry.audio.uri.path.endsWith('/track.m3u8')) {
        return audioBytes == entry.bytes;
      }
      // A stored playlist consists only of sequential, local AAC segments.
      if (audioBytes > entry.bytes || audioBytes > 1024 * 1024) return false;
      final lines = await audio.readAsLines();
      if (!lines.contains('#EXT-X-ENDLIST')) return false;
      var bytes = audioBytes;
      var index = 0;
      for (final rawLine in lines) {
        final line = rawLine.trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        if (index >= 400 || line != 'segment-$index.aac') return false;
        index++;
        final size = await File.fromUri(entry.audio.uri.resolve(line)).length();
        if (size <= 0) return false;
        bytes += size;
        if (bytes > entry.bytes) return false;
      }
      return index > 0 && bytes == entry.bytes;
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
  }

  void keepInUse(Uri? uri) {
    if (_inUse == uri) return;
    _inUse = uri;
    unawaited(_enqueue(() async => _makeRoom(0)));
  }

  void discard(Uri uri) {
    final match = _entries.entries
        .where((entry) => entry.value.audio.uri == uri)
        .firstOrNull;
    if (match == null) return;
    _entries.remove(match.key);
    unawaited(_enqueue(() async => _delete(match.value.directory)));
  }

  Future<void> remember(Song song, String variant, ProviderAudio audio) async {
    if (!supported ||
        song.isLiveRadio ||
        audio.uri.scheme != 'https' ||
        audio.uri.userInfo.isNotEmpty ||
        audio.uri.host.isEmpty) {
      return;
    }
    final playedAt = DateTime.now();
    await ready;
    final directory = _directory;
    if (directory == null || _limitMb == 0) return;
    final key = _key(song, variant);
    if (_entries.containsKey(key)) return;
    if (!_queued.add(key)) {
      await _writes;
      return;
    }

    await _enqueue(() async {
      try {
        if (_limitMb > 0) await _store(directory, key, audio, playedAt);
      } finally {
        _queued.remove(key);
      }
    });
  }

  String _key(Song song, String variant) {
    final id = song.isYouTubeMusic ? song.youtubeVideoId : song.audioUrl;
    return _keyForId(id, variant);
  }

  String _keyForId(String id, String variant) =>
      sha256.convert(utf8.encode('$variant\n$id')).toString();

  Future<void> _enqueue(Future<void> Function() operation) {
    _writes = _writes.then((_) async {
      try {
        await operation();
      } catch (_) {
        // The cache is optional and must never fail playback.
      }
    });
    return _writes;
  }

  Future<void> _store(
    Directory root,
    String key,
    ProviderAudio audio,
    DateTime playedAt,
  ) async {
    final partial = Directory.fromUri(root.uri.resolve('$key.part/'));
    final client = http.Client();
    try {
      await partial.create();
      final isHls = audio.uri.path.toLowerCase().endsWith('.m3u8');
      final file = isHls ? 'track.m3u8' : 'track.audio';
      var bytes = 0;
      Future<void> reserve(int count) async {
        bytes += count;
        if (!await _makeRoom(bytes)) {
          throw const FileSystemException(
              'Audio exceeds available cache space');
        }
      }

      if (isHls) {
        final playlist = await readCatalogPlaylist(client, audio.uri);
        var index = 0;
        await for (final segment
            in readCatalogSegments(client, playlist.segments)) {
          stripPackedAacMetadata(segment);
          await reserve(segment.length);
          await File.fromUri(partial.uri.resolve('segment-${index++}.aac'))
              .writeAsBytes(segment);
        }
        final manifest = utf8.encode(playlist.manifest);
        await reserve(manifest.length);
        await File.fromUri(partial.uri.resolve(file)).writeAsBytes(manifest);
      } else {
        final request = http.Request('GET', audio.uri)..followRedirects = false;
        final response =
            await client.send(request).timeout(const Duration(seconds: 12));
        final length = response.contentLength;
        final type =
            response.headers['content-type']?.split(';').first.toLowerCase();
        if (response.statusCode != 200 ||
            (length != null && length > _limitBytes) ||
            (type != null &&
                !type.startsWith('audio/') &&
                type != 'application/octet-stream' &&
                type != 'video/webm' &&
                type != 'video/mp4')) {
          return;
        }
        final output = await File.fromUri(partial.uri.resolve(file))
            .open(mode: FileMode.write);
        try {
          await for (final chunk
              in response.stream.timeout(const Duration(seconds: 15))) {
            await reserve(chunk.length);
            await output.writeFrom(chunk);
          }
        } finally {
          await output.close();
        }
        if (bytes == 0 || (length != null && bytes != length)) return;
      }

      final metadata = File.fromUri(partial.uri.resolve('entry.json'));
      await metadata.writeAsString(jsonEncode({
        'file': file,
        'bytes': bytes,
        'source': audio.source,
        'codec': audio.codec,
        'bitrate': audio.bitrate,
        'bitDepth': audio.bitDepth,
        'sampleRate': audio.sampleRate,
      }));
      await metadata.setLastModified(playedAt);
      if (!await _makeRoom(bytes)) return;
      final destination = Directory.fromUri(root.uri.resolve('$key/'));
      await partial.rename(destination.path);
      final entry = await _readEntry(destination);
      if (entry != null) _entries[key] = entry;
    } finally {
      client.close();
      await _delete(partial);
    }
  }

  Future<bool> _makeRoom(int bytes) async {
    if (bytes > _limitBytes) return false;
    var total =
        bytes + _entries.values.fold(0, (sum, entry) => sum + entry.bytes);
    if (total <= _limitBytes) return true;
    final oldest = _entries.entries.toList()
      ..sort((a, b) => a.value.lastUsed.compareTo(b.value.lastUsed));
    for (final entry in oldest) {
      if (entry.value.audio.uri == _inUse) continue;
      if (await _delete(entry.value.directory)) {
        _entries.remove(entry.key);
        total -= entry.value.bytes;
      }
      if (total <= _limitBytes) return true;
    }
    return false;
  }

  Future<_CacheEntry?> _readEntry(Directory directory) async {
    try {
      final metadata = File.fromUri(directory.uri.resolve('entry.json'));
      final data =
          jsonDecode(await metadata.readAsString()) as Map<String, dynamic>;
      final file = data['file'];
      final bytes = data['bytes'];
      if ((file != 'track.audio' && file != 'track.m3u8') ||
          bytes is! int ||
          bytes <= 0) {
        return null;
      }
      final uri = directory.uri.resolve(file as String);
      if (!await File.fromUri(uri).exists()) return null;
      return _CacheEntry(
        directory: directory,
        bytes: bytes,
        lastUsed: await metadata.lastModified(),
        audio: (
          uri: uri,
          source: data['source'] as String,
          codec: data['codec'] as String,
          bitrate: data['bitrate'] as int?,
          bitDepth: data['bitDepth'] as int?,
          sampleRate: data['sampleRate'] as int?,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _touch(_CacheEntry entry) async {
    try {
      await File.fromUri(entry.directory.uri.resolve('entry.json'))
          .setLastModified(entry.lastUsed);
    } on FileSystemException {
      // Android may have cleared the cache while the app was idle.
    }
  }

  Future<bool> _delete(Directory directory) async {
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
      return true;
    } on FileSystemException {
      return false;
    }
  }
}

class _CacheEntry {
  _CacheEntry({
    required this.directory,
    required this.audio,
    required this.bytes,
    required this.lastUsed,
  });

  final Directory directory;
  final ProviderAudio audio;
  final int bytes;
  DateTime lastUsed;
}
