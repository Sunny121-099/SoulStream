import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/playback_origin.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/origin_destination.dart';
import 'package:soulstream/screens/youtube_screen.dart';
import 'package:soulstream/services/player_manager.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/output_controls.dart';
import 'package:soulstream/widgets/sweet_buttons.dart';
import 'package:soulstream/widgets/track_slider.dart';

const _result = YouTubeVideoItem(videoId: 'newer123456', title: 'Fresh result',
    channelTitle: 'Singer', thumbnailUrl: '');

class _Catalog extends YouTubeApiService {
  final songs = <String, Completer<YouTubeSearchResult>>{};
  final suggestions = <String, Completer<YouTubeSuggestionsResult>>{};
  final artists = <String, Completer<List<CatalogEntry>>>{};
  bool available = true;

  @override
  Future<YouTubeSearchResult> searchCatalog(String query) =>
      (songs[query] = Completer<YouTubeSearchResult>()).future;

  @override
  Future<YouTubeSuggestionsResult> searchSuggestions(String query) =>
      (suggestions[query] = Completer<YouTubeSuggestionsResult>()).future;

  @override
  Future<List<CatalogEntry>> searchEntries(String query, CatalogKind kind) =>
      (artists[query] = Completer<List<CatalogEntry>>()).future;

  @override
  Future<YouTubeSearchResult> playlistTracks(String browseId) async =>
      YouTubeSearchResult(items: available ? [_result] : []);

  @override
  Future<CatalogPage> loadPage(CatalogEntry entry) async =>
      (entry: entry, tracks: <Song>[if (available) _result.toSong()],
       albums: <CatalogEntry>[]);
}

// Uses the platform harness in player_and_transitions_test.
void previewChecks() {
  test('Every origin round trips and missing destinations stay hidden', () async {
    final catalog = _Catalog();
    final player = PlayerManager();
    final queue = player.queue.toList();
    final current = player.currentSong;
    final labels = {
      const PlaybackOrigin(OriginType.quickPicks, 'picks'): 'Back to Quick Picks',
      const PlaybackOrigin(OriginType.search, 'Open album', mode: 'song'): 'Back to search results',
      const PlaybackOrigin(OriginType.playlist, 'p1'): 'Open playlist',
      const PlaybackOrigin(OriginType.catalogPlaylist, 'VL1', name: 'Mix'): 'Open playlist',
      const PlaybackOrigin(OriginType.catalogMix, 'VL2', name: 'Album'): 'Open mix',
      const PlaybackOrigin(OriginType.album, 'MPRE1', name: 'Playlist'): 'Open album',
      const PlaybackOrigin(OriginType.artist, 'UC1', name: 'Artist'): 'Open artist',
      const PlaybackOrigin(OriginType.mix, 'seed'): 'Open mix',
    };
    Future<OriginDestination?> resolve(PlaybackOrigin? source) =>
        OriginDestination.resolve(source, catalog: catalog,
          canReturn: (_) => catalog.available, playlistExists: (_) => catalog.available,
          mixExists: (_) => catalog.available);
    for (final entry in labels.entries) {
      final restored = PlaybackOrigin.read(entry.key.toJson())!;
      expect(restored.toJson(), entry.key.toJson());
      expect((await resolve(restored))?.source.label, entry.value);
    }
    catalog.available = false;
    for (final source in labels.keys) {
      expect(await resolve(source), isNull);
    }
    expect(await resolve(null), isNull);
    expect(PlaybackOrigin.read({'type': 'search', 'id': ''}), isNull);
    expect(PlaybackOrigin.read({'type': 'bogus', 'id': 'p1'}), isNull);
    expect(player.queue, queue);
    expect(player.currentSong, current);
  });

  testWidgets('Like follows the saved track through reversals and motion changes', (tester) async {
    final player = PlayerManager();
    const first = Song(id: 'heart1', title: 'First', artist: 'A', album: '',
        imageUrl: '', audioUrl: 'first.mp3', duration: Duration.zero);
    const second = Song(id: 'heart2', title: 'Second', artist: 'B', album: '',
        imageUrl: '', audioUrl: 'second.mp3', duration: Duration.zero);
    Future<void> show(Song song, {bool reduced = false}) =>
        tester.pumpWidget(MaterialApp(home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Scaffold(body: ListenableBuilder(
            listenable: player,
            builder: (_, __) => SweetHeartButton(key: ValueKey(song.id),
              liquid: true, isFavorite: player.isFavorite(song),
              onToggle: () => player.toggleFavorite(song)),
          )),
        )));
    double fill() => (tester.widget<ClipPath>(find.byWidgetPredicate(
        (w) => w is ClipPath && w.clipper is HeartFill)).clipper as HeartFill).fraction;
    Future<void> tap() async {
      await tester.tap(find.byType(SweetHeartButton));
      await tester.pump();
    }
    await show(first);
    await tap();
    await tester.pump(const Duration(milliseconds: 120));
    final partial = fill();
    expect(partial, inExclusiveRange(0, 1));
    await tap();
    await tester.pump(const Duration(milliseconds: 40));
    expect(fill(), lessThan(partial));
    await tap();
    await show(second);
    expect(fill(), 0);
    expect(player.isFavorite(first), isTrue);
    expect(player.isFavorite(second), isFalse);
    await show(first, reduced: true);
    expect(fill(), 1);
    await tap();
    expect(fill(), 0);
    expect(player.isFavorite(first), isFalse);
    await tester.pump(const Duration(milliseconds: 60)); // Finish the like haptic.
  });

  testWidgets('Expansion focuses, songs win the race and collapse keeps results', (tester) async {
    final api = _Catalog();
    await tester.pumpWidget(MaterialApp(home: YouTubeScreen(api: api)));
    Future<void> press(String label) async {
      await tester.tap(find.byTooltip(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
    }
    await press('Expand search');
    expect(tester.testTextInput.isVisible, isTrue);
    for (final q in ['older', 'newer']) {
      await tester.enterText(find.byType(TextField), q);
      await tester.pump(const Duration(milliseconds: 300));
    }
    const other = YouTubeVideoItem(videoId: 'other123456', title: 'Other result',
        channelTitle: 'Other singer', thumbnailUrl: '');
    api.songs['newer']!.complete(const YouTubeSearchResult(items: [_result, other]));
    await tester.pump();
    await tester.pump();
    expect(find.text('Fresh result'), findsOneWidget);
    api.songs['older']!.complete(const YouTubeSearchResult());
    api.suggestions['older']!.complete(const YouTubeSuggestionsResult(queries: ['Stale suggestion']));
    api.artists['older']!.complete(const [CatalogEntry(kind: CatalogKind.artist, name: 'Stale artist')]);
    api.suggestions['newer']!.complete(const YouTubeSuggestionsResult());
    api.artists['newer']!.complete([]);
    await tester.pump();
    expect(find.textContaining('Stale'), findsNothing);
    await press('Collapse search');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text('Fresh result'), findsOneWidget);
    await press('Expand search');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'newer');
    final player = PlayerManager();
    final wasAutoPlay = player.autoPlayMix;
    await tester.runAsync(() async { player.setAutoPlayMix(false); });
    final chosen = find.text('Other result');
    await tester.ensureVisible(chosen);
    await tester.runAsync(() async { await tester.tap(chosen); });
    await tester.pump();
    expect(player.queue.map((song) => song.youtubeVideoId), [other.videoId]);
    await tester.runAsync(() => player.stopPlayback());
    await tester.runAsync(() async { player.setAutoPlayMix(wasAutoPlay); });
    await press('Clear search');
    expect(find.text('Fresh result'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Last Christmas exact recording wins and repeated search stays stable', (tester) async {
    final api = _Catalog();
    const query = 'Last Christmas';
    const official = YouTubeVideoItem(videoId: 'GJvGf_ifiKw',
        title: query, channelTitle: 'Wham!', thumbnailUrl: '',
        album: query, artistId: 'UC_wham_fixture', albumId: 'MPRE_original');
    const ai = YouTubeVideoItem(videoId: 'AIcover0011',
        title: 'Last Christmas (AI cover)', channelTitle: 'Synthetic versions',
        thumbnailUrl: '');
    const provisional = YouTubeVideoItem(videoId: 'suggest0001',
        title: 'Provisional cover', channelTitle: 'Suggestion', thumbnailUrl: '');
    await tester.pumpWidget(MaterialApp(home: YouTubeScreen(api: api)));
    await tester.tap(find.byTooltip('Expand search'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await tester.enterText(find.byType(TextField), query);
    await tester.pump(const Duration(milliseconds: 300));
    final first = api.songs[query]!;
    final oldArtist = api.artists[query]!;
    api.suggestions[query]!.complete(const YouTubeSuggestionsResult(
        tracks: [provisional]));
    await tester.pump();
    // Provisional song suggestions must not appear while real songs are pending.
    expect(find.text('Provisional cover'), findsNothing);
    first.complete(const YouTubeSearchResult(items: [ai]));
    await tester.pump();
    await tester.pump();
    expect(find.text('Last Christmas (AI cover)'), findsOneWidget);

    // Use the on-screen submit control rather than awaiting an IME platform
    // message whose handler can own an intentionally unresolved request.
    await tester.tap(find.byTooltip('Search'));
    await tester.pump();
    final second = api.songs[query]!;
    expect(second, isNot(same(first)));
    expect(find.text('Last Christmas (AI cover)'), findsOneWidget);
    second.complete(const YouTubeSearchResult(items: [ai, official, official]));
    await tester.pump();
    await tester.pump();
    expect(find.text('Wham!'), findsOneWidget);
    expect(find.text('Last Christmas (AI cover)'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const ValueKey('GJvGf_ifiKw'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('AIcover0011'))).dy));

    oldArtist.complete(const [CatalogEntry(kind: CatalogKind.artist, name: 'Stale artist')]);
    api.artists[query]!.complete(const [
      CatalogEntry(kind: CatalogKind.artist, name: 'Current artist'),
    ]);
    await tester.pump();
    expect(find.text('Stale artist'), findsNothing);
    expect(find.text('Wham!'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const ValueKey('GJvGf_ifiKw'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('AIcover0011'))).dy));
    // Case/whitespace-only edits preserve the visible result.
    await tester.enterText(find.byType(TextField), ' Last CHRISTMAS ');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Wham!'), findsOneWidget);
    expect(api.songs.length, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Scrub holds its own value and seeks only on release', (tester) async {
    final seeks = <double>[];
    double? preview;
    Future<void> show(double position) => tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TrackSlider(position: position, maximum: 120000,
        buffered: 95000, playing: false, enabled: true, onSeek: seeks.add,
        onScrub: (value) => preview = value))));
    Slider slider() => tester.widget<Slider>(find.byType(Slider));
    await show(10000);
    expect(SliderTheme.of(tester.element(find.byType(Slider))).thumbShape,
        SliderComponentShape.noThumb);
    expect(tester.getSize(find.byType(Slider)).height, greaterThanOrEqualTo(48));
    slider().onChangeStart!(10000);
    slider().onChanged!(71456);
    await show(11500);
    expect(slider().value, 71456);
    expect(preview, 71456);
    expect(seeks, isEmpty);
    slider().onChangeEnd!(71456);
    expect(seeks, [71456]);
    expect(preview, isNull);
    await show(71500);
    expect(slider().value, 71500);
  });

  testWidgets('System volume follows route events and ignores feedback during drags', (tester) async {
    const events = EventChannel('com.soulstream.app/media_volume');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late MockStreamHandlerEventSink output;
    messenger.setMockStreamHandler(events, MockStreamHandler.inline(
        onListen: (_, sink) { output = sink; }, onCancel: (_) {}));
    int level = 3;
    int limit = 15;
    messenger.setMockMethodCallHandler(playerChannel, (call) async {
      if (call.method != 'mediaOutput') return null;
      final value = (call.arguments as Map)['level'];
      if (value is int) level = value;
      return {'level': level, 'max': limit, 'fixed': false, 'route': 'Earbuds'};
    });
    Slider slider() => tester.widget<Slider>(find.byType(Slider));
    Future<void> flush() async {
      await tester.pump();
      await tester.pump();
    }
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: OutputControls(
        onPipeline: () {}, leading: const SizedBox(), trailing: const SizedBox()))));
    await flush();
    expect(slider().value, 3);
    expect(SliderTheme.of(tester.element(find.byType(Slider))).thumbShape,
        SliderComponentShape.noThumb);
    expect(tester.getSize(find.byType(Slider)).height, greaterThanOrEqualTo(48));
    slider().onChangeStart!(3);
    slider().onChanged!(8);
    await flush();
    expect(level, 8);
    level = 12;
    output.success(level);
    await flush();
    expect(slider().value, 8);
    slider().onChanged!(9);
    slider().onChangeEnd!(9);
    await flush();
    expect(level, 9);
    limit = 30;
    level = 22;
    output.success(level);
    await flush();
    await tester.pump(const Duration(milliseconds: 220));
    expect(slider().max, 30);
    expect(slider().value, 22);
    await tester.pumpWidget(const SizedBox());
    await flush();
    messenger.setMockStreamHandler(events, null);
  });
}
