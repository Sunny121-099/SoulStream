import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import '../services/lyrics_service.dart';
import '../services/player_manager.dart';
import '../services/youtube_api_service.dart';
import '../services/youtube_extraction_service.dart';
import '../widgets/playlist_picker.dart';

class YouTubeScreen extends StatefulWidget {
  const YouTubeScreen({super.key});

  @override
  State<YouTubeScreen> createState() => _YouTubeScreenState();
}

class _YouTubeScreenState extends State<YouTubeScreen> {
  final YouTubeApiService _apiService = YouTubeApiService();
  final YouTubeExtractionService _extractionService = YouTubeExtractionService();
  final LyricsService _lyricsService = LyricsService();
  final PlayerManager _playerManager = PlayerManager();
  final TextEditingController _inputController = TextEditingController();

  late final YoutubePlayerController _ytController;

  String _apiKey = '';
  String _backendUrl = '';
  bool _isSearching = false;
  bool _isExtractingAudio = false;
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
    _playerManager.addListener(_onPlayerManagerChanged);
    _loadStoredSettings();
  }

  @override
  void dispose() {
    _playerManager.removeListener(_onPlayerManagerChanged);
    _inputController.dispose();
    _ytController.close();
    _extractionService.dispose();
    super.dispose();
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
    final key = await _apiService.loadApiKey();
    final backend = await _apiService.loadBackendUrl();
    if (!mounted) return;
    setState(() {
      _apiKey = key;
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

  Future<void> _extractAndPlayAudio() async {
    final item = _activeVideo;
    if (item == null || _isExtractingAudio) return;
    setState(() => _isExtractingAudio = true);
    try {
      await _ytController.pauseVideo();
      final extracted = await _extractionService.extractAudio(
        videoId: item.videoId, title: item.title,
        artist: item.channelTitle, imageUrl: item.defaultThumbnail,
      );
      await _playerManager.playSong(extracted.song);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Playing extracted audio via ${extracted.engine}')),
        );
      }
    } catch (error) {
      await _ytController.playVideo();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Audio extraction failed: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _isExtractingAudio = false);
    }
  }
  Future<void> _handleSubmit(String rawInput) async {
    final input = rawInput.trim();
    if (input.isEmpty) return;

    final videoId = YouTubeApiService.extractVideoId(input);
    if (videoId != null) {
      setState(() {
        _isSearching = true;
        _statusMessage = null;
      });
      final item = await _apiService.fetchOEmbedMetadata(videoId);
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        if (!_results.any((e) => e.videoId == item.videoId)) {
          _results = [item, ..._results];
        }
      });
      await _playVideo(item);
      return;
    }

    setState(() {
      _isSearching = true;
      _statusMessage = null;
    });

    final searchResult = await _apiService.searchMusicVideos(
      query: input,
      apiKey: _apiKey,
      backendUrl: _backendUrl,
    );
    if (!mounted) return;

    setState(() {
      _isSearching = false;
      _results = searchResult.items;
      _statusMessage = searchResult.error ??
          (searchResult.items.isEmpty ? 'No YouTube music results found.' : null);
    });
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
    final keyController = TextEditingController(text: _apiKey);
    final backendController = TextEditingController(text: _backendUrl);
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xFF14141E),
        title: const Text(
          'YouTube Search Settings',
          style: TextStyle(color: Colors.white),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'YouTube Data API v3 Key (stored only on this device):',
                style: TextStyle(color: Colors.grey[300], fontSize: 12),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: keyController,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'AIza...',
                  hintStyle: TextStyle(color: Colors.grey[600]),
                  filled: true,
                  fillColor: Colors.grey[900],
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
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
          if (_apiKey.isNotEmpty || _backendUrl.isNotEmpty)
            TextButton(
              onPressed: () async {
                await _apiService.clearApiKey();
                await _apiService.clearBackendUrl();
                if (!mounted || !dialogCtx.mounted) return;
                setState(() {
                  _apiKey = '';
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
              final nextKey = keyController.text.trim();
              final nextBackend = backendController.text.trim();
              await _apiService.saveApiKey(nextKey);
              await _apiService.saveBackendUrl(nextBackend);
              if (!mounted || !dialogCtx.mounted) return;
              setState(() {
                _apiKey = nextKey;
                _backendUrl = nextBackend;
                _statusMessage = null;
              });
              Navigator.pop(dialogCtx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ).whenComplete(() {
      keyController.dispose();
      backendController.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasSearchSource = _apiKey.isNotEmpty || _backendUrl.isNotEmpty;

    return Scaffold(
      backgroundColor: const Color(0xFF06060A),
      appBar: AppBar(
        title: const Text(
          'YouTube Player',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 12),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.45)),
            ),
            child: const Center(
              child: Text(
                'Official IFrame',
                style: TextStyle(
                  color: Colors.redAccent,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.info_outline, color: Colors.white70),
            tooltip: 'Open-source license',
            onPressed: () => showAboutDialog(
              context: context,
              applicationName: 'SoulStream',
              applicationLegalese: 'Copyright (C) SoulStream contributors. Licensed under the GNU General Public License version 3. This program comes with ABSOLUTELY NO WARRANTY. You may redistribute and modify it under the terms of GPL-3.0. See the LICENSE file in the source repository.',
              children: const [
                SizedBox(height: 8),
                Text('Includes NewPipeExtractor and InnerTubeX (GPL-3.0) and youtube_explode_dart (BSD-3-Clause). See THIRD_PARTY_NOTICES.md for details.'),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              hasSearchSource ? Icons.vpn_key : Icons.vpn_key_outlined,
              color: hasSearchSource ? Colors.greenAccent : Colors.white70,
            ),
            tooltip: 'Configure YouTube API Key or Backend URL',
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
                        hintText: hasSearchSource
                            ? 'Search YouTube Music or paste YouTube URL...'
                            : 'Paste YouTube / YT Music link or video ID...',
                        hintStyle: TextStyle(color: Colors.grey[500], fontSize: 13),
                        prefixIcon:
                            const Icon(Icons.play_circle_outline, color: Colors.redAccent),
                        suffixIcon: value.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, color: Colors.grey),
                                onPressed: () => _inputController.clear(),
                              )
                            : IconButton(
                                icon: const Icon(Icons.arrow_forward, color: Colors.white70),
                                onPressed: () => _handleSubmit(_inputController.text),
                              ),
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
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: YoutubePlayer(
                      controller: _ytController,
                      aspectRatio: 16 / 9,
                    ),
                  ),
                ),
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
                        icon: _isExtractingAudio
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.greenAccent))
                            : const Icon(Icons.graphic_eq, color: Colors.greenAccent),
                        tooltip: 'Extract audio and play in SoulStream',
                        onPressed: _isExtractingAudio ? null : _extractAndPlayAudio,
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
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 165),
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
                                      'Compliant YouTube IFrame Player',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Paste any YouTube or YouTube Music link above to play immediately and save to Library playlists, or configure an API key / FastAPI backend.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: Colors.grey[400], fontSize: 13),
                                    ),
                                    const SizedBox(height: 16),
                                    OutlinedButton.icon(
                                      onPressed: _openSettingsDialog,
                                      icon: const Icon(Icons.vpn_key_outlined),
                                      label: Text(
                                        hasSearchSource
                                            ? 'Update YouTube Settings'
                                            : 'Configure API Key / Backend',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.builder(
                              itemCount: _results.length,
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 165),
                              itemBuilder: (context, index) {
                                final item = _results[index];
                                final song = item.toSong();
                                final isCurrent = _activeVideo?.videoId == item.videoId;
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
                                    onTap: () => _playVideo(item),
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
          'No lyrics found on LRCLIB for this video.',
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
      ),
    );
  }
}
