import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/widgets/music_shelves.dart';

void main() {
  testWidgets('Featured music remains without the duplicate mood shelf', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: SingleChildScrollView(child: SizedBox(width: 310,
        child: MusicShelves(tracks: [
          Song(id: '1', title: 'Featured song', artist: 'Test artist',
            album: '', imageUrl: '', audioUrl: '', duration: Duration.zero),
        ]))),
    )));
    expect(find.text('Featured song'), findsOneWidget);
    expect(find.text('Find Your Mood'), findsNothing);
    expect(find.text('Show all'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
