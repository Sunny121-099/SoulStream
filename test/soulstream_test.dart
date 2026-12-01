import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/playlist.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/services/artwork_palette.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/services/music_service.dart';
import 'package:soulstream/services/scrobble_service.dart';
import 'package:soulstream/services/usage_tracker.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/soulstream_logo.dart';

void main() {
  group('Song', () {
    test('detects bundled asset tracks, source, and round-trips JSON', () {
      const song = Song(
        id: '1',
        title: 'Rainy Window',
        artist: 'SoulStream Acoustic',
        album: 'Offline Vibe Pack',
        imageUrl: '',
        audioUrl: 'assets/audio/rainy_window.wav',
        duration: Duration(seconds: 12),
        moodTag: 'Rainy Day Acoustic',
        sourceName: 'Offline Vibe Pack',
      );

      expect(song.isAsset, isTrue);
      expect(song.displaySource, 'Offline Vibe Pack');

      final decoded = Song.fromJson(song.toJson());
      expect(decoded.id, '1');
      expect(decoded.title, 'Rainy Window');
      expect(decoded.duration, const Duration(seconds: 12));
      expect(decoded.moodTag, 'Rainy Day Acoustic');
      expect(decoded.sourceName, 'Offline Vibe Pack');
      expect(decoded.isAsset, isTrue);
      expect(decoded.isLiveRadio, isFalse);
    });

    test('redacts temporary extracted stream URLs and headers from JSON', () {
      const extracted = Song(
        id: 'yt_extract_dQw4w9WgXcQ',
        title: 'Temporary stream',
        artist: 'YouTube',
        album: 'YouTube',
        imageUrl: '',
        audioUrl: 'https://rr.example.googlevideo.com/temporary-signed-url',
        duration: Duration(minutes: 3),
        streamHeaders: {'User-Agent': 'temporary-agent'},
        isEphemeralStream: true,
      );
      final stored = extracted.toJson();
      expect(stored['audioUrl'], isEmpty);
      expect(stored['streamHeaders'], isEmpty);
      expect(Song.fromJson(stored).isEphemeralStream, isTrue);
    });
    test('serializes UserPlaylist with songs and live radio flag', () {
      const radio = Song(
        id: 'radio_1',
        title: 'Lo-Fi 24/7',
        artist: 'Global • 128kbps',
        album: 'Live Radio',
        imageUrl: '',
        audioUrl: 'https://example.com/stream.mp3',
        duration: Duration.zero,
        isLiveRadio: true,
      );
      expect(radio.displaySource, 'Live Radio');

      final playlist = UserPlaylist(
        id: 'pl_1',
        name: 'Late Night Focus',
        songs: const [radio],
        createdAt: DateTime(2026, 11, 30),
      );
      final restored = UserPlaylist.fromJson(playlist.toJson());
      expect(restored.name, 'Late Night Focus');
      expect(restored.songs.length, 1);
      expect(restored.songs.first.isLiveRadio, isTrue);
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

  group('LyricsService', () {
    test('parses LRC timestamps and resolves active line index', () {
      const lrc = '[00:05.50] First line\n[00:12.00] Second line\n[00:25.25] Third line';
      final lines = LyricsService.parseLrc(lrc);
      expect(lines.length, 3);
      expect(lines[0].text, 'First line');
      expect(lines[1].timestamp, const Duration(seconds: 12));

      expect(LyricsService.activeLineIndex(lines, const Duration(seconds: 3)), -1);
      expect(LyricsService.activeLineIndex(lines, const Duration(seconds: 8)), 0);
      expect(LyricsService.activeLineIndex(lines, const Duration(seconds: 15)), 1);
      expect(LyricsService.activeLineIndex(lines, const Duration(seconds: 30)), 2);
    });
  });

  group('ArtworkPaletteService', () {
    test('extracts vibrant colors from RGBA pixel buffer', () {
      // 4 bright teal pixels (R=40, G=200, B=190, A=255)
      final rgba = <int>[
        40, 200, 190, 255,
        40, 200, 190, 255,
        40, 200, 190, 255,
        40, 200, 190, 255,
      ];
      final colors = ArtworkPaletteService.extractFromRgbaBytes(rgba, pixelCount: 4);
      expect(colors.primary, isNot(ArtworkColors.defaultTheme.primary));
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

  group('YouTubeApiService', () {
    test('extracts 11-char video IDs from YouTube & YT Music URLs', () {
      expect(YouTubeApiService.extractVideoId('dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(
        YouTubeApiService.extractVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        YouTubeApiService.extractVideoId('https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RD1'),
        'dQw4w9WgXcQ',
      );
      expect(
        YouTubeApiService.extractVideoId('https://youtu.be/dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(YouTubeApiService.extractVideoId('lofi chill beats'), isNull);
    });

    test('converts YouTubeVideoItem to and from Song with isYouTube flag', () {
      const item = YouTubeVideoItem(
        videoId: 'dQw4w9WgXcQ',
        title: 'Test Track',
        channelTitle: 'Test Channel',
        thumbnailUrl: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      final song = item.toSong();
      expect(song.isYouTube, isTrue);
      expect(song.displaySource, 'YouTube Official');

      final restoredSong = Song.fromJson(song.toJson());
      expect(restoredSong.isYouTube, isTrue);
      expect(restoredSong.youtubeVideoId, 'dQw4w9WgXcQ');

      final roundTrippedItem = YouTubeVideoItem.fromSong(restoredSong);
      expect(roundTrippedItem.videoId, 'dQw4w9WgXcQ');
      expect(roundTrippedItem.title, 'Test Track');
    });
  });

  group('Local device audio & ListenBrainz', () {
    test('detects MediaStore content URI and builds ListenBrainz payload', () {
      const localSong = Song(
        id: 'local_42',
        title: 'Midnight Drive',
        artist: 'Local Artist',
        album: 'Downloads',
        imageUrl: 'content://media/external/audio/albumart/9',
        audioUrl: 'content://media/external/audio/media/42',
        duration: Duration(minutes: 3),
      );
      expect(localSong.isLocalDevice, isTrue);
      expect(localSong.displaySource, 'Device Music');

      final payload = ScrobbleService.buildListenPayload(localSong, listenedAtSec: 1700000000);
      expect(payload['listen_type'], 'single');
      final entries = payload['payload'] as List;
      expect(entries.first['listened_at'], 1700000000);
      expect(entries.first['track_metadata']['track_name'], 'Midnight Drive');
    });
  });
}
