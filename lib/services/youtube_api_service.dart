import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class YouTubeVideoItem {
  final String videoId;
  final String title;
  final String channelTitle;
  final String thumbnailUrl;

  const YouTubeVideoItem({
    required this.videoId,
    required this.title,
    required this.channelTitle,
    required this.thumbnailUrl,
  });

  String get defaultThumbnail =>
      thumbnailUrl.isNotEmpty ? thumbnailUrl : 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
}

class YouTubeSearchResult {
  final List<YouTubeVideoItem> items;
  final String? error;

  const YouTubeSearchResult({
    this.items = const [],
    this.error,
  });
}

/// Official YouTube Data API v3 search + YouTube oEmbed metadata client.
class YouTubeApiService {
  static const String _apiKeyPref = 'youtube_data_api_key';

  Future<String> loadApiKey() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getString(_apiKeyPref) ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> saveApiKey(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_apiKeyPref, key.trim());
    } catch (_) {}
  }

  Future<void> clearApiKey() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_apiKeyPref);
    } catch (_) {}
  }

  /// Extracts an 11-character YouTube video ID from URLs or direct IDs.
  static String? extractVideoId(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    final directId = RegExp(r'^[a-zA-Z0-9_-]{11}$');
    if (directId.hasMatch(trimmed)) {
      return trimmed;
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    final host = uri.host.toLowerCase();
    if (host.contains('youtu.be') && uri.pathSegments.isNotEmpty) {
      final candidate = uri.pathSegments.first;
      if (directId.hasMatch(candidate)) return candidate;
    }

    if (host.contains('youtube.com')) {
      final vParam = uri.queryParameters['v'];
      if (vParam != null && directId.hasMatch(vParam)) {
        return vParam;
      }
      if (uri.pathSegments.length >= 2 &&
          (uri.pathSegments.first == 'embed' ||
              uri.pathSegments.first == 'shorts' ||
              uri.pathSegments.first == 'live')) {
        final candidate = uri.pathSegments[1];
        if (directId.hasMatch(candidate)) return candidate;
      }
    }

    return null;
  }

  /// Resolves title/author/thumbnail via YouTube's public oEmbed endpoint (no API key required).
  Future<YouTubeVideoItem> fetchOEmbedMetadata(String videoId) async {
    try {
      final uri = Uri.https('www.youtube.com', '/oembed', {
        'url': 'https://www.youtube.com/watch?v=$videoId',
        'format': 'json',
      });
      final resp = await http.get(uri).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        return YouTubeVideoItem(
          videoId: videoId,
          title: (data['title'] ?? 'YouTube Video').toString(),
          channelTitle: (data['author_name'] ?? 'YouTube').toString(),
          thumbnailUrl: (data['thumbnail_url'] ?? '').toString(),
        );
      }
    } catch (_) {}

    return YouTubeVideoItem(
      videoId: videoId,
      title: 'YouTube Video ($videoId)',
      channelTitle: 'Official YouTube Player',
      thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
    );
  }

  /// Searches YouTube Music category videos using the user's YouTube Data API v3 key.
  Future<YouTubeSearchResult> searchMusicVideos({
    required String query,
    required String apiKey,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      return const YouTubeSearchResult(
        error: 'Add your YouTube Data API v3 key in settings, or paste any YouTube URL above.',
      );
    }

    try {
      final uri = Uri.https('www.googleapis.com', '/youtube/v3/search', {
        'part': 'snippet',
        'type': 'video',
        'videoCategoryId': '10',
        'maxResults': '20',
        'q': query.trim(),
        'key': trimmedKey,
      });

      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      final body = jsonDecode(resp.body);

      if (resp.statusCode != 200) {
        final err = body is Map ? body['error'] : null;
        final apiMsg = err is Map ? err['message']?.toString() : null;
        return YouTubeSearchResult(
          error: apiMsg ?? 'YouTube Data API error (${resp.statusCode}).',
        );
      }

      final itemsRaw = body['items'];
      if (itemsRaw is! List) return const YouTubeSearchResult(items: []);

      final List<YouTubeVideoItem> items = [];
      for (final raw in itemsRaw) {
        if (raw is! Map) continue;
        final videoId = (raw['id']?['videoId'] ?? '').toString();
        final snippet = raw['snippet'];
        if (videoId.isEmpty || snippet is! Map) continue;

        final thumbs = snippet['thumbnails'];
        String thumbUrl = '';
        if (thumbs is Map) {
          thumbUrl = (thumbs['high']?['url'] ??
                  thumbs['medium']?['url'] ??
                  thumbs['default']?['url'] ??
                  '')
              .toString();
        }

        items.add(YouTubeVideoItem(
          videoId: videoId,
          title: _decodeEntities((snippet['title'] ?? 'Untitled').toString()),
          channelTitle: _decodeEntities((snippet['channelTitle'] ?? 'YouTube').toString()),
          thumbnailUrl: thumbUrl,
        ));
      }
      return YouTubeSearchResult(items: items);
    } catch (_) {
      return const YouTubeSearchResult(
        error: 'Could not reach YouTube Data API. Check your connection or API key.',
      );
    }
  }

  static String _decodeEntities(String input) {
    return input
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&#39;', "'")
        .replaceAll('&#039;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}
