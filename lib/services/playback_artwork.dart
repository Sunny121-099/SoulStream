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
    ImageProvider Function(String url)? network,
  })  : _refresh = refresh ?? _refreshVideo,
        _network = network ?? _cover;

  final Future<String?> Function(String id) _refresh;
  final ImageProvider Function(String url) _network;
  static const _delays = [500, 1500, 4000, 10000, 20000];
  int _revision = 0;
  Timer? _retry;
  VoidCallback? _detach;
  Song? _song;
  ImageProvider? _image;
  bool _exhausted = false;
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

  void recoverIfMissing(Song song) {
    if (_exhausted && identical(song, _song) && _image == null) select(song);
  }

  void select(Song? song) {
    final ticket = ++_revision;
    _retry?.cancel();
    _detach?.call();
    _song = song;
    _image = null;
    _exhausted = false;
    _resolvedUrl = null;
    notifyListeners();
    if (song == null || song.isAsset) return;
    unawaited(_attempt(song, ticket, song.imageUrl, 0));
  }

  Future<void> _attempt(Song song, int ticket, String url, int attempt) async {
    if (ticket != _revision) return;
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
    if (ticket != _revision) return;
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
    if (ticket != _revision) return;
    if (attempt >= _delays.length) {
      _exhausted = true;
      return;
    }
    final status =
        failure is NetworkImageLoadException ? failure.statusCode : null;
    final expired = const [401, 403, 404, 410].contains(status);
    if (expired && !canRefresh && song.localCoverUri.isEmpty) return;
    _retry = Timer(Duration(milliseconds: _delays[attempt]), () async {
      if (ticket != _revision) return;
      if (canRefresh && (attempt == 1 || (attempt == 0 && expired))) {
        try {
          final fresh = await _refresh(song.youtubeVideoId)
              .timeout(const Duration(seconds: 4));
          if (fresh != null && fresh.startsWith('https://')) url = fresh;
        } catch (_) {
          // Keep retrying the original recording's URL on metadata failure.
        }
      }
      if (ticket == _revision) {
        unawaited(_attempt(song, ticket, url, attempt + 1));
      }
    });
  }

  Future<Object?> _resolve(
      ImageProvider provider, int ticket, String? url) async {
    final done = Completer<Object?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((frame, _) {
      frame.dispose();
      if (!done.isCompleted) done.complete();
    }, onError: (error, _) {
      if (!done.isCompleted) done.complete(error);
    });
    void cancel() {
      if (!done.isCompleted) done.complete();
    }

    _detach = cancel;
    stream.addListener(listener);
    try {
      final error = await done.future.timeout(const Duration(seconds: 7),
          onTimeout: () => TimeoutException('Artwork timeout'));
      if (ticket != _revision) return null;
      if (error != null) {
        // Release a stalled or failed lookup before resolving the same key.
        await provider.evict();
        return error;
      }
      _resolvedUrl = url;
      _image = provider;
      notifyListeners();
      return null;
    } finally {
      stream.removeListener(listener);
      if (ticket == _revision) _detach = null;
    }
  }

  @override
  void dispose() {
    _revision++;
    _resolvedUrl = null;
    _retry?.cancel();
    _detach?.call();
    super.dispose();
  }
}
