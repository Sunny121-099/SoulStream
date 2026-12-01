import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

Future<http.Response> searchYouTubeMusic(String query) {
  final date = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  return http.post(
    Uri.https('music.youtube.com', '/youtubei/v1/search'),
    headers: {
      'Content-Type': 'application/json',
      'Origin': 'https://music.youtube.com',
    },
    body: jsonEncode({
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': '1.${date.replaceAll('-', '')}.01.00',
          'gl': 'IN',
          'hl': 'en',
        },
      },
      'query': query,
      'params': 'EgWKAQIIAWoMEA4QChADEAQQCRAF',
    }),
  ).timeout(const Duration(seconds: 10));
}

Future<Uri> resolveYouTubeAudio(String videoId) async {
  final youtube = YoutubeExplode();
  try {
    final manifest = await youtube.videos.streamsClient
        .getManifest(videoId, requireWatchPage: false)
        .timeout(const Duration(seconds: 20));
    return manifest.audioOnly.withHighestBitrate().url;
  } finally {
    youtube.close();
  }
}
