import 'package:flutter/material.dart';

import '../services/player_manager.dart';
import '../services/youtube_api_service.dart';
import '../widgets/track_actions.dart';
import 'player_screen.dart';

class ExplorePlaylistsScreen extends StatefulWidget {
  const ExplorePlaylistsScreen({
    super.key,
    required this.catalog,
    required this.title,
    required this.query,
  });

  final YouTubeApiService catalog;
  final String title;
  final String query;

  @override
  State<ExplorePlaylistsScreen> createState() => _ExplorePlaylistsScreenState();
}

class _ExplorePlaylistsScreenState extends State<ExplorePlaylistsScreen> {
  late var _playlists =
      widget.catalog.explorePlaylists(widget.title, widget.query);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: FutureBuilder<List<YouTubePlaylist>>(
        future: _playlists,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final playlists = snapshot.data ?? [];
          if (playlists.isEmpty) {
            return Center(
              child: TextButton.icon(
                onPressed: () => setState(() {
                  _playlists = widget.catalog
                      .explorePlaylists(widget.title, widget.query);
                }),
                icon: const Icon(Icons.refresh),
                label: const Text('Could not load playlists. Retry'),
              ),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 175),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 225,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 0.83,
            ),
            itemCount: playlists.length,
            itemBuilder: (context, index) {
              final playlist = playlists[index];
              return Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => PlaylistTracksScreen(
                      catalog: widget.catalog,
                      playlist: playlist,
                    ),
                  )),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _PlaylistArt(url: playlist.artwork)),
                      Padding(
                        padding: const EdgeInsets.all(9),
                        child: Text(playlist.title,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _PlaylistArt extends StatelessWidget {
  const _PlaylistArt({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    const placeholder = Center(child: Icon(Icons.queue_music_rounded));
    return url.isEmpty
        ? placeholder
        : Image.network(url,
            fit: BoxFit.cover, errorBuilder: (_, __, ___) => placeholder);
  }
}

class PlaylistTracksScreen extends StatefulWidget {
  const PlaylistTracksScreen({
    super.key,
    required this.catalog,
    required this.playlist,
  });

  final YouTubeApiService catalog;
  final YouTubePlaylist playlist;

  @override
  State<PlaylistTracksScreen> createState() => _PlaylistTracksScreenState();
}

class _PlaylistTracksScreenState extends State<PlaylistTracksScreen> {
  late var _tracks = widget.catalog.playlistTracks(widget.playlist.id);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.playlist.title)),
      body: FutureBuilder<YouTubeSearchResult>(
        future: _tracks,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final tracks = snapshot.data?.items ?? [];
          if (tracks.isEmpty) {
            return Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _tracks =
                    widget.catalog.playlistTracks(widget.playlist.id)),
                icon: const Icon(Icons.refresh),
                label: const Text('No playable tracks loaded. Retry'),
              ),
            );
          }
          final queue = tracks.map((item) => item.toSong()).toList();
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 175),
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              final track = tracks[index];
              return ListTile(
                leading: SizedBox.square(
                  dimension: 48,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _PlaylistArt(url: track.defaultThumbnail),
                  ),
                ),
                title: Text(track.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(track.channelTitle,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: TrackActions(song: queue[index]),
                onTap: () {
                  PlayerManager().playSong(queue[index], queue: queue);
                  Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute<void>(
                        builder: (_) => const PlayerScreen()),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
