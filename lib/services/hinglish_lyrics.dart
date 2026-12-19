import 'lyrics_service.dart';

/// A display-only Hindi romanizer. Hindi normally omits some written
/// consonants' implied vowels; the rules here favor a casual reading over
/// a reversible transcription, and cannot know every name or dialect.
class HinglishLyrics {
  HinglishLyrics._();

  static final _devanagari = RegExp(r'[\u0900-\u0963\u0971-\u097f]+');
  static final _lines = Expando<LyricLine>();

  static const _consonants = {
    'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'ng',
    'च': 'ch', 'छ': 'chh', 'ज': 'j', 'झ': 'jh', 'ञ': 'ny',
    'ट': 't', 'ठ': 'th', 'ड': 'd', 'ढ': 'dh', 'ण': 'n',
    'त': 't', 'थ': 'th', 'द': 'd', 'ध': 'dh', 'न': 'n', 'ऩ': 'n',
    'प': 'p', 'फ': 'ph', 'ब': 'b', 'भ': 'bh', 'म': 'm',
    'य': 'y', 'र': 'r', 'ऱ': 'r', 'ल': 'l', 'ळ': 'l', 'व': 'v',
    'श': 'sh', 'ष': 'sh', 'स': 's', 'ह': 'h',
    'क़': 'q', 'ख़': 'kh', 'ग़': 'gh', 'ज़': 'z', 'ड़': 'r',
    'ढ़': 'rh', 'फ़': 'f', 'य़': 'y',
  };
  static const _nukta = {
    'क': 'q', 'ख': 'kh', 'ग': 'gh', 'ज': 'z', 'ड': 'r',
    'ढ': 'rh', 'फ': 'f', 'य': 'y', 'न': 'n', 'र': 'r', 'ल': 'l',
  };
  static const _vowels = {
    'अ': 'a', 'आ': 'aa', 'इ': 'i', 'ई': 'ee', 'उ': 'u', 'ऊ': 'oo',
    'ऋ': 'ri', 'ए': 'e', 'ऐ': 'ai', 'ओ': 'o', 'औ': 'au',
    'ऍ': 'e', 'ऑ': 'o', 'ऎ': 'e', 'ऒ': 'o',
  };
  static const _matras = {
    'ा': 'aa', 'ि': 'i', 'ी': 'ee', 'ु': 'u', 'ू': 'oo', 'ृ': 'ri',
    'े': 'e', 'ै': 'ai', 'ो': 'o', 'ौ': 'au', 'ॅ': 'e', 'ॉ': 'o',
    'ॆ': 'e', 'ॊ': 'o',
  };

  static String text(String original) => _segments([original]).single;

  static LyricLine line(LyricLine original) {
    if (!_devanagari.hasMatch(original.text) &&
        !original.words.any((word) => _devanagari.hasMatch(word.text))) {
      return original;
    }
    return _lines[original] ??= _romanizeLine(original);
  }

  static LyricLine _romanizeLine(LyricLine original) {
    // Work on the complete word before splitting back into its original
    // timed spans. In particular, a syllable boundary isn't a word ending.
    final parts = _segments(original.words.map((word) => word.text).toList());
    return LyricLine(
      timestamp: original.timestamp,
      text: text(original.text),
      words: [
        for (var i = 0; i < original.words.length; i++)
          LyricWord(timestamp: original.words[i].timestamp, text: parts[i]),
      ],
    );
  }

  static List<String> _segments(List<String> parts) {
    final source = parts.join();
    if (!_devanagari.hasMatch(source)) return parts;
    final result = List.generate(parts.length, (_) => StringBuffer());
    final owner = <int>[
      for (var i = 0; i < parts.length; i++)
        for (var j = 0; j < parts[i].length; j++) i,
    ];
    void emit(int start, String value) => result[owner[start]].write(value);
    var written = 0;
    for (final match in _devanagari.allMatches(source)) {
      for (; written < match.start; written++) {
        emit(written, source[written]);
      }
      for (final item in _word(match.group(0)!)) {
        emit(match.start + item.$1, item.$2);
      }
      written = match.end;
    }
    for (; written < source.length; written++) {
      emit(written, source[written]);
    }
    return result.map((part) => part.toString()).toList();
  }

  static Iterable<(int, String)> _word(String word) sync* {
    final letters = <_HindiLetter>[];
    for (var i = 0; i < word.length; i++) {
      final char = word[i];
      final consonant = _consonants[char];
      if (consonant != null) {
        final source = i;
        final dotted = i + 1 < word.length && word[i + 1] == '़';
        if (dotted) i++;
        var vowel = 'a';
        var vowelSource = source;
        var implied = true;
        if (i + 1 < word.length) {
          final next = word[i + 1];
          if (next == '्' || _matras.containsKey(next)) {
            vowel = _matras[next] ?? '';
            vowelSource = ++i;
            implied = false;
          }
        }
        letters.add(_HindiLetter(source, dotted ? _nukta[char] ?? consonant : consonant,
            vowelSource, vowel, implied));
      } else {
        final vowel = _vowels[char];
        final following = i + 1 < word.length ? word[i + 1] : '';
        final nasal = switch (following) {
          'क' || 'ख' || 'ग' || 'घ' => 'ng',
          'प' || 'फ' || 'ब' || 'भ' || 'म' => 'm',
          _ => 'n',
        };
        final literal = switch (char) {
          'ं' || 'ँ' => nasal,
          'ः' => 'h',
          'ऽ' => "'",
          _ => char,
        };
        letters.add(_HindiLetter(i, vowel == null ? literal : '', i, vowel ?? '', false));
      }
    }

    var last = letters.length - 1;
    while (last >= 0 && letters[last].vowel.isEmpty &&
        'ंँः'.contains(word[letters[last].source])) {
      last--;
    }
    if (last > 0 && letters[last].implied) letters[last].vowel = '';
    // Remove a conservative set of medial schwas from right to left,
    // e.g. karna, without changing any explicit vowel.
    for (var i = last - 1; i > 0; i--) {
      final current = letters[i];
      final next = letters[i + 1];
      if (current.implied && next.consonant.isNotEmpty &&
          next.vowel.isNotEmpty && letters[i - 1].vowel.isNotEmpty &&
          !'यलवह'.contains(word[current.source])) {
        current.vowel = '';
      }
    }
    for (var i = 0; i < letters.length; i++) {
      final part = letters[i];
      if (part.consonant.isNotEmpty) yield (part.source, part.consonant);
      if (part.vowel.isNotEmpty) {
        final value = i == last && part.vowel == 'aa' && part.consonant.isNotEmpty
            ? 'a' : part.vowel;
        yield (part.vowelSource, value);
      }
    }
  }
}

class _HindiLetter {
  _HindiLetter(this.source, this.consonant, this.vowelSource, this.vowel, this.implied);
  final int source;
  final String consonant;
  final int vowelSource;
  String vowel;
  final bool implied;
}
