import 'package:flutter/material.dart';
import '../models/playlist.dart';
import '../services/player_manager.dart';
import '../widgets/song_tile.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  int _tab = 0; // 0: Favorites, 1: Playlists, 2: History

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
        title: const Text(
          'Your Library',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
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
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Favorites'), icon: Icon(Icons.favorite)),
                ButtonSegment(value: 1, label: Text('Playlists'), icon: Icon(Icons.queue_music)),
                ButtonSegment(value: 2, label: Text('History'), icon: Icon(Icons.history)),
              ],
              selected: {_tab},
              onSelectionChanged: (sel) => setState(() => _tab = sel.first),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: playerManager,
              builder: (context, _) {
                if (_tab == 0) {
                  return _buildSongList(
                    songs: playerManager.favorites,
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
                  songs: playerManager.history,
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

  Widget _buildSongList({
    required List songs,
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
          queue: List.from(songs),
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
              '${pl.songs.length} tracks',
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

        return Scaffold(
          backgroundColor: const Color(0xFF06060A),
          appBar: AppBar(
            title: Text(pl.name, style: const TextStyle(color: Colors.white)),
            backgroundColor: Colors.transparent,
            actions: [
              if (pl.songs.isNotEmpty)
                TextButton.icon(
                  onPressed: () => playerManager.playSong(pl.songs.first, queue: pl.songs),
                  icon: const Icon(Icons.play_arrow, color: Colors.deepPurpleAccent),
                  label: const Text('Play All'),
                ),
            ],
          ),
          body: pl.songs.isEmpty
              ? const Center(
                  child: Text(
                    'Empty playlist — tap ⋮ on any song to add tracks!',
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              : ListView.builder(
                  itemCount: pl.songs.length,
                  padding: const EdgeInsets.all(12),
                  itemBuilder: (context, index) {
                    final song = pl.songs[index];
                    return SongTile(
                      song: song,
                      queue: pl.songs,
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
