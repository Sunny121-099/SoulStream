import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/services/disliked_tracks.dart';
import 'package:soulstream/services/listening_context.dart';
import 'package:soulstream/services/recommendation_filter.dart';
import 'package:soulstream/services/soul/ranking.dart';
import 'package:soulstream/services/soul_ai_service.dart';

import 'soul_ranking_test.dart' show a, b, now, profile, radio, replayCandidates, picks;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Replay previous deterministic Soul Mix and the new page with the same tracks', () async {
    SharedPreferences.setMockInitialValues({});
    final listening = ListeningContext(backendUrl: '', locationPermissionCheck: () async => false);
    addTearDown(listening.dispose);
    await Future.wait([
      listening.ready,
      DislikedTracks.instance.ready,
      SoulAiService.instance.ready,
    ]);
    final report = WeatherData.fromWmoCode(
      temperature: 19,
      code: 63,
      cityName: 'Silchar',
      now: now,
    );
    final moment = SoulMoment(now, report: report, permitted: true);
    final pool = replayCandidates();
    final times = <int>[];
    for (final seed in [a, b]) {
      final artist = seed.channelTitle;
      final plan = SoulAiService.instance.buildContextualPlan(
        weather: report,
        clock: now,
        effect: report.effectType(now),
        favoriteArtists: [artist],
        topTrackTitles: [seed.title],
      );
      // Same response to both old broad queries and new radio request.
      // Exercise the old local fallback, without an external model or network.
      final old = await listening.recommend(
        RecommendationFilter.filterAutomaticVideos([...pool, ...pool]),
        [artist],
        situation: ListeningSituation(
          now: now,
          output: 'speaker',
          powerSaver: false,
          weather: 'Rain',
        ),
      );
      expect(old, isNotNull);
      final taste = profile(seed);
      final input = [radio(seed, pool)];
      final page = SoulRanking(taste, moment).build(input);
      final mix = page[SoulShelf.mix];
      expect(mix.first.item.channelTitle, artist);
      expect(picks(page).every((p) => pool.contains(p.item)), isTrue);
      for (var i = 0; i < 55; i++) {
        final watch = Stopwatch()..start();
        SoulRanking(taste, moment).build(input);
        if (i >= 5) times.add(watch.elapsedMicroseconds);
      }
      // ignore: avoid_print
      print(
        'SOUL_COMPARE ' +
            jsonEncode({
              'seed': artist,
              'previousQuery': plan.blendedMix.query,
              'previousMix': [for (final t in old!.items) t.title],
              'mix': [
                for (final p in mix) [p.item.title, p.item.channelTitle, p.why],
              ],
              'all': [for (final p in picks(page)) p.item.title],
            }),
      );
    }
    times.sort();
    // ignore: avoid_print
    print('SOUL_TIMING n=${times.length} p50us=${times[49]} p95us=${times[94]}');
  });
}
