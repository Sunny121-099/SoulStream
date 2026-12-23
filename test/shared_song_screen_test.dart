import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/shared_song_screen.dart';
import 'package:soulstream/services/song_share_link.dart';

const song = Song(id:'yt_12345678901',title:'Fixture Song',artist:'Fixture Artist',
    album:'',imageUrl:'',audioUrl:'https://music.youtube.com/watch?v=12345678901',
    youtubeVideoId:'12345678901',duration:Duration.zero);

void main() {
  test('preview activation uses branded outgoing URL only with verified gate', () {
    const enabled = bool.fromEnvironment('SOULSTREAM_TRACK_LINKS_READY');
    const preview = bool.fromEnvironment('SOULSTREAM_PREVIEW');
    expect(previewSharedLinkImport, enabled && preview);
    final text = SongShareLink.shareText(song);
    const path = preview ? '/SoulStream/test-song/' : '/SoulStream/song/';
    const otherPath = preview ? '/SoulStream/song/' : '/SoulStream/test-song/';
    expect(text.contains('https://${SongShareLink.host}$path?v=12345678901'), enabled);
    expect(text.contains('https://${SongShareLink.host}$otherPath?v='), isFalse);
    expect(text.contains('https://music.youtube.com/watch?v='), !enabled);
  });

  testWidgets('preview link dialog validates exact pasted URL and returns only after explicit Open',
      (tester) async {
    String? accepted;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(onPressed: () async {
        accepted = await showDialog<String>(context:context,
          builder: (_) => const SharedSongLinkDialog());
      }, child: const Text('Open dialog')),
    ))));
    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'https://example.test/?v=12345678901');
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Paste one valid SoulStream song link.'), findsOneWidget);
    expect(accepted, isNull);
    await tester.enterText(find.byType(TextField),
      'https://sunny121-099.github.io/SoulStream/song/?v=12345678901');
    expect(accepted, isNull);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(accepted, '12345678901');
    accepted = null;
    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),
      'https://craftedbysunny.github.io/SoulStream/song/?v=12345678901');
    expect(accepted,isNull);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(accepted,'12345678901');
  });

  testWidgets('opening shared song never starts playback until explicit tap',
      (tester) async {
    String? requested;
    Song? played;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(
      builder:(context)=>TextButton(onPressed:()=>Navigator.of(context).push(
        MaterialPageRoute<void>(builder:(_)=>SharedSongScreen(
          videoId:'12345678901',
          resolveForTesting:(id) async { requested=id; return song; },
          playForTesting:(track)=>played=track,
        ))),child:const Text('Open incoming link')),
    ))));
    await tester.tap(find.text('Open incoming link'));
    await tester.pumpAndSettle();
    expect(requested,'12345678901');
    expect(find.text('Fixture Song'),findsOneWidget);
    expect(played,isNull);
    await tester.tap(find.text('Play song'));
    await tester.pumpAndSettle();
    expect(played,song);
  });

  testWidgets('invalid and mismatched recording cannot present Play action',
      (tester) async {
    var resolverCalls=0;
    await tester.pumpWidget(MaterialApp(home:SharedSongScreen(
      videoId:'https://example.test',resolveForTesting:(_) async {
        resolverCalls++; return song;
      },
    )));
    await tester.pumpAndSettle();
    expect(resolverCalls,0);
    expect(find.text('Play song'),findsNothing);
    await tester.pumpWidget(MaterialApp(home:SharedSongScreen(
      key: const ValueKey('mismatch'),videoId:'00000000000',
      resolveForTesting:(_) async { resolverCalls++; return song; },
    )));
    await tester.pumpAndSettle();
    expect(resolverCalls,1);
    expect(find.text('Play song'),findsNothing);
    expect(find.textContaining('could not be verified'),findsOneWidget);
  });
}
