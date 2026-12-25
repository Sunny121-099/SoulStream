import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models/song.dart';
import 'ai_catalog_policy.dart';
import 'youtube_music_auth.dart';
import 'youtube_public_client.dart';

// Only request a larger genuine rendition when the provider's existing URL
// advertises square sizing. Do not shrink better covers or reshape video art.
String _preferMusicArtworkRendition(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
      !const {'yt3.googleusercontent.com', 'lh3.googleusercontent.com'}.contains(uri.host)) {
    return url;
  }
  final dimensions = RegExp(r'=w(\d+)-h(\d+)(?=-|$)').firstMatch(uri.path);
  final square = RegExp(r'=s(\d+)(?=-|$)').firstMatch(uri.path);
  final w = int.tryParse(dimensions?.group(1) ?? '');
  final h = int.tryParse(dimensions?.group(2) ?? '');
  final side = int.tryParse(square?.group(1) ?? '');
  if (w != null && w > 0 && w == h && w < 640) {
    return url.replaceFirst(dimensions!.group(0)!, '=w640-h640');
  }
  if (side != null && side > 0 && side < 640) {
    return url.replaceFirst(square!.group(0)!, '=s640');
  }
  return url;
}

class YouTubeVideoItem {
  final String videoId;
  final String title;
  final String channelTitle;
  final String thumbnailUrl;
  final Duration duration;
  final String album;
  final String albumId;
  final String artistId;
  final bool catalogAiDisclosed;

  const YouTubeVideoItem({
    required this.videoId,
    required this.title,
    required this.channelTitle,
    required this.thumbnailUrl,
    this.duration = Duration.zero,
    this.album = '',
    this.albumId = '',
    this.artistId = '',
    this.catalogAiDisclosed = false,
  });

  bool get isBlockedByCatalogPolicy => AiCatalogPolicy.blocksPublishedTrack(
        id: videoId, title: title, artist: channelTitle, album: album,
        disclosed: catalogAiDisclosed,
      );

  String get defaultThumbnail {
    var url = thumbnailUrl.isNotEmpty
        ? thumbnailUrl
        : 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
    url = _preferMusicArtworkRendition(url);
    if (kIsWeb && kDebugMode && url.startsWith('https://')) {
      return Uri.http(YouTubeApiService._previewHost, '/art', {'url': url})
          .toString();
    }
    return url;
  }

  Song toSong({bool explicitSearchSelection = false}) => Song(
        id: 'yt_$videoId',
        title: title,
        artist: channelTitle,
        album: album,
        artistId: artistId,
        albumId: albumId,
        imageUrl: defaultThumbnail,
        audioUrl: 'https://music.youtube.com/watch?v=$videoId',
        duration: duration,
        sourceName: 'YouTube Music',
        youtubeVideoId: videoId,
        catalogAiDisclosed: isBlockedByCatalogPolicy,
        explicitSearchSelection: explicitSearchSelection,
      );

  factory YouTubeVideoItem.fromSong(Song song) => YouTubeVideoItem(
        videoId: song.youtubeVideoId,
        title: song.title,
        channelTitle: song.artist,
        thumbnailUrl: song.imageUrl,
        duration: song.duration,
        album: song.album,
        artistId: song.artistId,
        albumId: song.albumId,
        catalogAiDisclosed: song.catalogAiDisclosed,
      );
}

typedef YouTubePlaylist = ({
  String id,
  String title,
  String subtitle,
  String artwork
});

class YouTubeSearchResult {
  final List<YouTubeVideoItem> _items;
  final List<YouTubeVideoItem>? _explicitSearchItems;
  /// Only intentional Song Search reads these unfiltered candidates, including
  /// music top-card rows. Automatic search keeps the original parser.
  List<YouTubeVideoItem> get explicitItems =>
      List.unmodifiable(_explicitSearchItems ?? _items);
  List<YouTubeVideoItem> get items =>
      _items.where((item) => !item.isBlockedByCatalogPolicy).toList(growable: false);
  final String? error;

  const YouTubeSearchResult({
    List<YouTubeVideoItem> items = const [],
    List<YouTubeVideoItem>? explicitSearchItems,
    this.error,
  }) : _items = items, _explicitSearchItems = explicitSearchItems;
}

class YouTubeHomeShelf {
  final String title;
  final List<YouTubeVideoItem> items;

  const YouTubeHomeShelf({
    required this.title,
    required this.items,
  });
}

class YouTubeSuggestionsResult {
  final List<String> queries;
  final List<YouTubeVideoItem> _tracks;
  List<YouTubeVideoItem> get tracks =>
      _tracks.where((item) => !item.isBlockedByCatalogPolicy).toList(growable: false);

  const YouTubeSuggestionsResult({
    this.queries = const [],
    List<YouTubeVideoItem> tracks = const [],
  }) : _tracks = tracks;
}

enum CatalogKind { artist, album }

class CatalogEntry {
  const CatalogEntry({required this.kind, required this.name, this.id = '',
      this.subtitle = '', this.artwork = '', this.artist = ''});
  final CatalogKind kind;
  final String name;
  final String id;
  final String subtitle;
  final String artwork;
  final String artist;
}

typedef CatalogPage = ({CatalogEntry entry, List<Song> tracks, List<CatalogEntry> albums});

/// Local-only counters: no account name, title, ID, cursor or raw response.
class LikedSongsImportStats {
  int pages = 0;
  int fetchedRows = 0;
  int parsedRows = 0;
  int duplicates = 0;
  int unavailable = 0;
  int excluded = 0;
  String stopReason = 'not started';

  int get uniqueTracks => parsedRows - duplicates;
  String get summary => '$pages pages • $fetchedRows rows • $uniqueTracks unique • '
      '$duplicates duplicates • $unavailable unavailable • $excluded excluded • $stopReason';
}

class YouTubeApiService {
  static const String _apiKeyPref = 'youtube_data_api_key';
  static const String _backendUrlPref = 'youtube_backend_url';
  static const _webPreview = kIsWeb && kDebugMode;
  static const _previewHost = '127.0.0.1:8765';

  Future<List<YouTubeHomeShelf>> fetchHomeShelves() async {
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    try {
      final contents = await _browseCatalog('FEmusic_home',
          usePreview: !auth.isSignedIn);
      return parseHomeShelves(contents);
    } catch (_) {}
    return const [];
  }

  Future<List<YouTubeVideoItem>> fetchListeningHistory() async {
    if (!YouTubeMusicAuth().isSignedIn) return const [];
    try {
      final contents = await _browseCatalog('FEmusic_history', usePreview: false);
      return parseCatalogTracks(contents, fromPlaylist: true).take(20).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<YouTubeSearchResult> trendingTracks() async {
    try {
      final contents = await _browseCatalog('FEmusic_charts');
      final tracks = parseCatalogTracks(contents, fromPlaylist: true);
      if (tracks.isNotEmpty) return YouTubeSearchResult(items: tracks);
      final playlists = _readPlaylists(contents);
      if (playlists.isNotEmpty) {
        final regional = playlists.where((playlist) =>
            playlist.title.toLowerCase().contains('india')).firstOrNull;
        final chart = regional ?? playlists.first;
        final result = await playlistTracks(chart.id);
        if (result.items.isNotEmpty) return result;
      }
    } catch (_) {}
    return const YouTubeSearchResult();
  }

  static ({String artist, String album, String artistId, String albumId}) _browseCredits(Object? runs) {
    final artists = <String>{};
    var album = '';
    var albumId = '';
    var artistId = '';
    if (runs is List) {
      for (final run in runs.whereType<Map>()) {
        final text = run['text'];
        final endpoint = run['navigationEndpoint'];
        if (text is! String || text.trim().isEmpty || endpoint is! Map) {
          continue;
        }
        final browse = endpoint['browseEndpoint'];
        if (browse is! Map) continue;
        final id = browse['browseId'];
        final context = browse['browseEndpointContextSupportedConfigs'];
        final config = context is Map
            ? context['browseEndpointContextMusicConfig']
            : null;
        final type = config is Map ? config['pageType'] : null;
        if (type == 'MUSIC_PAGE_TYPE_ALBUM' ||
            (id is String && id.startsWith('MPRE'))) {
          album = text.trim();
          if (id is String) albumId = id;
        } else if (type == 'MUSIC_PAGE_TYPE_ARTIST' ||
            type == 'MUSIC_PAGE_TYPE_USER_CHANNEL' ||
            (id is String && id.startsWith('UC'))) {
          if (artists.isEmpty && id is String) artistId = id;
          artists.add(text.trim());
        }
      }
    }
    return (artist: artists.join(', '), album: album, artistId: artistId, albumId: albumId);
  }

  static List<YouTubeHomeShelf> parseHomeShelves(Object? data) {
    final shelves = <YouTubeHomeShelf>[];
    final validId = RegExp(r'^[a-zA-Z0-9_-]{11}$');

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

    String readRuns(Object? node) {
      final runs = node is Map ? node['runs'] : null;
      if (runs is! List) return '';
      return runs
          .whereType<Map>()
          .map((r) => (r['text'] ?? '').toString())
          .join()
          .trim();
    }

    List<YouTubeVideoItem> extractShelfItems(Object? contents) {
      final items = <String, YouTubeVideoItem>{};
      for (final item in parseCatalogTracks(contents, fromPlaylist: true)) {
        items.putIfAbsent(item.videoId, () => item);
      }

      void visitTwoRow(Object? node) {
        if (node is List) {
          for (final child in node) {
            visitTwoRow(child);
          }
          return;
        }
        if (node is! Map) return;
        final twoRow = node['musicTwoRowItemRenderer'];
        if (twoRow is Map) {
          final id = read(twoRow, ['navigationEndpoint', 'watchEndpoint', 'videoId']);
          if (id is String && validId.hasMatch(id) &&
              !AiCatalogPolicy.recordDisclosure(id, twoRow)) {
            final title = readRuns(twoRow['title']);
            if (title.isNotEmpty) {
              final subtitle = readRuns(twoRow['subtitle']);
              final credits = _browseCredits(read(twoRow, ['subtitle', 'runs']));
              final thumbs = read(twoRow, [
                'thumbnailRenderer',
                'musicThumbnailRenderer',
                'thumbnail',
                'thumbnails',
              ]);
              final image = thumbs is List && thumbs.isNotEmpty
                  ? read(thumbs.last, ['url'])
                  : null;
              items.putIfAbsent(
                id,
                () => YouTubeVideoItem(
                  videoId: id,
                  title: title,
                  channelTitle: credits.artist.isNotEmpty
                      ? credits.artist
                      : subtitle.isNotEmpty ? subtitle : 'YouTube Music',
                  thumbnailUrl: image is String ? image : '',
                  album: credits.album,
                  artistId: credits.artistId,
                  albumId: credits.albumId,
                ),
              );
            }
          }
          return;
        }
        for (final child in node.values) {
          visitTwoRow(child);
        }
      }

      visitTwoRow(contents);
      return items.values.where((item) => !item.isBlockedByCatalogPolicy)
          .toList(growable: false);
    }

    void visitShelves(Object? node) {
      if (node is List) {
        for (final child in node) {
          visitShelves(child);
        }
        return;
      }
      if (node is! Map) return;

      final carousel = node['musicCarouselShelfRenderer'];
      if (carousel is Map) {
        final title = readRuns(read(carousel, [
          'header',
          'musicCarouselShelfBasicHeaderRenderer',
          'title',
        ]));
        final items = extractShelfItems(carousel['contents']);
        if (items.isNotEmpty) {
          shelves.add(YouTubeHomeShelf(
            title: title.isNotEmpty ? title : 'YouTube Music picks',
            items: items,
          ));
        }
        return;
      }

      final shelf = node['musicShelfRenderer'];
      if (shelf is Map) {
        final title = readRuns(shelf['title']);
        final items = extractShelfItems(shelf['contents']);
        if (items.isNotEmpty) {
          shelves.add(YouTubeHomeShelf(
            title: title.isNotEmpty ? title : 'YouTube Music picks',
            items: items,
          ));
        }
        return;
      }

      for (final child in node.values) {
        visitShelves(child);
      }
    }

    visitShelves(data);
    return shelves;
  }

  /// Read the entire authenticated Liked Songs playlist. The account/consent
  /// guard is checked before every page and after every awaited response.
  /// An incomplete response is never presented as the full collection.
  Future<List<YouTubeVideoItem>> fetchSignedInLikedSongs({LikedSongsImportStats? stats, bool accountView = false}) async {
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    final revision = auth.sessionRevision;
    bool current() => auth.sessionRevision == revision &&
        auth.isSignedIn && auth.likedSongsImportEnabled;
    Future<Object?> read(Future<http.Response> request) async {
      final response = await request;
      if (!current()) throw StateError('Liked Songs session changed');
      if (response.statusCode != 200) {
        throw StateError('Liked Songs unavailable');
      }
      return jsonDecode(response.body);
    }
    if (!current()) throw StateError('Liked Songs permission required');
    // VLLM is YouTube Music's account Liked Songs playlist, not a public search.
    final first = await read(browseYouTubeMusic('VLLM', sessionHeaders: auth.authHeaders()));
    final initial = _likedPlaylistPage(first);
    final Object? selected;
    if (initial.found) {
      selected = first;
    } else {
      selected = await read(browseYouTubeMusic('FEmusic_liked_videos', sessionHeaders: auth.authHeaders()));
    }
    return collectLikedSongsPages(
      selected,
      (token) async {
        if (!current()) throw StateError('Liked Songs session changed');
        return read(postYouTubeMusic('browse', {'continuation': token}, sessionHeaders: auth.authHeaders()));
      },
      isCurrent: current,
      stats: stats,
      accountView: accountView,
    );
  }

  /// Page traversal is injectable for deterministic tests without account data.
  @visibleForTesting
  static Future<List<YouTubeVideoItem>> collectLikedSongsPages(
    Object? initial,
    Future<Object?> Function(String token) continuation, {
    bool Function()? isCurrent,
    LikedSongsImportStats? stats,
    bool accountView = true,
  }) async {
    final tracks = <String, YouTubeVideoItem>{};
    final seenTokens = <String>{};
    var next = initial;
    try {
      for (var page = 0; page < 100; page++) {
        if (isCurrent?.call() == false) {
          if (stats != null) stats.stopReason = 'session changed';
          throw StateError('Liked Songs session changed');
        }
        final parsed = _likedPlaylistPage(next);
        if (!parsed.found) {
          if (stats != null) stats.stopReason = 'invalid page';
          throw const FormatException('Invalid Liked Songs page');
        }
        if (stats != null) stats.pages++;
        for (final raw in parsed.rows) {
          if (raw is Map && raw.containsKey('continuationItemRenderer')) continue;
          if (stats != null) stats.fetchedRows++;
          final row = raw is Map ? raw['musicResponsiveListItemRenderer'] : null;
          if (row is! Map) {
            if (stats != null) stats.excluded++;
            continue;
          }
          if (row['musicItemRendererDisplayPolicy'] ==
              'MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT') {
            if (stats != null) stats.unavailable++;
            continue;
          }
          final item = parseCatalogTracks({'musicResponsiveListItemRenderer': row},
              fromPlaylist: true, fromAccountLikes: accountView).firstOrNull;
          if (item == null) {
            if (stats != null) stats.excluded++;
            continue;
          }
          if (stats != null) stats.parsedRows++;
          if (tracks.containsKey(item.videoId)) {
            if (stats != null) stats.duplicates++;
          } else {
            tracks[item.videoId] = item;
          }
        }
        if (parsed.tokens.isEmpty && !parsed.unknownCursor) {
          if (stats != null) stats.stopReason = 'end of playlist';
          return List.unmodifiable(tracks.values);
        }
        if (parsed.unknownCursor || parsed.tokens.length != 1 ||
            !seenTokens.add(parsed.tokens.single)) {
          if (stats != null) stats.stopReason = 'invalid or repeated continuation';
          throw const FormatException('Incomplete Liked Songs playlist');
        }
        next = await continuation(parsed.tokens.single);
      }
      if (stats != null) stats.stopReason = 'page limit';
      throw const FormatException('Liked Songs pagination limit reached');
    } catch (_) {
      if (stats != null && stats.stopReason == 'not started') {
        stats.stopReason = 'request failed';
      }
      rethrow;
    }
  }

  static ({bool found, List<Object?> rows, Set<String> tokens, bool unknownCursor}) _likedPlaylistPage(Object? payload) {
    var found = false;
    final rows = <Object?>[];
    final tokens = <String>{};
    var unknownCursor = false;

    void token(Object? value) {
      if (value is String && value.isNotEmpty) tokens.add(value);
    }

    void collectContinuation(Object? value) {
      if (value is List) {
        for (final child in value) {
          collectContinuation(child);
        }
      } else if (value is Map) {
        for (final key in const ['nextContinuationData', 'reloadContinuationData']) {
          final next = value[key];
          if (next is Map) {
            final candidate = next['continuation'];
            if (candidate is! String || candidate.isEmpty) unknownCursor = true;
            token(candidate);
          }
        }
        final cursor = value['continuationItemRenderer'];
        if (cursor is Map) {
          var recognized = false;
          void readCommand(Object? node) {
            if (node is List) {
              for (final child in node) { readCommand(child); }
            } else if (node is Map) {
              final command = node['continuationCommand'];
              if (command is Map && command['token'] is String &&
                  (command['token'] as String).isNotEmpty) {
                recognized = true;
                token(command['token']);
              }
              for (final child in node.values) { readCommand(child); }
            }
          }
          readCommand(cursor);
          if (!recognized) unknownCursor = true;
        }
      }
    }

    void addRows(Object? value) {
      if (value is! List) return;
      found = true;
      rows.addAll(value);
      collectContinuation(value);
    }

    void visit(Object? value) {
      if (value is List) {
        for (final child in value) {
          visit(child);
        }
      } else if (value is Map) {
        for (final key in const [
          'musicPlaylistShelfRenderer', 'musicPlaylistShelfContinuation',
          'musicShelfRenderer', 'musicShelfContinuation',
        ]) {
          final shelf = value[key];
          if (shelf is Map) {
            addRows(shelf['contents']);
            collectContinuation(shelf['continuations']);
            return;
          }
        }
        final append = value['appendContinuationItemsAction'] ?? value['reloadContinuationItemsCommand'];
        if (append is Map) {
          addRows(append['continuationItems']);
          return;
        }
        for (final child in value.values) {
          visit(child);
        }
      }
    }

    visit(payload);
    return (found: found, rows: rows, tokens: tokens, unknownCursor: unknownCursor);
  }

  Future<List<YouTubePlaylist>> fetchSignedInPlaylists() async {
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    if (!auth.isSignedIn) return const [];
    try {
      final response = await browseYouTubeMusic('FEmusic_liked_playlists');
      if (response.statusCode == 200) {
        final playlists = _readPlaylists(jsonDecode(response.body)['contents']);
        return playlists
            .where((pl) => pl.id != 'VLLM' && pl.id != 'LM')
            .toList(growable: false);
      }
    } catch (_) {}
    return const [];
  }

  Future<bool> setVideoLikeStatus(String videoId, {required bool liked,
      int? expectedSessionRevision}) async {
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    if (!auth.isSignedIn || videoId.isEmpty ||
        (expectedSessionRevision != null && auth.sessionRevision != expectedSessionRevision)) {
      return false;
    }
    try {
      final response = await postYouTubeMusic(
        liked ? 'like/like' : 'like/removelike',
        {'target': {'videoId': videoId}},
        sessionHeaders: auth.authHeaders(),
      );
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<String?> createYouTubePlaylist(String title) async {
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    if (!auth.isSignedIn || title.trim().isEmpty) return null;
    try {
      final response = await postYouTubeMusic('playlist/create', {
        'title': title.trim(),
        'privacyStatus': 'PRIVATE',
      });
      if (response.statusCode == 200) {
        final id = jsonDecode(response.body)['playlistId'];
        if (id is String && id.isNotEmpty) return id;
      }
    } catch (_) {}
    return null;
  }

  Future<bool> editYouTubePlaylist({
    required String playlistId,
    required String videoId,
    required bool add,
  }) async {
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    if (!auth.isSignedIn || playlistId.isEmpty || videoId.isEmpty) {
      return false;
    }
    final cleanId =
        playlistId.startsWith('VL') ? playlistId.substring(2) : playlistId;
    try {
      final response = await postYouTubeMusic('browse/edit_playlist', {
        'playlistId': cleanId,
        'actions': [
          if (add)
            {'action': 'ACTION_ADD_VIDEO', 'addedVideoId': videoId}
          else
            {'action': 'ACTION_REMOVE_VIDEO', 'removedVideoId': videoId},
        ],
      });
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<YouTubeSuggestionsResult> searchSuggestions(String query) async {
    query = query.trim();
    if (query.isEmpty) return const YouTubeSuggestionsResult();
    try {
      final response = await getYouTubeMusicSearchSuggestions(query);
      if (response.statusCode == 200) {
        return parseSearchSuggestions(jsonDecode(response.body));
      }
    } catch (_) {}
    return const YouTubeSuggestionsResult();
  }

  static YouTubeSuggestionsResult parseSearchSuggestions(Object? data) {
    final queries = <String>[];
    final seenQueries = <String>{};
    for (final row in _renderers(data, 'searchSuggestionRenderer')) {
      final runs = row['suggestion']?['runs'];
      if (runs is! List) continue;
      final text = runs
          .whereType<Map>()
          .map((r) => (r['text'] ?? '').toString())
          .join()
          .trim();
      if (text.isNotEmpty && !AiCatalogPolicy.blocksCredit(text) &&
          seenQueries.add(text.toLowerCase())) {
        queries.add(text);
      }
    }
    final tracks = parseCatalogTracks(data, fromPlaylist: true);
    return YouTubeSuggestionsResult(queries: queries, tracks: tracks);
  }

  Future<List<YouTubeVideoItem>> fetchUpNextMix(
    String videoId, {
    String fallbackQuery = '',
  }) async {
    if (videoId.isEmpty) return const [];
    try {
      final response = _webPreview
          ? await http.get(Uri.http(_previewHost, '/next', {'id': videoId}))
              .timeout(const Duration(seconds: 10))
          : await getYouTubeMusicNextMix(videoId);
      if (response.statusCode == 200) {
        final mix = parseUpNextMix(jsonDecode(response.body), excludeId: videoId);
        if (mix.isNotEmpty) return mix;
      }
    } catch (_) {}

    if (fallbackQuery.trim().isNotEmpty) {
      final fallback = await searchCatalog(fallbackQuery);
      return fallback.items
          .where((item) => item.videoId != videoId)
          .take(12)
          .toList(growable: false);
    }
    return const [];
  }

  static List<YouTubeVideoItem> parseUpNextMix(
    Object? data, {
    String excludeId = '',
  }) {
    final tracks = <String, YouTubeVideoItem>{};
    final validId = RegExp(r'^[a-zA-Z0-9_-]{11}$');
    for (final row in _renderers(data, 'playlistPanelVideoRenderer')) {
      final id = row['videoId'];
      if (id is! String || !validId.hasMatch(id) || id == excludeId ||
          AiCatalogPolicy.recordDisclosure(id, row)) {
        continue;
      }
      final title = _firstRun(row['title']).trim();
      if (title.isEmpty) continue;
      final artist = _firstRun(row['longBylineText']).trim().isNotEmpty
          ? _firstRun(row['longBylineText']).trim()
          : _firstRun(row['shortBylineText']).trim();
      final longCredits = _browseCredits(row['longBylineText']?['runs']);
      final shortCredits = _browseCredits(row['shortBylineText']?['runs']);
      final thumbs = row['thumbnail']?['thumbnails'];
      final url = thumbs is List && thumbs.isNotEmpty ? thumbs.last['url'] : null;
      tracks.putIfAbsent(
        id,
        () => YouTubeVideoItem(
          videoId: id,
          title: title,
          channelTitle: artist.isNotEmpty ? artist : 'YouTube Music',
          thumbnailUrl: url is String ? url : '',
          duration: _parseTrackDuration(_firstRun(row['lengthText'])),
          artistId: longCredits.artistId.isNotEmpty ? longCredits.artistId : shortCredits.artistId,
          album: longCredits.album.isNotEmpty ? longCredits.album : shortCredits.album,
          albumId: longCredits.albumId.isNotEmpty ? longCredits.albumId : shortCredits.albumId,
        ),
      );
    }
    for (final item in parseCatalogTracks(data, fromPlaylist: true)) {
      if (item.videoId == excludeId) continue;
      final existing = tracks[item.videoId];
      if (existing == null ||
          (existing.artistId.isEmpty && existing.albumId.isEmpty &&
              existing.album.isEmpty &&
              (item.artistId.isNotEmpty || item.albumId.isNotEmpty ||
                  item.album.isNotEmpty))) {
        tracks[item.videoId] = item;
      }
    }
    return tracks.values.where((item) => !item.isBlockedByCatalogPolicy)
        .take(20).toList(growable: false);
  }

  static List<CatalogEntry> parseEntries(Object? data, CatalogKind kind) {
    final entries = <String, CatalogEntry>{};
    for (final row in _renderers(data, 'musicResponsiveListItemRenderer')
        .followedBy(_renderers(data, 'musicTwoRowItemRenderer'))) {
      final id = row['navigationEndpoint']?['browseEndpoint']?['browseId'];
      if (id is! String || !id.startsWith(kind == CatalogKind.artist ? 'UC' : 'MPRE')) continue;
      final columns = row['flexColumns'];
      dynamic column(int i) {
        if (columns is! List || columns.length <= i) return null;
        return columns[i]['musicResponsiveListItemFlexColumnRenderer']?['text'];
      }
      final title = _firstRun(column(0) ?? row['title']).trim();
      if (title.isEmpty) continue;
      final sub = column(1) ?? row['subtitle'];
      final runs = sub?['runs'];
      final subtitle = runs is List
          ? runs.whereType<Map>().map((r) => r['text'] ?? '').join().trim() : '';
      final images = (row['thumbnail'] ?? row['thumbnailRenderer'])
          ?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'];
      final art = images is List && images.isNotEmpty ? images.last['url'] : null;
      final artist = _browseCredits(runs).artist;
      if (AiCatalogPolicy.blocksCredit(artist) ||
          AiCatalogPolicy.blocksCredit(title) ||
          AiCatalogPolicy.recordDisclosure('', row)) {
        continue;
      }
      entries[id] = CatalogEntry(kind: kind, id: id, name: title, subtitle: subtitle,
        artwork: art is String ? art : '', artist: artist);
    }
    return entries.values.toList();
  }

  Future<List<CatalogEntry>> searchEntries(String query, CatalogKind kind) async {
    if (query.trim().isEmpty) return [];
    final response = await postYouTubeMusic('search', {
      'query': query.trim(),
      'params': kind == CatalogKind.artist ? 'EgWKAQIgAWoMEA4QChADEAQQCRAF'
          : 'EgWKAQIYAWoMEA4QChADEAQQCRAF',
    });
    if (response.statusCode != 200) throw StateError('Catalogue unavailable');
    return parseEntries(jsonDecode(utf8.decode(response.bodyBytes))['contents'], kind);
  }

  Future<CatalogPage> loadPage(CatalogEntry entry) async {
    final contents = await _browseCatalog(entry.id);
    final artist = entry.kind == CatalogKind.artist;
    final albums = artist ? parseEntries(contents, CatalogKind.album) : <CatalogEntry>[];
    // Only the album shelf belongs to this record. Exclude suggested releases.
    final shelf = _renderers(contents, 'musicShelfRenderer').firstOrNull ??
        _renderers(contents, 'musicPlaylistShelfRenderer').firstOrNull;
    final rows = parseCatalogTracks(shelf ?? contents, fromPlaylist: true);
    final tracks = <Song>[];
    for (final item in rows) {
      final title = item.channelTitle;
      tracks.add(YouTubeVideoItem(
        videoId: item.videoId,
        title: item.title,
        channelTitle: title != 'YouTube Music' && title.isNotEmpty ? title
            : artist ? entry.name : entry.artist,
        thumbnailUrl: item.thumbnailUrl.isEmpty ? entry.artwork : item.thumbnailUrl,
        duration: item.duration,
        album: artist ? item.album : entry.name,
        albumId: artist ? item.albumId : entry.id,
        artistId: artist && item.artistId.isEmpty ? entry.id : item.artistId,
      ).toSong());
    }
    return (entry: entry, tracks: tracks.where(AiCatalogPolicy.allowsSong).toList(), albums: albums);
  }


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
          final rows = parseCatalogTracks(data['contents'],
              includeBlockedForExplicitSearch: true);
          final explicit = <String, YouTubeVideoItem>{
            // Cards are a real song result, but may be outside the list rows.
            for (final card in parseExplicitTopSongCards(data['contents']))
              card.videoId: card,
            // Prefer normal row metadata for a duplicate ID.
            for (final row in rows) row.videoId: row,
          };
          return YouTubeSearchResult(items: rows,
              explicitSearchItems: explicit.values.toList(growable: false));
        }
      }
    } catch (_) {
      // Preserve the catalog restriction when the service is unavailable.
    }
    return YouTubeSearchResult(
      error: _webPreview
          ? 'Could not load music catalog through the local preview server.'
          : 'Music search is unavailable right now. Please try again.',
    );
  }

  Future<Object?> _browseCatalog(String id,
      {String? params, bool usePreview = true}) async {
    final response = _webPreview && usePreview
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

  Future<void> refreshExploreCategories() async {
    final pending = _loadMoodCategories();
    _moodCategories = pending;
    try {
      await pending;
    } catch (_) {
      if (identical(_moodCategories, pending)) _moodCategories = null;
    }
  }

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

  static Duration _parseTrackDuration(String text) {
    final clock = text.trim();
    if (!RegExp(r'^\d{1,3}(?::[0-5]\d){1,2}$').hasMatch(clock)) {
      return Duration.zero;
    }
    final seconds = clock
        .split(':')
        .fold(0, (total, part) => total * 60 + int.parse(part));
    return Duration(seconds: seconds);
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
      if (title.isEmpty || AiCatalogPolicy.blocksCredit(title) ||
          AiCatalogPolicy.recordDisclosure('', row)) continue;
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

  /// Song searches can return the best music result in a musicCardShelfRenderer
  /// instead of a responsive-list row. Keep this view explicit-only; require an
  /// actual ATV watch endpoint and artist credit, never fabricate IDs
  /// or broaden the music-only catalog to arbitrary video cards.
  static List<YouTubeVideoItem> parseExplicitTopSongCards(Object? contents) {
    final items = <String, YouTubeVideoItem>{};
    final validId = RegExp(r'^[a-zA-Z0-9_-]{11}$');
    for (final row in _renderers(contents, 'musicCardShelfRenderer')) {
      if (row['musicItemRendererDisplayPolicy'] ==
          'MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT') continue;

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

      final endpoints = <Object?>[
        read(row, ['onTap', 'watchEndpoint']),
        read(row, ['navigationEndpoint', 'watchEndpoint']),
        read(row, ['title', 'runs', 0, 'navigationEndpoint', 'watchEndpoint']),
        for (final button in _renderers(row['buttons'], 'buttonRenderer'))
          read(button, ['command', 'watchEndpoint']),
        for (final button in _renderers(row['buttons'], 'musicPlayButtonRenderer'))
          read(button, ['playNavigationEndpoint', 'watchEndpoint']),
      ];
      final watch = endpoints.whereType<Map>().where((endpoint) {
        final id = endpoint['videoId'];
        return id is String && validId.hasMatch(id) &&
            read(endpoint, ['watchEndpointMusicSupportedConfigs',
                'watchEndpointMusicConfig', 'musicVideoType']) ==
                'MUSIC_VIDEO_TYPE_ATV';
      }).firstOrNull;
      if (watch == null) continue;
      final id = watch['videoId'] as String;
      final title = _firstRun(row['title']).trim();
      final runs = read(row, ['subtitle', 'runs']);
      final credits = _browseCredits(runs);
      if (title.isEmpty || credits.artist.isEmpty) continue;
      final thumbs = read(row, ['thumbnail', 'musicThumbnailRenderer',
          'thumbnail', 'thumbnails']);
      final image = thumbs is List && thumbs.isNotEmpty
          ? read(thumbs.last, ['url']) : null;
      var duration = Duration.zero;
      if (runs is List) {
        for (final run in runs.whereType<Map>()) {
          final value = run['text'];
          if (value is! String) continue;
          final parsed = _parseTrackDuration(value);
          if (parsed > Duration.zero) duration = parsed;
        }
      }
      items.putIfAbsent(id, () => YouTubeVideoItem(
        videoId: id, title: title, channelTitle: credits.artist,
        thumbnailUrl: image is String ? image : '', duration: duration,
        album: credits.album, albumId: credits.albumId,
        artistId: credits.artistId,
        catalogAiDisclosed: AiCatalogPolicy.recordDisclosure(id, row),
      ));
    }
    return items.values.toList(growable: false);
  }

  static List<YouTubeVideoItem> parseCatalogTracks(Object? contents,
      {bool fromPlaylist = false, bool includeBlockedForExplicitSearch = false,
      bool fromAccountLikes = false}) {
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
        ]) ?? (fromAccountLikes ? (read(row, ['navigationEndpoint', 'watchEndpoint']) ??
            read(row, ['flexColumns', 0, 'musicResponsiveListItemFlexColumnRenderer',
                'text', 'runs', 0, 'navigationEndpoint', 'watchEndpoint'])) : null);
        final id = read(row, ['playlistItemData', 'videoId']) ??
            read(watch, ['videoId']);
        final type = read(watch, [
          'watchEndpointMusicSupportedConfigs',
          'watchEndpointMusicConfig',
          'musicVideoType',
        ]);
        if (id is! String ||
            !RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(id) ||
            (!fromAccountLikes && type != 'MUSIC_VIDEO_TYPE_ATV' &&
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
        final disclosed = AiCatalogPolicy.recordDisclosure(id, row);
        if (disclosed && !includeBlockedForExplicitSearch) return;
        final title = column(0);
        final artist = column(1);
        final flex = row['flexColumns'];
        final credits = _browseCredits([
          if (flex is List)
            for (final col in flex.skip(1))
              if (read(col, ['musicResponsiveListItemFlexColumnRenderer',
                  'text', 'runs']) case List runs) ...runs,
        ]);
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
        final length = read(row, [
          'fixedColumns', 0, 'musicResponsiveListItemFixedColumnRenderer', 'text',
        ]);
        final duration = _parseTrackDuration(_firstRun(length));
        tracks.putIfAbsent(
            id,
            () => YouTubeVideoItem(
                  videoId: id,
                  title: title,
                  channelTitle: credits.artist.isNotEmpty
                      ? credits.artist
                      : artist is String && artist.isNotEmpty
                      ? artist
                      : 'YouTube Music',
                  thumbnailUrl: image is String ? image : '',
                  duration: duration,
                  album: credits.album,
                  artistId: credits.artistId,
                  albumId: credits.albumId,
                  catalogAiDisclosed: disclosed,
                ));
      }
    }

    visit(contents);
    return tracks.values
        .where((item) => includeBlockedForExplicitSearch || !item.isBlockedByCatalogPolicy)
        .toList(growable: false);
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
  Future<void> warmPreviewStream(String videoId, {bool lowQuality = false}) async {
    if (videoId.isEmpty || (kIsWeb && !_webPreview)) return;
    try {
      if (!_webPreview) {
        await for (final _ in songAudioFormats(videoId, lowQuality: lowQuality)) {
          return;
        }
        return;
      }
      final uri = Uri.http(_previewHost, '/audio', {
        'id': videoId,
        if (lowQuality) 'quality': 'low',
      });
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
      {bool musicCatalog = false,
      bool lowQuality = false,
      bool catalogFallbackOnly = false}) async {
    if (_webPreview) {
      return (
        uri: Uri.http(_previewHost, '/audio', {
          'id': videoId,
          if (lowQuality) 'quality': 'low',
        }),
        bitrate: null,
        codec: null
      );
    }
    if (!kIsWeb && !catalogFallbackOnly) {
      final catalogFuture =
          resolveCatalogAudio(videoId, lowQuality: lowQuality)
              .timeout(const Duration(seconds: 12))
              .then<ResolvedAudio?>((v) => v, onError: (_) => null);
      if (musicCatalog) {
        final directFuture =
            resolveYouTubeFormat(videoId, lowQuality: lowQuality)
                .then<ResolvedAudio?>((v) => v, onError: (_) => null);
        return (await catalogFuture) ?? (await directFuture);
      }
      final directFuture =
          resolveYouTubeFormat(videoId, lowQuality: lowQuality)
              .then<ResolvedAudio?>((v) => v, onError: (_) => null);
      return (await directFuture) ?? (await catalogFuture);
    }
    try {
      return await resolveYouTubeFormat(videoId, lowQuality: lowQuality);
    } catch (_) {}
    return null;
  }

  void invalidateAudio(String videoId, {required bool lowQuality}) =>
      forgetYouTubeFormat(videoId, lowQuality: lowQuality);

  Stream<ResolvedAudio> songAudioFormats(String id,
      {required bool lowQuality}) async* {
    if (kIsWeb) {
      final audio = await getAudioFormat(id, musicCatalog: true, lowQuality: lowQuality);
      if (audio != null) yield audio;
      return;
    }
    Future<ResolvedAudio?> attempt(Future<ResolvedAudio> Function() resolve) async {
      try {
        return await resolve().timeout(const Duration(seconds: 10));
      } catch (_) {
        return null;
      }
    }

    // Run both resolvers concurrently, but prefer the HLS catalog stream first
    // because ExoPlayer gets HTTP 403 on open-ended GETs to c=ANDROID direct URLs.
    final catalog = attempt(() => resolveCatalogAudio(id, lowQuality: lowQuality));
    final direct = attempt(() => resolveYouTubeFormat(id, lowQuality: lowQuality));
    final primary = await catalog;
    if (primary != null) yield primary;
    final fallback = await direct;
    if (fallback != null && fallback.uri != primary?.uri) yield fallback;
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

  /// The room's oEmbed image is a recording video frame. Prefer exact
  /// square catalog artwork if available, without substituting a similarly
  /// named recording, another mix member or artist avatar.
  Future<String?> fetchExactMusicArtwork(String videoId, {String fallbackQuery = ''}) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) return null;
    try {
      final response = await getYouTubeMusicNextMix(videoId)
          .timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        final exact = parseExactMusicArtwork(jsonDecode(response.body), videoId);
        if (exact != null) return exact;
      }
    } catch (_) {}
    // Some radio panels omit the seed (or only retain a wide video still).
    // The search text is just a lookup hint: accept only the exact video ID
    // from the existing Music catalog response, never a title/artist match.
    if (fallbackQuery.trim().isEmpty) return null;
    try {
      final query = fallbackQuery.trim();
      final response = await (_webPreview
          ? http.get(Uri.http(_previewHost, '/catalog', {'q': query}))
          : searchYouTubeMusic(query)).timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        return parseExactMusicArtwork(jsonDecode(response.body), videoId);
      }
    } catch (_) {}
    return null;
  }

  static final _artDimensions = RegExp(r'=w(\d+)-h(\d+)(?=-|$)');
  static final _artSquareSize = RegExp(r'=s(\d+)(?=-|$)');

  @visibleForTesting
  static String? parseExactMusicArtwork(Object? data, String videoId) {
    if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) return null;
    if (AiCatalogPolicy.blocksId(videoId)) return null;
    String? best;
    var bestSide = -1;
    Object? read(Object? node, List<String> path) {
      for (final key in path) {
        if (node is! Map) return null;
        node = node[key];
      }
      return node;
    }
    void inspect(Object? thumbnails) {
      if (thumbnails is! List) return;
      for (final thumb in thumbnails.whereType<Map>()) {
        final raw = thumb['url'];
        if (raw is! String) continue;
        final uri = Uri.tryParse(raw);
        if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
            !const {'yt3.googleusercontent.com', 'lh3.googleusercontent.com'}
                .contains(uri.host)) continue;
        final dimensions = _artDimensions.firstMatch(uri.path);
        final squareSize = _artSquareSize.firstMatch(uri.path);
        final width = (thumb['width'] is num ? (thumb['width'] as num).toInt() : null)
            ?? int.tryParse(dimensions?.group(1) ?? squareSize?.group(1) ?? '');
        final height = (thumb['height'] is num ? (thumb['height'] as num).toInt() : null)
            ?? int.tryParse(dimensions?.group(2) ?? squareSize?.group(1) ?? '');
        if (width != null && height != null &&
            (width <= 0 || height <= 0 ||
            (width - height).abs() > (width < height ? width : height) * .12)) continue;
        final side = width == null || height == null ? 0 : (width < height ? width : height);
        if (side <= bestSide) continue;
        // Request the provider's genuine 640px square variant only when its
        // URL already advertises resizable square artwork. No fabricated
        // maxres URL or local image upscaling.
        best = _preferMusicArtworkRendition(raw);
        bestSide = side;
      }
    }

    // Read all exact renderer candidates instead of the deduplicated and
    // capped (20-item) recommendation list. A better square candidate may
    // follow a low-resolution/wide row for the same exact recording.
    for (final row in _renderers(data, 'playlistPanelVideoRenderer')) {
      if (row['videoId'] != videoId) continue;
      if (AiCatalogPolicy.recordDisclosure(videoId, row)) return null;
      inspect(read(row, ['thumbnail', 'thumbnails']));
    }
    for (final row in _renderers(data, 'musicResponsiveListItemRenderer')) {
      final id = read(row, ['playlistItemData', 'videoId']);
      final watchId = read(row, ['overlay', 'musicItemThumbnailOverlayRenderer',
          'content', 'musicPlayButtonRenderer', 'playNavigationEndpoint',
          'watchEndpoint', 'videoId']);
      if ((id ?? watchId) != videoId ||
          (id != null && watchId != null && id != watchId)) continue;
      if (AiCatalogPolicy.recordDisclosure(videoId, row)) return null;
      inspect(read(row, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']));
    }
    return best;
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
          catalogAiDisclosed: AiCatalogPolicy.recordDisclosure(videoId, raw) ||
              AiCatalogPolicy.recordDisclosure(videoId, snippet),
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
                catalogAiDisclosed: AiCatalogPolicy.recordDisclosure(
                    (item['video_id'] ?? '').toString(), item),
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
