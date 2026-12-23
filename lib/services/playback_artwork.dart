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
  // One exact metadata lookup per recording while it remains in the bounded
  // room-session cache, shared across retries and revisits. It is artwork
  // only; a pending network request never delays the audio transport.
  final _catalogRequests = <String, Future<String?>>{};
  final ImageProvider Function(String url) _network;
  static const _delays = [500, 1500, 4000, 10000, 20000];
  int _revision = 0;
  Timer? _retry;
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
    // A failed lookup must not poison later visits to the recording.
    unawaited(request.then((url) {
      if (url == null && identical(_catalogRequests[id], request)) {
        _catalogRequests.remove(id);
      }
    }));
    return request;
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
    _cancelResolves();
    final retain = song != null && identical(song, _song) && _image != null;
    if (!retain) {
      _priority = -1;
      _image = null;
      _resolvedUrl = null;
    }
    _song = song;
    _preferMusicCatalog = preferMusicCatalog;
    _exhausted = false;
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
    try {
      final fresh = await _catalogFor(song);
      if (ticket != _revision) return;
      if (fresh != null && fresh != song.imageUrl && fresh.startsWith('https://')) {
        await _resolve(_network(fresh), ticket, fresh,
            priority: 1, budget: const Duration(seconds: 4));
      }
    } catch (_) {
      // Keep only the existing recording frame if catalog/CDN lookup fails.
    }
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
    final listener = ImageStreamListener((frame, _) {
      final w = frame.image.width;
      final h = frame.image.height;
      frame.dispose();
      // An exact CDN track thumbnail may still be a wide video frame. Do
      // not pass a mislabeled landscape/portrait frame off as square art.
      if (!done.isCompleted) done.complete(priority > 0 &&
          ((w - h).abs() > (w < h ? w : h) * .12)
          ? StateError('Catalog artwork is not square') : null);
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
        // Release a stalled or failed lookup before resolving the same key.
        await provider.evict();
        return error;
      }
      if (priority >= _priority) {
        _priority = priority;
        if (priority > 0) _retry?.cancel();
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
    _cancelResolves();
    _catalogRequests.clear();
    super.dispose();
  }
}
