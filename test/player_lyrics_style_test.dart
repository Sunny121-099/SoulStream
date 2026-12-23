import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/lyrics_credit.dart';
import 'package:soulstream/widgets/timed_lyric_text.dart';

void main() {
  testWidgets(
      'Style opens directly, keeps all styles and persists the selection',
      (tester) async {
    SharedPreferences.setMockInitialValues({'lyrics_appearance_v1': 'classic'});
    final appearance = LyricsAppearance.instance;
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: LyricsCredit(
          LyricsResult(provider: LyricsProvider.betterLyrics),
          showStyle: true,
        ),
      ),
    ));
    final prefs = await SharedPreferences.getInstance();
    expect(find.text('BetterLyrics'), findsNothing);
    expect(find.textContaining('Sources'), findsNothing);
    for (final style in [
      LyricsStyle.karaoke,
      LyricsStyle.bitChord,
      LyricsStyle.spotlight,
      LyricsStyle.underline,
      LyricsStyle.stacked
    ]) {
      await tester.tap(find.text('Lyrics Style'));
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate((w) => w is SimpleDialog), findsOneWidget);
      expect(find.text('Retry automatically'), findsNothing);
      for (final item in LyricsStyle.values) {
        expect(find.text(item.label), findsOneWidget);
      }
      await tester.ensureVisible(find.text(style.label));
      await tester.tap(find.text(style.label));
      await tester.pumpAndSettle();
      expect(appearance.value, style);
      expect(prefs.getString('lyrics_appearance_v1'), style.name);
    }
  });

  testWidgets('Only required links and contributor attribution remain',
      (tester) async {
    Future<void> show(LyricsResult data) => tester.pumpWidget(
        MaterialApp(home: Scaffold(body: LyricsCredit(data, showStyle: true))));
    await show(LyricsResult(
        provider: LyricsProvider.genius,
        link: Uri.https('genius.com', '/song')));
    expect(find.textContaining('Genius'), findsNothing);
    await show(LyricsResult(
        provider: LyricsProvider.biniLyrics, link: Uri.https('lrc.red', '/')));
    expect(find.text('lrc.red'), findsOneWidget);
    await show(LyricsResult(
        provider: LyricsProvider.unison,
        credit: 'Curator',
        authorLink: Uri.https('unison.betterlyrics.org', '/curator/1'),
        link: Uri.https('unison.betterlyrics.org', '/song/1')));
    expect(find.text('Lyrics from Unison'), findsOneWidget);
    expect(find.text('Curator'), findsOneWidget);
    expect(find.text('Lyrics Style'), findsOneWidget);
    expect(tester.getCenter(find.text('Lyrics from Unison')).dx,
        lessThan(tester.getCenter(find.text('Lyrics Style')).dx));
    expect(tester.getCenter(find.text('Curator')).dx,
        lessThan(tester.getCenter(find.byTooltip('Translate lyrics')).dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Underline follows actual word starts, seeks backward and falls back to lines',
      (tester) async {
    const first = Duration(seconds: 2);
    const second = Duration(milliseconds: 2740);
    const line = LyricLine(timestamp: first, text: 'Blue sky', words: [
      LyricWord(timestamp: first, text: 'Blue '),
      LyricWord(timestamp: second, text: 'sky'),
    ]);
    Future<void> show(LyricLine current, Duration at) =>
        tester.pumpWidget(MaterialApp(
            home: TimedLyricText(
                line: current, position: at, underline: Colors.pink)));
    LyricUnderline sweep() => tester
        .widget<CustomPaint>(find.byKey(const ValueKey('word_underline')))
        .foregroundPainter! as LyricUnderline;
    await show(line, second);
    expect(sweep().start, 5);
    expect(sweep().progress, 1);
    await show(line, first + const Duration(milliseconds: 370));
    expect(sweep().start, 0);
    expect(sweep().end, 4);
    expect(sweep().progress, .5);
    await show(line, first);
    await tester.pumpAndSettle();
    expect(sweep().progress, 0);
    await show(
        const LyricLine(timestamp: first, text: 'No word offsets'), second);
    final fallback = tester.widget<Text>(find.byType(Text));
    expect(fallback.data, 'No word offsets');
    expect(fallback.style?.decoration, TextDecoration.underline);
    expect(fallback.textSpan, isNull);
  });

  testWidgets('BitChord brightens only the sung words, including after a seek',
      (tester) async {
    const line =
        LyricLine(timestamp: Duration.zero, text: 'First second third', words: [
      LyricWord(timestamp: Duration.zero, text: 'First '),
      LyricWord(timestamp: Duration(seconds: 1), text: 'second '),
      LyricWord(timestamp: Duration(seconds: 2), text: 'third'),
    ]);
    Future<void> show(int ms) => tester.pumpWidget(MaterialApp(
        home: TimedLyricText(
            line: line,
            position: Duration(milliseconds: ms),
            progressive: true)));
    Color? word(int i) =>
        ((tester.widget<Text>(find.byType(Text)).textSpan! as TextSpan)
                .children![i] as TextSpan)
            .style
            ?.color;
    await show(1000);
    expect(word(0), isNull);
    expect(word(1), Colors.white60);
    expect(word(2), Colors.white38);
    await show(1800);
    await tester.pumpAndSettle();
    expect(word(1)!.a, greaterThan(Colors.white60.a));
    expect(word(2), Colors.white38);
    await show(0);
    expect(word(1), Colors.white38);
  });
}
