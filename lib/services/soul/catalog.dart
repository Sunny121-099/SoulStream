import 'dart:async';

import '../youtube_api_service.dart';
import '../weak_network_budget.dart';
import 'taste.dart';

enum SoulSource { saved, radio, artist, credit, chart }

/// Every response keeps its retrieval evidence. A search never inherits the
/// trust of a radio response, even when it was requested for the same seed.
typedef SoulRequest = ({SoulSource source, String key, String artist, String title});
typedef SoulBatch = ({SoulRequest request, List<YouTubeVideoItem> items});
typedef SoulFetch = Future<List<YouTubeVideoItem>> Function(SoulRequest request);

SoulRequest requestFor(SoulSource source, String key, {String artist = '', String title = ''}) =>
    (source: source, key: key, artist: artist, title: title);

class SoulCatalog {
  SoulCatalog(this.api);
  final YouTubeApiService api;
  Future<List<YouTubeVideoItem>> fetch(SoulRequest request) async {
    switch (request.source) {
      case SoulSource.radio:
        return api.fetchUpNextMix(request.key);
      case SoulSource.artist:
        final page = await api.loadPage(
          CatalogEntry(kind: CatalogKind.artist, name: request.artist, id: request.key),
        );
        return page.tracks.map(YouTubeVideoItem.fromSong).toList();
      case SoulSource.credit:
        return (await api.searchCatalog(request.artist)).items;
      case SoulSource.chart:
        return (await api.trendingTracks()).items;
      case SoulSource.saved:
        return const [];
    }
  }
}

List<SoulRequest> requestsFor(SoulTaste taste, {bool saver = false, int turn = 0}) {
  if (taste.cold) return [requestFor(SoulSource.chart, 'chart')];
  final jobs = <SoulRequest>[];
  final seeds = taste.anchors;
  void radio(TasteSeed seed) {
    final v = seed.item;
    jobs.add(requestFor(SoulSource.radio, v.videoId, artist: v.channelTitle, title: v.title));
  }

  if (seeds.isNotEmpty) radio(seeds.first);
  final choices = taste.preferred
      .where((name) => !seeds.any((s) => credits(s.item.channelTitle).contains(artistName(name))))
      .toList();
  if (choices.isNotEmpty) {
    final a = choices[turn % choices.length];
    jobs.add(requestFor(SoulSource.credit, artistName(a), artist: a));
  }
  if (seeds.length > 1) radio(seeds[1 + turn % (seeds.length - 1)]);
  if (seeds.isNotEmpty) {
    final first = seeds.first.item;
    final artist = leadName(first.channelTitle);
    if (first.artistId.startsWith('UC')) {
      jobs.add(requestFor(SoulSource.artist, first.artistId, artist: artist));
    } else {
      jobs.add(requestFor(SoulSource.credit, artistName(artist), artist: artist));
    }
  }
  if (choices.length > 1) {
    final a = choices[(turn + 1) % choices.length];
    jobs.add(requestFor(SoulSource.credit, artistName(a), artist: a));
  }
  if (seeds.length > 2) radio(seeds[1 + (turn + 1) % (seeds.length - 1)]);
  return jobs.take(saver ? 2 : 4).toList();
}

/// A single tab owns the cache. Keep timed-out HTTP calls in the occupancy
/// count until they really settle. Stale calls cannot publish or fill a cache.
class SoulLoader {
  SoulLoader(this.fetch, {this.budget = const Duration(milliseconds: 2400)});
  final SoulFetch fetch;
  final Duration budget;
  int _epoch = 0;
  int _active = 0;
  Completer<void> _capacity = Completer<void>();
  void _release() {
    _active--;
    _capacity.complete();
    _capacity = Completer<void>();
  }

  final _cache = <SoulRequest, ({DateTime at, List<YouTubeVideoItem> items})>{};
  Completer<void> _stop = Completer<void>();
  void cancel({bool purge = false}) {
    _epoch++;
    if (!_stop.isCompleted) _stop.complete();
    _stop = Completer<void>();
    if (purge) _cache.clear();
  }

  Future<void> load(
    SoulTaste taste,
    void Function(List<SoulBatch>) emit, {
    bool refresh = false,
    bool saver = false,
    int turn = 0,
  }) async {
    cancel();
    final ticket = _epoch;
    final stopped = _stop.future;
    final requests = requestsFor(taste, saver: saver, turn: turn);
    final results = <SoulRequest, List<YouTubeVideoItem>>{};
    final missing = <SoulRequest>[];
    for (final req in requests) {
      final cached = _cache[req];
      if (cached != null && DateTime.now().difference(cached.at) < const Duration(minutes: 15)) {
        results[req] = cached.items;
        if (!refresh) continue;
      }
      missing.add(req);
    }
    List<SoulBatch> snapshot() => [
      for (final req in requests)
        if (results.containsKey(req)) (request: req, items: results[req]!),
      if (taste.seeds.isNotEmpty)
        (
          request: requestFor(SoulSource.saved, 'library'),
          items: [
            for (final s in taste.seeds.take(16))
              if (s.weight >= 3) s.item,
          ],
        ),
    ];
    final local = snapshot();
    if (local.any((b) => b.items.isNotEmpty)) emit(local);
    var delivered = false;
    var next = 0;
    final clock = Stopwatch()..start();
    Future<void> worker() async {
      while (ticket == _epoch && next < missing.length) {
        final left = budget - clock.elapsed;
        if (left <= Duration.zero) break;
        if (_active >= 2) {
          // A cancelled HTTP request can still occupy a socket. Wait only
          // inside this run's shared deadline, then keep any local results.
          final free = await boundedHomePart(
            Future.any([stopped, _capacity.future]).then((_) => true),
            false,
            budget: left,
          );
          if (!free) return;
          continue;
        }
        final req = missing[next++];
        _active++;
        final call = Future.sync(() => fetch(req)).whenComplete(_release);
        final rows = await boundedHomePart(
          Future.any([call, stopped.then((_) => <YouTubeVideoItem>[])]),
          <YouTubeVideoItem>[],
          budget: left,
        );
        if (ticket != _epoch) return;
        if (rows.isEmpty) continue;
        final items = rows.take(24).toList(growable: false);
        if (_cache.length >= 10) _cache.remove(_cache.keys.first);
        _cache[req] = (at: DateTime.now(), items: items);
        results[req] = items;
        if (!delivered) {
          delivered = true;
          emit(snapshot());
        }
      }
    }

    await Future.wait([worker(), if (!saver) worker()]);
    if (ticket == _epoch) emit(snapshot());
  }
}
