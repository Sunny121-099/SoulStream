import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

enum LyricsProvider {
  lyricsPlus('LyricsPlus', 'Syllable by syllable, word-level timings'),
  lrclibExact('LRCLIB', 'Exact track match, synced and plain lyrics'),
  lrclibSearch('LRCLIB Search', 'Fuzzy search fallback across catalogue');

  final String label;
  final String subtitle;
  const LyricsProvider(this.label, this.subtitle);
}

class LyricsSourcesConfig extends ChangeNotifier {
  LyricsSourcesConfig._();
  static final instance = LyricsSourcesConfig._();

  static const _orderKey = 'lyrics_sources_order_v1';
  static const _enabledKey = 'lyrics_sources_enabled_v1';
  static const _prioritizeSyllableKey = 'lyrics_prioritize_syllable_v1';

  List<LyricsProvider> _order = List.of(LyricsProvider.values);
  List<LyricsProvider> get order => List.unmodifiable(_order);

  Set<LyricsProvider> _enabled = Set.of(LyricsProvider.values);
  Set<LyricsProvider> get enabled => Set.unmodifiable(_enabled);
  bool isEnabled(LyricsProvider p) => _enabled.contains(p);
  
  bool _prioritizeSyllable = true;
  bool get prioritizeSyllable => _prioritizeSyllable;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedOrder = prefs.getStringList(_orderKey);
      if (savedOrder != null && savedOrder.isNotEmpty) {
        final parsed = <LyricsProvider>[];
        for (final name in savedOrder) {
          for (final p in LyricsProvider.values) {
            if (p.name == name && !parsed.contains(p)) {
              parsed.add(p);
            }
          }
        }
        for (final p in LyricsProvider.values) {
          if (!parsed.contains(p)) parsed.add(p);
        }
        _order = parsed;
      }

      final savedEnabled = prefs.getStringList(_enabledKey);
      if (savedEnabled != null) {
        final parsed = <LyricsProvider>{};
        for (final name in savedEnabled) {
          for (final p in LyricsProvider.values) {
            if (p.name == name) parsed.add(p);
          }
        }
        _enabled = parsed;
      }

      _prioritizeSyllable = prefs.getBool(_prioritizeSyllableKey) ?? true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _orderKey,
        _order.map((e) => e.name).toList(),
      );
      await prefs.setStringList(
        _enabledKey,
        _enabled.map((e) => e.name).toList(),
      );
      await prefs.setBool(_prioritizeSyllableKey, _prioritizeSyllable);
    } catch (_) {}
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _order.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    if (newIndex < 0 || newIndex >= _order.length || oldIndex == newIndex) {
      return;
    }
    final item = _order.removeAt(oldIndex);
    _order.insert(newIndex, item);
    LyricsService.clearCache();
    notifyListeners();
    await _save();
  }

  Future<void> toggle(LyricsProvider p) async {
    if (_enabled.contains(p)) {
      _enabled.remove(p);
    } else {
      _enabled.add(p);
    }
    LyricsService.clearCache();
    notifyListeners();
    await _save();
  }

  Future<void> setPrioritizeSyllable(bool v) async {
    if (_prioritizeSyllable == v) return;
    _prioritizeSyllable = v;
    LyricsService.clearCache();
    notifyListeners();
    await _save();
  }

  Future<void> resetToDefault() async {
    _order = List.of(LyricsProvider.values);
    _enabled = Set.of(LyricsProvider.values);
    _prioritizeSyllable = true;
    LyricsService.clearCache();
    notifyListeners();
    await _save();
  }
}

class LyricWord {
  final Duration timestamp;
  final String text;

  const LyricWord({required this.timestamp, required this.text});
}

class LyricLine {
  final Duration timestamp;
  final String text;
  final List<LyricWord> words;

  const LyricLine({
    required this.timestamp,
    required this.text,
    this.words = const [],
  });
}

class LyricsResult {
  final List<LyricLine> syncedLines;
  final String plainLyrics;
  final bool isSynced;

  const LyricsResult({
    this.syncedLines = const [],
    this.plainLyrics = '',
    this.isSynced = false,
  });

  bool get isEmpty => syncedLines.isEmpty && plainLyrics.trim().isEmpty;
}

/// Fetches timed lyrics from LyricsPlus with LRCLIB as a fallback.
class LyricsService {
  static final Map<String, LyricsResult> _cache = {};

  static void clearCache() => _cache.clear();

  Future<LyricsResult> fetchLyrics({
    required String title,
    required String artist,
    String album = '',
    Duration duration = Duration.zero,
  }) async {
    final key = '${title.toLowerCase()}::${artist.toLowerCase()}'
        '::${album.toLowerCase()}::${duration.inSeconds}';
    final cached = _cache[key];
    if (cached != null) return cached;

    final config = LyricsSourcesConfig.instance;
    LyricsResult? fallback;

    for (final provider in config.order) {
      if (!config.enabled.contains(provider)) continue;

      LyricsResult result;
      switch (provider) {
        case LyricsProvider.lyricsPlus:
          result = await _fetchLyricsPlus(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
          );
        case LyricsProvider.lrclibExact:
          result = await _fetchLrclibExact(title: title, artist: artist);
        case LyricsProvider.lrclibSearch:
          result = await _fetchLrclibSearch(title: title, artist: artist);
      }

      if (result.isEmpty) continue;
      final hasWords = result.syncedLines.any((l) => l.words.isNotEmpty);
      if (!config.prioritizeSyllable || hasWords) {
        return _cache[key] = result;
      }
      fallback ??= result;
    }

    if (fallback != null) {
      return _cache[key] = fallback;
    }

    return const LyricsResult();
  }

  Future<LyricsResult> _fetchLyricsPlus({
    required String title,
    required String artist,
    String album = '',
    Duration duration = Duration.zero,
  }) async {
    try {
      final uri = Uri.https('lyricsplus.prjktla.my.id', '/v2/lyrics/get', {
        'title': title,
        'artist': artist,
        if (album.isNotEmpty) 'album': album,
        if (duration > Duration.zero)
          'duration': (duration.inMilliseconds / 1000).toString(),
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        return parseLyricsPlus(jsonDecode(response.body));
      }
    } catch (_) {}
    return const LyricsResult();
  }

  Future<LyricsResult> _fetchLrclibExact({
    required String title,
    required String artist,
  }) async {
    try {
      final exactUri = Uri.https('lrclib.net', '/api/get', {
        'track_name': title,
        'artist_name': artist,
      });
      final resp = await http
          .get(exactUri, headers: {'User-Agent': 'SoulStream/1.0'})
          .timeout(const Duration(seconds: 6));

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        return _fromApiMap(data);
      }
    } catch (_) {}
    return const LyricsResult();
  }

  Future<LyricsResult> _fetchLrclibSearch({
    required String title,
    required String artist,
  }) async {
    try {
      final searchUri = Uri.https('lrclib.net', '/api/search', {
        'q': '$title $artist',
      });
      final searchResp = await http
          .get(searchUri, headers: {'User-Agent': 'SoulStream/1.0'})
          .timeout(const Duration(seconds: 6));

      if (searchResp.statusCode == 200) {
        final list = jsonDecode(searchResp.body);
        if (list is List && list.isNotEmpty) {
          final first = Map<String, dynamic>.from(list.first as Map);
          return _fromApiMap(first);
        }
      }
    } catch (_) {}
    return const LyricsResult();
  }

  LyricsResult _fromApiMap(Map<String, dynamic> data) {
    final syncedRaw = (data['syncedLyrics'] ?? '').toString();
    final plainRaw = (data['plainLyrics'] ?? '').toString();
    final lines = parseLrc(syncedRaw);
    if (lines.isNotEmpty) {
      return LyricsResult(
        syncedLines: lines,
        plainLyrics: plainRaw,
        isSynced: true,
      );
    }
    return LyricsResult(plainLyrics: plainRaw, isSynced: false);
  }

  /// LyricsPlus v2 line and word offsets are absolute milliseconds.
  static LyricsResult parseLyricsPlus(Object? data) {
    if (data is! Map || data['lyrics'] is! List) return const LyricsResult();
    final lines = <LyricLine>[];
    for (final entry in (data['lyrics'] as List).whereType<Map>()) {
      final time = entry['time'];
      final text = entry['text'];
      if (time is! num || !time.isFinite || time < 0 ||
          text is! String || text.trim().isEmpty) {
        continue;
      }
      final words = <LyricWord>[];
      final segments = entry['syllabus'];
      if (segments is List) {
        for (final segment in segments.whereType<Map>()) {
          final start = segment['time'];
          final word = segment['text'];
          if (start is num && start.isFinite && start >= 0 && word is String) {
            words.add(LyricWord(
              timestamp: Duration(milliseconds: start.round()),
              text: word,
            ));
          }
        }
      }
      lines.add(LyricLine(
        timestamp: Duration(milliseconds: time.round()),
        text: text.trim(),
        words: words.map((word) => word.text).join().trim() == text.trim()
            ? List.unmodifiable(words)
            : const [],
      ));
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return LyricsResult(syncedLines: lines, isSynced: lines.isNotEmpty);
  }

  /// Parses `[mm:ss.xx]` LRC timestamps into sorted [LyricLine] entries.
  static List<LyricLine> parseLrc(String lrc) {
    if (lrc.trim().isEmpty) return const [];
    final regex = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\](.*)');
    final List<LyricLine> parsed = [];

    for (final rawLine in lrc.split('\n')) {
      final match = regex.firstMatch(rawLine.trim());
      if (match == null) continue;

      final minutes = int.tryParse(match.group(1) ?? '0') ?? 0;
      final seconds = int.tryParse(match.group(2) ?? '0') ?? 0;
      final fracRaw = match.group(3) ?? '0';
      final millis = int.tryParse(fracRaw.padRight(3, '0').substring(0, 3)) ?? 0;
      final text = (match.group(4) ?? '').trim();

      if (text.isEmpty) continue;

      parsed.add(LyricLine(
        timestamp: Duration(
          minutes: minutes,
          seconds: seconds,
          milliseconds: millis,
        ),
        text: text,
      ));
    }

    parsed.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return parsed;
  }

  /// Returns the index of the active lyric line for [position], or -1 if none yet.
  static int activeLineIndex(List<LyricLine> lines, Duration position) {
    int active = -1;
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].timestamp <= position) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }
}
