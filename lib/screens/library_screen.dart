import 'package:flutter/material.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../services/app_haptics.dart';
import '../services/player_manager.dart';
import '../services/scrobble_service.dart';
import '../services/youtube_api_service.dart';
import '../services/youtube_music_auth.dart';
import '../widgets/song_tile.dart';
import 'explore_playlists_screen.dart';
import 'youtube_music_signin_screen.dart';
import 'downloads_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final ScrobbleService _scrobbleService = ScrobbleService();
  int _tab = 0;

  Future<void> _openScrobbleDialog() async {
    final existing = await _scrobbleService.loadToken();
    if (!mounted) return;
    final controller = TextEditingController(text: existing);

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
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
      builder: (dialogCtx) => AlertDialog(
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

  void _openPlaylist(BuildContext context, UserPlaylist playlist) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _PlaylistDetailScreen(playlistId: playlist.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playerManager = PlayerManager();

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          'Library',
          style: Theme.of(context).textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                color: Colors.white,
              ),
        ),
        centerTitle: false,
        backgroundColor: Colors.black,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.download_outlined, color: Colors.white),
            tooltip: 'Downloads',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const DownloadsScreen()),
            ),
          ),
          if (_tab == 1)
            IconButton(
              icon: const Icon(Icons.add, color: Colors.white),
              tooltip: 'Create Playlist',
              onPressed: () => _promptNewPlaylist(context, playerManager),
            ),
          ListenableBuilder(
            listenable: Listenable.merge([YouTubeMusicAuth(), playerManager]),
            builder: (context, _) {
              if (!YouTubeMusicAuth().isSignedIn) return const SizedBox.shrink();
              return IconButton(
                icon: playerManager.isSyncingLibrary
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.sync_rounded, color: Colors.white70),
                tooltip: 'Sync YouTube Music library',
                onPressed: playerManager.isSyncingLibrary
                    ? null
                    : playerManager.syncYouTubeLibrary,
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.tune_outlined, color: Colors.white70),
            tooltip: 'ListenBrainz Scrobbling',
            onPressed: _openScrobbleDialog,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFF16161B),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Row(
                children: [
                  _libraryTile(0, 'Liked', Icons.favorite_outline,
                      const Color(0xFF282832)),
                  const SizedBox(width: 4),
                  _libraryTile(1, 'Playlists', Icons.queue_music,
                      const Color(0xFF282832)),
                ],
              ),
            ),
          ),
          ListenableBuilder(
            listenable: YouTubeMusicAuth(),
            builder: (context, _) {
              if (YouTubeMusicAuth().isSignedIn) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF471B8A), Color(0xFFA02B4F)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Sign in to YouTube Music for personalized recommendations.',
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<bool>(
                            builder: (_) => const YouTubeMusicSignInScreen(),
                          ),
                        ),
                        child: const Text(
                          'Sign in',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: playerManager,
              builder: (context, _) {
                if (_tab == 0) {
                  return RefreshIndicator(
                    onRefresh: playerManager.syncYouTubeLibrary,
                    child: _buildSongList(
                      songs: playerManager.favorites
                          .where((song) => song.isYouTubeMusic)
                          .toList(),
                      emptyIcon: Icons.favorite_border,
                      emptyTitle: 'No favorite songs yet',
                      emptySubtitle: 'Heart tracks you love to save them here!',
                      playerManager: playerManager,
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: playerManager.syncYouTubeLibrary,
                  child: _buildPlaylistsTab(context, playerManager),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _libraryTile(int index, String label, IconData icon, Color color) {
    final selected = _tab == index;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              AppHaptics().tabTap();
              setState(() => _tab = index);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon,
                      color: selected ? Colors.white : Colors.white60,
                      size: 18),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? Colors.white : Colors.white60,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
  Widget _buildSongList({
    required List<Song> songs,
    required IconData emptyIcon,
    required String emptyTitle,
    required String emptySubtitle,
    required PlayerManager playerManager,
  }) {
    if (songs.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(emptyIcon, size: 64, color: Colors.grey[700]),
            const SizedBox(height: 16),
            Text(emptyTitle, style: const TextStyle(color: Colors.grey, fontSize: 16)),
            const SizedBox(height: 8),
            Text(emptySubtitle, style: TextStyle(color: Colors.grey[600], fontSize: 12)),
          ],
        ),
      );
    }

    return ListView.builder(
      itemCount: songs.length,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 165),
      itemBuilder: (context, index) {
        return SongTile(
          song: songs[index],
          queue: List<Song>.from(songs),
          playerManager: playerManager,
          showPlayingIndicator: false,
        );
      },
    );
  }

  Widget _buildPlaylistsTab(BuildContext context, PlayerManager playerManager) {
    final playlists = playerManager.playlists;
    final ytmPlaylists = playerManager.ytmPlaylists.where(
      (yt) => !playlists.any(
        (local) =>
            local.youtubePlaylistId == yt.id ||
            'VL${local.youtubePlaylistId}' == yt.id,
      ),
    ).toList();
    if (playlists.isEmpty && ytmPlaylists.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 360,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.queue_music, size: 64, color: Colors.grey[700]),
                  const SizedBox(height: 16),
                  const Text('No playlists yet', style: TextStyle(color: Colors.grey, fontSize: 16)),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _promptNewPlaylist(context, playerManager),
                    icon: const Icon(Icons.add),
                    label: const Text('Create Playlist'),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final totalCount = playlists.length + ytmPlaylists.length;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: totalCount,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 165),
      itemBuilder: (context, index) {
        if (index < playlists.length) {
          final pl = playlists[index];
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF141418),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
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
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${pl.songs.where((song) => song.isYouTubeMusic).length} tracks'
                '${pl.youtubePlaylistId.isNotEmpty ? ' • Synced with YouTube Music' : ''}',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, color: Colors.white54),
                onPressed: () => playerManager.deletePlaylist(pl.id),
              ),
              onTap: () => _openPlaylist(context, pl),
            ),
          );
        }

        final ytPl = ytmPlaylists[index - playlists.length];
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF141418),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: ListTile(
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ytPl.artwork.isNotEmpty
                  ? Image.network(
                      ytPl.artwork,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.square(
                        dimension: 48,
                        child: Icon(Icons.queue_music_rounded, color: Colors.white70),
                      ),
                    )
                  : Container(
                      width: 48,
                      height: 48,
                      color: const Color(0xFF22222A),
                      child: const Icon(Icons.queue_music_rounded, color: Colors.white70),
                    ),
            ),
            title: Text(
              ytPl.title,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              ytPl.subtitle.isNotEmpty
                  ? '${ytPl.subtitle} • YouTube Music'
                  : 'YouTube Music playlist',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PlaylistTracksScreen(
                  catalog: YouTubeApiService(),
                  playlist: ytPl,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlaylistDetailScreen extends StatelessWidget {
  final String playlistId;

  const _PlaylistDetailScreen({required this.playlistId});

  @override
  Widget build(BuildContext context) {
    final playerManager = PlayerManager();

    return ListenableBuilder(
      listenable: playerManager,
      builder: (context, _) {
        final pl = playerManager.playlists.firstWhere(
          (p) => p.id == playlistId,
          orElse: () => UserPlaylist(
            id: playlistId,
            name: 'Playlist',
            createdAt: DateTime.now(),
          ),
        );
        final tracks = pl.songs.where((song) => song.isYouTubeMusic).toList();

        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            title: Text(pl.name, style: const TextStyle(color: Colors.white)),
            backgroundColor: Colors.black,
          ),
          body: tracks.isEmpty
              ? const Center(
                  child: Text(
                    'Empty playlist — tap ⋮ on any song to add tracks!',
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              : ListView.builder(
                  itemCount: tracks.length,
                  padding: const EdgeInsets.all(12),
                  itemBuilder: (context, index) {
                    final song = tracks[index];
                    return SongTile(
                      song: song,
                      queue: tracks,
                      onPlay: () {
                        Navigator.pop(context);
                        playerManager.playSong(song, queue: tracks);
                      },
                      playerManager: playerManager,
                      onRemove: () => playerManager.removeSongFromPlaylist(pl.id, song),
                    );
                  },
                ),
        );
      },
    );
  }
}
