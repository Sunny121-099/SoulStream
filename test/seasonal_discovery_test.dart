import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/disliked_tracks.dart';
import 'package:soulstream/services/seasonal_discovery.dart';
import 'package:soulstream/services/seasonal_experience.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/seasonal_special_shelf.dart';

YouTubeVideoItem song(String id, String title,
    {String artist = 'Singer - Topic', String album = 'Studio Album',
     bool ai = false}) => YouTubeVideoItem(
  videoId: id,
  title: title,
  channelTitle: artist,
  thumbnailUrl: '',
  artistId: 'UC_artist',
  albumId: 'MPRE_album',
  album: album,
  duration: const Duration(minutes: 3),
  catalogAiDisclosed: ai,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final prefs = AppPreferences.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefs.init();
    await DislikedTracks.instance.ready;
  });

  test('no invented IDs, AI, nonseasonal, duplicate or hidden songs', () async {
    final eligible = song('aaaaaaaaaaa', 'Last Christmas');
    final hidden = song('bbbbbbbbbbb', 'Christmas Bells');
    await DislikedTracks.instance.toggle(hidden.toSong());
    try {
      final tracks = SeasonalDiscovery.rank(SeasonalShelfKind.christmas, [
        eligible, eligible,
        song('ccccccccccc', 'Jingle Bells', ai: true),
        song('ddddddddddd', 'Random Song'),
        song('fake', 'Christmas Song'),
        song('eeeeeeeeeee', 'Christmas Playlist'),
        hidden,
      ], personalized: false, languageCode: 'en');
      expect(tracks.map((s) => s.youtubeVideoId), ['aaaaaaaaaaa']);
      expect(tracks.single.explicitSearchSelection, isFalse);
      expect(tracks.single.isYouTubeMusic, isTrue);
    } finally {
      await DislikedTracks.instance.toggle(hidden.toSong());
    }
  });

  test('ranking respects original setting, content display and local taste',
      () async {
    final first = song('aaaaaaaaaaa', 'Jingle Bells', artist: 'One - Topic');
    final favorite = song('bbbbbbbbbbb', 'Last Christmas', artist: 'Two - Topic');
    final alternate = song('ccccccccccc', 'White Christmas (Remix)', artist: 'Three - Topic');
    final catalog = [first, favorite, alternate];
    expect(SeasonalDiscovery.rank(SeasonalShelfKind.christmas, catalog,
      personalized: false, languageCode: 'en',
      favorites: [favorite.toSong()]).first.youtubeVideoId, first.videoId);
    expect(SeasonalDiscovery.rank(SeasonalShelfKind.christmas, catalog,
      personalized: true, languageCode: 'en',
      favorites: [favorite.toSong()]).first.youtubeVideoId, favorite.videoId);
    await prefs.setPreferOriginalRecordings(true);
    final filtered = SeasonalDiscovery.rank(SeasonalShelfKind.christmas, catalog,
      personalized: true, languageCode: 'en',
      favorites: [favorite.toSong()],
      allowsDisplay: (s) => s.youtubeVideoId != first.videoId);
    expect(filtered.map((s) => s.youtubeVideoId), [favorite.videoId]);
    await prefs.setPreferOriginalRecordings(false);
  });

  test('New Year results and locale queries; personal evidence never in queries',
      () async {
    final queries = <String>[];
    final client = SeasonalDiscovery(search: (query) async {
      queries.add(query);
      return [song('aaaaaaaaaaa', 'New Year Party'),
        song('bbbbbbbbbbb', 'Jingle Bells'),
        song('ccccccccccc', 'Random Song')];
    });
    final result = await client.load(kind: SeasonalShelfKind.newYear,
      personalized: true, languageCode: 'hi', dataSaver: true,
      preferredArtists: ['Private taste marker']);
    expect(queries, ['Hindi New Year celebration party songs']);
    expect(result.map((s) => s.youtubeVideoId), ['aaaaaaaaaaa']);
    expect(SeasonalDiscovery.queries(SeasonalShelfKind.christmas,
      languageCode: 'as', dataSaver: false),
      ['Assamese Christmas songs carols', 'Christmas songs carols']);
  });

  test('when personalization disabled and catalog fails, no private fallback',
      () async {
    final private = song('aaaaaaaaaaa', 'Last Christmas');
    final client = SeasonalDiscovery(search: (_) async => throw StateError('offline'));
    final disabled = await client.load(kind: SeasonalShelfKind.christmas,
      personalized: false, languageCode: 'en', dataSaver: false,
      knownCatalog: [private], favorites: [private.toSong()]);
    expect(disabled, isEmpty);
    final enabled = await client.load(kind: SeasonalShelfKind.christmas,
      personalized: true, languageCode: 'en', dataSaver: false,
      knownCatalog: [private]);
    expect(enabled.single.youtubeVideoId, private.videoId);
  });

  testWidgets('chip loads only on tap, clears stale results and switches seasons',
      (tester) async {
    var calls = 0;
    final pending = Completer<List<Song>>();
    final track = song('aaaaaaaaaaa', 'Last Christmas').toSong();
    Widget subject(SeasonalShelfKind kind, int revision,
        Future<List<Song>> Function() load) => MaterialApp(
      home: Scaffold(body: SeasonalSpecialShelf(
        kind: kind, requestKey: revision,
        load: load, isEligible: (_) => true,
        songRow: (_, song, queue) => Text(song.title),
      )),
    );
    await tester.pumpWidget(subject(SeasonalShelfKind.christmas, 0, () {
      calls++;
      return pending.future;
    }));
    expect(calls, 0);
    await tester.tap(find.byKey(const ValueKey('seasonal-special-chip')));
    await tester.pump();
    expect(calls, 1);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.pumpWidget(subject(SeasonalShelfKind.newYear, 1,
        () async => []));
    pending.complete([track]);
    await tester.pumpAndSettle();
    expect(find.text('New Year Special'), findsOneWidget);
    expect(find.text(track.title), findsNothing);
    expect(calls, 1);
    await tester.tap(find.byKey(const ValueKey('seasonal-special-chip')));
    await tester.pumpAndSettle();
    expect(find.text('No matching seasonal songs right now.'), findsOneWidget);
  });

  testWidgets('opt-out control can be re-enabled', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SeasonalExperienceSwitch()),
    ));
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(prefs.seasonalExperience, isFalse);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(prefs.seasonalExperience, isTrue);
  });
}
