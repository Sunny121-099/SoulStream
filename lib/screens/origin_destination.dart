import 'package:flutter/material.dart';

import '../models/playback_origin.dart';
import '../services/youtube_api_service.dart';
import 'catalog_screen.dart';
import 'explore_playlists_screen.dart';
import 'library_screen.dart';

/// Only offer a network destination after it resolves. Pass on that same
/// response so opening it does not issue another request or rebuild the queue.
class OriginDestination {
  const OriginDestination(this.source, this.icon, [this.page]);
  final PlaybackOrigin source;
  final IconData icon;
  final Widget? page;

  static Future<OriginDestination?> resolve(
    PlaybackOrigin? source, {
    required bool Function(PlaybackOrigin) canReturn,
    required bool Function(String) playlistExists,
    required bool Function(String) mixExists,
    required YouTubeApiService catalog,
  }) async {
    if (source == null || !source.valid) return null;
    switch (source.type) {
      case OriginType.quickPicks:
      case OriginType.search:
        if (!canReturn(source)) return null;
        return OriginDestination(source, source.type == OriginType.search
            ? Icons.search_rounded : Icons.grid_view_rounded);
      case OriginType.playlist:
        if (!playlistExists(source.id)) return null;
        return OriginDestination(source, Icons.playlist_play,
            PlaylistDetailScreen(playlistId: source.id));
      case OriginType.mix:
        if (!mixExists(source.id)) return null;
        return OriginDestination(source, Icons.queue_music_rounded);
      case OriginType.catalogMix:
      case OriginType.catalogPlaylist:
        final tracks = await catalog.playlistTracks(source.id);
        if (tracks.items.isEmpty) return null;
        return OriginDestination(source, Icons.playlist_play,
          PlaylistTracksScreen(catalog: catalog, initialTracks: tracks,
            isMix: source.type == OriginType.catalogMix,
            playlist: (id: source.id, title: source.name, subtitle: '', artwork: '')));
      case OriginType.album:
      case OriginType.artist:
        final album = source.type == OriginType.album;
        final entry = CatalogEntry(kind: album ? CatalogKind.album : CatalogKind.artist,
            name: source.name, id: source.id);
        final data = await catalog.loadPage(entry);
        if (data.tracks.isEmpty && data.albums.isEmpty) return null;
        final artwork = data.tracks.firstOrNull?.imageUrl ?? '';
        final decorated = CatalogEntry(kind: entry.kind, name: entry.name,
            id: entry.id, artwork: artwork, artist: data.tracks.firstOrNull?.artist ?? '');
        return OriginDestination(source, album ? Icons.album : Icons.mic_none,
            CatalogScreen(entry: decorated, initialPage: (
              entry: decorated, tracks: data.tracks, albums: data.albums,
            )));
    }
  }
}
