import 'package:flutter/material.dart';

import '../services/app_preferences.dart';
import '../services/disliked_tracks.dart';
import '../services/recommendation_filter.dart';
import '../services/original_recording_policy.dart';
import '../services/player_manager.dart';
import '../models/playback_origin.dart';
import '../models/song.dart';
import '../services/player_sheet_controller.dart';
import '../services/youtube_api_service.dart';
import '../widgets/design_effects.dart';
import '../widgets/page_cover_art.dart';
import '../widgets/samsung_weather_canvas.dart';
import '../widgets/soul_refresh_stage.dart';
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
  void initState() {
    super.initState();
    AppPreferences.instance.addListener(_preferencesChanged);
  }

  @override
  void dispose() {
    AppPreferences.instance.removeListener(_preferencesChanged);
    super.dispose();
  }

  void _preferencesChanged() { if (mounted) setState(() {}); }

  Future<void> _refresh() async {
    final next = widget.catalog.explorePlaylists(widget.title, widget.query);
    setState(() => _playlists = next);
    try {
      await next;
    } catch (_) {
      // The FutureBuilder shows the retry action.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: FutureBuilder<List<YouTubePlaylist>>(
        future: _playlists,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done &&
              !snapshot.hasData) {
            return const GridSkeletonView();
          }
          final catalogPlaylists = snapshot.data ?? [];
          final playlists = AppPreferences.instance.preferOriginalRecordings
              ? catalogPlaylists.where((playlist) =>
                  !OriginalRecordingPolicy.isExplicitAlternate(title: playlist.title,
                      album: playlist.title)).toList()
              : catalogPlaylists;
          if (playlists.isEmpty) {
            return SoulStreamErrorState(
              message: ErrorHumor.nextFeedLine(),
              onRetry: _refresh,
            );
          }
          return SoulRefreshWrapper(
            storySubject: 'playlists',
            onRefresh: _refresh,
            child: GridView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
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
                return WeatherSurfaceFrost(
                  borderRadius: 16,
                  strength: 0.55,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () =>
                          Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => PlaylistTracksScreen(
                          catalog: widget.catalog,
                          playlist: playlist,
                          isRecommendation: true,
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
                  ),
                );
              },
            ),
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
    return ProgressiveArtworkImage(
      url: url,
      fallbackIcon: Icons.queue_music_rounded,
      seed: url,
    );
  }
}

class PlaylistTracksScreen extends StatefulWidget {
  const PlaylistTracksScreen({
    super.key,
    required this.catalog,
    required this.playlist,
    this.isMix = false,
    this.isRecommendation = false,
    this.initialTracks,
  });

  final bool isMix;
  final bool isRecommendation;
  final YouTubeSearchResult? initialTracks;

  final YouTubeApiService catalog;
  final YouTubePlaylist playlist;

  @override
  State<PlaylistTracksScreen> createState() => _PlaylistTracksScreenState();
}

class _PlaylistTracksScreenState extends State<PlaylistTracksScreen> {
  late var _tracks = widget.initialTracks == null
      ? widget.catalog.playlistTracks(widget.playlist.id)
      : Future.value(widget.initialTracks!);

  @override
  void initState() {
    super.initState();
    DislikedTracks.instance.addListener(_hiddenChanged);
    AppPreferences.instance.addListener(_hiddenChanged);
  }

  @override
  void dispose() {
    DislikedTracks.instance.removeListener(_hiddenChanged);
    AppPreferences.instance.removeListener(_hiddenChanged);
    super.dispose();
  }

  void _hiddenChanged() {
    if (mounted && (widget.isMix || widget.isRecommendation)) setState(() {});
  }

  Future<void> _refresh() async {
    final next = widget.catalog.playlistTracks(widget.playlist.id);
    setState(() => _tracks = next);
    try {
      await next;
    } catch (_) {
      // The FutureBuilder shows the retry action.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.playlist.title)),
      body: FutureBuilder<YouTubeSearchResult>(
        future: _tracks,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done &&
              !snapshot.hasData) {
            return const TrackListSkeleton();
          }
          final available = snapshot.data?.items ?? [];
          final tracks = widget.isMix || widget.isRecommendation
              ? RecommendationFilter.filterAutomaticVideos(available)
              : available;
          if (tracks.isEmpty && available.isNotEmpty) {
            return const Center(child: Text('No visible recommendations in this mix.'));
          }
          if (tracks.isEmpty) {
            return SoulStreamErrorState(
              message: ErrorHumor.nextFeedLine(),
              onRetry: _refresh,
            );
          }
          final queue = tracks.map((item) => item.toSong()).toList();
          void play(Song song, {bool wholePlaylist = false}) {
            PlayerManager().playSong(song,
                queue: wholePlaylist ? queue : null,
                queueTitle: widget.playlist.title,
                origin: PlaybackOrigin(widget.isMix
                    ? OriginType.catalogMix : OriginType.catalogPlaylist,
                  widget.playlist.id, name: widget.playlist.title));
            PlayerSheetController.instance.openOrPush(
              context,
              (_) => const PlayerScreen(),
            );
          }
          return SoulRefreshWrapper(
            storySubject: 'this playlist',
            onRefresh: _refresh,
            child: ListenableBuilder(
              listenable: AppPreferences.instance,
              builder: (context, _) {
                final wideCover = AppPreferences.instance.fullScreenPageArtwork;
                return ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 175),
                  itemCount: tracks.length + (wideCover ? 1 : 0) + 1,
                  itemBuilder: (context, row) {
                    if (wideCover && row == 0) {
                      return PageCoverArt(
                        url: widget.playlist.artwork,
                        seed: widget.playlist.title,
                        fallbackIcon: Icons.queue_music_rounded,
                      );
                    }
                    final offset = wideCover ? 1 : 0;
                    if (row == offset) {
                      return ListTile(
                        leading: const Icon(Icons.play_arrow_rounded),
                        title: const Text('Play all'),
                        onTap: () => play(queue.first, wholePlaylist: true),
                      );
                    }
                    final index = row - offset - 1;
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
                      onTap: () => play(queue[index]),
                    );
                  },
                );
              },
            ),
          );
        },
      ),
    );
  }
}
