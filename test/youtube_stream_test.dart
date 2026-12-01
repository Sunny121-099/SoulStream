// Copyright (c) 2026 SoulStream
// Licensed under the MIT License.

import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/services/stream_extractor_service.dart';
import 'package:soulstream/services/music/providers/direct_stream_provider.dart';

void main() {
  group('YouTube Stream Extraction Tests', () {
    final youtubeService = YouTubeApiService();
    final streamExtractor = StreamExtractorService();
    final directStreamProvider = DirectStreamProvider(streamExtractor, youtubeService);

    test('YouTube Stream URL Extraction', () async {
      // Test with a known YouTube video ID
      const testVideoId = 'dQw4w9WgXcQ'; // Rick Astley - Never Gonna Give You Up

      // Fetch the direct stream URL
      final streamUrl = await directStreamProvider.getYouTubeStreamUrl(testVideoId);

      // Verify the URL is not null and is a valid YouTube stream URL
      expect(streamUrl, isNotNull);
      expect(streamUrl!.contains('googlevideo.com'), isTrue); // YouTube streams typically go through googlevideo.com
    });

    test('YouTube Video ID Extraction', () async {
      // Test extracting video ID from a URL
      const testUrl = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';
      final videoId = YouTubeApiService.extractVideoId(testUrl);

      expect(videoId, equals('dQw4w9WgXcQ'));
    });

    test('YouTube Stream URL Extraction from Direct ID', () async {
      // Test with a direct video ID
      const testVideoId = 'dQw4w9WgXcQ';
      final streamUrl = await youtubeService.getDirectStreamUrl(testVideoId);

      expect(streamUrl, isNotNull);
      expect(streamUrl!.contains('googlevideo.com'), isTrue);
    });
  });
}