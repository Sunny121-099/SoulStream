import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models/song.dart';
import 'youtube_public_client.dart';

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

  String get defaultThumbnail {
    var url = thumbnailUrl.isNotEmpty
        ? thumbnailUrl
        : 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
    final image = Uri.tryParse(url);
    if (image != null &&
        {'yt3.googleusercontent.com', 'lh3.googleusercontent.com'}
            .contains(image.host)) {
      // YouTube Music search returns small covers with a resizable URL.
      url = url.replaceFirst(RegExp(r'=w\d+-h\d+(?=-|$)'), '=w640-h640');
    }
    if (kIsWeb && kDebugMode && url.startsWith('https://')) {
      return Uri.http(YouTubeApiService._previewHost, '/art', {'url': url})
          .toString();
    }
    return url;
  }

  Song toSong() => Song(
        id: 'yt_$videoId',
        title: title,
        artist: channelTitle,
        album: '',
        imageUrl: defaultThumbnail,
        audioUrl: 'https://music.youtube.com/watch?v=$videoId',
        duration: Duration.zero,
        sourceName: 'YouTube Music',
        youtubeVideoId: videoId,
      );

  factory YouTubeVideoItem.fromSong(Song song) => YouTubeVideoItem(
        videoId: song.youtubeVideoId,
        title: song.title,
        channelTitle: song.artist,
        thumbnailUrl: song.imageUrl,
      );
}

typedef YouTubePlaylist = ({
  String id,
  String title,
  String subtitle,
  String artwork
});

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
  static const _webPreview = kIsWeb && kDebugMode;
  static const _previewHost = '127.0.0.1:8765';

  Future<YouTubeSearchResult> searchCatalog(String query) async {
    query = query.trim();
    if (query.isEmpty) return const YouTubeSearchResult();
    try {
      final response = _webPreview
          ? await http
              .get(Uri.http(_previewHost, '/catalog', {'q': query}))
              .timeout(const Duration(seconds: 12))
          : await searchYouTubeMusic(query);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map && data['contents'] is Map) {
          return YouTubeSearchResult(
              items: parseCatalogTracks(data['contents']));
        }
      }
    } catch (_) {
      // Preserve the catalog restriction when the service is unavailable.
    }
    return YouTubeSearchResult(
      error: _webPreview
          ? 'Could not load YouTube Music through the local preview server.'
          : 'YouTube Music is unavailable. Please try again.',
    );
  }

  Future<Object?> _browseCatalog(String id, {String? params}) async {
    final response = _webPreview
        ? await http
            .get(Uri.http(_previewHost, '/browse', {
              'id': id,
              if (params != null) 'params': params,
            }))
            .timeout(const Duration(seconds: 12))
        : await browseYouTubeMusic(id, params: params);
    if (response.statusCode != 200) {
      throw StateError('YouTube Music browse unavailable');
    }
    return jsonDecode(response.body)['contents'];
  }

  Future<YouTubeSearchResult> playlistTracks(String browseId) async {
    try {
      final contents = await _browseCatalog(browseId);
      return YouTubeSearchResult(
          items: parseCatalogTracks(contents, fromPlaylist: true));
    } catch (_) {
      return const YouTubeSearchResult(error: 'Could not load this playlist.');
    }
  }

  Future<Map<String, String>>? _moodCategories;

  Future<Map<String, String>> _loadMoodCategories() async {
    final contents = await _browseCatalog('FEmusic_moods_and_genres');
    return {
      for (final row in _renderers(contents, 'musicNavigationButtonRenderer'))
        if (_firstRun(row['buttonText']).isNotEmpty &&
            row['clickCommand']?['browseEndpoint']?['params'] is String)
          _firstRun(row['buttonText']).toLowerCase():
              row['clickCommand']['browseEndpoint']['params'] as String,
    };
  }

  Future<List<YouTubePlaylist>> explorePlaylists(
      String label, String query) async {
    try {
      final categories = await (_moodCategories ??= _loadMoodCategories());
      final params = categories[label.toLowerCase()];
      if (params != null) {
        final playlists = _readPlaylists(await _browseCatalog(
            'FEmusic_moods_and_genres_category',
            params: params));
        if (playlists.isNotEmpty) return playlists;
      }
    } catch (_) {
      _moodCategories = null;
    }
    final response = _webPreview
        ? await http
            .get(Uri.http(_previewHost, '/catalog', {
              'q': query,
              'playlists': '1',
            }))
            .timeout(const Duration(seconds: 12))
        : await searchYouTubeMusic(query, playlists: true);
    if (response.statusCode != 200) {
      throw StateError('YouTube Music playlists unavailable');
    }
    return _readPlaylists(jsonDecode(response.body)['contents']);
  }

  static Iterable<Map> _renderers(Object? node, String key) sync* {
    if (node is Map) {
      final row = node[key];
      if (row is Map) yield row;
      for (final value in node.values) {
        yield* _renderers(value, key);
      }
    } else if (node is List) {
      for (final value in node) {
        yield* _renderers(value, key);
      }
    }
  }

  static String _firstRun(dynamic value) {
    if (value is! Map || value['runs'] is! List) return '';
    final runs = value['runs'] as List;
    if (runs.isEmpty || runs.first is! Map) return '';
    return (runs.first['text'] ?? '').toString();
  }

  static List<YouTubePlaylist> _readPlaylists(Object? contents) {
    final playlists = <String, YouTubePlaylist>{};
    for (final row in _renderers(contents, 'musicTwoRowItemRenderer')
        .followedBy(_renderers(contents, 'musicResponsiveListItemRenderer'))) {
      final id = row['navigationEndpoint']?['browseEndpoint']?['browseId'];
      if (id is! String || !id.startsWith('VL')) continue;
      final columns = row['flexColumns'];
      String column(int index) => columns is List && columns.length > index
          ? _firstRun(columns[index]
              ['musicResponsiveListItemFlexColumnRenderer']?['text'])
          : '';
      final title = columns is List ? column(0) : _firstRun(row['title']);
      if (title.isEmpty) continue;
      final thumbs = (row['thumbnailRenderer'] ??
              row['thumbnail'])?['musicThumbnailRenderer']?['thumbnail']
          ?['thumbnails'];
      final url =
          thumbs is List && thumbs.isNotEmpty ? thumbs.last['url'] : null;
      final artwork = url is String && _webPreview && url.startsWith('https://')
          ? Uri.http(_previewHost, '/art', {'url': url}).toString()
          : url is String
              ? url
              : '';
      playlists.putIfAbsent(
          id,
          () => (
                id: id,
                title: title,
                subtitle:
                    columns is List ? column(1) : _firstRun(row['subtitle']),
                artwork: artwork,
              ));
    }
    return playlists.values.take(24).toList(growable: false);
  }

  static List<YouTubeVideoItem> parseCatalogTracks(Object? contents,
      {bool fromPlaylist = false}) {
    final tracks = <String, YouTubeVideoItem>{};
    dynamic read(Object? value, List<Object> path) {
      for (final key in path) {
        if (value is Map) {
          value = value[key];
        } else if (value is List && key is int && key < value.length) {
          value = value[key];
        } else {
          return null;
        }
      }
      return value;
    }

    void visit(Object? value) {
      if (value is List) {
        for (final child in value) {
          visit(child);
        }
      } else if (value is Map) {
        final row = value['musicResponsiveListItemRenderer'];
        if (row is! Map) {
          for (final child in value.values) {
            visit(child);
          }
          return;
        }
        if (row['musicItemRendererDisplayPolicy'] ==
            'MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT') {
          return;
        }
        final watch = read(row, [
          'overlay',
          'musicItemThumbnailOverlayRenderer',
          'content',
          'musicPlayButtonRenderer',
          'playNavigationEndpoint',
          'watchEndpoint',
        ]);
        final id = read(row, ['playlistItemData', 'videoId']) ??
            read(watch, ['videoId']);
        final type = read(watch, [
          'watchEndpointMusicSupportedConfigs',
          'watchEndpointMusicConfig',
          'musicVideoType',
        ]);
        if (id is! String ||
            !RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(id) ||
            (type != 'MUSIC_VIDEO_TYPE_ATV' &&
                !(fromPlaylist &&
                    (type == 'MUSIC_VIDEO_TYPE_OMV' ||
                        (type == null && row['playlistItemData'] is Map))))) {
          return;
        }
        dynamic column(int index) => read(row, [
              'flexColumns',
              index,
              'musicResponsiveListItemFlexColumnRenderer',
              'text',
              'runs',
              0,
              'text',
            ]);
        final title = column(0);
        final artist = column(1);
        if (title is! String || title.trim().isEmpty) return;
        final images = read(row, [
          'thumbnail',
          'musicThumbnailRenderer',
          'thumbnail',
          'thumbnails',
        ]);
        final image = images is List && images.isNotEmpty
            ? read(images.last, ['url'])
            : null;
        tracks.putIfAbsent(
            id,
            () => YouTubeVideoItem(
                  videoId: id,
                  title: title,
                  channelTitle: artist is String && artist.isNotEmpty
                      ? artist
                      : 'YouTube Music',
                  thumbnailUrl: image is String ? image : '',
                ));
      }
    }

    visit(contents);
    return tracks.values.toList(growable: false);
  }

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
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  /// Resolves the direct audio stream URL for a given video ID.
  Future<void> warmPreviewStream(String videoId) async {
    if (!_webPreview || videoId.isEmpty) return;
    try {
      final uri = Uri.http(_previewHost, '/audio', {'id': videoId});
      await http.get(uri,
          headers: {'Range': 'bytes=0-0'}).timeout(const Duration(seconds: 36));
    } catch (_) {
      // Playback will retry if preloading failed.
    }
  }

  Future<String?> getDirectStreamUrl(String videoId,
          {bool musicCatalog = false}) async =>
      (await getAudioFormat(videoId, musicCatalog: musicCatalog))
          ?.uri
          .toString();

  Future<ResolvedAudio?> getAudioFormat(String videoId,
      {bool musicCatalog = false}) async {
    if (_webPreview) {
      return (
        uri: Uri.http(_previewHost, '/audio', {'id': videoId}),
        bitrate: null,
        codec: null
      );
    }
    if (musicCatalog && !kIsWeb) {
      try {
        return await resolveCatalogAudio(videoId);
      } catch (_) {
        // Keep the existing extractor available for tracks with other formats.
      }
    }
    try {
      return await resolveYouTubeFormat(videoId);
    } catch (_) {
      return null;
    }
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

  /// Searches with the configured provider, or public YouTube search by default.
  Future<YouTubeSearchResult> searchMusicVideos({
    required String query,
    required String apiKey,
    String backendUrl = '',
  }) async {
    query = query.trim();
    if (query.isEmpty) return const YouTubeSearchResult();

    final normalizedBackend = _normalizeBaseUrl(backendUrl);
    if (normalizedBackend.isNotEmpty) {
      final backendResult = await _searchViaBackend(query, normalizedBackend);
      if (backendResult.items.isNotEmpty || apiKey.trim().isEmpty) {
        return backendResult;
      }
    }

    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      final youtube = YoutubeExplode();
      try {
        final videos = await youtube.search
            .search(query)
            .timeout(const Duration(seconds: 8));
        return YouTubeSearchResult(
          items: videos
              .map((video) => YouTubeVideoItem(
                    videoId: video.id.value,
                    title: video.title,
                    channelTitle: video.author,
                    thumbnailUrl: video.thumbnails.highResUrl,
                  ))
              .toList(),
        );
      } catch (_) {
        return const YouTubeSearchResult(
          error:
              'YouTube search is unavailable. Try again or paste a video link.',
        );
      } finally {
        youtube.close();
      }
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
          channelTitle: _decodeEntities(
              (snippet['channelTitle'] ?? 'YouTube').toString()),
          thumbnailUrl: thumbUrl,
        ));
      }
      return YouTubeSearchResult(items: items);
    } catch (_) {
      return const YouTubeSearchResult(
        error:
            'Could not reach YouTube Data API. Check your connection or API key.',
      );
    }
  }

  Future<YouTubeSearchResult> _searchViaBackend(
      String query, String baseUrl) async {
    try {
      final uri =
          Uri.parse('$baseUrl/search/${Uri.encodeComponent(query.trim())}');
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
                title:
                    _decodeEntities((item['title'] ?? 'Untitled').toString()),
                channelTitle: _decodeEntities(
                    (item['channel_title'] ?? 'YouTube').toString()),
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
