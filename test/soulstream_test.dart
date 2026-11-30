import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/services/music_service.dart';
import 'package:soulstream/services/usage_tracker.dart';
import 'package:soulstream/widgets/soulstream_logo.dart';

void main() {
  group('Song', () {
    test('detects bundled asset tracks and round-trips JSON', () {
      const song = Song(
        id: '1',
        title: 'Rainy Window',
        artist: 'SoulStream Acoustic',
        album: 'Offline Vibe Pack',
        imageUrl: '',
        audioUrl: 'assets/audio/rainy_window.wav',
        duration: Duration(seconds: 12),
        moodTag: 'Rainy Day Acoustic',
      );

      expect(song.isAsset, isTrue);

      final decoded = Song.fromJson(song.toJson());
      expect(decoded.id, '1');
      expect(decoded.title, 'Rainy Window');
      expect(decoded.duration, const Duration(seconds: 12));
      expect(decoded.moodTag, 'Rainy Day Acoustic');
      expect(decoded.isAsset, isTrue);
    });
  });

  group('WeatherData', () {
    test('maps weather code and time of day into mood and greeting', () {
      final morningSunny = WeatherData.fromWmoCode(
        temperature: 26.5,
        code: 0,
        cityName: 'Silchar',
        now: DateTime(2026, 11, 30, 9),
      );
      expect(morningSunny.timePeriod, 'Morning');
      expect(morningSunny.timeGreeting, 'Good Morning');
      expect(morningSunny.recommendedMood, 'Morning • Sunny & Upbeat');

      final lateNightRain = WeatherData.fromWmoCode(
        temperature: 19.0,
        code: 63,
        cityName: 'Mumbai',
        now: DateTime(2026, 11, 30, 23),
      );
      expect(lateNightRain.timePeriod, 'Late Night');
      expect(lateNightRain.timeGreeting, 'Late Night Vibes');
      expect(lateNightRain.conditionName, 'Rain / Drizzle');
      expect(lateNightRain.recommendedMood, 'Late Night • Rainy Day Acoustic');
    });
  });

  group('MusicService offline catalog', () {
    test('prioritizes matching offline tracks for mood query', () {
      final service = MusicService();
      final rainyFirst = service.getOfflineSongs('rainy acoustic');
      expect(rainyFirst, isNotEmpty);
      expect(rainyFirst.first.id, 'offline_rainy_window');
      expect(rainyFirst.every((s) => s.isAsset), isTrue);
    });
  });

  group('UsageTracker formatting', () {
    test('formats seconds, minutes, and hours cleanly', () {
      expect(UsageTracker.formatDurationSeconds(42), '42s');
      expect(UsageTracker.formatDurationSeconds(185), '3m');
      expect(UsageTracker.formatDurationSeconds(3725), '1h 2m');
    });
  });

  testWidgets('SoulStreamLogo renders at requested size', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SoulStreamLogo(size: 48)),
      ),
    );
    expect(find.byType(SoulStreamLogo), findsOneWidget);
  });
}
