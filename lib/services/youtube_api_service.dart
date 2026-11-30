import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';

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

  Song toSong() => Song(
        id: 'yt_$videoId',
        title: title,
        artist: channelTitle,
        album: 'YouTube Official',
        imageUrl: defaultThumbnail,
        audioUrl: 'https://www.youtube.com/watch?v=$videoId',
        duration: Duration.zero,
        sourceName: 'YouTube Official',
        youtubeVideoId: videoId,
      );

  factory YouTubeVideoItem.fromSong(Song song) => YouTubeVideoItem(
        videoId: song.youtubeVideoId,
        title: song.title,
        channelTitle: song.artist,
        thumbnailUrl: song.imageUrl,
      );
}

class YouTubeSearchResult {
  final List<YouTubeVideoItem> items;
  final String? error;

  const YouTubeSearchResult({
    this.items = const [],
    this.error,
  });
}

/// Official YouTube Data API v3, FastAPI companion backend, and oEmbed client.
class YouTubeApiService {
  static const String _apiKeyPref = 'youtube_data_api_key';
  static const String _backendUrlPref = 'youtube_backend_url';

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

  Future<String> loadBackendUrl() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _normalizeBaseUrl(prefs.getString(_backendUrlPref) ?? '');
    } catch (_) {
      return '';
    }
  }

  Future<void> saveBackendUrl(String url) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_backendUrlPref, _normalizeBaseUrl(url));
    } catch (_) {}
  }

  Future<void> clearBackendUrl() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_backendUrlPref);
    } catch (_) {}
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.endsWith('/') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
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

  /// Searches via the optional official FastAPI backend if configured, or YouTube Data API v3.
  Future<YouTubeSearchResult> searchMusicVideos({
    required String query,
    required String apiKey,
    String backendUrl = '',
  }) async {
    final normalizedBackend = _normalizeBaseUrl(backendUrl);
    if (normalizedBackend.isNotEmpty) {
      final backendResult = await _searchViaBackend(query, normalizedBackend);
      if (backendResult.items.isNotEmpty || apiKey.trim().isEmpty) {
        return backendResult;
      }
    }

    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      return const YouTubeSearchResult(
        error:
            'Configure a YouTube Data API v3 key or Backend URL in settings, or paste any YouTube URL above.',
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

  Future<YouTubeSearchResult> _searchViaBackend(String query, String baseUrl) async {
    try {
      final uri = Uri.parse('$baseUrl/search/${Uri.encodeComponent(query.trim())}');
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      final body = jsonDecode(resp.body);

      if (resp.statusCode != 200) {
        final detail = body is Map ? body['detail']?.toString() : null;
        return YouTubeSearchResult(
          error: detail ?? 'Backend error (${resp.statusCode}).',
        );
      }

      final rawItems = body is Map ? body['items'] : null;
      if (rawItems is! List) return const YouTubeSearchResult(items: []);

      final items = rawItems
          .whereType<Map>()
          .map((item) => YouTubeVideoItem(
                videoId: (item['video_id'] ?? '').toString(),
                title: _decodeEntities((item['title'] ?? 'Untitled').toString()),
                channelTitle:
                    _decodeEntities((item['channel_title'] ?? 'YouTube').toString()),
                thumbnailUrl: (item['thumbnail_url'] ?? '').toString(),
              ))
          .where((item) => item.videoId.isNotEmpty)
          .toList();

      return YouTubeSearchResult(items: items);
    } catch (_) {
      return const YouTubeSearchResult(
        error: 'Could not reach SoulStream FastAPI backend.',
      );
    }
  }

  /// Creates a real YouTube playlist via the companion FastAPI OAuth backend.
  Future<String?> createBackendPlaylist({
    required String backendUrl,
    required String title,
    String description = 'Created with SoulStream',
  }) async {
    final base = _normalizeBaseUrl(backendUrl);
    if (base.isEmpty) return null;
    try {
      final resp = await http
          .post(
            Uri.parse('$base/playlist/create'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'title': title, 'description': description}),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final body = jsonDecode(resp.body);
        return body['id']?.toString();
      }
    } catch (_) {}
    return null;
  }

  /// Adds a video to a real YouTube playlist via the companion FastAPI OAuth backend.
  Future<bool> addToBackendPlaylist({
    required String backendUrl,
    required String playlistId,
    required String videoId,
  }) async {
    final base = _normalizeBaseUrl(backendUrl);
    if (base.isEmpty) return false;
    try {
      final resp = await http
          .post(
            Uri.parse('$base/playlist/add'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'playlist_id': playlistId, 'video_id': videoId}),
          )
          .timeout(const Duration(seconds: 8));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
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
