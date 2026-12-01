import 'package:flutter/material.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../services/player_manager.dart';
import '../services/scrobble_service.dart';
import '../widgets/song_tile.dart';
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
      backgroundColor: const Color(0xFF06060A),
      appBar: AppBar(
        title: Text(
          'Library',
          style: Theme.of(context)
              .textTheme
              .displaySmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        centerTitle: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.download_outlined),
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
          if (_tab == 2)
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined, color: Colors.white70),
              tooltip: 'Clear History',
              onPressed: playerManager.clearHistory,
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined, color: Colors.white70),
            tooltip: 'ListenBrainz Scrobbling',
            onPressed: _openScrobbleDialog,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _libraryTile(0, 'Liked', Icons.favorite_outline, const Color(0xFF71334C)),
                const SizedBox(width: 8),
                _libraryTile(1, 'Playlists', Icons.queue_music, const Color(0xFF443476)),
                const SizedBox(width: 8),
                _libraryTile(2, 'History', Icons.history, const Color(0xFF245767)),
              ],
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: playerManager,
              builder: (context, _) {
                if (_tab == 0) {
                  return _buildSongList(
                    songs: playerManager.favorites.where((song) => song.isYouTubeMusic).toList(),
                    emptyIcon: Icons.favorite_border,
                    emptyTitle: 'No favorite songs yet',
                    emptySubtitle: 'Heart tracks you love to save them here!',
                    playerManager: playerManager,
                  );
                }
                if (_tab == 1) {
                  return _buildPlaylistsTab(context, playerManager);
                }
                return _buildSongList(
                  songs: playerManager.history.where((song) => song.isYouTubeMusic).toList(),
                  emptyIcon: Icons.history,
                  emptyTitle: 'No listening history yet',
                  emptySubtitle: 'Tracks you play will show up here.',
                  playerManager: playerManager,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _libraryTile(int index, String label, IconData icon, Color color) {
    return Expanded(
      child: Semantics(
        selected: _tab == index,
        button: true,
        child: Material(
          color: _tab == index ? color : Color.alphaBlend(color.withValues(alpha: 0.55), const Color(0xFF191724)),
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => _tab = index),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                children: [
                  Icon(icon, color: Colors.white, size: 24),
                  const SizedBox(height: 5),
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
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
    if (playlists.isEmpty) {
      return Center(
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
      );
    }

    return ListView.builder(
      itemCount: playlists.length,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 165),
      itemBuilder: (context, index) {
        final pl = playlists[index];
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: Colors.grey.shade900.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(14),
          ),
          child: ListTile(
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.deepPurpleAccent.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.queue_music, color: Colors.deepPurpleAccent),
            ),
            title: Text(
              pl.name,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              '${pl.songs.where((song) => song.isYouTubeMusic).length} tracks',
              style: TextStyle(color: Colors.grey[400], fontSize: 12),
            ),
            trailing: IconButton(
              icon: Icon(Icons.delete_outline, color: Colors.grey[500]),
              onPressed: () => playerManager.deletePlaylist(pl.id),
            ),
            onTap: () => _openPlaylist(context, pl),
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
          backgroundColor: const Color(0xFF06060A),
          appBar: AppBar(
            title: Text(pl.name, style: const TextStyle(color: Colors.white)),
            backgroundColor: Colors.transparent,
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
