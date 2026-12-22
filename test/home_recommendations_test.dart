import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/home_recommendations.dart';
import 'package:soulstream/services/recommendation_filter.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/services/weather_discovery.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/design_effects.dart';
import 'package:soulstream/widgets/home_recommendations.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';

YouTubeVideoItem _item(String id, String artist, {String? title}) =>
    YouTubeVideoItem(
      videoId: id,
      title: title ?? 'Song $id',
      channelTitle: artist,
      thumbnailUrl: '',
      artistId: 'UC_${artist.trim()}',
      album: 'Album $id',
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

  testWidgets('Home keeps Search separate and shows one short mood line',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SamsungWeatherBanner(
          onSearch: () {},
          compactHomeHeader: true,
        ),
      ),
    ));
    final weather = find.byKey(const ValueKey('weatherSummary'));
    final search = find.byTooltip('Search songs or artists');
    expect(weather, findsOneWidget);
    expect(search, findsOneWidget);
    expect(tester.getTopLeft(weather).dy, greaterThan(tester.getBottomLeft(search).dy));
    expect(find.byKey(const ValueKey('weatherMoodHeadline')), findsOneWidget);
    expect(find.byKey(const ValueKey('weatherMoodSubtitle')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Missing cover can use the alternate thumbnail', (tester) async {
    const alternate = 'https://i.ytimg.com/vi/PkMkRsfTH2k/hqdefault.jpg';
    await tester.pumpWidget(const MaterialApp(
      home: ProgressiveArtworkImage(
        url: '',
        fallbackUrl: alternate,
        width: 80,
        height: 80,
      ),
    ));
    expect(find.byWidgetPredicate((widget) =>
        widget is ProgressiveArtworkImage && widget.url == alternate),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('Reported Valhalla release is excluded without blocking other artists', () {
    final reported = _item('PkMkRsfTH2k', 'Ragal Ironbull - Topic',
        title: 'VALHALLA CALLING');
    final alternate = _item('new-upload', 'Ragal Ironbull',
        title: 'VALHALLA CALLING');
    final other = _item('original', 'Miracle of Sound',
        title: 'Valhalla Calling');
    expect(RecommendationFilter.isEligibleVideo(reported), isFalse);
    expect(RecommendationFilter.isEligibleSong(alternate.toSong()), isFalse);
    expect(RecommendationFilter.isEligibleVideo(other), isTrue);
  });

  test('AutoPlay falls back when radio contains only queued or rejected songs',
      () async {
    final picked = await RecommendationFilter.autoPlayCandidates(
      mix: () async => [
        _item('queued', 'KAROL G'),
        _item('long', 'Random channel', title: 'Three hours of relaxation'),
        const YouTubeVideoItem(
          videoId: 'unknown',
          title: 'Unverified upload',
          channelTitle: 'Unknown',
          thumbnailUrl: '',
        ),
      ],
      fallback: () async => [
        _item('queued', 'KAROL G'),
        _item('next', 'KAROL G'),
        _item('next', 'KAROL G'),
        _item('loop', 'Random channel', title: 'Extended loop'),
      ],
      isQueued: (item) => item.videoId == 'queued',
    );
    expect(picked.map((item) => item.videoId), ['next']);
  });

  test('AutoPlay keeps an eligible related mix without a catalog request',
      () async {
    var fallbacks = 0;
    final picked = await RecommendationFilter.autoPlayCandidates(
      mix: () async => [_item('related', 'KAROL G')],
      fallback: () async {
        fallbacks++;
        return [_item('fallback', 'KAROL G')];
      },
      isQueued: (_) => false,
    );
    expect(fallbacks, 0);
    expect(picked.single.videoId, 'related');
  });

  test('AutoPlay ranks close credits ahead of unrelated radio rows', () async {
    final seed = _item('seed', 'Rishi Roy, Dabzee', title: 'NISHANI').toSong();
    final picks = await RecommendationFilter.autoPlayCandidates(
      seed: seed,
      mix: () async => [
        _item('other', 'Khesari Lal Yadav', title: 'Maai'),
        _item('closer', 'Dabzee - Topic'),
      ],
      fallback: () async => [],
      isQueued: (_) => false,
    );
    expect(picks.map((item) => item.videoId), ['closer', 'other']);
  });

  test('AutoPlay skips contradictory language and unrelated search fallback', () async {
    final seed = _item('seed', 'Dabzee', title: 'Nishani (Malayalam)').toSong();
    final other = _item('other', 'Khesari Lal Yadav', title: 'Maai (Bhojpuri)');
    final picks = await RecommendationFilter.autoPlayCandidates(
      seed: seed,
      mix: () async => [other],
      fallback: () async => [
        _item('generic', 'Random channel'),
        _item('same', 'Dabzee - Topic'),
      ],
      isQueued: (_) => false,
    );
    expect(picks.single.videoId, 'same');

    final bhojpuriSeed = _item('bhojpuri', 'Khesari Lal Yadav',
        title: 'Maai (Bhojpuri)').toSong();
    final sameLanguage = await RecommendationFilter.autoPlayCandidates(
      seed: bhojpuriSeed,
      mix: () async => [_item('bhojpuri-related', 'Pawan Singh', title: 'A song (Bhojpuri)')],
      fallback: () async => [],
      isQueued: (_) => false,
    );
    expect(sameLanguage.single.videoId, 'bhojpuri-related');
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

  test('Fresh songs outrank recent plays from every source', () {
    final recent = _item('old', 'Artist', title: 'My song').toSong();
    final tracks = homeRecommendations([
      [_item('upload', 'Artist - Topic', title: 'My song (Official Audio)')],
      [_item('played', 'Other')],
      [_item('first', 'New'), _item('second', 'New')],
    ], preferredArtists: ['Artist'], recentlyPlayed: {'played'}, recentSongs: [recent]);
    expect(tracks.take(2).map((s) => s.youtubeVideoId), ['first', 'second']);
    expect(tracks.length, 4);
  });

  test('Merges upload labels while keeping remixes, covers and distinct scripts', () {
    final tracks = homeRecommendations([
      [
        _item('a', 'Singer', title: 'তুমি  আমার'),
        _item('b', 'Singer - Topic', title: ' তুমি আমার [Official Music Video]'),
        _item('c', 'SINGER', title: 'তুমি আমার | Official Audio'),
        _item('d', 'Singer', title: 'তুমি আমার (Remix)'),
        _item('e', 'Another singer', title: 'তুমি আমার'),
        _item('f', 'Singer', title: 'Tum Ho'),
        _item('g', 'Singer', title: 'Tum Ho (Live)'),
      ]
    ]);
    expect(tracks.map((s) => s.youtubeVideoId), unorderedEquals(['a','d','e','f','g']));
  });

  test('Refresh replaces the previous nine covers when alternatives exist', () {
    final source = List.generate(20, (i) => _item('id$i', 'Artist $i'));
    final first = homeRecommendations([source]).take(9).toList();
    final next = homeRecommendations([source], rotation: 1, previousPicks: first);
    final seen = first.map((song) => song.youtubeVideoId).toSet();
    expect(next.take(9).any((s) => seen.contains(s.youtubeVideoId)), isFalse);
    expect(next.length, 20);
    final small = homeRecommendations([source.take(3).toList()], previousPicks: first);
    expect(small.length, 3);
  });

  test('Balances favorite collaborations with discovery and artist variety', () {
    final songs = homeRecommendations([
      [
        for (var i = 0; i < 7; i++) _item('new$i', 'New $i'),
        _item('collab', 'First, Favorite'),
        _item('repeat', 'First, Other'),
        _item('solo', 'Favorite'),
        _item('last', 'Last'),
      ],
    ], preferredArtists: ['Favorite']);
    expect(songs.first.youtubeVideoId, 'collab');
    expect(songs[1].youtubeVideoId, 'new0');
    expect(songs[3].youtubeVideoId, 'solo');
    expect(songs.take(9).map((s) => s.artist.split(', ').first).toSet().length, 9);
  });

  test('Home keeps the existing filters and rotates mood searches within budget', () {
    expect(HomeMood.values.map((m) => m.label), [
      'Quick Picks', 'Weather', 'Romance', 'Feel good', 'Party', 'Energize', 'Commute',
      'Focus', 'Workout', 'Chill', 'Sleep',
    ]);
    expect(HomeMood.weather.searches(0, dataSaver: false), isEmpty);
    for (final mood in HomeMood.values.skip(2)) {
      final normal = mood.searches(0, dataSaver: false);
      final refreshed = mood.searches(1, dataSaver: false);
      expect(normal, [mood.query, mood.alternate]);
      expect(refreshed.toSet().difference(normal.toSet()), hasLength(1));
      expect(mood.searches(1, dataSaver: true), [mood.alternate]);
    }
  });

  Future<void> showHome(
    WidgetTester tester, {
    required List<Song> picks,
    Future<List<Song>> Function(HomeMood)? load,
    void Function(Song, List<Song>, String)? play,
    ValueChanged<Song>? more,
    VoidCallback? applyPending,
    VoidCallback? dismissPending,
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
                onPlay: (s, q, t, _) => play?.call(s, q, t),
                onMore: more ?? (_) {},
                onApplyPending: applyPending,
                onDismissPending: dismissPending,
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

  testWidgets('New artists uses visible music and Weather loads only on demand',
      (tester) async {
    final tracks = _songs(5);
    final calls = <WeatherSound>[];
    final rain = Completer<List<Song>>();
    final played = <String>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: SizedBox(width: 340, child: SingleChildScrollView(
        child: HomeRecommendations(
          picks: tracks, refreshCount: 0,
          unfamiliar: {tracks[1].id, tracks[3].id},
          program: (scene: 'Rain', match: WeatherSound.window,
              contrast: WeatherSound.movement),
          loadWeather: (sound) {
            calls.add(sound);
            return sound == WeatherSound.window
                ? rain.future : Future.value(_songs(2, 'Dance'));
          },
          loadMood: (_) async => [],
          onPlay: (_, queue, title, origin) => played.addAll(queue.map((s) => s.id)),
          onMore: (_) {},
        ),
      )),
    )));
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('quick_picks_discovery_menu'));
    expect(menu, findsOneWidget);
    expect(find.text('New artists'), findsNothing);
    expect(find.byType(FilterChip), findsNothing);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    final newArtists = find.widgetWithText(
      CheckedPopupMenuItem<bool>, 'New artists');
    expect(tester.widget<CheckedPopupMenuItem<bool>>(newArtists).checked, isFalse);
    await tester.tap(newArtists);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick_picks_play_all')));
    expect(played, [tracks[1].id, tracks[3].id]);
    expect(find.byTooltip('Quick Picks options · New artists selected'), findsOneWidget);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckedPopupMenuItem<bool>>(newArtists).checked, isTrue);
    final all = find.widgetWithText(CheckedPopupMenuItem<bool>, 'Quick Picks');
    expect(tester.widget<CheckedPopupMenuItem<bool>>(all).checked, isFalse);
    await tester.tap(all);
    await tester.pumpAndSettle();
    played.clear();
    await tester.tap(find.byKey(const ValueKey('quick_picks_play_all')));
    expect(played, tracks.map((s) => s.id).toList());
    expect(calls, isEmpty);
    await select(tester, 'Weather');
    await tester.pump();
    expect(find.text('Rain · Acoustic soul'), findsOneWidget);
    await tester.tap(find.text('Lift it'));
    await tester.pumpAndSettle();
    rain.complete(_songs(2, 'Acoustic'));
    await tester.pumpAndSettle();
    expect(find.text('Dance 0'), findsOneWidget);
    expect(find.text('Acoustic 0'), findsNothing);
    await tester.tap(find.text('Match sky'));
    await tester.pumpAndSettle();
    expect(find.text('Acoustic 0'), findsOneWidget);
    expect(calls, [WeatherSound.window, WeatherSound.movement]);
  });

  for (final reduced in [false, true]) {
    testWidgets('One pill follows rapid taps with reduced motion $reduced', (tester) async {
      final platform = tester.binding.platformDispatcher;
      platform.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: reduced);
      addTearDown(platform.clearAccessibilityFeaturesTestValue);
      await showHome(tester, width: 600, picks: _songs(1));
      final pill = find.byKey(const ValueKey('quick_picks_indicator'));
      final start = tester.getRect(pill);
      final romance = find.widgetWithText(ChoiceChip, 'Romance');
      final next = find.widgetWithText(ChoiceChip, 'Feel good');
      await tester.tap(romance);
      await tester.pump();
      expect(tester.widget<ChoiceChip>(romance).selected, isTrue);
      final label = tester.widget<ChoiceChip>(romance).labelStyle!.color!;
      final paint = tester.widget<DecoratedBox>(pill).decoration as BoxDecoration;
      for (final color in [paint.color!, const Color(0xFF191921)]) {
        final ratio = (label.computeLuminance() + .05) / (color.computeLuminance() + .05);
        expect(ratio, greaterThanOrEqualTo(4.5));
      }
      if (!reduced) {
        expect(tester.getRect(pill), start);
        await tester.pump(const Duration(milliseconds: 45));
        expect(tester.getRect(pill).left, greaterThan(start.left));
      }
      await tester.tap(next);
      await tester.pump();
      expect(tester.widget<ChoiceChip>(next).selected, isTrue);
      if (!reduced) await tester.pump(const Duration(milliseconds: 300));
      expect(pill, findsOneWidget);
      expect(tester.getRect(pill).center.dx, closeTo(tester.getRect(next).center.dx, .1));
      expect(tester.getRect(pill).width, closeTo(tester.getRect(next).width, .1));
    });
  }

  testWidgets('Pending refresh is inline and dismissible above Quick Picks',
      (tester) async {
    final picks = _songs(3);
    var refreshes = 0;
    var dismisses = 0;
    Future<void> buildPending() => showHome(
      tester,
      picks: picks,
      applyPending: () => refreshes++,
      dismissPending: () => dismisses++,
    );
    await buildPending();
    final control = find.byKey(const ValueKey('quick_picks_pending_refresh'));
    final grid = find.byType(PageView);
    expect(tester.getBottomLeft(control).dy, lessThan(tester.getTopLeft(grid).dy));
    await tester.tap(find.text('Refresh picks'));
    expect(refreshes, 1);
    await tester.tap(find.byTooltip('Dismiss new recommendations'));
    expect(dismisses, 1);
    await showHome(tester, picks: picks);
    expect(control, findsNothing);
  });

  testWidgets('Quick Picks artwork fills a square card without forcing square decoding',
      (tester) async {
    await showHome(tester, picks: _songs(3));
    final cover = find.descendant(
      of: find.byType(PageView),
      matching: find.byType(ProgressiveArtworkImage),
    ).first;
    final artwork = tester.widget<ProgressiveArtworkImage>(cover);
    final size = tester.getSize(cover);
    expect(size.width, closeTo(size.height, 0.01));
    expect(artwork.fit, BoxFit.cover);
    expect(artwork.width, isNull);
    expect(artwork.height, size.height);
  });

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
    expect(queue, [songs[10]]);
    await tester.longPress(cover);
    expect(menu, songs[10]);
    final quickPicksPlayAll = find.byKey(const ValueKey('quick_picks_play_all'));
    await tester.ensureVisible(quickPicksPlayAll);
    await tester.tap(quickPicksPlayAll);
    expect(current, songs.first);
    expect(queue, songs.take(18).toList());
    final songMixesPlayAll = find.widgetWithText(OutlinedButton, 'Play all');
    await tester.ensureVisible(songMixesPlayAll);
    await tester.tap(songMixesPlayAll);
    expect(current, songs[18]);
    expect(queue, songs.skip(18).toList());
    final singleMixSong = find.text('Song 19');
    await tester.ensureVisible(singleMixSong);
    await tester.pumpAndSettle();
    await tester.tap(singleMixSong);
    expect(current, songs[19]);
    expect(queue, [songs[19]]);
    final more = find.byTooltip('More options for Song 18');
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    expect(menu, songs[18]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('An individual mood pick is a seed; Play all keeps display order',
      (tester) async {
    final tracks = _songs(3, 'Mood Track');
    late Song selected;
    late List<Song> queue;
    await showHome(tester, picks: _songs(1), load: (_) async => tracks,
      play: (song, list, _) {
        selected = song;
        queue = list;
      });
    await select(tester, 'Romance');
    await tester.pumpAndSettle();
    final cover = find.descendant(of: find.byType(PageView),
        matching: find.byType(InkWell)).hitTestable().at(1);
    await tester.tap(cover);
    expect(selected, tracks[1]);
    expect(queue, [tracks[1]]);
    await tester.tap(find.byKey(const ValueKey('mood_picks_play_all')));
    expect(selected, tracks.first);
    expect(queue, tracks);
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
