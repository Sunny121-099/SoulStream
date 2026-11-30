import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import '../services/lyrics_service.dart';
import '../services/player_manager.dart';
import '../services/youtube_api_service.dart';

class YouTubeScreen extends StatefulWidget {
  const YouTubeScreen({super.key});

  @override
  State<YouTubeScreen> createState() => _YouTubeScreenState();
}

class _YouTubeScreenState extends State<YouTubeScreen> {
  final YouTubeApiService _apiService = YouTubeApiService();
  final LyricsService _lyricsService = LyricsService();
  final TextEditingController _inputController = TextEditingController();

  late final YoutubePlayerController _ytController;

  String _apiKey = '';
  bool _isSearching = false;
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
    _loadStoredApiKey();
  }

  @override
  void dispose() {
    _inputController.dispose();
    _ytController.close();
    super.dispose();
  }

  Future<void> _loadStoredApiKey() async {
    final key = await _apiService.loadApiKey();
    if (!mounted) return;
    setState(() => _apiKey = key);
  }

  Future<void> _playVideo(YouTubeVideoItem item) async {
    final audioManager = PlayerManager();
    if (audioManager.isPlaying) {
      await audioManager.togglePlayPause();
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
    );
    if (!mounted) return;

    setState(() {
      _isSearching = false;
      _results = searchResult.items;
      _statusMessage = searchResult.error ??
          (searchResult.items.isEmpty ? 'No YouTube music results found.' : null);
    });
  }

  void _openApiKeyDialog() {
    final controller = TextEditingController(text: _apiKey);
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xFF14141E),
        title: const Text(
          'YouTube Data API v3 Key',
          style: TextStyle(color: Colors.white),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Optional for keyword search. Paste your Google Cloud YouTube Data API v3 key (saved only on this device). You can also paste any YouTube link directly without a key.',
              style: TextStyle(color: Colors.grey[400], fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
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
          ],
        ),
        actions: [
          if (_apiKey.isNotEmpty)
            TextButton(
              onPressed: () async {
                await _apiService.clearApiKey();
                if (!mounted || !dialogCtx.mounted) return;
                setState(() => _apiKey = '');
                Navigator.pop(dialogCtx);
              },
              child: const Text('Clear', style: TextStyle(color: Colors.redAccent)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final nextKey = controller.text.trim();
              await _apiService.saveApiKey(nextKey);
              if (!mounted || !dialogCtx.mounted) return;
              setState(() {
                _apiKey = nextKey;
                _statusMessage = null;
              });
              Navigator.pop(dialogCtx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  @override
  Widget build(BuildContext context) {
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
            icon: Icon(
              _apiKey.isNotEmpty ? Icons.vpn_key : Icons.vpn_key_outlined,
              color: _apiKey.isNotEmpty ? Colors.greenAccent : Colors.white70,
            ),
            tooltip: 'Configure YouTube Data API v3 Key',
            onPressed: _openApiKeyDialog,
          ),
        ],
      ),
      body: Column(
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
                    hintText: _apiKey.isNotEmpty
                        ? 'Search YouTube Music or paste YouTube URL...'
                        : 'Paste YouTube / YT Music link or video ID...',
                    hintStyle: TextStyle(color: Colors.grey[500], fontSize: 13),
                    prefixIcon: const Icon(Icons.play_circle_outline, color: Colors.redAccent),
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
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 4),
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
                  TextButton.icon(
                    onPressed: () => setState(() => _showLyrics = !_showLyrics),
                    icon: Icon(
                      Icons.lyrics_outlined,
                      size: 18,
                      color: _showLyrics ? Colors.redAccent : Colors.white70,
                    ),
                    label: Text(
                      _showLyrics ? 'Hide Lyrics' : 'Lyrics',
                      style: TextStyle(
                        color: _showLyrics ? Colors.redAccent : Colors.white70,
                      ),
                    ),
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
                                  'Paste any YouTube or YouTube Music link above to play immediately, or tap the key icon to add your YouTube Data API v3 key for search.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.grey[400], fontSize: 13),
                                ),
                                const SizedBox(height: 16),
                                OutlinedButton.icon(
                                  onPressed: _openApiKeyDialog,
                                  icon: const Icon(Icons.vpn_key_outlined),
                                  label: Text(
                                    _apiKey.isNotEmpty
                                        ? 'Update YouTube API Key'
                                        : 'Set YouTube Data API v3 Key',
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
                            final isCurrent = _activeVideo?.videoId == item.videoId;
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
                                  style: TextStyle(color: Colors.grey[400], fontSize: 12),
                                ),
                                trailing: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white70,
                                ),
                                onTap: () => _playVideo(item),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ],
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
