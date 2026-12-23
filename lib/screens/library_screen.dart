import 'dart:async';

import 'package:flutter/material.dart';
import '../services/soul_color_mode.dart';
import '../widgets/glass_overlays.dart';

import '../models/playlist.dart';
import '../models/playback_origin.dart';
import '../models/song.dart';
import '../services/app_haptics.dart';
import '../services/app_preferences.dart';
import '../services/download_service.dart';
import '../services/disliked_tracks.dart';
import '../services/analytics_events.dart';
import '../services/analytics_runtime.dart';
import '../services/local_audio_service.dart';
import '../services/player_manager.dart';
import '../services/scrobble_service.dart';
import '../services/usage_tracker.dart';
import '../services/listening_insights.dart';
import 'listening_dashboard_screen.dart';
import '../services/youtube_api_service.dart';
import '../services/youtube_music_auth.dart';
import '../widgets/design_effects.dart';
import '../widgets/page_cover_art.dart';
import '../widgets/samsung_weather_canvas.dart';
import '../widgets/song_tile.dart';
import '../widgets/soul_refresh_stage.dart';
import '../widgets/soulstream_logo.dart';
import 'downloads_screen.dart';
import 'shared_song_screen.dart';
import 'explore_playlists_screen.dart';
import 'youtube_music_signin_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    this.onOpenAccountTab,
  });

  final VoidCallback? onOpenAccountTab;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final ScrobbleService _scrobbleService = ScrobbleService();
  final PageController _cardController = PageController(viewportFraction: 0.88);
  ListeningSnapshot? _cardStats;
  int _cardPlays = -1, _cardMinutes = -1, _cardHistoryLength = -1;

  @override
  void dispose() {
    _cardController.dispose();
    super.dispose();
  }

  Future<void> _openScrobbleDialog() async {
    final existing = await _scrobbleService.loadToken();
    if (!mounted) return;
    final controller = TextEditingController(text: existing);

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => SoulGlassAlertDialog(
        backgroundColor: const Color(0xFF14141E),
        title: const Text(
          'ListenBrainz Scrobbling',
          style: TextStyle(color: Colors.white),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Optional: paste your ListenBrainz User Token to scrobble tracks played in SoulStream.',
              style: TextStyle(color: Colors.grey[400], fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'ListenBrainz token...',
                hintStyle: TextStyle(color: Colors.grey[600]),
                filled: true,
                fillColor: Colors.grey[900],
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (existing.isNotEmpty)
            TextButton(
              onPressed: () async {
                await _scrobbleService.clearToken();
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
              },
              child: const Text('Clear', style: TextStyle(color: Colors.redAccent)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              await _scrobbleService.saveToken(controller.text);
              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
  }

  void _promptNewPlaylist(BuildContext context, PlayerManager playerManager) {
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => SoulGlassAlertDialog(
        backgroundColor: const Color(0xFF14141E),
        title: const Text('New Playlist', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Playlist name...',
            hintStyle: TextStyle(color: Colors.grey[500]),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              playerManager.createPlaylist(controller.text);
              Navigator.pop(dialogCtx);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  void _openHistorySheet(BuildContext context, PlayerManager playerManager) {
    showSoulGlassSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF121218),
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          minChildSize: 0.35,
          builder: (_, controller) => ListenableBuilder(
            listenable: Listenable.merge([playerManager, DislikedTracks.instance]),
            builder: (context, _) {
            final tracks = DislikedTracks.instance.visibleRecents(playerManager.history);
            if (tracks.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Your recently played tracks will appear here.',
                    style: TextStyle(color: Colors.white60),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView.builder(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: tracks.length + 1,
              itemBuilder: (_, index) {
                if (index == 0) {
                  return const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Listening History',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  );
                }
                final song = tracks[index - 1];
                return SongTile(
                  song: song,
                  playerManager: playerManager,
                  showPlayingIndicator: false,
                );
              },
            );
          }),
        );
      },
    );
  }

  void _openAccountQuickSheet(
      BuildContext context, PlayerManager playerManager) {
    final auth = YouTubeMusicAuth();
    showSoulGlassCentered<void>(
      context, (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  child: const Icon(Icons.person_outline, color: Colors.white),
                ),
                title: Text(
                  auth.isSignedIn ? 'YouTube Music connected' : 'Guest listener',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  auth.isSignedIn
                      ? (auth.likedSongsImportEnabled ? 'Account liked songs enabled' : 'Connected; liked songs import is optional')
                      : 'Sign in to sync your liked songs & playlists',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ),
              const Divider(color: Colors.white12),
              if (auth.isSignedIn)
                ListTile(
                  leading: const Icon(Icons.sync_rounded, color: Colors.white),
                  title: const Text('Sync YouTube Music library',
                      style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    playerManager.syncYouTubeLibrary();
                  },
                )
              else
                ListTile(
                  leading: const Icon(Icons.login_rounded, color: Colors.white),
                  title: const Text('Sign in to YouTube Music',
                      style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    Navigator.of(context).push(
                      MaterialPageRoute<bool>(
                        builder: (_) => const YouTubeMusicSignInScreen(),
                      ),
                    );
                  },
                ),
              ListTile(
                leading: const Icon(Icons.tune_outlined, color: Colors.white),
                title: const Text('ListenBrainz Scrobbling',
                    style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _openScrobbleDialog();
                },
              ),
              if (previewSharedLinkImport)
                ListTile(
                  leading: const Icon(Icons.link_rounded, color: Colors.white),
                  title: const Text('Open shared song link'),
                  subtitle: const Text('Paste a link to test in this Preview'),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    unawaited(openPreviewSharedSongLink(context));
                  },
                ),
              if (widget.onOpenAccountTab != null)
                ListTile(
                  leading:
                      const Icon(Icons.settings_outlined, color: Colors.white),
                  title: const Text('Open Account & Settings',
                      style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    widget.onOpenAccountTab!();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _openPlaylist(BuildContext context, UserPlaylist playlist) {
    AnalyticsRuntime.instance.feature(AnalyticsFeature.playlist, AnalyticsAction.open);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailScreen(playlistId: playlist.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playerManager = PlayerManager();
    final downloads = DownloadService();
    final usage = UsageTracker();
    final ytmAuth = YouTubeMusicAuth();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable:
              Listenable.merge([playerManager, downloads, usage, ytmAuth]),
          builder: (context, _) {
            final likedSongs = playerManager.favorites
                .where((song) => song.isYouTubeMusic || song.isLocalDevice)
                .toList(growable: false);
            final playlists = playerManager.playlists;
            final ytmPlaylists = playerManager.ytmPlaylists
                .where(
                  (yt) => !playlists.any(
                    (local) =>
                        local.youtubePlaylistId == yt.id ||
                        'VL${local.youtubePlaylistId}' == yt.id,
                  ),
                )
                .toList(growable: false);
            final cards = _buildExperienceCards(
              playerManager: playerManager,
              usage: usage,
            );

            return SoulRefreshWrapper(
              storySubject: 'your Library',
              onRefresh: playerManager.syncYouTubeLibrary,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(0, 8, 0, 178),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.10)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Listening history',
                              onPressed: () {
                                AppHaptics().tabTap();
                                _openHistorySheet(context, playerManager);
                              },
                              icon: const Icon(Icons.history_rounded,
                                  color: Colors.white, size: 22),
                            ),
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: IconButton(
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Account & Scrobbling',
                                onPressed: () {
                                  AppHaptics().tabTap();
                                  _openAccountQuickSheet(
                                      context, playerManager);
                                },
                                icon: playerManager.isSyncingLibrary
                                    ? const ClassicLoadingRing(size: 16)
                                    : const Icon(Icons.person_rounded,
                                        color: Colors.white70, size: 19),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: Text(
                      'Library',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.9,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 186,
                    child: PageView.builder(
                      controller: _cardController,
                      padEnds: false,
                      itemCount: cards.length,
                      itemBuilder: (context, index) {
                        return Padding(
                          padding: EdgeInsets.only(
                            left: index == 0 ? 16 : 6,
                            right: index == cards.length - 1 ? 16 : 6,
                          ),
                          child: cards[index],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  _LibraryActionRow(
                    icon: Icons.download_rounded,
                    label: 'Downloads',
                    count: downloads.downloads.length,
                    onTap: () {
                      AnalyticsRuntime.instance.feature(AnalyticsFeature.downloads, AnalyticsAction.open);
                      AppHaptics().tabTap();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => const DownloadsScreen()),
                      );
                    },
                  ),
                  Divider(
                    height: 1,
                    indent: 58,
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  _LibraryActionRow(
                    icon: Icons.folder_rounded,
                    label: 'Local Music',
                    onTap: () {
                      AppHaptics().tabTap();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => const LocalMusicScreen()),
                      );
                    },
                  ),
                  const SizedBox(height: 22),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Row(
                      children: [
                        const Text(
                          'Playlists',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const Spacer(),
                        if (ytmAuth.isSignedIn)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Sync YouTube Music playlists',
                            onPressed: playerManager.isSyncingLibrary
                                ? null
                                : playerManager.syncYouTubeLibrary,
                            icon: playerManager.isSyncingLibrary
                                ? const ClassicLoadingRing(size: 16)
                                : const Icon(Icons.sync_rounded,
                                    color: Colors.white60, size: 20),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _SquareActionCard(
                            title: 'New playlist',
                            subtitle: ytmAuth.isSignedIn
                                ? 'Saved to YouTube Music'
                                : 'Create custom mix',
                            onTap: () {
                              AppHaptics().tabTap();
                              _promptNewPlaylist(context, playerManager);
                            },
                            emblem: const Icon(
                              Icons.add_rounded,
                              color: Colors.white,
                              size: 40,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: _SquareActionCard(
                            title: 'Liked Songs',
                            subtitle: '${likedSongs.length} favorites',
                            onTap: () {
                              AppHaptics().tabTap();
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const _LikedSongsScreen(),
                                ),
                              );
                            },
                            emblem: Container(
                              width: 54,
                              height: 54,
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.favorite_rounded,
                                color: Color(0xFF141418),
                                size: 28,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (playlists.isNotEmpty || ytmPlaylists.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          for (final pl in playlists)
                            WeatherSurfaceFrost(
                              borderRadius: 16,
                              strength: 0.75,
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                decoration: BoxDecoration(
                                  color: const Color(0xCC141418),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.08)),
                                ),
                                child: ListTile(
                                  leading: Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF22222A),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      pl.youtubePlaylistId.isNotEmpty
                                          ? Icons.cloud_done_outlined
                                          : Icons.queue_music_rounded,
                                      color: Colors.white,
                                    ),
                                  ),
                                  title: Text(
                                    pl.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${pl.songs.where((s) => s.isYouTubeMusic || s.isLocalDevice).length} tracks'
                                    '${pl.youtubePlaylistId.isNotEmpty ? ' • Synced with YouTube Music' : ''}',
                                    style: const TextStyle(
                                        color: Colors.white54, fontSize: 12),
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.delete_outline,
                                        color: Colors.white54),
                                    onPressed: () =>
                                        playerManager.deletePlaylist(pl.id),
                                  ),
                                  onTap: () => _openPlaylist(context, pl),
                                ),
                              ),
                            ),
                          for (final ytPl in ytmPlaylists)
                            WeatherSurfaceFrost(
                              borderRadius: 16,
                              strength: 0.75,
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                decoration: BoxDecoration(
                                  color: const Color(0xCC141418),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.08)),
                                ),
                                child: ListTile(
                                  leading: ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: ProgressiveArtworkImage(
                                      url: ytPl.artwork,
                                      width: 48,
                                      height: 48,
                                      seed: ytPl.title,
                                      fallbackIcon: Icons.queue_music_rounded,
                                      fallbackIconSize: 22,
                                    ),
                                  ),
                                  title: Text(
                                    ytPl.title,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    ytPl.subtitle.isNotEmpty
                                        ? '${ytPl.subtitle} • YouTube Music'
                                        : 'YouTube Music playlist',
                                    style: const TextStyle(
                                        color: Colors.white54, fontSize: 12),
                                  ),
                                  trailing: const Icon(
                                      Icons.chevron_right_rounded,
                                      color: Colors.white54),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => PlaylistTracksScreen(
                                        catalog: YouTubeApiService(),
                                        playlist: ytPl,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (!ytmAuth.isSignedIn) ...[
                    const SizedBox(height: 36),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 36),
                      child: Column(
                        children: [
                          const Text(
                            'Sign in to your Google account to see your liked songs, playlists, and YouTube Music history.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 13.5,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 18),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 28, vertical: 13),
                            ),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<bool>(
                                builder: (_) =>
                                    const YouTubeMusicSignInScreen(),
                              ),
                            ),
                            child: const Text(
                              'Sign in',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _buildExperienceCards({
    required PlayerManager playerManager,
    required UsageTracker usage,
  }) {
    Map<Song, int> knownCounts() => {
      for (final song in playerManager.history)
        if (playerManager.playCountFor(song) > 0) song: playerManager.playCountFor(song),
    };
    // Avoid rebuilding the historical rank ledger every second while Home's
    // usage ticker updates. Play starts, elapsed minutes and cleared history
    // all invalidate this display snapshot.
    if (_cardStats == null || _cardPlays != usage.totalPlays ||
        _cardMinutes != usage.totalListeningMinutes ||
        _cardHistoryLength != playerManager.history.length) {
      _cardPlays = usage.totalPlays;
      _cardMinutes = usage.totalListeningMinutes;
      _cardHistoryLength = playerManager.history.length;
      _cardStats = ListeningSnapshot.build(usage.listeningDetails,
          ListeningRange.allTime, DateTime.now(), knownAllTimePlayCounts: knownCounts());
    }
    final stats = _cardStats!;
    final topSong = stats.songs.firstOrNull;
    final topArtist = stats.artists.firstOrNull;
    final topAlbum = stats.albums.firstOrNull;
    void open(ListeningMetric metric) {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ListeningDashboardScreen(initialMetric: metric,
          usage: usage, knownPlayCounts: knownCounts),
      ));
    }

    return [
      _ExperienceStatCard(
        key: const Key('exp_card_minutes'),
        gradientColors: const [Color(0xFF33302A), Color(0xFF1B1A1F)],
        headline: '${usage.totalListeningMinutes}',
        subtitle: 'MINUTES LISTENED',
        bottomSubtitle:
            '${usage.totalPlays} ${usage.totalPlays == 1 ? 'play' : 'plays'} • All time',
        memberSince: usage.memberSinceLabel,
        onTap: () => open(ListeningMetric.time),
      ),
      _ExperienceStatCard(
        key: const Key('exp_card_song'),
        gradientColors: const [Color(0xFF362D2A), Color(0xFF1A191E)],
        headline: topSong?.name ?? 'No top song yet',
        subtitle: 'TOP SONG',
        bottomSubtitle: topSong == null ? 'Listen to begin' : '${topSong.plays} plays • ${topSong.subtitle}',
        memberSince: usage.memberSinceLabel,
        onTap: () => open(ListeningMetric.songs),
      ),
      _ExperienceStatCard(
        key: const Key('exp_card_artist'),
        gradientColors: const [Color(0xFF1D393B), Color(0xFF151F23)],
        headline: topArtist?.name ?? 'Discovering',
        subtitle: 'TOP ARTIST',
        bottomSubtitle: topArtist == null ? 'Listen to begin' : '${topArtist.plays} recorded plays',
        memberSince: usage.memberSinceLabel,
        onTap: () => open(ListeningMetric.artists),
      ),
      _ExperienceStatCard(
        key: const Key('exp_card_album'),
        gradientColors: const [Color(0xFF373135), Color(0xFF1B191F)],
        headline: topAlbum?.name ?? 'No album yet',
        subtitle: 'TOP ALBUM',
        bottomSubtitle: topAlbum == null ? 'Albums with recorded plays' : '${topAlbum.plays} plays • ${topAlbum.subtitle}',
        memberSince: usage.memberSinceLabel,
        onTap: () => open(ListeningMetric.albums),
      ),
    ];
  }
}

class _ExperienceStatCard extends StatelessWidget {
  const _ExperienceStatCard({
    super.key,
    required this.gradientColors,
    required this.headline,
    required this.subtitle,
    required this.bottomSubtitle,
    required this.memberSince,
    this.onTap,
  });

  final List<Color> gradientColors;
  final String headline;
  final String subtitle;
  final String bottomSubtitle;
  final String memberSince;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return WeatherSurfaceFrost(
      borderRadius: 24,
      strength: 0.9,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradientColors,
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Expanded(
                      child: Text(
                        'YOUR LISTENING EXPERIENCE',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                    SoulStreamLogo(size: 28, showBackdrop: false),
                  ],
                ),
                const Spacer(),
                Text(
                  headline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    shadows: [
                      Shadow(color: Colors.white30, blurRadius: 12),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                ),
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'SOULSTREAM LISTENER',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            bottomSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          'MEMBER SINCE',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                          ),
                        ),
                        Text(
                          memberSince,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LibraryActionRow extends StatelessWidget {
  const _LibraryActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.count = 0,
  });

  final IconData icon;
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(
          children: [
            Icon(icon, color: Colors.white, size: 22),
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (count > 0)
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            const Icon(Icons.chevron_right_rounded,
                color: Colors.white38, size: 22),
          ],
        ),
      ),
    );
  }
}

class _SquareActionCard extends StatelessWidget {
  const _SquareActionCard({
    required this.title,
    required this.subtitle,
    required this.emblem,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Widget emblem;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WeatherSurfaceFrost(
          borderRadius: 16,
          strength: 0.85,
          child: AspectRatio(
            aspectRatio: 1.0,
            child: Material(
              color: const Color(0xCC18181D),
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.07)),
                  ),
                  alignment: Alignment.center,
                  child: emblem,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _LikedSongsScreen extends StatelessWidget {
  const _LikedSongsScreen();

  @override
  Widget build(BuildContext context) {
    final playerManager = PlayerManager();
    final auth = YouTubeMusicAuth();
    return Scaffold(
      backgroundColor: SoulPalette.page(context),
      appBar: AppBar(
        title: const Text('Liked Songs', style: TextStyle(color: Colors.white)),
        backgroundColor: SoulPalette.page(context),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([playerManager, auth]),
        builder: (context, _) {
          final songs = playerManager.favorites
              .where((song) => song.isYouTubeMusic || song.isLocalDevice)
              .toList(growable: false);
          final enabled = auth.likedSongsImportEnabled;
          final loading = playerManager.isSyncingYouTubeLikes;
          Future<void> changeConsent(bool value) async {
            try {
              await auth.setLikedSongsImportEnabled(value);
              if (value) await playerManager.syncYouTubeLikes();
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Could not save Liked Songs permission.'),
                ));
              }
            }
          }
          return RefreshIndicator(
            onRefresh: () async {
              if (auth.likedSongsImportEnabled) await playerManager.syncYouTubeLikes();
            },
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: songs.length + 1,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 160),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (auth.isSignedIn)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF15151C),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            children: [
                              SwitchListTile(
                                key: const Key('ytm_liked_songs_consent'),
                                title: const Text('Show YouTube Music likes',
                                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                subtitle: const Text(
                                    'Read liked songs from this account and show them alongside device favorites. Turning off removes the account view only.',
                                    style: TextStyle(color: Colors.white70, fontSize: 12)),
                                value: enabled,
                                onChanged: changeConsent,
                              ),
                              if (enabled)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                                  child: Row(children: [
                                    Expanded(
                                      child: Text(
                                        loading ? 'Reading your account likes…'
                                          : playerManager.youtubeLikesError ??
                                              (playerManager.hasSyncedYouTubeLikes
                                                ? 'Account likes refreshed'
                                                : 'Waiting for account likes'),
                                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Refresh account liked songs',
                                      onPressed: loading ? null : playerManager.syncYouTubeLikes,
                                      icon: loading
                                          ? const SizedBox.square(
                                              dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                          : const Icon(Icons.refresh_rounded, color: Colors.white),
                                    ),
                                  ]),
                                ),
                            ],
                          ),
                        ),
                      Text('${songs.length} visible favorites',
                          style: const TextStyle(color: Colors.white70)),
                      if (songs.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 36),
                          child: Center(child: Text(
                            'Heart tracks you love to save them here!',
                            style: TextStyle(color: Colors.white60),
                          )),
                        ),
                    ],
                  );
                }
                final song = songs[index - 1];
                return SongTile(
                  song: song,
                  playerManager: playerManager,
                  showPlayingIndicator: false,
                  onPlay: () => playerManager.playSong(song,
                      queue: songs, queueTitle: 'Liked Songs'),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class LocalMusicScreen extends StatefulWidget {
  const LocalMusicScreen({super.key});

  @override
  State<LocalMusicScreen> createState() => _LocalMusicScreenState();
}

class _LocalMusicScreenState extends State<LocalMusicScreen> {
  final _localAudio = LocalAudioService();
  final _player = PlayerManager();
  late Future<LocalAudioScanResult> _scan;

  @override
  void initState() {
    super.initState();
    _scan = _localAudio.scanDeviceMusic();
  }

  void _rescan({bool requestAgain = false}) {
    final next = _localAudio.scanDeviceMusic(requestAgain: requestAgain);
    setState(() {
      _scan = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SoulPalette.page(context),
      appBar: AppBar(
        title: const Text('Local Music', style: TextStyle(color: Colors.white)),
        backgroundColor: SoulPalette.page(context),
        actions: [
          IconButton(
            tooltip: 'Rescan device audio',
            onPressed: _rescan,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ],
      ),
      body: FutureBuilder<LocalAudioScanResult>(
        future: _scan,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const TrackListSkeleton();
          }
          final result = snapshot.data ?? const LocalAudioScanResult();
          if (result.permissionDenied) {
            return SoulStreamErrorState(
              message:
                  'Local Music needs access to songs on this device. You can still stream without it. If Android stops asking, allow music access in App settings.',
              retryLabel: 'Grant & rescan',
              onRetry: () => _rescan(requestAgain: true),
            );
          }
          if (result.songs.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.library_music_outlined,
                        color: Colors.white38, size: 56),
                    const SizedBox(height: 12),
                    const Text(
                      'No local audio files found on this device',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 15),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _rescan,
                      child: const Text('Scan again'),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.builder(
            itemCount: result.songs.length,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 160),
            itemBuilder: (_, index) => SongTile(
              song: result.songs[index],
              playerManager: _player,
              showPlayingIndicator: false,
              onPlay: () => _player.playSong(result.songs[index],
                  queue: result.songs, queueTitle: 'Local Music'),
            ),
          );
        },
      ),
    );
  }
}

class PlaylistDetailScreen extends StatelessWidget {
  final String playlistId;

  const PlaylistDetailScreen({super.key, required this.playlistId});

  @override
  Widget build(BuildContext context) {
    final playerManager = PlayerManager();

    final prefs = AppPreferences.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([playerManager, prefs]),
      builder: (context, _) {
        final pl = playerManager.playlists.firstWhere(
          (p) => p.id == playlistId,
          orElse: () => UserPlaylist(
            id: playlistId,
            name: 'Playlist',
            createdAt: DateTime.now(),
          ),
        );
        final tracks = pl.songs
            .where((song) => song.isYouTubeMusic || song.isLocalDevice)
            .toList();

        void play(Song song) {
          Navigator.pop(context);
          playerManager.playSong(song,
              queue: tracks, queueTitle: pl.name,
              origin: PlaybackOrigin(OriginType.playlist, pl.id));
        }
        final wideCover = prefs.fullScreenPageArtwork;
        return Scaffold(
          backgroundColor: SoulPalette.page(context),
          appBar: AppBar(
            title: Text(pl.name, style: const TextStyle(color: Colors.white)),
            backgroundColor: SoulPalette.page(context),
          ),
          body: tracks.isEmpty
              ? const Center(
                  child: Text(
                    'Empty playlist — tap ⋮ on any song to add tracks!',
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              : ListView.builder(
                  itemCount: tracks.length + (wideCover ? 1 : 0) + 1,
                  padding: EdgeInsets.symmetric(
                    horizontal: wideCover ? 0 : 12, vertical: wideCover ? 0 : 12,
                  ),
                  itemBuilder: (context, row) {
                    if (wideCover && row == 0) {
                      return PageCoverArt(
                        url: tracks.map((song) => song.imageUrl)
                            .firstWhere((url) => url.isNotEmpty, orElse: () => ''),
                        seed: pl.id,
                        fallbackIcon: Icons.queue_music_rounded,
                      );
                    }
                    final offset = wideCover ? 1 : 0;
                    if (row == offset) {
                      return ListTile(
                        leading: const Icon(Icons.play_arrow_rounded),
                        title: const Text('Play all'),
                        onTap: () => play(tracks.first),
                      );
                    }
                    final song = tracks[row - offset - 1];
                    final tile = SongTile(
                      song: song,
                      onPlay: () => play(song),
                      playerManager: playerManager,
                      onRemove: () =>
                          playerManager.removeSongFromPlaylist(pl.id, song),
                    );
                    return wideCover
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: tile,
                          )
                        : tile;
                  },
                ),
        );
      },
    );
  }
}
