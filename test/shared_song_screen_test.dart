import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/shared_song_screen.dart';

const song = Song(id:'yt_12345678901',title:'Fixture Song',artist:'Fixture Artist',
    album:'',imageUrl:'',audioUrl:'https://music.youtube.com/watch?v=12345678901',
    youtubeVideoId:'12345678901',duration:Duration.zero);

void main() {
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
