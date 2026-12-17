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
      LyricsStyle.spotlight,
      LyricsStyle.underline,
      LyricsStyle.stacked
    ]) {
      await tester.tap(find.text('Lyrics Style'));
      await tester.pumpAndSettle();
      expect(find.byType(SimpleDialog), findsOneWidget);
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
    TextSpan span(int i) =>
        (tester.widget<Text>(find.byType(Text)).textSpan! as TextSpan)
            .children![i] as TextSpan;
    await show(line, second);
    expect(span(1).style?.decoration, TextDecoration.underline);
    expect(span(0).style?.decoration, isNull);
    await show(line, second - const Duration(milliseconds: 1));
    expect(span(1).style?.decoration, isNull);
    expect(span(0).style?.decoration, TextDecoration.underline);
    await show(
        const LyricLine(timestamp: first, text: 'No word offsets'), second);
    final fallback = tester.widget<Text>(find.byType(Text));
    expect(fallback.data, 'No word offsets');
    expect(fallback.style?.decoration, TextDecoration.underline);
    expect(fallback.textSpan, isNull);
  });
}
