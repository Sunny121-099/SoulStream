import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/home_recommendations.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/home_recommendations.dart';

YouTubeVideoItem _item(String id, String artist, {String? title}) =>
    YouTubeVideoItem(
      videoId: id,
      title: title ?? 'Song $id',
      channelTitle: artist,
      thumbnailUrl: '',
    );

List<Song> _songs(int count, [String name = 'Song']) => List.generate(
      count,
      (i) => Song(
        id: '$name $i',
        title: '$name $i',
        artist: 'Artist $i',
        album: '',
        imageUrl: '',
        audioUrl: '',
        duration: const Duration(minutes: 3),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await WeatherAtmosphere.instance.ready;
  });

  test('Interleaves sources, prioritizes new songs and removes duplicates', () {
    final tracks = homeRecommendations([
      [
        _item('old', 'Favorite'),
        _item('a', 'Singer'),
        _item('new', 'Favorite'),
        _item('b', 'Singer'),
      ],
      [
        _item('c', 'Other'),
        _item('c', 'Duplicate ID'),
        _item('d', ' other ', title: ' SONG C '),
        _item('', 'Missing'),
      ],
    ], preferredArtists: ['favorite'], recentlyPlayed: {'old'});

    expect(tracks.map((song) => song.youtubeVideoId), ['new', 'c', 'a', 'b', 'old']);
  });

  test('Refresh rotates results without dropping a small catalog', () {
    final tracks = List.generate(5, (i) => _item('$i', 'Same artist'));
    final first = homeRecommendations([tracks]);
    final next = homeRecommendations([tracks], rotation: 1);
    expect(next.first.id, isNot(first.first.id));
    expect(next.map((s) => s.id).toSet(), first.map((s) => s.id).toSet());
    expect(homeRecommendations([[]]), isEmpty);
  });

  Future<void> showHome(
    WidgetTester tester, {
    required List<Song> picks,
    Future<List<Song>> Function(HomeMood)? load,
    void Function(Song, List<Song>, String)? play,
    ValueChanged<Song>? more,
    double width = 354,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(
              child: HomeRecommendations(
                picks: picks,
                refreshCount: 0,
                loadMood: load ?? (_) async => [],
                onRefresh: () async {},
                onPlay: play ?? (_, __, ___) {},
                onMore: more ?? (_) {},
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  Future<void> select(WidgetTester tester, String label) async {
    final chip = find.widgetWithText(ChoiceChip, label);
    await tester.ensureVisible(chip);
    await tester.pump();
    await tester.tap(chip);
  }

  testWidgets('Two pages of nine covers and an independent Play all queue',
      (tester) async {
    final songs = _songs(30);
    late List<Song> queue;
    late Song current;
    Song? menu;
    await showHome(tester, picks: songs, play: (song, tracks, title) {
      current = song;
      queue = tracks;
    }, more: (song) => menu = song);
    expect(find.text('Song 0'), findsOneWidget);
    expect(find.text('Song 8'), findsOneWidget);
    expect(find.text('Song 18'), findsOneWidget);
    expect(find.text('Song mixes'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-270, 0));
    await tester.pumpAndSettle();
    // The artwork and label are painted under a full-cover InkWell.
    final cover = find.descendant(
      of: find.byType(PageView),
      matching: find.byType(InkWell),
    ).hitTestable().at(1);
    expect(find.text('Song 10'), findsOneWidget);
    await tester.tap(cover);
    expect(current, songs[10]);
    expect(queue, songs.take(18).toList());
    await tester.longPress(cover);
    expect(menu, songs[10]);
    await tester.tap(find.text('Play all'));
    expect(current, songs[18]);
    expect(queue, songs.skip(18).toList());
    await tester.tap(find.byTooltip('More options for Song 18'));
    expect(menu, songs[18]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Late responses cannot replace the selected mood', (tester) async {
    final romance = Completer<List<Song>>();
    final happy = Completer<List<Song>>();
    var requests = 0;
    await showHome(tester, width: 440, picks: _songs(9), load: (mood) {
      requests++;
      return mood == HomeMood.romance ? romance.future : happy.future;
    });
    await select(tester, 'Romance');
    await tester.pump();
    await select(tester, 'Feel good');
    await tester.pump();
    happy.complete(_songs(5, 'Happy'));
    await tester.pumpAndSettle();
    romance.complete(_songs(3, 'Romantic'));
    await tester.pumpAndSettle();
    expect(find.text('Happy 0'), findsOneWidget);
    expect(find.text('Romantic 0'), findsNothing);
    await select(tester, 'Romance');
    await tester.pumpAndSettle();
    expect(find.text('Romantic 0'), findsOneWidget);
    expect(requests, 2);
    await select(tester, 'Quick Picks');
    await tester.pumpAndSettle();
    expect(find.text('Song 0'), findsOneWidget);
  });

  testWidgets('Narrow screens handle failed loads, retry and one result',
      (tester) async {
    var searches = 0;
    await showHome(tester, width: 288, picks: _songs(1), load: (_) async {
      if (++searches == 1) return [];
      return _songs(1, 'Retry result');
    });
    await select(tester, 'Romance');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Retry result 0'), findsOneWidget);
    expect(find.text('Play all'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
