import 'dart:math' as math;

import '../../models/lake_weather.dart';
import '../../models/weather_mood.dart';
import '../original_recording_policy.dart';
import '../youtube_api_service.dart';
import 'catalog.dart';
import 'listening_memory.dart';
import 'taste.dart';

enum SoulShelf { mix, time, location, weather }

class SoulMoment {
  SoulMoment(this.clock, {WeatherData? report, bool permitted = false}) {
    final stamp = report?.observedAt;
    final age = stamp == null ? null : clock.difference(stamp);
    weather =
        permitted &&
            report != null &&
            !report.isFallback &&
            age != null &&
            !age.isNegative &&
            age <= const Duration(minutes: 30)
        ? report
        : null;
    sky = LakeWeather.forReport(weather);
    final place = weather?.cityName.trim() ?? '';
    city =
        place.length >= 3 &&
            place.length < 70 &&
            !{
              'your area',
              'local area',
              'unknown',
              'current location',
            }.contains(place.toLowerCase())
        ? place
        : null;
  }
  final DateTime clock;
  late final WeatherData? weather;
  late final LakeWeather sky;
  late final String? city;
  DayPart get part => DayPart.at(clock);
  String get period => switch (part) {
    DayPart.morning => 'Morning',
    DayPart.afternoon => 'Afternoon',
    DayPart.evening => 'Evening',
    DayPart.night => 'Late night',
  };
  int get weatherCue => switch (sky.conditions) {
    LakeConditions.neutral => 0,
    LakeConditions.clear when part != DayPart.night => 1,
    LakeConditions.wind => 1,
    _ => -1,
  };
  // A city name by itself could be the subject of a song, a movie title,
  // or even an artist. Require a catalog attribution for the performance.
  late final RegExp? _local = city == null
      ? null
      : RegExp(
          r'(?:^|[\s(\[])(?:(?:recorded|live|sessions?) (?:in|at|from) ' +
              RegExp.escape(city!) +
              r'|' +
              RegExp.escape(city!) +
              r' (?:live sessions?|sessions?|music festival|folk))(?:$|[\s)\],.!-])',
          caseSensitive: false,
        );
  bool local(String metadata) => _local?.hasMatch(metadata) ?? false;
}

class SoulPick {
  const SoulPick(this.item, this.why);
  final YouTubeVideoItem item;
  final String why;
}

class SoulPage {
  const SoulPage(this.rows, {this.local = false, this.cold = false, this.anchor});
  final Map<SoulShelf, List<SoulPick>> rows;
  final bool local, cold;
  final String? anchor;
  List<SoulPick> operator [](SoulShelf shelf) => rows[shelf] ?? const [];
  bool get empty => rows.values.every((v) => v.isEmpty);
}

class _Ranked {
  _Ranked(
    this.item,
    this.key,
    this.lead,
    this.score,
    this.habit,
    this.weather,
    this.local,
    this.reason,
    this.familiar,
  );
  final YouTubeVideoItem item;
  final String key, lead, reason;
  final bool familiar, local;
  final int score, habit, weather;
}

/// First gate evidence by the provider that supplied it. Then allocate
/// recordings across the whole page so a great song earns exactly one slot.
class SoulRanking {
  SoulRanking(this.taste, this.moment, {this.lastPage = const {}});
  final SoulTaste taste;
  final SoulMoment moment;
  final Set<String> lastPage;
  late final _seeds = {for (final seed in taste.seeds) seed.item.videoId: seed};

  _Ranked? _candidate(YouTubeVideoItem v, SoulRequest req, int index) {
    final s = v.toSong(), key = hideKey(v.channelTitle, v.title);
    final id = v.videoId;
    if (taste.skipKeys.contains(key) || taste.skipIds.contains(id)) return null;
    final names = credits(s.artist);
    final lead = names.first;
    final affinity = taste.affinity(s, names);
    final album = taste.byAlbum.containsKey(s.albumId);
    final hasPlayed = taste.known.contains(id) || taste.heard.contains(key);
    final language = languageOf(s);
    final supported = taste.languages[language] ?? 0;
    final evidence = OriginalRecordingPolicy.catalogEvidence(
      channel: v.channelTitle,
      artistId: v.artistId,
      albumId: v.albumId,
    );
    final seed = _seeds[req.key];
    final isStrong = affinity >= 4 || album;
    String why;
    int score;
    switch (req.source) {
      case SoulSource.radio:
        if (seed == null || id == req.key) return null;
        if (!isStrong && (index >= 8 || seed.weight < 3 && index >= 3)) return null;
        if (!isStrong &&
            language != null &&
            supported == 0 &&
            taste.languages.values.any((v) => v >= 8)) {
          return null;
        }
        score = 20 + math.min<int>(12, seed.weight) - math.min<int>(14, index * 2);
        why = 'From “${seed.item.title}” radio';
      case SoulSource.artist:
        if (req.key.isEmpty || v.artistId != req.key || !taste.byId.containsKey(req.key)) {
          return null;
        }
        score = 20 - math.min<int>(9, index);
        why = 'From ${req.artist}’s catalog';
      case SoulSource.credit:
        if (!names.contains(artistName(req.artist)) || affinity == 0) return null;
        score = 18 - math.min<int>(9, index);
        why = 'Featuring ${req.artist}';
      case SoulSource.saved:
        final own = _seeds[id];
        if (own == null || own.weight < 3) return null;
        score = 17 + math.min<int>(13, own.weight);
        why = own.liked
            ? 'In your likes'
            : own.inPeriod > 0
            ? 'Played this time of day'
            : 'From your listening';
      case SoulSource.chart:
        if (!taste.cold || evidence == 0 || index >= 12) return null;
        score = 18 - index;
        why = 'From the music charts';
    }
    if (!hasPlayed && isStrong) {
      if (album) {
        why = 'From an album you know';
      } else if (names.length > 1 && (taste.byName[lead] ?? 0) == 0) {
        final guest = names
            .skip(1)
            .firstWhere((n) => (taste.byName[n] ?? 0) >= 4, orElse: () => '');
        if (guest.isNotEmpty) {
          score += 5;
          why = 'A familiar collaborator';
        }
      } else if (taste.preferred.any((v) => artistName(v) == lead)) {
        why = 'One of your favorite artists';
      }
    }
    score +=
        math.min<int>(affinity, 16) + (album ? 6 : 0) + math.min<int>(6, supported) + 2 * evidence;
    if (hasPlayed) score -= taste.recent.contains(id) ? 22 : 13;
    if (lastPage.contains(key)) score -= 7;
    score -= math.min<int>(18, 6 * (taste.penalties[lead] ?? 0));
    final habit = math.min<int>(4, taste.habits[lead] ?? 0);
    final weather = moment.weatherCue * texture(s);
    final local = moment.local(v.title) || moment.local(v.album);
    if (score < 1) return null;
    return _Ranked(v, key, lead, score, habit, weather, local, why, hasPlayed);
  }

  SoulPage build(List<SoulBatch> batches) {
    final hidden = hiddenVersions();
    // Register disclosures from every source before allowing the same ID
    // from a different one. Recheck eligibility on refresh and on playback.
    for (final b in batches) {
      for (final v in b.items) {
        if (v.isBlockedByCatalogPolicy) hidden.add(hideKey(v.channelTitle, v.title));
      }
    }
    final byId = <String, _Ranked>{};
    for (final batch in batches) {
      for (final pair in batch.items.indexed) {
        final v = pair.$2;
        if (!usable(v, hidden)) continue;
        final entry = _candidate(v, batch.request, pair.$1);
        if (entry != null && entry.score > (byId[v.videoId]?.score ?? -1)) {
          byId[v.videoId] = entry;
        }
      }
    }
    final pool = byId.values.toList();
    final local = pool.any((c) => c.local) && !taste.cold;
    final rows = {for (final shelf in SoulShelf.values) shelf: <SoulPick>[]};
    final total = <String, int>{};
    final used = {for (final shelf in SoulShelf.values) shelf: <String>{}};
    final albumHits = <String, int>{};
    final anchored = taste.seeds.where((s) => s.weight >= 4).firstOrNull;
    final anchor = anchored == null
        ? taste.preferred.firstOrNull
        : leadName(anchored.item.channelTitle);
    void choose(SoulShelf shelf) {
      _Ranked? best;
      var high = -1000;
      final picks = rows[shelf]!;
      final matchingSky =
          shelf == SoulShelf.weather && picks.isEmpty && pool.any((c) => c.weather > 0);

      for (final c in pool) {
        if (shelf == SoulShelf.location && local && !c.local) continue;
        if (matchingSky && c.weather <= 0) continue;
        if (shelf == SoulShelf.weather && moment.weatherCue != 0 && c.weather < 0) continue;
        final hits = total[c.lead] ?? 0;
        if (hits >= 3 || (used[shelf]!.contains(c.lead) && shelf != SoulShelf.mix)) continue;
        if (shelf == SoulShelf.mix &&
            picks.isNotEmpty &&
            credits(picks.last.item.channelTitle).first == c.lead) {
          continue;
        }
        final album = c.item.albumId;
        final fatigue =
            hits * 9 +
            (used[shelf]!.contains(c.lead) ? 13 : 0) +
            (album.isEmpty ? 0 : (albumHits[album] ?? 0) * 6);
        final context = switch (shelf) {
          SoulShelf.time => c.habit * 9,
          SoulShelf.weather => c.weather * 7 + c.habit,
          SoulShelf.location => c.habit * 2,
          SoulShelf.mix => c.habit * 2 + c.weather * 2 + (c.local ? 2 : 0) + (c.familiar ? 0 : 3),
        };
        final value = c.score + context - fatigue;
        if (value > high) {
          best = c;
          high = value;
        }
      }
      if (best == null) return;
      final b = best;
      pool.removeWhere((c) => c.key == b.key);
      used[shelf]!.add(b.lead);
      total.update(b.lead, (x) => x + 1, ifAbsent: () => 1);
      albumHits.update(b.item.albumId, (x) => x + 1, ifAbsent: () => 1);
      final why = switch (shelf) {
        SoulShelf.location when b.local => 'Catalog mentions ${moment.city!}',
        SoulShelf.time when b.habit >= 2 => 'A regular at this time of day',
        SoulShelf.weather when b.weather > 0 =>
          moment.weatherCue < 0 ? 'A softer pick for this sky' : 'A brighter pick for this sky',
        _ => b.reason,
      };
      picks.add(SoulPick(b.item, why));
    }

    if (local && pool.any((c) => !c.local) && pool.any((c) => c.local && !c.familiar)) {
      // Reserve one place-linked performance, never consume the sole recording.
      choose(SoulShelf.location);
    }
    choose(SoulShelf.mix);
    if (!taste.cold) {
      if (pool.any((c) => c.habit > 0)) choose(SoulShelf.time);
      if (pool.any((c) => c.weather > 0)) choose(SoulShelf.weather);
    }
    for (var i = 0; i < 9 && pool.isNotEmpty; i++) {
      for (final shelf in SoulShelf.values) {
        if (rows[shelf]!.length > i && shelf != SoulShelf.mix) continue;
        if (taste.cold && shelf != SoulShelf.mix) continue;
        if (rows[shelf]!.length >=
            (taste.cold
                ? 5
                : shelf == SoulShelf.mix
                ? 10
                : 6)) {
          continue;
        }
        choose(shelf);
      }
    }
    return SoulPage(
      rows,
      local: local && rows[SoulShelf.location]!.isNotEmpty,
      cold: taste.cold,
      anchor: anchor,
    );
  }
}
