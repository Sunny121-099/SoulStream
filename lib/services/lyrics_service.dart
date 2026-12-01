import 'dart:convert';
import 'package:http/http.dart' as http;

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
        final result = parseLyricsPlus(jsonDecode(response.body));
        if (!result.isEmpty) return _cache[key] = result;
      }
    } catch (_) {
      // The alternate provider can still return lyrics.
    }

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
        final result = _fromApiMap(data);
        if (!result.isEmpty) {
          _cache[key] = result;
          return result;
        }
      }

      // Fallback search if exact match wasn't found.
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
          final result = _fromApiMap(first);
          _cache[key] = result;
          return result;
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
