import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/services/ai_catalog_policy.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/disliked_tracks.dart';
import 'package:soulstream/services/recommendation_filter.dart';
import 'package:soulstream/services/soul/catalog.dart';
import 'package:soulstream/services/soul/listening_memory.dart';
import 'package:soulstream/services/soul/ranking.dart';
import 'package:soulstream/services/soul/taste.dart';
import 'package:soulstream/services/youtube_api_service.dart';

final now = DateTime(2026, 12, 22, 19, 30);
YouTubeVideoItem v(
  int id,
  String name,
  String artist, {
  String album = '',
  String? artistId,
  bool ai = false,
}) => YouTubeVideoItem(
  videoId: 'fixture${id.toString().padLeft(4, '0')}',
  channelTitle: artist,
  title: name,
  album: album,
  thumbnailUrl: '',
  artistId: artistId ?? 'UC$artist',
  duration: const Duration(minutes: 4),
  catalogAiDisclosed: ai,
);
final a = v(1, 'A seed', 'North', album: 'Assamese');
final b = v(2, 'B seed', 'South', album: 'Tamil');
SoulTaste profile(YouTubeVideoItem seed) => SoulTaste(
  enabled: true,
  part: DayPart.evening,
  memory: ListeningMemory(),
  favorites: [seed.toSong()],
);
SoulBatch radio(YouTubeVideoItem seed, List<YouTubeVideoItem> tracks) => (
  request: requestFor(SoulSource.radio, seed.videoId, artist: seed.channelTitle, title: seed.title),
  items: tracks,
);
List<SoulPick> picks(SoulPage page) => page.rows.values.expand((row) => row).toList();

List<YouTubeVideoItem> replayCandidates() => [
  v(310, 'Weekly picks', 'Crowd'),
  v(311, 'Rain (Official Audio)', 'North', album: 'Assamese'),
  v(312, 'Rain', 'North', album: 'Assamese'),
  v(313, 'Rhythm', 'South', album: 'Tamil'),
  v(314, 'Radio interview', 'North'),
  v(315, 'Song (AI Cover)', 'South'),
  v(316, 'Closer', 'North', album: 'Assamese'),
  v(317, 'Open', 'South', album: 'Tamil'),
  v(318, 'New voice', 'West, North', artistId: 'UCWest'),
  v(319, 'Tide', 'East, South', artistId: 'UCEast'),
  v(320, 'Dawn', 'North', album: 'Assamese'),
  v(321, 'Lights', 'South', album: 'Tamil'),
];
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.instance.init();
    await DislikedTracks.instance.ready;
  });
  test('replay and actual completions outrank a stray start, persist without raw events', () async {
    final store = ListeningMemory();
    final prefs = await SharedPreferences.getInstance();
    await store.load(prefs);
    final log = ListenObserver(store);
    void sample(String id, int seconds, {bool healthy = true, bool end = false}) => log.sample(
      id: id,
      now: now,
      duration: const Duration(seconds: 100),
      position: Duration(seconds: seconds),
      healthy: healthy,
      ended: end,
    );
    for (var i = 0; i <= 100; i++) {
      sample(b.videoId, i, end: i == 100);
    }
    for (var i = 0; i <= 100; i++) {
      sample(b.videoId, i, end: i == 100);
    }
    sample(a.videoId, 0);
    sample(a.videoId, 99);
    sample(a.videoId, 100, end: true);
    final saved = ListeningMemory();
    await saved.load(prefs);
    expect(saved.completed(b.videoId, DayPart.evening), 2);
    expect(saved.completed(b.videoId, DayPart.morning), 0);
    expect(saved.completed(a.videoId), 0);
    final taste = SoulTaste(
      enabled: true,
      part: DayPart.evening,
      memory: saved,
      history: [a.toSong(), b.toSong()],
      count: (s) => s.id == b.toSong().id ? 3 : 1,
    );
    expect(taste.seeds.first.item.videoId, b.videoId);
    expect(taste.habits['south'], 2);
    expect(taste.languages['tamil'], greaterThan(taste.languages['assamese']!));
    expect(prefs.getString(ListeningMemory.storageKey), isNot(contains('South')));
    saved.retain({});
    expect(saved.completed(b.videoId), 0);
    expect(prefs.getString(ListeningMemory.storageKey), isNull);
  });
  test('skip signal is reversible. Seeks, stalls, and pauses are not skips', () {
    final m = ListeningMemory();
    final log = ListenObserver(m);
    void sample(String id, int i, {bool healthy = true}) => log.sample(
      id: id,
      position: Duration(seconds: i),
      duration: const Duration(minutes: 3),
      healthy: healthy,
      now: now,
    );
    for (var i = 0; i < 9; i++) {
      sample(a.videoId, i);
    }
    for (var i = 0; i < 9; i++) {
      sample(b.videoId, i);
    }
    sample(b.videoId, 9, healthy: false);
    sample(a.videoId, 0);
    sample(a.videoId, 12);
    sample(b.videoId, 0);
    expect(m.skipped(a.videoId), 1);
    expect(m.skipped(b.videoId), 0);
    final taste = SoulTaste(
      enabled: true,
      part: DayPart.evening,
      memory: m,
      history: [a.toSong()],
      favorites: [b.toSong()],
    );
    final rows = SoulRanking(taste, SoulMoment(now)).build([
      radio(b, [a]),
    ]);
    expect(rows.empty, isTrue);
    m.record(a.videoId, DayPart.evening, completed: true);
    expect(m.skipped(a.videoId), 0);
  });
  test('original recording default off, opt-in changes cached candidates, manual selection stays available', () async {
    final p = AppPreferences.instance;
    final remix = v(125, 'Track (Remix)', 'North');
    final r = SoulRanking(profile(a), SoulMoment(now));
    expect(p.preferOriginalRecordings, isFalse);
    expect(
      r.build([
        radio(a, [remix]),
      ]).empty,
      isFalse,
    );
    await p.setPreferOriginalRecordings(true);
    try {
      expect(
        r.build([
          radio(a, [remix]),
        ]).empty,
        isTrue,
      );
      expect(AiCatalogPolicy.allowsPlayback(remix.toSong(explicitSearchSelection: true)), isTrue);
    } finally {
      await p.setPreferOriginalRecordings(false);
    }
  });
  test(
    'dislikes, normalized reuploads, unrelated search and identified AI stay out across sources',
    () async {
      final target = v(104, 'Hidden', 'North');
      final store = DislikedTracks.instance;
      expect(await store.toggle(target.toSong()), isTrue);
      final ai = v(105, 'Explicit disclosure', 'North', ai: true);
      final duplicate = v(106, 'Bright', 'North');
      final rejected = [
        target,
        v(107, 'Hidden (Official Audio)', 'North - Topic'),
        ai,
        v(110, 'AI song', 'North'),
        v(111, 'Interview with a singer', 'North'),
      ];
      final pool = [
        ...rejected,
        duplicate,
        v(108, 'Bright (Lyrics)', 'North'),
        v(109, 'Other', 'Northeast'),
      ];
      final page = SoulRanking(profile(a), SoulMoment(now)).build([
        (request: requestFor(SoulSource.credit, 'north', artist: 'North'), items: pool),
        radio(a, [v(105, 'Undisclosed copy', 'North')]),
      ]);
      expect(picks(page).map((p) => p.item.title), ['Bright']);
      expect(RecommendationFilter.allowsAutomaticVideo(ai), isFalse);
      expect(AiCatalogPolicy.allowsPlayback(ai.toSong(explicitSearchSelection: true)), isTrue);
      expect(
        AiCatalogPolicy.allowsPlayback(ai.toSong(explicitSearchSelection: true), automatic: true),
        isFalse,
      );
      expect(await store.toggle(target.toSong()), isFalse);
    },
  );
  test('cold and opted out never request artist or radio, never invent personal reasons', () {
    for (final enabled in [true, false]) {
      final taste = SoulTaste(
        enabled: enabled,
        part: DayPart.evening,
        memory: ListeningMemory(),
        artists: enabled ? [] : ['North'],
        history: enabled ? [] : [a.toSong()],
        favorites: enabled ? [] : [b.toSong()],
      );
      final jobs = requestsFor(taste);
      expect(jobs.single.source, SoulSource.chart);
      expect(taste.known, isEmpty);
      final page = SoulRanking(taste, SoulMoment(now)).build([
        (request: jobs.single, items: [a, b]),
      ]);
      expect(page.anchor, isNull);
      expect(picks(page).every((p) => p.why == 'From the music charts'), isTrue);
    }
  });
  test('time selects an artist repeatedly finished in this period, rain is a soft cue', () {
    final memory = ListeningMemory();
    for (var i = 0; i < 3; i++) {
      memory.record(b.videoId, DayPart.evening, completed: true);
    }
    final taste = SoulTaste(
      enabled: true,
      part: DayPart.evening,
      memory: memory,
      history: [b.toSong()],
      favorites: [a.toSong()],
    );
    final moment = SoulMoment(
      now,
      permitted: true,
      report: WeatherData.fromWmoCode(cityName: 'Silchar', code: 63, temperature: 21, now: now),
    );
    final page = SoulRanking(taste, moment).build([
      radio(b, [
        v(210, 'First', 'South'),
        v(211, 'Second', 'South'),
        v(212, 'Third', 'North'),
        v(213, 'Acoustic', 'Harbor'),
        v(214, 'Dance', 'Harbor'),
      ]),
    ]);
    expect(page[SoulShelf.time].first.item.channelTitle, 'South');
    expect(page[SoulShelf.weather].first.item.title, 'Acoustic');
    expect(page[SoulShelf.mix].first.item.channelTitle, 'South');
  });
  test('local requires actual place evidence and consent. Sparse, stale and denied contexts fail closed', () {
    final report = WeatherData.fromWmoCode(
      cityName: 'Silchar',
      code: 61,
      temperature: 24,
      now: now,
    );
    final sparse = radio(a, [v(220, 'Silchar', 'North'), v(221, 'Small set', 'North')]);
    final live = radio(a, [
      v(222, 'Live in Silchar', 'North'),
      v(223, 'Silchar Sessions', 'North'),
    ]);
    for (final moment in [
      SoulMoment(now, report: report),
      SoulMoment(now.add(const Duration(hours: 1)), report: report, permitted: true),
    ]) {
      expect(moment.city, isNull);
      expect(moment.weather, isNull);
      expect(SoulRanking(profile(a), moment).build([live, sparse]).local, isFalse);
    }
    final moment = SoulMoment(now, report: report, permitted: true);
    final r = SoulRanking(profile(a), moment);
    expect(r.build([sparse]).local, isFalse);
    final page = r.build([live, sparse]);
    expect(page.local, isTrue);
    expect(
      page[SoulShelf.location].every(
        (p) =>
            p.item.videoId == live.items.first.videoId || p.item.videoId == live.items.last.videoId,
      ),
      isTrue,
    );
    expect(requestsFor(profile(a)).join(), isNot(contains('Silchar')));
  });
  test('untrusted search is exact-credit only. Artist browse needs the same ID', () {
    final taste = profile(a);
    final page = SoulRanking(taste, SoulMoment(now)).build([
      (
        request: requestFor(SoulSource.artist, a.artistId, artist: 'North'),
        items: [
          v(230, 'Wrong', 'North', artistId: 'UCother'),
          v(231, 'Correct', 'North'),
        ],
      ),
      (
        request: requestFor(SoulSource.credit, 'north', artist: 'North'),
        items: [
          v(232, 'North', 'West'),
          v(233, 'Another', 'North', artistId: 'UCother'),
        ],
      ),
    ]);
    expect(picks(page).map((p) => p.item.title), ['Correct']);
  });
  testWidgets('slow sources share two slots, ignore stale replies and retain ready results', (
    tester,
  ) async {
    final pending = Completer<List<YouTubeVideoItem>>();
    var calls = 0, updates = 0;
    final loader = SoulLoader((r) {
      calls++;
      return pending.future;
    });
    final first = loader.load(profile(a), (_) {
      updates++;
    });
    expect(calls, 2);
    expect(updates, 1);
    await tester.pump(const Duration(milliseconds: 2401));
    await first;
    expect(updates, 2);
    pending.complete([b]);
    await tester.pump();
    expect(updates, 2);
    final next = loader.load(profile(a), (_) {
      updates++;
    });
    loader.cancel(purge: true);
    await tester.pump();
    await next;
    expect(updates, 3);
  });
  test('network failures, repeated refresh, cache and Data Saver use bounded work', () async {
    var calls = 0, live = 0, peak = 0;
    final loader = SoulLoader((r) async {
      calls++;
      live++;
      if (live > peak) peak = live;
      await Future<void>.delayed(Duration.zero);
      live--;
      if (r.source == SoulSource.artist) throw TimeoutException('fixture');
      return [v(250, 'Related', 'North')];
    });
    final taste = profile(a);
    List<SoulBatch> result = [];
    await loader.load(taste, (items) => result = items, saver: true);
    expect(peak, 1);
    expect(result.first.items.single.title, 'Related');
    expect(calls, 2);
    await loader.load(taste, (items) => result = items);
    expect(calls, 3);
    loader.cancel(purge: true);
    await loader.load(taste, (items) => result = items);
    expect(peak, 2);
  });
  test('two outstanding old requests cannot overwrite or starve a new profile', () async {
    final old = Completer<List<YouTubeVideoItem>>();
    var active = 0, peak = 0, first = 0;
    final loader = SoulLoader((req) async {
      active++;
      if (active > peak) peak = active;
      try {
        if (req.artist == 'North') return await old.future;
        return [v(289, 'Second listener', 'South')];
      } finally {
        active--;
      }
    });
    final initial = loader.load(profile(a), (_) => first++);
    List<SoulBatch> latest = [];
    final current = loader.load(profile(b), (rows) => latest = rows);
    old.complete([v(290, 'Stale response', 'North')]);
    await Future.wait([current, initial]);
    expect(peak, 2);
    expect(first, 1);
    expect(latest.first.items.first.title, 'Second listener');
    expect(latest.expand((row) => row.items).any((v) => v.channelTitle == 'North'), isFalse);
  });
  test('language conflicts and empty search credits do not pad a thin radio', () {
    final taste = profile(a);
    final r = SoulRanking(taste, SoulMoment(now));
    final page = r.build([
      radio(a, [
        v(281, 'One', 'New Artist', album: 'Tamil'),
        v(282, 'Two', 'Next Artist', album: 'Assamese'),
      ]),
    ]);
    expect(picks(page).map((p) => p.item.title), ['Two']);
    expect(picks(page).first.why, contains(a.title));
    expect(requestsFor(taste).first.key, a.videoId);
    expect(requestsFor(taste).last.key, a.artistId);
  });
  test('deterministic replay of identical candidates for contrasting listeners', () {
    final items = replayCandidates();
    final before = RecommendationFilter.filterAutomaticVideos(items).take(10);
    final report = <String, Object>{'beforeFirstPaint': before.map((v) => v.title).toList()};
    for (final seed in [a, b]) {
      final r = SoulRanking(profile(seed), SoulMoment(now));
      final page = r.build([radio(seed, items)]);
      final all = picks(page);
      final mix = page[SoulShelf.mix];
      expect(mix.first.item.channelTitle, seed.channelTitle);
      expect(all.map((p) => recordingKey(p.item.toSong())).toSet().length, all.length);
      expect(all.every((p) => items.contains(p.item)), isTrue);
      expect(all.every((p) => p.why.isNotEmpty && !p.item.title.contains('interview')), isTrue);
      expect(r.build([radio(seed, items)])[SoulShelf.mix].first.item, mix.first.item);
      report[seed.channelTitle] = {
        for (final s in SoulShelf.values)
          s.name: [
            for (final p in page[s]) [p.item.title, p.why],
          ],
      };
    }
    // ignore: avoid_print
    print('SOUL_REPLAY ' + jsonEncode(report));
  });
}
