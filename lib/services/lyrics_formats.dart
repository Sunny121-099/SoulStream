part of 'lyrics_service.dart';

/// The player consumes absolute offsets. Never estimate syllables from a line.
class LyricsFormats {
  static Duration? _time(String? value) {
    if (value == null || value.isEmpty) return null;
    if (value.endsWith('ms')) {
      final ms = double.tryParse(value.substring(0, value.length - 2));
      if (ms == null || !ms.isFinite || ms < 0) return null;
      return Duration(milliseconds: ms.round());
    }
    final fields = value.replaceFirst(RegExp(r's$'), '').split(':');
    if (fields.length > 3) return null;
    var seconds = 0.0;
    for (final field in fields) {
      final n = double.tryParse(field);
      if (n == null || !n.isFinite || n < 0) return null;
      seconds = seconds * 60 + n;
    }
    if (seconds > 86400) return null;
    return Duration(milliseconds: (seconds * 1000).round());
  }

  static LyricsResult _result(List<LyricLine> lines, [String plain = '']) {
    lines.sort((a,b) => a.timestamp.compareTo(b.timestamp));
    return LyricsResult(syncedLines: lines, isSynced: lines.isNotEmpty, plainLyrics: plain);
  }

  static LyricsResult ttml(String input) {
    if (input.isEmpty || input.contains('<!DOCTYPE')) return const LyricsResult();
    final elements = XmlDocument.parse(input).descendants.whereType<XmlElement>();
    final lines = <LyricLine>[];
    final plain = <String>[];
    for (final p in elements.where((node) => node.name.local == 'p')) {
      if (p.ancestors.whereType<XmlElement>().any((e) => e.name.local == 'head')) continue;
      final start = _time(p.getAttribute('begin'));
      final words = <LyricWord>[];
      final buffer = StringBuffer();
      var explicit = false;
      void walk(XmlNode node, Duration? at) {
        if (node is XmlElement) {
          if (node.attributes.any((a) => a.name.local == 'role' &&
              ['x-translation', 'x-roman', 'x-bg'].contains(a.value))) {
            return;
          }
          final begin = _time(node.getAttribute('begin'));
          if (begin != null && node != p) explicit = true;
          for (final child in node.children) {
            walk(child, begin ?? at);
          }
        } else if (node is XmlText || node is XmlCDATA) {
          final text = (node.value ?? '').replaceAll(RegExp(r'\s+'), ' ');
          if (text.isEmpty) return;
          buffer.write(text);
          if (text.trim().isEmpty && words.isNotEmpty) {
            final last = words.removeLast();
            words.add(LyricWord(timestamp: last.timestamp, text: last.text + text));
          } else if (text.trim().isNotEmpty && at != null) {
            words.add(LyricWord(timestamp: at, text: text));
          }
        }
      }

      walk(p, start);
      final text = buffer.toString().trim();
      if (text.isEmpty) continue;
      plain.add(text);
      final timestamp = start ?? (words.isEmpty ? null : words.first.timestamp);
      if (timestamp == null) continue;
      final complete = words.map((w) => w.text).join().trim() == text;
      final agent = [
        p,
        ...p.ancestors.whereType<XmlElement>(),
      ].expand((node) => node.attributes)
          .where((attr) => attr.name.local == 'agent')
          .map((attr) => attr.value.trim())
          .where((value) => value.isNotEmpty)
          .firstOrNull;
      lines.add(LyricLine(timestamp: timestamp, text: text, speaker: agent,
        words: explicit && complete ? words : const []));
    }
    return _result(lines, plain.join('\n'));
  }

  static LyricsResult qrc(String input) {
    if (input.contains('<!DOCTYPE')) return const LyricsResult();
    var data = input;
    if (input.trimLeft().startsWith('<')) {
      for (final e in XmlDocument.parse(input).descendants.whereType<XmlElement>()) {
        final content = e.getAttribute('LyricContent');
        if (content != null && content.isNotEmpty) {
          data = content;
          break;
        }
      }
    }
    final rows = RegExp(r'\[(\d+),\d+\]([^\[\r\n]*)');
    final segments = RegExp(r'([^\r\n]*?)\((\d+),\d+(?:,\d+)?\)');
    final lines = <LyricLine>[];
    for (final row in rows.allMatches(data)) {
      final words = <LyricWord>[];
      for (final m in segments.allMatches(row[2]!)) {
        words.add(LyricWord(timestamp: Duration(milliseconds: int.parse(m[2]!)), text: m[1]!));
      }
      final text = words.map((w) => w.text).join().trim();
      if (text.isEmpty) continue;
      lines.add(LyricLine(timestamp: Duration(milliseconds: int.parse(row[1]!)),
        text: text, words: words));
    }
    return _result(lines);
  }

  static LyricsResult document(String input, {bool allowPlain = false}) {
    final text = input.trim();
    if (text.startsWith('<')) return ttml(text);
    final lines = LyricsService.parseLrc(text);
    return _result(lines, allowPlain && lines.isEmpty ? text : '');
  }

  static Iterable<dynamic> _values(dynamic node, String key) sync* {
    if (node is Map) {
      if (node.containsKey(key)) yield node[key];
      for (final v in node.values) {
        yield* _values(v, key);
      }
    } else if (node is List) {
      for (final v in node) {
        yield* _values(v, key);
      }
    }
  }

  static String? lyricsTab(Object? response) {
    for (final tab in _values(response, 'tabRenderer').whereType<Map>()) {
      final endpoint = tab['endpoint']?['browseEndpoint'];
      final id = endpoint?['browseId'];
      if (id is String && (id.startsWith('MPLY') ||
          tab['title'] == 'Lyrics' ||
          _values(endpoint, 'pageType').contains('MUSIC_PAGE_TYPE_TRACK_LYRICS'))) {
        return id;
      }
    }
    return null;
  }

  static LyricsResult youtubeMusic(Object? response) {
    final lines = <LyricLine>[];
    final plain = <String>[];
    for (final block in _values(response, 'timedLyricsData').whereType<List>()) {
      for (final entry in block.whereType<Map>()) {
        final text = entry['lyricLine'];
        if (text is! String || text.trim().isEmpty) continue;
        plain.add(text);
        final start = int.tryParse('${entry['cueRange']?['startTimeMilliseconds']}');
        if (start != null && start >= 0) {
          lines.add(LyricLine(timestamp: Duration(milliseconds: start), text: text));
        }
      }
    }
    if (plain.isEmpty) {
      for (final renderer in _values(response, 'musicDescriptionShelfRenderer').whereType<Map>()) {
        final runs = renderer['description']?['runs'];
        if (runs is List) {
          plain.add(runs.whereType<Map>().map((r) => r['text'] ?? '').join());
          break;
        }
      }
    }
    return _result(lines, plain.join('\n'));
  }

  static LyricsResult genius(String page) {
    final lyrics = <String>[];
    final doc = html.parse(page);
    for (final section in doc.querySelectorAll('[data-lyrics-container="true"]')) {
      for (final extra in section.querySelectorAll('script, style, button, [data-exclude-from-selection="true"]')) {
        extra.remove();
      }
      for (final br in section.querySelectorAll('br')) {
        br.replaceWith(dom.Text('\n'));
      }
      lyrics.add(section.text.trim());
    }
    return LyricsResult(plainLyrics: lyrics.join('\n').trim());
  }
}
