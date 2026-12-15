import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/models/weather_mood.dart';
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
        youtubeVideoId: '$name $i',
        title: '$name $i',
        artist: 'Artist $i',
        album: '',
        imageUrl: '',
        audioUrl: '',
        duration: const Duration(minutes: 3),
      ),
    );

HomeScene _scene({
  int hour = 18,
  bool automatic = true,
  bool local = true,
  bool saver = false,
  int weatherCode = 61,
}) {
  final now = DateTime(2026, 12, 15, hour);
  return homeScene(
    now: now,
    automatic: automatic,
    useLocation: local,
    dataSaver: saver,
    weather: WeatherData.fromWmoCode(
      temperature: 21,
      code: weatherCode,
      cityName: 'Private Town',
      placeType: WeatherPlaceType.mountain,
      now: now,
    ),
  );
}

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

  test('Home uses broad conditions and honours location and data preferences', () {
    final scene = _scene();
    expect(scene.sources, [HomeMood.time, HomeMood.location, HomeMood.weather]);
    expect(scene.timeQuery, contains('evening'));
    expect(scene.locationQuery, contains('mountain'));
    expect(scene.weatherQuery, contains('rain'));
    for (final mood in scene.sources) {
      expect(scene.queryFor(mood), isNot(contains('Private Town')));
    }
    expect(_scene(hour: 23).period, 'Late Night');
    expect(_scene(hour: 5).period, 'Early Morning');
    expect(_scene(hour: 8).period, 'Morning');
    expect(_scene(hour: 12).period, 'Noon');
    expect(_scene(hour: 15).period, 'Afternoon');
    expect(_scene(hour: 20).period, 'Night');
    expect(_scene(local: false).weatherQuery, isNull);
    expect(_scene(local: false).locationQuery, isNull);
    expect(_scene(saver: true).sources, [HomeMood.time]);
    expect(_scene(automatic: false).sources, isEmpty);
    expect(_scene(automatic: false).place, isNull);
  });

  test('The blended queue includes each source and keeps a single copy of a song', () {
    final base = _songs(3);
    final tracks = blendHomePicks(base, [
      _songs(1, 'Time'),
      [base.first, ..._songs(1, 'Place')],
      _songs(1, 'Rain'),
    ]);
    expect(tracks.map((song) => song.title), unorderedEquals([
      'Song 0', 'Song 1', 'Song 2', 'Time 0', 'Place 0', 'Rain 0',
    ]));
    expect(blendHomePicks(base, [[], []]), same(base));
  });

  Future<void> showHome(
    WidgetTester tester, {
    required List<Song> picks,
    HomeScene? scene,
    VoidCallback? setup,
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
                scene: scene ?? _scene(automatic: false),
                onLocalSetup: setup ?? () {},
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
    await select(tester, 'For You');
    await tester.pumpAndSettle();
    expect(find.text('Song 0'), findsOneWidget);
  });

  testWidgets('For You keeps picks visible and reuses its filter searches', (tester) async {
    final weather = Completer<List<Song>>();
    final calls = <HomeMood>[];
    await showHome(tester, picks: _songs(2), scene: _scene(), load: (mood) {
      calls.add(mood);
      if (mood == HomeMood.weather) return weather.future;
      return Future.value(_songs(1, mood.label));
    });
    expect(find.text('Song 0'), findsOneWidget);
    weather.complete(_songs(1, 'Rain'));
    await tester.pumpAndSettle();
    for (final title in ['Location 0', 'Rain 0', 'Time 0', 'Song 0']) {
      expect(find.text(title), findsOneWidget);
    }
    await select(tester, 'Weather');
    await tester.pumpAndSettle();
    expect(find.text('Rain 0'), findsOneWidget);
    expect(find.text('Time 0'), findsNothing);
    await select(tester, 'Quick Picks');
    await tester.pumpAndSettle();
    expect(find.text('Song 0'), findsOneWidget);
    expect(find.text('Rain 0'), findsNothing);
    expect(calls, [HomeMood.time, HomeMood.location, HomeMood.weather]);
  });

  testWidgets('Location stays optional and time is usable without it', (tester) async {
    var settings = 0;
    final calls = <HomeMood>[];
    await showHome(tester, width: 288, picks: _songs(2), setup: () => settings++,
        load: (mood) async {
      calls.add(mood);
      return _songs(1, mood.label);
    });
    await select(tester, 'Location');
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.tap(find.text('Settings'));
    expect(settings, 1);
    await tester.tap(find.text('Use time instead'));
    await tester.pumpAndSettle();
    expect(calls, [HomeMood.time]);
    expect(find.text('Time 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Location opt-out discards pending weather and place results', (tester) async {
    final pending = Completer<List<Song>>();
    Future<List<Song>> load(HomeMood mood) => mood == HomeMood.time
        ? Future.value(_songs(1, 'Clock')) : pending.future;
    await showHome(tester, picks: _songs(1), scene: _scene(), load: load);
    await showHome(tester, picks: _songs(1), scene: _scene(local: false), load: load);
    pending.complete(_songs(1, 'Old location'));
    await tester.pumpAndSettle();
    expect(find.text('Clock 0'), findsOneWidget);
    expect(find.text('Old location 0'), findsNothing);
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
