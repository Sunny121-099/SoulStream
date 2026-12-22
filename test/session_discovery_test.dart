import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/disliked_tracks.dart';
import 'package:soulstream/models/lake_weather.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/home_recommendations.dart';
import 'package:soulstream/services/recommendation_filter.dart';
import 'package:soulstream/services/session_discovery.dart';
import 'package:soulstream/services/weak_network_budget.dart';
import 'package:soulstream/services/weather_discovery.dart';
import 'package:soulstream/services/youtube_api_service.dart';

YouTubeVideoItem track(String id, String lead, [String? title]) =>
    YouTubeVideoItem(
      videoId: id,
      title: title ?? 'Song $id',
      channelTitle: lead,
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
      artistId: 'UC$lead',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.instance.init();
    await DislikedTracks.instance.ready;
  });

  test('307 radio/discovery ranks cannot bypass 319 AI, dislike or original policy', () async {
    final prefs = AppPreferences.instance;
    final store = DislikedTracks.instance;
    final seed = track('abcdefghijk','River','Original seed');
    final remix = track('bcdefghijkl','River','Favorite track (Remix)');
    final ai = track('cdefghijklm','River','AI generated song');
    final hidden = track('defghijklmn','River','Hidden song');
    final good = track('efghijklmno','River','Original next');
    await store.toggle(hidden.toSong());
    try {
      await prefs.setPreferOriginalRecordings(true);
      final radio = await RecommendationFilter.autoPlayCandidates(
        seed: seed.toSong(), keepRadioOrder: true,
        mix: () async => [ai, remix, hidden, good], fallback: () async => [],
        isQueued: (_) => false);
      expect(radio,[good]);
      expect(homeRecommendations([[ai,remix,hidden,good]])
          .map((song) => song.youtubeVideoId),[good.videoId]);
      expect(distinctSeeds([ai,remix,hidden,good],3),[good]);
      expect(YouTubeSearchResult(items:[remix]).items,[remix]);
      await prefs.setPreferOriginalRecordings(false);
      expect(RecommendationFilter.filterVideos([ai,remix,hidden,good]),[remix,good]);
    } finally {
      await prefs.setPreferOriginalRecordings(false);
      await store.toggle(hidden.toSong());
    }
  });

  test(
    'Two different seeds take priority over a second release by one artist',
    () {
      final a = track('a', 'River'),
          b = track('b', 'River - Topic'),
          c = track('c', 'Dust');
      expect(distinctSeeds([a, b, c, a], 2), [a, c]);
      expect(distinctSeeds([a, a, b], 3), [a, b]);
    },
  );

  test(
    'A collaboration and a related discovery outrank independent charts',
    () {
      final saved = track('saved', 'Moon');
      final nearby = track('r', 'Sky');
      final bridge = track('b', 'First, Moon');
      final items = [
        for (var i = 0; i < 10; i++) track('g$i', 'Chart $i'),
        saved,
        nearby,
        bridge,
      ];
      final before = homeRecommendations([items]);
      final after = homeRecommendations(
        [items],
        evidence: HomeEvidence(favorites: [saved.toSong()], related: [nearby]),
      );
      expect(before.take(9).map((s) => s.youtubeVideoId), isNot(contains('b')));
      expect(after.take(2).map((s) => s.youtubeVideoId), ['b', 'r']);
      expect(after.last.youtubeVideoId, 'saved');
      expect(after.take(9).map((s) => s.artist).toSet(), hasLength(9));
    },
  );

  test(
    'Recording deduplication preserves scripts, artist changes and versions',
    () {
      final seed = track('s', 'River', 'তুমি').toSong();
      final alternate = track(
        'a',
        'River - Topic',
        'তুমি (Official Audio)',
      ).toSong();
      final version = track('b', 'River', 'তুমি (Live)').toSong();
      final other = track('c', 'Dust', 'তুমি').toSong();
      final planned = SessionDiscovery().plan(
        seed: seed,
        candidates: [alternate, version, other, version],
      );
      expect(planned, unorderedEquals([version, other]));
    },
  );

  test(
    'Deliberate skips cool an artist temporarily, playback failures do not',
    () {
      final session = SessionDiscovery();
      final seed = track('s', 'North').toSong();
      final skip = track('r', 'South').toSong();
      final same = track('a', 'South').toSong();
      final other = track('b', 'East').toSong();
      bool leave(Song song, int sec, {bool healthy = true, bool auto = true}) =>
          session.leave(
            song,
            manualNext: true,
            automatic: auto,
            healthy: healthy,
            position: Duration(seconds: sec),
            duration: song.duration,
          );
      expect(leave(seed, 165), isFalse);
      expect(leave(skip, 8, healthy: false), isFalse);
      expect(leave(skip, 8, auto: false), isFalse);
      expect(leave(skip, 1), isFalse);
      expect(session.radioSeed(skip), skip);
      expect(leave(skip, 8), isTrue);
      expect(session.radioSeed(skip), seed);
      expect(session.plan(seed: seed, candidates: [same, other]).first, other);
      for (var i = 0; i < 4; i++) {
        leave(seed, 45);
      }
      expect(session.radioSeed(skip), skip);
      session.reset();
      expect(session.plan(seed: seed, candidates: [same, other]).first, same);
    },
  );

  test('Unknown channel with an artist ID is a safe sparse-metadata path', () {
    final sparse = track('s', 'YouTube Music');
    final known = YouTubeVideoItem(
      videoId: 'a',
      title: 'Hello',
      channelTitle: 'Arun',
      thumbnailUrl: '',
      artistId: sparse.artistId,
    );
    expect(
      SessionDiscovery().plan(
        seed: sparse.toSong(),
        candidates: [known.toSong()],
      ),
      hasLength(1),
    );
  });

  test(
    'Shuffle respects Play next and plays each manual entry before radio',
    () {
      final rng = Random(7);
      for (final size in [2, 5, 30, 150]) {
        final queue = [
          for (var i = 0; i < size; i++) track('s$i', 'Lead ${i % 8}').toSong(),
        ];
        final original = queue.toList();
        final bag = ShuffleCycle(rng);
        var index = 0;
        final seen = {0};
        for (var j = 1; j < size; j++) {
          index = bag.next(
            queue,
            index,
            automatic: {queue.last},
            pinned: {queue[1]},
          );
          expect(seen.add(index), isTrue);
          if (j == 1) expect(index, 1);
          if (j == size - 1) expect(index, size - 1);
        }
        expect(bag.next(queue, index, automatic: {}), isNot(index));
        expect(queue, original);
      }
    },
  );

  test(
    'Weather follows existing report, offers a choice and degrades to time',
    () {
      for (final c in LakeConditions.values) {
        final program = weatherProgram(c, hour: 21, day: false);
        expect(program.match.energy, -program.contrast.energy);
        expect(program.match.query, isNot(contains('Silchar')));
      }
      expect(
        weatherProgram(LakeConditions.neutral, hour: 6, day: true).scene,
        'Morning',
      );
      final rain = weatherProgram(LakeConditions.rain, hour: 21, day: false);
      final tracks = [
        track('a', 'A', 'Acoustic').toSong(),
        track('b', 'B', 'Club').toSong(),
        track('c', 'C', 'Unknown').toSong(),
      ];
      expect(rain.match.complement(tracks), [tracks.first]);
      expect(rain.contrast.complement(tracks), [tracks[1]]);
    },
  );

  testWidgets('Radio bounds waits, ignores stale replies and reuses the reserve',
      (tester) async {
    final network = Completer<List<int>>();
    var requests = 0;
    var current = true;
    Future<List<int>> page({bool saver = false}) => radioPage(
      load: () {
        requests++;
        return network.future;
      },
      reserve: [7, 8],
      dataSaver: saver,
      isCurrent: () => current,
    );
    expect(await page(saver: true), [7, 8]);
    expect(requests, 0);
    final first = page();
    await tester.pump(const Duration(milliseconds: 1200));
    expect(await first, [7, 8]);
    final pending = page();
    current = false;
    network.complete([9]);
    await tester.pump();
    expect(await pending, isEmpty);
    expect(await page(), isEmpty);
    expect(requests, 2);
  });

  testWidgets(
    'A hanging shelf yields the local result and ignores late replies',
    (tester) async {
      final late = Completer<int>();
      var shown = 0;
      final result = boundedHomePart(
        late.future,
        1,
        budget: const Duration(milliseconds: 2400),
      ).then((value) => shown = value);
      await tester.pump(const Duration(milliseconds: 2399));
      expect(shown, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(await result, 1);
      late.complete(2);
      await tester.pump();
      expect(shown, 1);
    },
  );

  test('Compare 24 deterministic radio sessions under identical candidate supply', () async {
    // Counterfactual stress fixture, not user ratings. Each radio returns
    // clustered releases, unknown metadata and contrasting editions.
    var oldRepeats = 0, nextRepeats = 0, oldJumps = 0, nextJumps = 0;
    var oldArtists = 0, newArtists = 0;
    final micros = <int>[];
    for (var n = 0; n < 24; n++) {
      final r = Random(300 + n);
      final start = track(
        'root',
        'Artist 0',
        n.isEven ? 'Acoustic' : 'Dance',
      ).toSong();
      final pool = List.generate(36, (i) {
        final artist = i < 5 ? 0 : 1 + r.nextInt(10);
        final descriptor = ['acoustic', 'dance', '', ''][r.nextInt(4)];
        return track('id$i', 'Artist $artist', 'Recording $i $descriptor');
      })..shuffle(r);
      final old = await RecommendationFilter.autoPlayCandidates(
        seed: start,
        mix: () async => pool,
        fallback: () async => [],
        isQueued: (_) => false,
      );
      final baseline = [start, ...old.take(12).map((s) => s.toSong())];
      final choices = pool.map((s) => s.toSong()).toList();
      final planned = [start];
      final session = SessionDiscovery();
      for (var batch = 0; batch < 3; batch++) {
        final watch = Stopwatch()..start();
        final tail = session.plan(
          seed: planned.last,
          candidates: choices,
          trail: planned.take(planned.length - 1),
          exclude: planned,
        );
        micros.add(watch.elapsedMicroseconds);
        planned.addAll(tail);
      }
      expect(planned.map(recordingKey).toSet(), hasLength(13));
      int repeats(List<Song> songs) => [
        for (var i = 1; i < songs.length; i++)
          if (songs[i].artist == songs[i - 1].artist) i,
      ].length;
      int jumps(List<Song> songs) => [
        for (var i = 1; i < songs.length; i++)
          if (texture(songs[i]) * texture(songs[i - 1]) < 0) i,
      ].length;
      oldRepeats += repeats(baseline);
      nextRepeats += repeats(planned);
      oldJumps += jumps(baseline);
      nextJumps += jumps(planned);
      oldArtists += baseline.map((s) => s.artist).toSet().length;
      newArtists += planned.map((s) => s.artist).toSet().length;
    }
    micros.sort();
    // ignore: avoid_print
    print(
      'SESSION_PROBE repeats=$oldRepeats/$nextRepeats opposingCues=$oldJumps/$nextJumps '
      'uniqueArtists=$oldArtists/$newArtists p50us=${micros[36]} p95us=${micros[68]}',
    );
    expect(nextRepeats, lessThan(oldRepeats));
    expect(nextJumps, lessThan(oldJumps));
    expect(newArtists, greaterThan(oldArtists));
  });
}
