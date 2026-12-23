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
                timedLine: line, position: position, waveActive: true),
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

  testWidgets('Original line-only preview uses subtle shimmer only while playing',
      (tester) async {
    const line = LyricLine(timestamp:Duration(seconds:1),text:'One line');
    Future<void> show(bool active, {bool reduced = false}) => tester.pumpWidget(
      MaterialApp(home: MediaQuery(data:MediaQueryData(disableAnimations:reduced),
        child:Scaffold(body:InlineLyricStatus(line.text, line:0,
          timedLine:line,position:const Duration(seconds:2),lineEnd:const Duration(seconds:3),waveActive:active)))));
    await show(true);
    expect(tester.widget<TimedLineShimmer>(find.byType(TimedLineShimmer)).progress,.5);
    final text = tester.widget<Text>(find.text(line.text));
    expect(text.style?.fontWeight, FontWeight.w600);
    expect(text.style?.color,Colors.white70);
    expect(text.style?.fontSize,isNull);
    expect(text.maxLines,1);
    await show(false);
    expect(find.byType(TimedLineShimmer),findsNothing);
    await show(true,reduced:true);
    expect(find.byType(PlayerTextWave),findsNothing);
    expect(find.text(line.text),findsOneWidget);
  });

  testWidgets('Parsed ELRC shows real timed words, never raw timestamps', (tester) async {
    final lyrics = LyricsResult(provider:LyricsProvider.lrclib,isSynced:true,
      syncedLines:LyricsService.parseLrc(
        '[00:02.00]<00:02.00>Blue <00:04.00>sky [Chorus]'));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:InlineLyricPreview(
      lyrics:lyrics,position:const Duration(seconds:3),hinglish:false,onTap:(){},
    ))));
    final rich = tester.widget<Text>(find.text('Blue sky [Chorus]'));
    final spans=(rich.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(spans.map((word)=>word.style?.color),
      [Color.lerp(Colors.white70,Colors.white,.5),Colors.white54]);
    expect(find.textContaining('00:02'),findsNothing);
    expect(find.textContaining('00:04'),findsNothing);
  });

  testWidgets('Compact credited primary shows its actual timed line and linked source corner',
      (tester) async {
    const first = Duration(seconds:2);
    const second = Duration(seconds:4);
    const primaryLine = LyricLine(timestamp:first,text:'Primary line',words:[
      LyricWord(timestamp:first,text:'Primary '),
      LyricWord(timestamp:second,text:'line'),
    ]);
    const alternate = LyricsResult(
      provider:LyricsProvider.youtubeCaptions,match:LyricsMatch.recording,isSynced:true,
      syncedLines:[LyricLine(timestamp:first,text:'Alternate line')],
    );
    final primary = LyricsResult(provider:LyricsProvider.lrcRed,
      match:LyricsMatch.recording,isSynced:true,syncedLines:[primaryLine],
      link:Uri.https('lrc.red','/'),compactAlternative:alternate);
    var opened=0;
    final linked=<Uri>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:InlineLyricPreview(
      lyrics:primary,position:const Duration(seconds:3),hinglish:false,
      onTap:()=>opened++,
      openCreditLink:(uri) async {linked.add(uri); return true;},
    ))));
    expect(find.text('Primary line'),findsOneWidget);
    expect(find.text('Alternate line'),findsNothing);
    final rich = tester.widget<Text>(find.text('Primary line'));
    final spans = (rich.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(spans.map((word)=>word.style?.color),
      [Color.lerp(Colors.white70,Colors.white,.5),Colors.white54]);
    final button=find.widgetWithText(TextButton,'lrc.red');
    expect(button,findsOneWidget);
    final hitSize=tester.getSize(button);
    expect(tester.getRect(find.text('Primary line')).right,
        lessThan(tester.getRect(button).left),
        reason:'timed lyric must appear before the required source');
    expect(tester.getRect(button).right,
        lessThanOrEqualTo(tester.getRect(find.byTooltip('Open full lyrics')).left));
    expect(hitSize.width,greaterThan(0));
    expect(hitSize.height, inInclusiveRange(24.0, 32.0),
        reason:'the original compact credit must not reserve a 48px row');
    await tester.tap(button);
    expect(opened,0);
    expect(linked,[Uri.https('lrc.red','/')]);
    await tester.tap(find.text('Primary line'));
    expect(opened,1);
  });

  testWidgets('Original small-phone lyric row stays one line and keeps provider links',
      (tester) async {
    const short = LyricLine(timestamp:Duration(seconds:1),text:'Short line');
    const long = LyricLine(timestamp:Duration(seconds:2),
      text:'A long and genuinely timed lyric that needs more than two lines on a compact screen',
      words:[
        LyricWord(timestamp:Duration(seconds:2),text:'A long and genuinely timed lyric '),
        LyricWord(timestamp:Duration(seconds:4),text:'that needs more than two lines on a compact screen'),
      ]);
    final data = LyricsResult(provider:LyricsProvider.unison,match:LyricsMatch.recording,
      isSynced:true,syncedLines:[short,long],credit:'Curator',
      authorLink:Uri.https('unison.betterlyrics.org','/curator/test'),
      link:Uri.https('unison.betterlyrics.org','/song/test'));
    var opened=0;
    Future<void> show(Duration p,{bool reduced=false}) => tester.pumpWidget(
      MaterialApp(home: MediaQuery(
        data: MediaQueryData(textScaler:TextScaler.linear(1.6),disableAnimations:reduced),
        child: Scaffold(body:Align(alignment:Alignment.topLeft,child:SizedBox(
          width:280,child:InlineLyricPreview(lyrics:data,position:p,
            hinglish:false,onTap:()=>opened++),
        ))),
      )));
    await show(const Duration(seconds:1));
    final allocation = find.byType(InlineLyricPreview);
    final initial = tester.getSize(allocation).height;
    await show(const Duration(seconds:3));
    await tester.pump(const Duration(milliseconds:60));
    expect(tester.takeException(),isNull);
    await tester.pumpAndSettle();
    final lyric = tester.widget<Text>(find.text(long.text));
    expect(lyric.style?.fontSize,isNull, reason:'inherit original theme font');
    expect(lyric.style?.fontWeight,FontWeight.w600);
    expect(lyric.maxLines,1);
    expect(lyric.overflow,TextOverflow.ellipsis);
    expect(tester.getSize(allocation).height,closeTo(initial,1),
      reason:'long lyrics must not stack a separate credit row');
    expect(initial,lessThan(48.0),reason:'compact lyric preview keeps original row size');
    expect(find.byTooltip('Open full lyrics'),findsOneWidget);
    expect(find.text('Lyrics from Unison'),findsOneWidget);
    expect(find.text('Curator'),findsOneWidget);
    expect(tester.getRect(find.text(long.text)).right,
        lessThan(tester.getRect(find.widgetWithText(TextButton,'Lyrics from Unison')).left));
    expect(tester.getRect(find.widgetWithText(TextButton,'Lyrics from Unison')).right,
        lessThanOrEqualTo(tester.getRect(find.widgetWithText(TextButton,'Curator')).left));
    expect(tester.getRect(find.widgetWithText(TextButton,'Curator')).right,
        lessThanOrEqualTo(tester.getRect(find.byTooltip('Open full lyrics')).left));
    expect(tester.takeException(),isNull);
    await tester.tap(find.byTooltip('Open full lyrics'));
    expect(opened,1);
    await show(const Duration(seconds:1),reduced:true);
    expect(find.byType(AnimatedSwitcher),findsNothing);
    expect(find.text('Short line'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('Short credited preview stays in one compact row at phone width', (tester) async {
    const line = LyricLine(timestamp: Duration(seconds: 2), text: 'Short line');
    final data = LyricsResult(provider: LyricsProvider.lrcRed, isSynced: true,
      syncedLines: const [line], link: Uri.https('lrc.red', '/'));
    Future<void> show(Duration at) => tester.pumpWidget(MaterialApp(home: Scaffold(
      body: Align(alignment: Alignment.topLeft, child: SizedBox(width: 280,
        child: InlineLyricPreview(lyrics: data, position: at, hinglish: false,
          onTap: () {}))))));
    await show(Duration.zero);
    final credit = find.widgetWithText(TextButton, 'lrc.red');
    final open = find.byKey(const ValueKey('instrumental_lyric_cue'));
    expect(open, findsOneWidget);
    expect(credit, findsOneWidget);
    expect(tester.getSize(find.byType(InlineLyricPreview)).height, lessThanOrEqualTo(32.0));
    expect(tester.getCenter(credit).dy, closeTo(tester.getCenter(open).dy, 1));
    await show(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Short line'), findsOneWidget);
    expect(tester.getCenter(credit).dy, closeTo(tester.getCenter(find.text('Short line')).dy, 1));
    expect(tester.getRect(find.text('Short line')).right, lessThan(tester.getRect(credit).left));
    expect(tester.takeException(), isNull);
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
    expect(find.byKey(const ValueKey('instrumental_lyric_cue')), findsOneWidget);
    await show(uncredited, const Duration(seconds: 2));
    await tester.pumpAndSettle();
    final text = tester.widget<Text>(find.text('One line'));
    expect(text.textSpan, isNull);
    expect(text.style?.color, Colors.white70);
    expect(find.byType(TextButton), findsNothing);
    for (final host in ['lrc.red', 'unison.betterlyrics.org']) {
      await show(LyricsResult(isSynced: true, syncedLines: [line],
          link: Uri.https(host, '/song')), const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('One line'), findsOneWidget);
      expect(find.byKey(const ValueKey('instrumental_lyric_cue')), findsNothing);
      final credit = host == 'lrc.red' ? 'lrc.red' : 'Lyrics from Unison';
      expect(find.widgetWithText(TextButton,credit),findsOneWidget);
      await tester.tap(find.text('One line'));
      expect(opened, greaterThan(0));
    }
    expect(opened, 2);
  });
}
