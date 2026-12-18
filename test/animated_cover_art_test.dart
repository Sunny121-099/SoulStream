import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/animated_cover_catalog.dart';
import 'package:soulstream/services/app_haptics.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/widgets/animated_cover_art.dart';

Song song({
  String id = 'offline_sunny_horizon',
  String title = 'Sunny Horizon',
  String artist = 'SoulStream Synth',
  String album = 'Offline Vibe Pack',
  String albumId = '',
  String source = 'Offline Vibe Pack',
  String audio = 'assets/audio/sunny_horizon.wav',
  bool live = false,
}) => Song(
  id: id,
  title: title,
  artist: artist,
  album: album,
  albumId: albumId,
  sourceName: source,
  imageUrl: '',
  audioUrl: audio,
  duration: const Duration(seconds: 12),
  isLiveRadio: live,
);

class _PendingBundle extends CachingAssetBundle {
  final pending = Completer<ByteData>();
  int loads = 0;

  @override
  Future<ByteData> load(String key) {
    loads++;
    return pending.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final prefs = AppPreferences.instance;
  final catalog = AnimatedCoverCatalog.bundled;
  const stillKey = ValueKey('existing_still_cover');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefs.init();
    await AppHaptics().setFluidMotion(true);
  });

  test('setting persists independently of both full-screen switches', () async {
    expect(prefs.animatedCoverArt, isFalse);
    await prefs.setAnimatedCoverArt(true);
    await prefs.setFullScreenCoverArt(false);
    await prefs.setFullScreenPageArtwork(true);
    await prefs.init();
    expect(prefs.animatedCoverArt, isTrue);
    expect(prefs.fullScreenCoverArt, isFalse);
    expect(prefs.fullScreenPageArtwork, isTrue);
    await prefs.setAnimatedCoverArt(false);
    expect(prefs.fullScreenCoverArt, isFalse);
    expect(prefs.fullScreenPageArtwork, isTrue);
  });

  test('exact scoped track ID wins; unique full metadata is fallback', () {
    expect(
      catalog.match(song(title: 'Wrong title'))?.trackId,
      'offline_sunny_horizon',
    );
    expect(
      catalog.match(song(id: 'other', title: ' sunny   HORIZON '))?.trackId,
      'offline_sunny_horizon',
    );
    expect(catalog.match(song(id: 'other', album: '')), isNull);
    expect(catalog.match(song(source: 'YouTube Music')), isNull);
    expect(catalog.match(song(audio: 'https://example.test/song')), isNull);
    expect(catalog.match(song(live: true)), isNull);
  });

  test(
    'album ID is second priority; ambiguous IDs and metadata fail closed',
    () {
      const track = AnimatedCoverClip(
        asset: 'track.webp',
        source: 'Example',
        trackId: 'track',
        title: 'Song',
        artist: 'Artist',
        album: 'Album',
      );
      const album = AnimatedCoverClip(
        asset: 'album.webp',
        source: 'Example',
        albumId: 'album',
        title: 'Song',
        artist: 'Artist',
        album: 'Album',
      );
      const otherAlbum = AnimatedCoverClip(
        asset: 'other.webp',
        source: 'Example',
        albumId: 'album',
      );
      Song example(String id, String albumId) => song(
        id: id,
        albumId: albumId,
        source: 'Example',
        title: 'Song',
        artist: 'Artist',
        album: 'Album',
      );
      const matches = AnimatedCoverCatalog([track, album]);
      expect(matches.match(example('track', 'album')), track);
      expect(matches.match(example('another', 'album')), album);
      expect(matches.match(example('another', 'missing')), isNull);
      expect(
        const AnimatedCoverCatalog([track, track, album])
            .match(example('track', 'album')),
        isNull,
      );
      expect(
        const AnimatedCoverCatalog([album, otherAlbum])
            .match(example('another', 'album')),
        isNull,
      );
    },
  );

  test(
    'three original bundled clips really decode as short silent loops',
    () async {
      for (final clip in catalog.clips) {
        final bytes = await rootBundle.load(clip.asset);
        final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        try {
          expect(codec.frameCount, greaterThan(1));
          expect(codec.repetitionCount, -1);
          var duration = Duration.zero;
          for (var i = 0; i < codec.frameCount; i++) {
            final frame = await codec.getNextFrame();
            duration += frame.duration;
            expect(frame.image.width, 320);
            expect(frame.image.height, 320);
            frame.image.dispose();
          }
          expect(duration, const Duration(milliseconds: 3600));
        } finally {
          codec.dispose();
        }
      }
    },
  );

  Widget page({
    required Song track,
    bool visible = true,
    bool reduce = false,
    AnimatedCoverCatalog? covers,
    AssetBundle? bundle,
    Animation<double>? expansion,
    ValueNotifier<bool>? lyrics,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: DefaultAssetBundle(
        bundle: bundle ?? rootBundle,
        child: Center(
          child: SizedBox.square(
            dimension: 200,
            child: AnimatedCoverArt(
              song: track,
              visible: visible,
              catalog: covers ?? catalog,
              expansion: expansion,
              lyricsVisible: lyrics,
              still: const ColoredBox(key: stillKey, color: Colors.blue),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('disabled, no match, collapse, lyrics and both reduced-motion '
      'settings never load a clip', (tester) async {
    final pending = _PendingBundle();
    final track = song();
    final expansion = AnimationController(vsync: tester, value: 0);
    final lyrics = ValueNotifier(false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(page(track: track, bundle: pending));
    expect(find.byKey(stillKey), findsOneWidget);
    expect(pending.loads, 0);
    await prefs.setAnimatedCoverArt(true);
    await tester.pumpWidget(
      page(track: track, bundle: pending, visible: false),
    );
    expect(pending.loads, 0);
    await tester.pumpWidget(page(track: track, bundle: pending, reduce: true));
    expect(pending.loads, 0);
    await AppHaptics().setFluidMotion(false);
    await tester.pumpWidget(page(track: track, bundle: pending));
    expect(pending.loads, 0);
    await AppHaptics().setFluidMotion(true);
    await tester.pumpWidget(
      page(
        track: song(id: 'other', title: 'Other'),
        bundle: pending,
      ),
    );
    expect(pending.loads, 0);
    await tester.pumpWidget(
      page(track: track, bundle: pending, expansion: expansion, lyrics: lyrics),
    );
    expect(pending.loads, 0);
    lyrics.value = true;
    expansion.value = 1;
    await tester.pump();
    expect(pending.loads, 0);
    expect(find.byKey(stillKey), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expansion.dispose();
    lyrics.dispose();
  });

  testWidgets('still remains during load and a late result after track change '
      'is ignored', (tester) async {
    await prefs.setAnimatedCoverArt(true);
    final pending = _PendingBundle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(page(track: song(), bundle: pending));
    expect(pending.loads, 1);
    expect(find.byKey(stillKey), findsOneWidget);
    expect(find.byType(RawImage), findsNothing);
    final still = tester.element(find.byKey(stillKey));
    await tester.pumpWidget(
      page(
        track: song(id: 'other', title: 'Other'),
        bundle: pending,
      ),
    );
    pending.pending.complete(ByteData(0));
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(tester.element(find.byKey(stillKey)), same(still));
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed load falls back without an exception', (tester) async {
    await prefs.setAnimatedCoverArt(true);
    final pending = _PendingBundle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(page(track: song(), bundle: pending));
    pending.pending.completeError(StateError('missing clip'));
    await tester.pump();
    expect(find.byKey(stillKey), findsOneWidget);
    expect(find.byType(RawImage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('real frames display and stop when Now Playing collapses', (
    tester,
  ) async {
    await prefs.setAnimatedCoverArt(true);
    final track = song();
    final pending = _PendingBundle();
    final expansion = AnimationController(vsync: tester, value: 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      page(track: track, bundle: pending, expansion: expansion),
    );
    expect(find.byKey(stillKey), findsOneWidget);
    final still = tester.element(find.byKey(stillKey));
    await tester.runAsync(() async {
      pending.pending.complete(
        await rootBundle.load(catalog.clips.first.asset),
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
    expect(find.byType(RawImage), findsOneWidget);
    expansion.value = 0;
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(tester.element(find.byKey(stillKey)), same(still));
    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(RawImage), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expansion.dispose();
  });
  testWidgets(
    'foreground, motion preference and track changes dispose a live clip',
    (tester) async {
      await prefs.setAnimatedCoverArt(true);
      final track = song();
      final pending = _PendingBundle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(page(track: track, bundle: pending));
      await tester.runAsync(() async {
        pending.pending.complete(
          await rootBundle.load(catalog.clips.first.asset),
        );
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await tester.pump();
      expect(find.byType(RawImage), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byType(RawImage), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await tester.pump();
      expect(find.byType(RawImage), findsOneWidget);

      await AppHaptics().setFluidMotion(false);
      await tester.pump();
      expect(find.byType(RawImage), findsNothing);
      await AppHaptics().setFluidMotion(true);
      await tester.pumpWidget(
        page(
          track: song(id: 'unmatched', title: 'Other'),
          bundle: pending,
        ),
      );
      await tester.pump(const Duration(seconds: 4));
      expect(find.byType(RawImage), findsNothing);
      expect(find.byKey(stillKey), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
