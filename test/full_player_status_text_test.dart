import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/player_status_text.dart';
import 'package:soulstream/services/lyrics_service.dart';

void main() {
  testWidgets('Inline lyrics fade only on a new line, skipping stale seek previews', (tester) async {
    Future<void> show(String text, int line, {bool reduced = false}) =>
        tester.pumpWidget(MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: InlineLyricStatus(text, line: line),
          ),
        ));

    await show('Opening line', 0);
    await show('Same line updated', 0);
    expect(find.text('Opening line'), findsNothing);
    expect(find.text('Same line updated'), findsOneWidget);

    await show('Next line', 1);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Same line updated'), findsOneWidget);
    expect(find.text('Next line'), findsOneWidget);

    await show('Seek destination', 7);
    expect(find.text('Same line updated'), findsNothing);
    expect(find.text('Seek destination'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.text('Next line'), findsNothing);

    await show('Reduced motion line', 8, reduced: true);
    expect(find.byType(AnimatedSwitcher), findsNothing);
    expect(find.text('Reduced motion line'), findsOneWidget);
  });

  testWidgets('Compact word highlight follows real timestamps, pauses and seeks',
      (tester) async {
    const first = Duration(seconds: 2);
    const second = Duration(seconds: 4);
    const line = LyricLine(timestamp: first, text: 'Blue sky', words: [
      LyricWord(timestamp: first, text: 'Blue '),
      LyricWord(timestamp: second, text: 'sky'),
    ]);
    Future<void> show(Duration position, {bool reduced = false}) =>
        tester.pumpWidget(MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: InlineLyricStatus(line.text, line: 0,
                timedLine: line, position: position),
          ),
        ));
    List<Color?> colors() {
      final text = tester.widget<Text>(find.byType(Text));
      return (text.textSpan! as TextSpan).children!
          .cast<TextSpan>().map((word) => word.style?.color).toList();
    }
    await show(first);
    expect(colors(), [Colors.white70, Colors.white54]);
    await show(const Duration(seconds: 3));
    final middle = [Color.lerp(Colors.white70, Colors.white, .5), Colors.white54];
    expect(colors(), middle);
    await tester.pump(const Duration(seconds: 2));
    expect(colors(), middle, reason: 'wall clock never advances the lyric');
    expect(find.byType(PlayerTextWave), findsNothing);
    await show(second);
    expect(colors(), [Colors.white, Colors.white]);
    await show(first);
    expect(colors(), [Colors.white70, Colors.white54]);
    await show(first, reduced: true);
    expect(colors(), [Colors.white, Colors.white54]);
    expect(find.byType(AnimatedSwitcher), findsNothing);
  });

  testWidgets('Compact preview uses line fallback and opens expanded credit view',
      (tester) async {
    const line = LyricLine(timestamp: Duration(seconds: 2), text: 'One line');
    var opened = 0;
    Future<void> show(LyricsResult data, Duration position) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(body: InlineLyricPreview(
            lyrics: data, position: position, hinglish: false,
            onTap: () => opened++,
          )),
        ));
    const uncredited = LyricsResult(isSynced: true, syncedLines: [line]);
    await show(uncredited, const Duration(seconds: 1));
    expect(find.text('Open lyrics'), findsOneWidget);
    await show(uncredited, const Duration(seconds: 2));
    await tester.pumpAndSettle();
    final text = tester.widget<Text>(find.text('One line'));
    expect(text.textSpan, isNull);
    expect(text.style?.color, Colors.white);
    for (final host in ['lrc.red', 'unison.betterlyrics.org']) {
      await show(LyricsResult(isSynced: true, syncedLines: [line],
          link: Uri.https(host, '/song')), const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('One line'), findsNothing);
      expect(find.text('Open lyrics'), findsOneWidget);
      expect(find.textContaining(host), findsNothing);
      await tester.tap(find.text('Open lyrics'));
      expect(opened, greaterThan(0));
    }
    expect(opened, 2);
  });
}
