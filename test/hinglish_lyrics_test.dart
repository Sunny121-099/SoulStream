import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/hinglish_lyrics.dart';
import 'package:soulstream/services/lyrics_service.dart';

void main() {
  test('romanizes Hindi without translating or changing mixed-script text', () {
    expect(HinglishLyrics.text('अर्ज़ किया है'), 'arz kiya hai');
    expect(HinglishLyrics.text('अर्ज़  किया है! Stay 🧡\nতুমি'), 'arz  kiya hai! Stay 🧡\nতুমি');
    expect(HinglishLyrics.text('तुम ही हो'), 'tum hee ho');
    expect(HinglishLyrics.text('क्या करना है? मैं हूँ'), 'kya karna hai? main hoon');
    expect(HinglishLyrics.text('फ़िक्र और ज़रा'), 'fikr aur zara');
  });

  test('keeps line and each syllable offset and does not mutate source', () {
    const original = LyricLine(timestamp: Duration(seconds: 1), text: 'अर्ज़ किया है', words: [
      LyricWord(timestamp: Duration(seconds: 1), text: 'अ'),
      LyricWord(timestamp: Duration(milliseconds: 1300), text: 'र्ज़ '),
      LyricWord(timestamp: Duration(milliseconds: 1900), text: 'कि'),
      LyricWord(timestamp: Duration(milliseconds: 2200), text: 'या '),
      LyricWord(timestamp: Duration(seconds: 3), text: 'है'),
    ]);
    final display = HinglishLyrics.line(original);
    expect(display.timestamp, original.timestamp);
    expect(display.words.map((word) => word.timestamp), original.words.map((word) => word.timestamp));
    expect(display.words.map((word) => word.text), ['a', 'rz ', 'ki', 'ya ', 'hai']);
    expect(display.words.map((word) => word.text).join(), display.text);
    expect(display.hasWordTiming, isTrue);
    expect(original.text, 'अर्ज़ किया है');
    expect(HinglishLyrics.line(original), same(display));
    const english = LyricLine(timestamp: Duration.zero, text: 'Already Latin');
    expect(HinglishLyrics.line(english), same(english));
  });
}
