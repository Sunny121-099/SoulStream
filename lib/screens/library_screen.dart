import 'package:flutter/material.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../services/download_service.dart';
import '../services/local_audio_service.dart';
import '../services/player_manager.dart';
import '../services/scrobble_service.dart';
import '../widgets/song_tile.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final LocalAudioService _localAudioService = LocalAudioService();
  final ScrobbleService _scrobbleService = ScrobbleService();
  final DownloadService _downloadService = DownloadService();

  int _tab = 0; // 0: Favorites, 1: Playlists, 2: Local, 3: History
  bool _isScanningLocal = false;
  bool _localPermissionDenied = false;
  List<Song> _localSongs = [];

  Future<void> _scanLocalMusic() async {
    setState(() {
      _isScanningLocal = true;
      _localPermissionDenied = false;
    });
    final res = await _localAudioService.scanDeviceMusic();
    if (!mounted) return;
    setState(() {
      _localSongs = res.songs;
      _localPermissionDenied = res.permissionDenied;
      _isScanningLocal = false;
    });
  }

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
              icon: const Icon(Icons.refresh, color: Colors.white),
              tooltip: 'Rescan Local Music',
              onPressed: _scanLocalMusic,
            ),
          if (_tab == 3)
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
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('Likes'), icon: Icon(Icons.favorite, size: 16)),
                ButtonSegment(value: 1, label: Text('Lists'), icon: Icon(Icons.queue_music, size: 16)),
                ButtonSegment(value: 2, label: Text('Local'), icon: Icon(Icons.folder, size: 16)),
                ButtonSegment(value: 3, label: Text('History'), icon: Icon(Icons.history, size: 16)),
              ],
              selected: {_tab},
              onSelectionChanged: (sel) {
                final next = sel.first;
                setState(() => _tab = next);
                if (next == 2 && _localSongs.isEmpty && !_isScanningLocal) {
                  _scanLocalMusic();
                }
              },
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
                if (_tab == 2) {
                  return _buildLocalTab(playerManager);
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

  Widget _buildLocalTab(PlayerManager playerManager) {
    return ListenableBuilder(
      listenable: _downloadService,
      builder: (context, _) {
        final downloads = _downloadService.downloads;

        if (_isScanningLocal && downloads.isEmpty) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.deepPurpleAccent),
          );
        }

        if (_localSongs.isEmpty && downloads.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.library_music_outlined, size: 64, color: Colors.grey[700]),
                  const SizedBox(height: 16),
                  Text(
                    _localPermissionDenied
                        ? 'Audio permission denied'
                        : 'No offline downloads or device audio yet',
                    style: const TextStyle(color: Colors.grey, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Download Audius tracks via ⋮ or scan MP3, M4A, FLAC, and WAV files on your device.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _scanLocalMusic,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Scan Device Music'),
                  ),
                ],
              ),
            ),
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 165),
          children: [
            if (downloads.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Text(
                  'Downloaded Offline (${downloads.length})',
                  style: TextStyle(
                    color: Colors.grey[300],
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              ...downloads.map(
                (song) => SongTile(
                  song: song,
                  queue: downloads,
                  playerManager: playerManager,
                ),
              ),
              const SizedBox(height: 12),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: Text(
                    'Device Music (${_localSongs.length})',
                    style: TextStyle(
                      color: Colors.grey[300],
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _scanLocalMusic,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Rescan'),
                ),
              ],
            ),
            if (_isScanningLocal)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                  child: CircularProgressIndicator(color: Colors.deepPurpleAccent),
                ),
              )
            else
              ..._localSongs.map(
                (song) => SongTile(
                  song: song,
                  queue: _localSongs,
                  playerManager: playerManager,
                ),
              ),
          ],
        );
      },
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
