import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' show YoutubeExplode;

import 'youtube_public_client.dart';

part 'lyrics_formats.dart';
part 'lyrics_providers.dart';

enum LyricsProvider {
  lrcRed('lrc.red', 'Recording match • syllable and word timings'),
  biniLyrics('BiniLyrics', 'Apple timings matched to the recording'),
  betterLyrics('BetterLyrics', 'Word timing from the Better Lyrics catalogue'),
  portato('BetterLyrics Portato', 'QQ Music karaoke timings'),
  lyricsPlus('LyricsPlus', 'Syllable timing from community mirrors'),
  unison('Unison', 'Lyrics contributed by listeners'),
  youtubeCaptions('YouTube captions', 'Captions for the exact video'),
  youtubeMusic('YouTube Music', 'Lyrics tab for the playing video'),
  kugou('KuGou', 'Line timing across languages'),
  lrclib('LRCLIB', 'Line timing by track or catalogue search'),
  genius('Genius', 'Plain text fallback from song pages');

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
      final savedEnabled = prefs.getStringList(_enabledKey);
      LyricsProvider? parse(String name) {
        if (name == 'lrclibExact' || name == 'lrclibSearch') {
          return LyricsProvider.lrclib;
        }
        for (final p in LyricsProvider.values) {
          if (p.name == name) return p;
        }
        return null;
      }

      // Respect explicit choices, including a user disabling all sources.
      _order = {
        ...?savedOrder?.map(parse).whereType<LyricsProvider>(),
        ...LyricsProvider.values,
      }.toList();
      _enabled = savedEnabled == null
          ? Set.of(LyricsProvider.values)
          : savedEnabled.map(parse).whereType<LyricsProvider>().toSet();
      if (_enabled.isNotEmpty && savedOrder != null) {
        _enabled.addAll(_order.where((p) => !savedOrder.map(parse).contains(p)));
      }
      LyricsService.clearCache();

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

  bool get hasWordTiming {
    if (words.length < 2 || words.first.timestamp < timestamp) return false;
    for (var i = 1; i < words.length; i++) {
      if (words[i].timestamp < words[i - 1].timestamp) return false;
    }
    return words.last.timestamp > words.first.timestamp;
  }

  const LyricLine({
    required this.timestamp,
    required this.text,
    this.words = const [],
  });
}

/// Evidence returned by the provider, independent of the timing format.
enum LyricsMatch { query, metadata, recording }

class LyricsResult {
  final LyricsMatch match;
  final List<LyricLine> syncedLines;
  final String plainLyrics;
  final bool isSynced;
  final LyricsProvider? provider;
  final String credit;
  final Uri? link;
  final Uri? authorLink;

  // These two catalogues require links where their lyrics are displayed.
  // BiniLyrics can resolve its documents directly through lrc.red.
  String get creditLabel => switch (link?.host) {
    'lrc.red' => 'lrc.red',
    'unison.betterlyrics.org' => 'Lyrics from Unison',
    _ => '',
  };
  bool get needsCredit => creditLabel.isNotEmpty;

  bool get hasWords => syncedLines.any((line) => line.hasWordTiming);
  int get _rank => match.index * 3 + (hasWords ? 2 : isSynced ? 1 : 0);

  LyricsResult attributed(LyricsProvider source, {
    String? by, Uri? url, Uri? author, LyricsMatch? confidence,
  }) =>
      LyricsResult(
        syncedLines: syncedLines,
        plainLyrics: plainLyrics,
        isSynced: isSynced,
        provider: source,
        match: confidence ?? match,
        credit: by ?? credit,
        link: url ?? link,
        authorLink: author ?? authorLink,
      );

  const LyricsResult({
    this.match = LyricsMatch.query,
    this.syncedLines = const [],
    this.plainLyrics = '',
    this.isSynced = false,
    this.provider,
    this.credit = '',
    this.link,
    this.authorLink,
  });

  bool get isEmpty => syncedLines.isEmpty && plainLyrics.trim().isEmpty;
}

typedef _Track = ({String title, String artist, String album, int seconds, String videoId});
typedef CaptionLookup = Future<LyricsResult> Function(String videoId);
typedef MusicLookup = Future<http.Response> Function(String endpoint, Map<String, Object?> fields);

class LyricsService {
  LyricsService({this.client, this.captions, this.music});

  final http.Client? client;
  final CaptionLookup? captions;
  final MusicLookup? music;
  static final _cache = <(_Track, LyricsProvider?, bool), LyricsResult>{};
  static int _revision = 0;
  int _request = 0;
  http.Client? _active;

  static void clearCache() {
    _revision++;
    _cache.clear();
  }

  void cancel() {
    _request++;
    _active?.close();
    _active = null;
  }

  Future<LyricsResult> fetchLyrics({
    required String title,
    required String artist,
    String album = '',
    Duration duration = Duration.zero,
    String videoId = '',
    LyricsProvider? only,
    bool refresh = false,
    bool rankByRecording = false,
  }) async {
    cancel();
    final track = (
      title: title.trim(),
      artist: artist.trim(),
      album: album.trim(),
      seconds: (duration.inMilliseconds / 1000).round(),
      videoId: RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(videoId) ? videoId : '',
    );
    final key = (track, only, rankByRecording);
    final config = LyricsSourcesConfig.instance;
    final eligible = config.order.where((p) {
      if (!config.isEnabled(p) || (only != null && p != only)) return false;
      if (p == LyricsProvider.youtubeCaptions || p == LyricsProvider.youtubeMusic) {
        return track.videoId.isNotEmpty;
      }
      return track.title.isNotEmpty && track.artist.isNotEmpty;
    }).toList();
    if (eligible.isEmpty) return const LyricsResult();
    final cached = _cache[key];
    if (!refresh && cached != null) return cached;

    final id = _request;
    final revision = _revision;
    final local = client ?? (_active = http.Client());
    final sources = _LyricsSources(local, track, captions, music);
    final preferWords = rankByRecording || config.prioritizeSyllable;
    Future<LyricsResult> lookup(LyricsProvider source) async {
      try {
        final result = await sources.get(source).timeout(const Duration(seconds: 4));
        if (result.isEmpty) return const LyricsResult();
        if (track.seconds > 0 && result.syncedLines.isNotEmpty) {
          final limit = Duration(seconds: track.seconds + 1);
          if (result.syncedLines.last.timestamp > limit ||
              result.syncedLines.any((l) => l.words.any((w) => w.timestamp > limit))) {
            return const LyricsResult();
          }
        }
        final exactVideo = source == LyricsProvider.youtubeCaptions ||
            source == LyricsProvider.youtubeMusic;
        return result.attributed(source,
            confidence: exactVideo ? LyricsMatch.recording : result.match);
      } catch (_) {
        // A missing track, malformed document or unavailable mirror is a miss.
        return const LyricsResult();
      }
    }

    LyricsResult remember(LyricsResult result) {
      if (!result.isEmpty && id == _request && revision == _revision) {
        if (_cache.length >= 80) _cache.remove(_cache.keys.first);
        _cache[key] = result;
      }
      return result;
    }

    try {
      // Limit parallel reads and break ties in configured order, never by
      // response speed. A weaker karaoke match cannot mask an exact video.
      var best = const LyricsResult();
      final unverified = <LyricsResult>[];
      final pending = <LyricsProvider, Future<LyricsResult>>{};
      bool useful(LyricsProvider p) {
        if (p == LyricsProvider.genius) return best.isEmpty;
        return best.match != LyricsMatch.recording || !best.isSynced || _wordSource(p);
      }

      for (var i = 0; i < eligible.length; i++) {
        if (id != _request || revision != _revision) return const LyricsResult();
        final p = eligible[i];
        if (!useful(p)) {
          pending.remove(p);
          continue;
        }
        pending.putIfAbsent(p, () => lookup(p));
        if (preferWords) {
          for (final next in eligible.skip(i + 1)) {
            if (pending.length >= 3) break;
            if (next != LyricsProvider.genius && useful(next)) {
              pending.putIfAbsent(next, () => lookup(next));
            }
          }
        }
        final result = await pending.remove(p)!;
        if (id != _request || revision != _revision) return const LyricsResult();
        if (result.isEmpty) continue;
        // Some direct endpoints return only the document. A successful HTTP
        // lookup alone doesn't establish that it is this recording.
        if (rankByRecording && result.match == LyricsMatch.query) {
          if (result.isSynced) unverified.add(result);
          continue;
        }
        if (!preferWords || (result.match == LyricsMatch.recording && result.hasWords)) {
          return remember(result);
        }
        if (best.isEmpty || result._rank > best._rank) best = result;
      }
      if (best.isSynced && !best.hasWords) {
        for (final candidate in unverified) {
          if (candidate.hasWords && _sameTimeline(candidate, best)) {
            return remember(candidate);
          }
        }
      }
      return remember(best);
    } finally {
      if (client == null) local.close();
      if (_request == id) _active = null;
    }
  }

  // Metadata-free karaoke can still improve a verified line transcript.
  // Require matching text and timing at distinct points across the track.
  static bool _sameTimeline(LyricsResult candidate, LyricsResult reference) {
    final punctuation = RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true);
    String normalize(String text) => text.toLowerCase().replaceAll(punctuation, '');
    final lines = reference.syncedLines;
    final words = candidate.syncedLines;
    if (lines.length < 3 || words.length < 3) return false;
    final matched = <String>{};
    var index = 0;
    var count = 0;
    for (final line in lines) {
      final time = line.timestamp.inMilliseconds;
      while (index < words.length && words[index].timestamp.inMilliseconds < time - 1200) {
        index++;
      }
      if (index == words.length) break;
      final text = normalize(line.text);
      if (text.isEmpty) continue;
      for (var i = index; i < words.length && words[i].timestamp.inMilliseconds <= time + 1200; i++) {
        if (normalize(words[i].text) != text) continue;
        matched.add(text);
        count++;
        index = i + 1;
        break;
      }
    }
    return matched.length >= 3 && count * 4 >= lines.length * 3 &&
        count * 4 >= words.length * 3;
  }

  static bool _wordSource(LyricsProvider p) =>
      p == LyricsProvider.lrcRed || p == LyricsProvider.biniLyrics ||
      p == LyricsProvider.betterLyrics || p == LyricsProvider.portato ||
      p == LyricsProvider.lyricsPlus || p == LyricsProvider.unison;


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
