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

  // Optional in-memory compact-only recording alternative. The primary
  // result remains intact for expanded lyrics and required attribution.
  final LyricsResult? compactAlternative;

  LyricsResult? get compactPreview => !needsCredit
      ? this
      : compactAlternative != null && !compactAlternative!.needsCredit &&
              compactAlternative!.isSynced
          ? compactAlternative
          : null;

  // These two catalogues require links where their lyrics are displayed.
  // BiniLyrics can resolve its documents directly through lrc.red.
  String get creditLabel => switch (link?.host) {
    'lrc.red' => 'lrc.red',
    'unison.betterlyrics.org' => 'Lyrics from Unison',
    _ => switch (provider) {
      LyricsProvider.lrcRed => 'lrc.red',
      LyricsProvider.unison => 'Lyrics from Unison',
      _ => '',
    },
  };
  Uri? get requiredCreditLink => switch (creditLabel) {
    'lrc.red' => link?.host == 'lrc.red' ? link : Uri.https('lrc.red', '/'),
    'Lyrics from Unison' => link?.host == 'unison.betterlyrics.org'
        ? link : Uri.https('unison.betterlyrics.org', '/'),
    _ => null,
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
        compactAlternative: compactAlternative,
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
    this.compactAlternative,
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
  int? _transientFailureRequest;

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
    bool retryTransient = false,
    bool Function()? shouldRetry,
  }) async {
    final expectedRequest = _request + 1;
    final revision = _revision;
    Future<LyricsResult> attempt(bool fresh) => _fetchLyricsOnce(
      title: title, artist: artist, album: album, duration: duration,
      videoId: videoId, only: only, refresh: fresh,
      rankByRecording: rankByRecording,
    );
    final first = await attempt(refresh);
    if (!retryTransient || !first.isEmpty ||
        _request != expectedRequest || _revision != revision ||
        _transientFailureRequest != expectedRequest ||
        !(shouldRetry?.call() ?? true)) return first;
    // Only one delayed retry for transient transport/server errors; no
    // retry for a normal no-lyrics response or rate-limited provider.
    await Future<void>.delayed(const Duration(seconds: 2));
    if (_request != expectedRequest || _revision != revision ||
        !(shouldRetry?.call() ?? true)) return first;
    return attempt(true);
  }

  Future<LyricsResult> _fetchLyricsOnce({
    required String title,
    required String artist,
    required String album,
    required Duration duration,
    required String videoId,
    required LyricsProvider? only,
    required bool refresh,
    required bool rankByRecording,
  }) async {
    cancel();
    _transientFailureRequest = null;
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
    final available = <LyricsResult>[
      for (final entry in _cache.entries)
        if (entry.key.$1 == track) entry.value,
    ];
    final cached = _cache[key];
    if (!refresh && cached != null) {
      return _withCompactAlternative(cached, available, config);
    }

    final id = _request;
    final revision = _revision;
    final local = client ?? (_active = http.Client());
    final sources = _LyricsSources(local, track, captions, music);
    final preferWords = rankByRecording || config.prioritizeSyllable;
    Future<LyricsResult> lookup(LyricsProvider source) async {
      try {
        final result = normalizeTimedResult(
            await sources.get(source).timeout(const Duration(seconds: 4)));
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
        final attributed = result.attributed(source,
            confidence: exactVideo ? LyricsMatch.recording : result.match);
        if (id == _request && revision == _revision) available.add(attributed);
        return attributed;
      } catch (error) {
        sources.noteTransportFailure(error);
        // A missing or malformed document is still a miss.
        return const LyricsResult();
      }
    }

    LyricsResult remember(LyricsResult result) {
      result = _withCompactAlternative(result, available, config);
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
      if (_request == id) {
        _active = null;
        if (revision == _revision && sources.hadTransientFailure && !sources.rateLimited) {
          _transientFailureRequest = id;
        }
      }
    }
  }

  // Never wait for another provider or replace the expanded primary result.
  // Only reuse completed/cache-hit candidates for the exact request's track
  // key. A metadata match also needs a strongly matching verified timeline.
  static LyricsResult _withCompactAlternative(
      LyricsResult primary, List<LyricsResult> available,
      LyricsSourcesConfig config) {
    if (!primary.needsCredit || !primary.isSynced) return primary;
    LyricsResult? alternate;
    for (final candidate in [
      if (primary.compactAlternative != null) primary.compactAlternative!,
      ...available,
    ]) {
      if (candidate.needsCredit || !candidate.isSynced ||
          candidate.syncedLines.isEmpty || candidate.provider == null ||
          !config.isEnabled(candidate.provider!)) continue;
      // Only an exact video source is independently exact. Other
      // 'recording' evidence can be metadata+duration, so also compare the
      // actual lyric timeline to the primary result before displaying it.
      final exactVideo = candidate.match == LyricsMatch.recording &&
          (candidate.provider == LyricsProvider.youtubeCaptions ||
              candidate.provider == LyricsProvider.youtubeMusic);
      final proven = exactVideo ||
          (candidate.match != LyricsMatch.query &&
              primary.match != LyricsMatch.query &&
              _sameTimeline(candidate, primary));
      if (!proven) continue;
      if (alternate == null || candidate._rank > alternate._rank) {
        alternate = candidate;
      }
    }
    return LyricsResult(match: primary.match, syncedLines: primary.syncedLines,
      plainLyrics: primary.plainLyrics, isSynced: primary.isSynced,
      provider: primary.provider, credit: primary.credit, link: primary.link,
      authorLink: primary.authorLink, compactAlternative: alternate);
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
      final clean = normalizeTimedLine(LyricLine(
        timestamp: Duration(milliseconds: time.round()),
        text: text.trim(), words: words,
      ));
      if (clean.text.isEmpty) continue;
      lines.add(LyricLine(timestamp:clean.timestamp,text:clean.text,
        words: clean.words.map((word) => word.text).join().trim() == clean.text
            ? List.unmodifiable(clean.words)
            : const [],
      ));
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return LyricsResult(syncedLines: lines, isSynced: lines.isNotEmpty);
  }

  // Only syntactically valid time tags are considered metadata. Ordinary
  // section labels, years, numbers and spoken clock times remain lyric text.
  static final _lineTag =
      RegExp(r'^\[(\d{1,3}):([0-5]\d)(?:\.(\d{1,3}))?\]');
  static final _wordTag =
      RegExp(r'<(?:(\d{1,2}):)?(\d{1,3}):([0-5]\d)\.(\d{1,3})>');

  static Duration _lineTagTime(Match m) => Duration(
      minutes: int.parse(m[1]!), seconds: int.parse(m[2]!),
      milliseconds: int.parse((m[3] ?? '').padRight(3, '0')));
  static Duration _wordTagTime(Match m) => Duration(
      hours: int.parse(m[1] ?? '0'), minutes: int.parse(m[2]!),
      seconds: int.parse(m[3]!),
      milliseconds: int.parse(m[4]!.padRight(3, '0')));

  static bool _sameOffset(Duration a, Duration b) =>
      (a - b).abs() <= const Duration(milliseconds: 5);

  /// Remove leaked provider markup only when the structured timing supplies
  /// evidence that the exact token represents that timing. Do not strip an
  /// arbitrary bracketed clock time embedded in the actual lyric.
  static LyricLine normalizeTimedLine(LyricLine line) {
    String clean(String input, Duration expected, Set<Duration> offsets,
        {bool trim = false}) {
      var value = input;
      final leading = value.trimLeft();
      final first = _lineTag.firstMatch(leading);
      if (first != null && _sameOffset(_lineTagTime(first), expected)) {
        // A repeated leading stamp is also metadata if it is one of the
        // known offsets. Preserve a different bracketed clock as lyric text.
        value = leading;
        while (true) {
          final tag = _lineTag.firstMatch(value);
          if (tag == null) break;
          // Multiple leading fractional stamps are LRC metadata once the
          // first one is corroborated by the structured line time.
          if (tag[3] == null &&
              !offsets.any((at) => _sameOffset(_lineTagTime(tag), at))) break;
          value = value.substring(tag.end).trimLeft();
        }
      }
      value = value.replaceAllMapped(_wordTag, (tag) =>
          offsets.any((at) => _sameOffset(_wordTagTime(tag), at)) ? '' : tag[0]!);
      return trim ? value.trim() : value;
    }

    final offsets = {line.timestamp, ...line.words.map((w) => w.timestamp)};
    final text = clean(line.text, line.timestamp, offsets, trim: true);
    final tags = _wordTag.allMatches(line.text).toList(growable: false);
    final enhanced = tags.isEmpty ? null : tags.first;
    // Some providers wrap an entire ELRC sequence in a timed span.
    final orderedChain = tags.length >= 2 &&
        (_wordTagTime(tags.first) - line.timestamp).abs() <=
            const Duration(seconds: 2) &&
        List.generate(tags.length - 1, (i) => i).every((i) =>
            _wordTagTime(tags[i]) <= _wordTagTime(tags[i + 1]));
    if (enhanced != null &&
        line.text.substring(0, enhanced.start).trim().isEmpty &&
        (orderedChain || (line.words.isEmpty &&
            _sameOffset(_wordTagTime(enhanced), line.timestamp)))) {
      final at = line.timestamp;
      final seconds = (at.inSeconds % 60).toString().padLeft(2,'0');
      final ms = (at.inMilliseconds % 1000).toString().padLeft(3,'0');
      final parsed = parseLrc('[${at.inMinutes}:$seconds.$ms]${line.text}');
      if (parsed.isNotEmpty) return parsed.first;
    }
    final words = <LyricWord>[
      for (final word in line.words)
        LyricWord(timestamp: word.timestamp,
          text: clean(word.text, word.timestamp, offsets)),
    ];
    return LyricLine(timestamp: line.timestamp, text: text, words: words);
  }

  /// Apply to provider results (including previously stored synced lyrics)
  /// without changing line/word offsets, matching evidence, or attribution.
  static LyricsResult normalizeTimedResult(LyricsResult result) {
    if (result.syncedLines.isEmpty) return result;
    // Earlier LRCLIB saves could retain a second leading LRC marker in text.
    // Re-parse this specific format alongside the stored original timestamp
    // so the previously lost repeated line timing is restored (not guessed).
    String lineTag(Duration at) {
      final seconds = at.inSeconds % 60;
      return '[${at.inMinutes}:${seconds.toString().padLeft(2,'0')}.'
          '${(at.inMilliseconds % 1000).toString().padLeft(3,'0')}]';
    }
    final lines = <LyricLine>[
      for (final line in result.syncedLines)
        if (result.provider == LyricsProvider.lrclib &&
            line.words.isEmpty &&
            _lineTag.firstMatch(line.text.trimLeft())?[3] != null)
          ...parseLrc('${lineTag(line.timestamp)}${line.text}')
        else
          normalizeTimedLine(line),
    ]..sort((a,b) => a.timestamp.compareTo(b.timestamp));
    final sameTranscript = result.plainLyrics.trim() ==
        result.syncedLines.map((l) => l.text).join('\n').trim();
    return LyricsResult(
      match: result.match, syncedLines: lines,
      plainLyrics: sameTranscript ? lines.map((l) => l.text).join('\n')
          : result.plainLyrics,
      isSynced: result.isSynced, provider: result.provider,
      credit: result.credit, link: result.link, authorLink: result.authorLink,
      compactAlternative: result.compactAlternative,
    );
  }

  /// Parse every leading LRC timestamp. Enhanced LRC word tags are explicit
  /// absolute times, not inferred syllable timings. A repeated line with
  /// earlier word timestamps retains only the valid line-level timing.
  static List<LyricLine> parseLrc(String lrc) {
    if (lrc.trim().isEmpty) return const [];
    final parsed = <LyricLine>[];
    for (final rawLine in lrc.split('\n')) {
      var body = rawLine.trimLeft();
      final stamps = <Duration>[];
      while (true) {
        final tag = _lineTag.firstMatch(body);
        if (tag == null) break;
        stamps.add(_lineTagTime(tag));
        final rest = body.substring(tag.end);
        final next = _lineTag.firstMatch(rest.trimLeft());
        // An adjacent timestamp is a repeated LRC line; after a separating
        // space an un-fractioned clock like [12:34] may be the actual lyric.
        if (rest != rest.trimLeft() && next != null && next[3] == null) {
          body = rest.trimLeft();
          break;
        }
        body = rest.trimLeft();
      }
      if (stamps.isEmpty) continue;
      final tags = _wordTag.allMatches(body).toList(growable: false);
      final text = body.replaceAll(_wordTag, '').trim();
      if (text.isEmpty) continue;
      final enhanced = <LyricWord>[];
      // A non-timed prefix cannot be given invented word timing.
      if (tags.isNotEmpty && body.substring(0, tags.first.start).trim().isEmpty) {
        for (var i = 0; i < tags.length; i++) {
          final tag = tags[i];
          final end = i+1 < tags.length ? tags[i+1].start : body.length;
          final token = body.substring(tag.end, end);
          if (token.isNotEmpty) {
            enhanced.add(LyricWord(timestamp: _wordTagTime(tag), text: token));
          }
        }
      }
      // The closing ELRC marker often follows a trailing space.
      while (enhanced.isNotEmpty && enhanced.first.text.trim().isEmpty) {
        enhanced.removeAt(0);
      }
      while (enhanced.isNotEmpty && enhanced.last.text.trim().isEmpty) {
        enhanced.removeLast();
      }
      if (enhanced.isNotEmpty) {
        final first = enhanced.first;
        enhanced[0] = LyricWord(timestamp: first.timestamp, text: first.text.trimLeft());
        final last = enhanced.last;
        enhanced[enhanced.length - 1] = LyricWord(
          timestamp: last.timestamp, text: last.text.trimRight());
      }
      for (final timestamp in stamps.toSet()) {
        final line = LyricLine(timestamp:timestamp, text:text, words:enhanced);
        // Never shift absolute ELRC markers to manufacture a second timeline.
        final validWords = line.hasWordTiming &&
            enhanced.map((w) => w.text).join() == text;
        parsed.add(LyricLine(timestamp:timestamp, text:text,
          words: validWords ? List.unmodifiable(enhanced) : const []));
      }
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
