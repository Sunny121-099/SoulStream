import '../widgets/track_download_button.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import '../services/lyrics_service.dart';
import '../services/player_manager.dart';
import '../services/youtube_api_service.dart';
import '../widgets/playlist_picker.dart';
import '../widgets/soulstream_logo.dart';
import '../widgets/timed_lyric_text.dart';

class YouTubeScreen extends StatefulWidget {
  const YouTubeScreen({super.key, this.searchRequest, this.onBack});

  final ValueNotifier<String?>? searchRequest;
  final VoidCallback? onBack;

  @override
  State<YouTubeScreen> createState() => _YouTubeScreenState();
}

class _YouTubeScreenState extends State<YouTubeScreen> {
  final YouTubeApiService _apiService = YouTubeApiService();
  final LyricsService _lyricsService = LyricsService();
  final PlayerManager _playerManager = PlayerManager();
  final TextEditingController _inputController = TextEditingController();

  late final YoutubePlayerController _ytController;
  late final Stream<YoutubeVideoState> _videoStateStream;

  String _backendUrl = '';
  bool _isSearching = false;
  int _searchVersion = 0;
  bool _showLyrics = false;
  bool _isLoadingLyrics = false;
  String? _statusMessage;
  YouTubeVideoItem? _activeVideo;
  List<YouTubeVideoItem> _results = [];
  LyricsResult _lyrics = const LyricsResult();

  @override
  void initState() {
    super.initState();
    _ytController = YoutubePlayerController(
      params: const YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: true,
        enableCaption: true,
      ),
    );
    _videoStateStream = _ytController.videoStateStream;
    _playerManager.addListener(_onPlayerManagerChanged);
    widget.searchRequest?.addListener(_onSearchRequest);
    _loadStoredSettings();
  }

  @override
  void dispose() {
    widget.searchRequest?.removeListener(_onSearchRequest);
    _playerManager.removeListener(_onPlayerManagerChanged);
    _inputController.dispose();
    _ytController.close();
    super.dispose();
  }

  void _onSearchRequest() {
    final query = widget.searchRequest?.value;
    if (query == null) return;
    _inputController.text = query;
    _handleSubmit(query);
  }

  void _onPlayerManagerChanged() {
    final requested = _playerManager.requestedYouTubeSong;
    if (requested != null && requested.isYouTube && mounted) {
      _playerManager.clearYouTubeRequest();
      final item = YouTubeVideoItem.fromSong(requested);
      if (!_results.any((e) => e.videoId == item.videoId)) {
        setState(() => _results = [item, ..._results]);
      }
      _playVideo(item, recordInHistory: false);
    }
  }

  Future<void> _loadStoredSettings() async {
    final backend = await _apiService.loadBackendUrl();
    if (!mounted) return;
    setState(() {
      _backendUrl = backend;
    });
  }

  Future<void> _playVideo(
    YouTubeVideoItem item, {
    bool recordInHistory = true,
  }) async {
    if (_playerManager.isPlaying) {
      await _playerManager.togglePlayPause();
    }
    if (!mounted) return;
    if (recordInHistory) {
      _playerManager.recordYouTubePlay(item.toSong());
    }

    setState(() {
      _activeVideo = item;
      _lyrics = const LyricsResult();
      _isLoadingLyrics = _showLyrics;
    });

    await _ytController.loadVideoById(videoId: item.videoId);

    final lyrics = await _lyricsService.fetchLyrics(
      title: item.title,
      artist: item.channelTitle,
    );
    if (!mounted) return;
    if (_activeVideo?.videoId == item.videoId) {
      setState(() {
        _lyrics = lyrics;
        _isLoadingLyrics = false;
      });
    }
  }

  Future<void> _handleSubmit(String rawInput) async {
    final input = rawInput.trim();
    if (input.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final version = ++_searchVersion;
    setState(() {
      _isSearching = true;
      _showLyrics = false;
      _statusMessage = null;
    });

    final searchResult = await _apiService.searchCatalog(input);
    if (!mounted || version != _searchVersion) return;

    setState(() {
      _isSearching = false;
      _results = searchResult.items;
      _statusMessage = searchResult.error ??
          (searchResult.items.isEmpty ? 'No YouTube music results found.' : null);
    });
  }

  Future<void> _openInYouTubeMusic(YouTubeVideoItem item) async {
    final uri = Uri.https('music.youtube.com', '/watch', {'v': item.videoId});
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open YouTube Music.')),
    );
  }

  Future<void> _syncPlaylistToYouTube(YouTubeVideoItem item) async {
    if (_backendUrl.isEmpty) return;
    final nameController = TextEditingController(text: 'SoulStream Mix');
    final created = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xFF14141E),
        title: const Text(
          'Create & Save to YouTube Playlist',
          style: TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: nameController,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Playlist title...',
            hintStyle: TextStyle(color: Colors.grey[500]),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, nameController.text.trim()),
            child: const Text('Sync'),
          ),
        ],
      ),
    );
    nameController.dispose();

    if (created == null || created.isEmpty || !mounted) return;
    final playlistId = await _apiService.createBackendPlaylist(
      backendUrl: _backendUrl,
      title: created,
    );
    if (playlistId == null || playlistId.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not create playlist on backend (check OAuth setup).'),
          ),
        );
      }
      return;
    }
    final ok = await _apiService.addToBackendPlaylist(
      backendUrl: _backendUrl,
      playlistId: playlistId,
      videoId: item.videoId,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Synced "${item.title}" to YouTube playlist "$created"'
                : 'Created playlist, but adding video failed.',
          ),
        ),
      );
    }
  }

  void _openSettingsDialog() {
    final backendController = TextEditingController(text: _backendUrl);
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xFF14141E),
        title: const Text(
          'YouTube Music Playlist Settings',
          style: TextStyle(color: Colors.white),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Optional Official FastAPI Backend URL (for OAuth playlists):',
                style: TextStyle(color: Colors.grey[300], fontSize: 12),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: backendController,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'http://10.0.2.2:8000',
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
        ),
        actions: [
          if (_backendUrl.isNotEmpty)
            TextButton(
              onPressed: () async {
                await _apiService.clearBackendUrl();
                if (!mounted || !dialogCtx.mounted) return;
                setState(() {
                  _backendUrl = '';
                });
                Navigator.pop(dialogCtx);
              },
              child: const Text('Clear All', style: TextStyle(color: Colors.redAccent)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final nextBackend = backendController.text.trim();
              await _apiService.saveBackendUrl(nextBackend);
              if (!mounted || !dialogCtx.mounted) return;
              setState(() {
                _backendUrl = nextBackend;
                _statusMessage = null;
              });
              Navigator.pop(dialogCtx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ).whenComplete(backendController.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      backgroundColor: const Color(0xFF06060A),
      appBar: AppBar(
        title: const Text(
          'Search',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: widget.onBack == null
            ? const Center(child: SoulStreamLogo(size: 32))
            : BackButton(onPressed: widget.onBack),
        actions: [
          IconButton(
            icon: Icon(
              Icons.settings_outlined,
              color: Colors.white70,
            ),
            tooltip: 'YouTube Music playlist settings',
            onPressed: _openSettingsDialog,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _playerManager,
        builder: (context, _) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _inputController,
                  builder: (context, value, _) {
                    return TextField(
                      controller: _inputController,
                      style: const TextStyle(color: Colors.white),
                      textInputAction: TextInputAction.search,
                      onSubmitted: _handleSubmit,
                      decoration: InputDecoration(
                        hintText: 'Search songs or artists',
                        hintStyle: TextStyle(color: Colors.grey[500], fontSize: 13),
                        prefixIcon: IconButton(
                          tooltip: 'Search',
                          icon: const Icon(Icons.search_rounded, color: Colors.white70),
                          onPressed: () => _handleSubmit(value.text),
                        ),
                        suffixIcon: value.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, color: Colors.grey),
                                onPressed: () {
                                  _inputController.clear();
                                  _searchVersion++;
                                  setState(() {
                                    _isSearching = false;
                                    _statusMessage = null;
                                    _results = [];
                                  });
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: Colors.grey[900],
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    );
                  },
                ),
              ),

              if (_activeVideo != null) ...[
                Offstage(
                  offstage: keyboardOpen,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: YoutubePlayer(
                        controller: _ytController,
                        aspectRatio: 16 / 9,
                      ),
                    ),
                  ),
                ),
                if (!keyboardOpen)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _activeVideo!.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              _activeVideo!.channelTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: Colors.grey[400], fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.open_in_new, color: Colors.white70),
                        tooltip: 'Open in YouTube Music',
                        onPressed: () => _openInYouTubeMusic(_activeVideo!),
                      ),
                      IconButton(
                        icon: Icon(
                          _playerManager.isFavorite(_activeVideo!.toSong())
                              ? Icons.favorite
                              : Icons.favorite_border,
                          color: _playerManager.isFavorite(_activeVideo!.toSong())
                              ? Colors.redAccent
                              : Colors.white70,
                        ),
                        tooltip: 'Save to Favorites',
                        onPressed: () =>
                            _playerManager.toggleFavorite(_activeVideo!.toSong()),
                      ),
                      IconButton(
                        icon: const Icon(Icons.playlist_add, color: Colors.white70),
                        tooltip: 'Add to Library Playlist',
                        onPressed: () => showPlaylistPicker(
                          context,
                          _playerManager,
                          _activeVideo!.toSong(),
                        ),
                      ),
                      if (_backendUrl.isNotEmpty)
                        IconButton(
                          icon: const Icon(Icons.cloud_upload_outlined, color: Colors.white70),
                          tooltip: 'Sync to YouTube Playlist via Backend',
                          onPressed: () => _syncPlaylistToYouTube(_activeVideo!),
                        ),
                      IconButton(
                        icon: Icon(
                          Icons.lyrics_outlined,
                          color: _showLyrics ? Colors.redAccent : Colors.white70,
                        ),
                        tooltip: _showLyrics ? 'Hide Lyrics' : 'Lyrics',
                        onPressed: () => setState(() => _showLyrics = !_showLyrics),
                      ),
                    ],
                  ),
                ),
              ],

              if (_showLyrics && _activeVideo != null)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    child: _buildLyricsCard(),
                  ),
                )
              else ...[
                if (_statusMessage != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, size: 16, color: Colors.amber[300]),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _statusMessage!,
                            style: TextStyle(color: Colors.amber[200], fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: _isSearching
                      ? const Center(
                          child: CircularProgressIndicator(color: Colors.redAccent),
                        )
                      : _results.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 28),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.smart_display_outlined,
                                      size: 64,
                                      color: Colors.grey[700],
                                    ),
                                    const SizedBox(height: 14),
                                    const Text(
                                      'Find a song',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Search the YouTube Music catalog.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: Colors.grey[400], fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.builder(
                              itemCount: _results.length,
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                              itemBuilder: (context, index) {
                                final item = _results[index];
                                final song = item.toSong();
                                final isCurrent = _playerManager.isCurrentSong(song) ||
                                    _activeVideo?.videoId == item.videoId;
                                final isFav = _playerManager.isFavorite(song);

                                return Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  decoration: BoxDecoration(
                                    color: isCurrent
                                        ? Colors.redAccent.withValues(alpha: 0.18)
                                        : Colors.grey.shade900.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(14),
                                    border: isCurrent
                                        ? Border.all(
                                            color: Colors.redAccent.withValues(alpha: 0.5),
                                          )
                                        : null,
                                  ),
                                  child: ListTile(
                                    leading: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Image.network(
                                        item.defaultThumbnail,
                                        width: 64,
                                        height: 48,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => Container(
                                          width: 64,
                                          height: 48,
                                          color: Colors.grey[800],
                                          child: const Icon(
                                            Icons.smart_display,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                    title: Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isCurrent ? Colors.redAccent : Colors.white,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    subtitle: Text(
                                      item.channelTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.grey[400],
                                        fontSize: 12,
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        TrackDownloadButton(song: song),
                                        IconButton(
                                          icon: Icon(
                                            isFav ? Icons.favorite : Icons.favorite_border,
                                            color: isFav ? Colors.redAccent : Colors.grey[500],
                                            size: 20,
                                          ),
                                          onPressed: () => _playerManager.toggleFavorite(song),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.playlist_add,
                                            color: Colors.white70,
                                            size: 20,
                                          ),
                                          onPressed: () => showPlaylistPicker(
                                            context,
                                            _playerManager,
                                            song,
                                          ),
                                        ),
                                      ],
                                    ),
                                    onTap: () => _playerManager.playSong(
                                      song,
                                      queue: _results.map((track) => track.toSong()).toList(),
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildLyricsCard() {
    if (_isLoadingLyrics) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.redAccent),
      );
    }
    if (_lyrics.isEmpty) {
      return Center(
        child: Text(
          'No lyrics found for this video.',
          style: TextStyle(color: Colors.grey[400]),
        ),
      );
    }
    final text = _lyrics.isSynced
        ? _lyrics.syncedLines.map((e) => e.text).join('\n')
        : _lyrics.plainLyrics;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_lyrics.isSynced)
                StreamBuilder<YoutubeVideoState>(
                  stream: _videoStateStream,
                  builder: (context, snapshot) {
                    final position = snapshot.data?.position ?? Duration.zero;
                    final index =
                        LyricsService.activeLineIndex(_lyrics.syncedLines, position);
                    if (index < 0) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: DefaultTextStyle(
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                        child: TimedLyricText(
                          line: _lyrics.syncedLines[index],
                          position: position,
                        ),
                      ),
                    );
                  },
                ),
              Expanded(
                child: SingleChildScrollView(
                  child: Text(
                    text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      height: 1.55,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
