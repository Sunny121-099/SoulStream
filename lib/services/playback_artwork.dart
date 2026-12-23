import 'dart:async';

import 'package:flutter/material.dart';

import '../models/song.dart';
import 'download_service.dart';
import 'youtube_api_service.dart';

/// One image request for the active recording, shared by both player sizes.
/// The audio transport never waits for this work.
class PlaybackArtwork extends ChangeNotifier {
  PlaybackArtwork({
    Future<String?> Function(String id)? refresh,
    Future<String?> Function(String id)? catalogArtwork,
    ImageProvider Function(String url)? network,
  })  : _refresh = refresh ?? _refreshVideo,
        _catalogArtwork = catalogArtwork == null ? _lookupCatalogArtwork
            : ((song) => catalogArtwork(song.youtubeVideoId)),
        _network = network ?? _cover;

  final Future<String?> Function(String id) _refresh;
  final Future<String?> Function(Song song) _catalogArtwork;
  // Share pending and successful exact metadata requests across revisits.
  // Failed/empty metadata or a failed image decode must not poison the
  // bounded room-session cache. No artwork request delays audio transport.
  final _catalogRequests = <String, Future<String?>>{};
  final ImageProvider Function(String url) _network;
  static const _delays = [500, 1500, 4000, 10000, 20000];
  int _revision = 0;
  Timer? _retry;
  Timer? _catalogRetry;
  static const _catalogDelays = [1500, 4000];
  final _detaches = <VoidCallback>{};
  int _priority = -1;
  Song? _song;
  ImageProvider? _image;
  bool _exhausted = false;
  bool _preferMusicCatalog = false;
  String? _resolvedUrl;
  String? get resolvedUrl => _resolvedUrl;
  ImageProvider? forSong(Song song) => identical(song, _song) ? _image : null;

  static ImageProvider _cover(String url) => ResizeImage(NetworkImage(url),
      width: 1080, policy: ResizeImagePolicy.fit);

  static Future<String?> _refreshVideo(String videoId) async {
    final item = await YouTubeApiService().fetchOEmbedMetadata(videoId);
    if (item.videoId != videoId) return null;
    return item.defaultThumbnail;
  }

  static Future<String?> _lookupCatalogArtwork(Song song) =>
      YouTubeApiService().fetchExactMusicArtwork(song.youtubeVideoId,
          fallbackQuery: '${song.artist} ${song.title}'.trim());

  Future<String?> _catalogFor(Song song) {
    final id = song.youtubeVideoId;
    final existing = _catalogRequests[id];
    if (existing != null) return existing;
    if (_catalogRequests.length >= 32) _catalogRequests.remove(_catalogRequests.keys.first);
    final request = (() async {
      try {
        return await _catalogArtwork(song).timeout(const Duration(seconds: 9));
      } catch (_) { return null; }
    })();
    _catalogRequests[id] = request;
    // A temporary network failure or a missing seed is not a permanent
    // negative cache entry. Only remove the very request that failed.
    unawaited(request.then((url) {
      if (url == null || !url.startsWith('https://')) {
        _forgetCatalog(id, request);
      }
    }));
    return request;
  }

  void _forgetCatalog(String id, Future<String?> request) {
    if (identical(_catalogRequests[id], request)) {
      _catalogRequests.remove(id);
    }
  }

  void _cancelResolves() {
    for (final cancel in List<VoidCallback>.of(_detaches)) { cancel(); }
    _detaches.clear();
  }

  // oEmbed supplies a video frame; only this fallback (or missing art)
  // needs the extra catalog lookup. Already-resizable album art is fine.
  static bool _needsCatalogArtwork(Song song) {
    if (!song.isYouTubeMusic ||
        !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(song.youtubeVideoId)) return false;
    if (song.imageUrl.isEmpty) return true;
    final uri = Uri.tryParse(song.imageUrl);
    return uri != null &&
        (uri.host == 'img.youtube.com' || uri.host.endsWith('.ytimg.com')) &&
        uri.pathSegments.length >= 3 &&
        const {'vi', 'vi_webp'}.contains(uri.pathSegments.first) &&
        uri.pathSegments[1] == song.youtubeVideoId;
  }

  void recoverIfMissing(Song song) {
    if (_exhausted && identical(song, _song) && _image == null) {
      select(song, preferMusicCatalog: _preferMusicCatalog);
    }
  }

  void select(Song? song, {bool preferMusicCatalog = false}) {
    final ticket = ++_revision;
    _retry?.cancel();
    _catalogRetry?.cancel();
    _cancelResolves();
    _priority = -1;
    _song = song;
    _preferMusicCatalog = preferMusicCatalog;
    _image = null;
    _exhausted = false;
    _resolvedUrl = null;
    notifyListeners();
    if (song == null || song.isAsset) return;
    unawaited(_initialArtwork(song, ticket));
  }

  Future<void> _initialArtwork(Song song, int ticket) async {
    if (!_preferMusicCatalog || !_needsCatalogArtwork(song)) {
      await _attempt(song, ticket, song.imageUrl, 0);
      return;
    }
    // Display the recording's existing frame immediately. Catalog metadata
    // and the square image decode happen independently, without blanking a
    // working preview while a weak network completes the lookup.
    unawaited(_attempt(song, ticket, song.imageUrl, 0));
    unawaited(_attemptCatalog(song, ticket, 0));
  }

  Future<void> _attemptCatalog(Song song, int ticket, int attempt) async {
    if (ticket != _revision || _priority > 0) return;
    final id = song.youtubeVideoId;
    final request = _catalogFor(song);
    try {
      final fresh = await request;
      if (ticket != _revision) return;
      if (fresh != null && fresh != song.imageUrl && fresh.startsWith('https://')) {
        final failure = await _resolve(_network(fresh), ticket, fresh,
            priority: 1, budget: const Duration(seconds: 4));
        if (ticket != _revision || failure == null) return;
      }
    } catch (_) {
      // Metadata and CDN failures are independent of a working video frame.
    }
    if (ticket != _revision || _priority > 0) return;
    _forgetCatalog(id, request);
    if (attempt >= _catalogDelays.length) return;
    _catalogRetry = Timer(Duration(milliseconds: _catalogDelays[attempt]), () {
      unawaited(_attemptCatalog(song, ticket, attempt + 1));
    });
  }

  Future<void> _attempt(Song song, int ticket, String url, int attempt) async {
    if (ticket != _revision || _priority > 0) return;
    final canRefresh =
        RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(song.youtubeVideoId);
    if (song.localCoverUri.isNotEmpty) {
      try {
        final bytes = await DownloadService()
            .artworkFor(song.localCoverUri, refresh: attempt > 0)
            .timeout(const Duration(seconds: 3));
        if (ticket != _revision) return;
        if (bytes != null && bytes.isNotEmpty) {
          if (await _resolve(MemoryImage(bytes), ticket, null) == null) return;
        }
      } catch (_) {
        // Network artwork can still be available for a downloaded song.
      }
    }
    if (ticket != _revision || _priority > 0) return;
    if (url.isEmpty && canRefresh) {
      url = 'https://i.ytimg.com/vi/${song.youtubeVideoId}/hqdefault.jpg';
    }
    Object? failure;
    if (url.startsWith('https://') || url.startsWith('http://')) {
      try {
        failure = await _resolve(_network(url), ticket, url);
        if (failure == null) return;
      } catch (error) {
        failure = error;
      }
    } else if (!canRefresh && song.localCoverUri.isEmpty) {
      return;
    }
    if (ticket != _revision || _priority > 0) return;
    if (attempt >= _delays.length) {
      _exhausted = true;
      return;
    }
    final status =
        failure is NetworkImageLoadException ? failure.statusCode : null;
    final expired = const [401, 403, 404, 410].contains(status);
    if (expired && !canRefresh && song.localCoverUri.isEmpty) return;
    _retry = Timer(Duration(milliseconds: _delays[attempt]), () async {
      if (ticket != _revision || _priority > 0) return;
      if (canRefresh && (attempt == 1 || (attempt == 0 && expired))) {
        try {
          final fresh = await _refresh(song.youtubeVideoId)
              .timeout(const Duration(seconds: 4));
          if (fresh != null && fresh.startsWith('https://')) url = fresh;
        } catch (_) {
          // Keep retrying the original recording's URL on metadata failure.
        }
      }
      if (ticket == _revision && _priority < 1) {
        unawaited(_attempt(song, ticket, url, attempt + 1));
      }
    });
  }

  Future<Object?> _resolve(
      ImageProvider provider, int ticket, String? url,
      {int priority = 0, Duration budget = const Duration(seconds: 7)}) async {
    final done = Completer<Object?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    var decodedSmallSquare = false;
    final listener = ImageStreamListener((frame, _) {
      final w = frame.image.width;
      final h = frame.image.height;
      frame.dispose();
      // An exact CDN track thumbnail may still be a wide video frame. Do
      // not pass a mislabeled landscape/portrait frame off as square art.
      final side = w < h ? w : h;
      // Check real decoded pixels, rather than trusting URL dimensions.
      // A tiny square thumbnail is a valid fallback, not a quality upgrade.
      if (!done.isCompleted) {
        final square = (w - h).abs() <= side * .12;
        decodedSmallSquare = priority > 0 && square && side < 320;
        done.complete(priority > 0 && (!square || decodedSmallSquare)
            ? StateError('Catalog artwork is not a high-resolution square')
            : null);
      }
    }, onError: (error, _) {
      if (!done.isCompleted) done.complete(error);
    });
    void cancel() {
      if (!done.isCompleted) done.complete();
    }

    _detaches.add(cancel);
    stream.addListener(listener);
    try {
      final error = await done.future.timeout(budget,
          onTimeout: () => TimeoutException('Artwork timeout'));
      if (ticket != _revision) return null;
      if (error != null) {
        if (decodedSmallSquare) {
          // A real, small album cover is still preferable to a blank player.
          // Keep any existing video/album frame and continue seeking better
          // catalog artwork. Do not evict or repeatedly fetch valid pixels.
          if (_image == null) {
            _priority = 0;
            _resolvedUrl = url;
            _image = provider;
            notifyListeners();
          }
        } else {
          // Release a stalled or failed lookup before resolving the same key.
          await provider.evict();
        }
        return error;
      }
      if (priority >= _priority) {
        _priority = priority;
        if (priority > 0) {
          _retry?.cancel();
          _catalogRetry?.cancel();
        }
        _resolvedUrl = url;
        _image = provider;
        notifyListeners();
      }
      return null;
    } finally {
      stream.removeListener(listener);
      _detaches.remove(cancel);
    }
  }

  @override
  void dispose() {
    _revision++;
    _resolvedUrl = null;
    _retry?.cancel();
    _catalogRetry?.cancel();
    _cancelResolves();
    _catalogRequests.clear();
    super.dispose();
  }
}
