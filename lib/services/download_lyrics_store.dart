import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import 'lyrics_service.dart';

typedef OfflineLyricsLookup = Future<LyricsResult> Function(Song song);

/// Private, per-download lyrics. Store only matched documents from the
/// existing LRCLIB selected-track API (https://lrclib.net/docs), not cached
/// pages, video captions or proprietary-provider documents. No export/share.
class DownloadLyricsStore {
  DownloadLyricsStore({OfflineLyricsLookup? lookup})
      : _lookup = lookup ?? _lookupLrclib;

  static final instance = DownloadLyricsStore();
  static const _prefix = 'download_lyrics_v1_';
  static const _maxBytes = 128 * 1024;
  final OfflineLyricsLookup _lookup;
  final _pending = <String>{};
  Future<void> _writes = Future.value();
  Future<void> _lookups = Future.value();

  String _key(Song song) =>
      '$_prefix${base64Url.encode(utf8.encode(song.id))}';

  static bool _eligible(LyricsResult result) =>
      result.provider == LyricsProvider.lrclib &&
      result.match != LyricsMatch.query &&
      !result.isEmpty;

  static bool get sourceEnabled =>
      LyricsSourcesConfig.instance.isEnabled(LyricsProvider.lrclib);

  static Future<LyricsResult> _lookupLrclib(Song song) =>
      LyricsService().fetchLyrics(
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: song.duration,
        rankByRecording: true,
        only: LyricsProvider.lrclib,
      );

  static Map<String, Object?> _encode(LyricsResult result) => {
    'match': result.match.name,
    'provider': result.provider?.name,
    'plain': result.plainLyrics,
    'isSynced': result.isSynced,
    'credit': result.credit,
    'link': result.link?.toString(),
    'author': result.authorLink?.toString(),
    'lines': result.syncedLines.map((line) => {
      'at': line.timestamp.inMilliseconds,
      'text': line.text,
      'words': line.words.map((word) => {
        'at': word.timestamp.inMilliseconds,
        'text': word.text,
      }).toList(),
    }).toList(),
  };

  static LyricsResult _decode(Map<String, dynamic> value) {
    if (value['provider'] != LyricsProvider.lrclib.name) {
      return const LyricsResult();
    }
    return LyricsResult(
      provider: LyricsProvider.lrclib,
      match: LyricsMatch.values.byName(value['match'] as String),
      plainLyrics: value['plain'] as String,
      isSynced: value['isSynced'] as bool,
      credit: value['credit'] as String,
      link: value['link'] is String ? Uri.tryParse(value['link'] as String) : null,
      authorLink: value['author'] is String
          ? Uri.tryParse(value['author'] as String)
          : null,
      syncedLines: (value['lines'] as List).map((item) {
        final line = item as Map<String, dynamic>;
        return LyricLine(
          timestamp: Duration(milliseconds: line['at'] as int),
          text: line['text'] as String,
          words: (line['words'] as List).map((item) {
            final word = item as Map<String, dynamic>;
            return LyricWord(
              timestamp: Duration(milliseconds: word['at'] as int),
              text: word['text'] as String,
            );
          }).toList(growable: false),
        );
      }).toList(growable: false),
    );
  }

  Future<LyricsResult?> read(Song song) async {
    if (song.id.isEmpty || !sourceEnabled) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final serialized = prefs.getString(_key(song));
      if (serialized == null || utf8.encode(serialized).length > _maxBytes) {
        return null;
      }
      final envelope = jsonDecode(serialized) as Map<String, dynamic>;
      if (envelope['track'] != _identity(song)) return null;
      final lyrics = LyricsService.normalizeTimedResult(
          _decode(envelope['lyrics'] as Map<String, dynamic>));
      return _eligible(lyrics) ? lyrics : null;
    } catch (_) {
      return null;
    }
  }

  String _identity(Song song) => jsonEncode([
    song.id, song.title, song.artist, song.album, song.duration.inMilliseconds,
  ]);

  Future<void> save(Song song, LyricsResult result,
      {required bool Function() stillDownloaded}) {
    if (song.id.isEmpty || !sourceEnabled || !_eligible(result)) {
      return Future.value();
    }
    final value = jsonEncode({
      'track': _identity(song),
      'lyrics': _encode(result),
    });
    if (utf8.encode(value).length > _maxBytes) return Future.value();
    return _serialize(() async {
      if (!stillDownloaded() || !sourceEnabled) return;
      final prefs = await SharedPreferences.getInstance();
      if (stillDownloaded() && sourceEnabled) {
        await prefs.setString(_key(song), value);
      }
    });
  }

  Future<void> _serialize(Future<void> Function() action) {
    _writes = _writes.then((_) async {
      try {
        await action();
      } catch (_) {
        // Optional lyrics storage never breaks a successful audio download.
      }
    });
    return _writes;
  }

  /// Only one selected-track lookup at a time. No bulk catalogue scan.
  Future<void> prefetch(Song song,
      {required bool Function() stillDownloaded}) {
    if (song.id.isEmpty || song.title.trim().isEmpty ||
        song.artist.trim().isEmpty || !sourceEnabled ||
        !_pending.add(_key(song))) return Future.value();
    _lookups = _lookups.then((_) async {
      try {
        if (!stillDownloaded() || !sourceEnabled || await read(song) != null) {
          return;
        }
        final result = await _lookup(song);
        await save(song, result, stillDownloaded: stillDownloaded);
        // Keep batch downloads considerate to the provider.
        await Future<void>.delayed(const Duration(milliseconds: 350));
      } catch (_) {
        // Retry on a subsequent play or explicit lyrics retry.
      } finally {
        _pending.remove(_key(song));
      }
    });
    return _lookups;
  }

  Future<void> remove(Song song) => _serialize(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(song));
  });
}
