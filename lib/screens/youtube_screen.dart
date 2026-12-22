import '../widgets/track_actions.dart';
import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import '../services/lyrics_service.dart';
import '../services/music_request_order.dart';
import '../models/playback_origin.dart';
import '../services/app_haptics.dart';
import '../widgets/lyrics_credit.dart';
import 'catalog_screen.dart';
import '../services/listening_context.dart';
import '../services/player_manager.dart';
import '../widgets/humming_search_dialog.dart';
import '../services/youtube_api_service.dart';
import '../widgets/playlist_picker.dart';
import '../widgets/design_effects.dart';
import '../widgets/soulstream_logo.dart';
import '../widgets/sweet_buttons.dart';
import '../widgets/timed_lyric_text.dart';

class YouTubeScreen extends StatefulWidget {
  const YouTubeScreen({
    super.key, this.searchRequest, this.searchFocus, this.onBack, this.api,
  });

  final ValueNotifier<String?>? searchRequest;
  final FocusNode? searchFocus;
  final VoidCallback? onBack;
  final YouTubeApiService? api;

  @override
  State<YouTubeScreen> createState() => YouTubeScreenState();
}

class YouTubeScreenState extends State<YouTubeScreen> {
  late final YouTubeApiService _apiService = widget.api ?? YouTubeApiService();
  final _localFocus = FocusNode();
  FocusNode get _focus => widget.searchFocus ?? _localFocus;
  bool _expanded = false;
  bool _focusAfterExpand = false;
  String _resultQuery = '';

  void expandSearch() {
    if (_expanded) {
      _focus.requestFocus();
      return;
    }
    _focusAfterExpand = true;
    setState(() => _expanded = true);
  }

  void _finishExpansion() {
    if (!mounted || !_expanded || !_focusAfterExpand) return;
    _focusAfterExpand = false;
    _focus.requestFocus();
  }

  bool dismissKeyboard() {
    // The outer Scaffold can consume the IME inset before it reaches Search.
    final visible = _focusAfterExpand || View.of(context).viewInsets.bottom > 0;
    _focusAfterExpand = false;
    _focus.unfocus();
    return visible;
  }

  void _collapseInput() {
    dismissKeyboard();
    setState(() => _expanded = false);
  }

  void returnToResults(PlaybackOrigin source) {
    final mode = SoulSearchMode.values.asNameMap()[source.mode];
    if (mode == null) return;
    dismissKeyboard();
    final reuse = _resultQuery == source.id && _searchMode == mode &&
        _directory == null && (_results.isNotEmpty || _trackSuggestions.isNotEmpty);
    setState(() {
      _expanded = true;
      _inputController.text = source.id;
      _searchMode = mode;
      _directory = null;
    });
    if (!reuse) unawaited(_handleSubmit(source.id));
  }

  final LyricsService _lyricsService = LyricsService();
  final PlayerManager _playerManager = PlayerManager();
  final TextEditingController _inputController = TextEditingController();

  YoutubePlayerController? _ytController;
  Stream<YoutubeVideoState>? _videoStateStream;

  String _backendUrl = '';
  AppLifecycleListener? _webLifecycle;
  bool _isSearching = false;
  bool _showSuggestions = false;
  int _searchVersion = 0;
  bool _showLyrics = false;
  bool _isLoadingLyrics = false;
  bool _hasSearchError = false;
  String? _statusMessage;
  SoulSearchMode _searchMode = SoulSearchMode.song;
  CatalogKind? _directory;
  List<CatalogEntry> _entries = [];
  Timer? _searchDebounce;

  Future<void> _loadEntries(String query, int version) async {
    final kind = _directory;
    try {
      final items = await _apiService.searchEntries(query, kind ?? CatalogKind.artist);
      if (!mounted || version != _searchVersion) return;
      setState(() {
        _entries = kind == null ? items.take(3).toList() : items;
        if (kind != null) {
          _isSearching = false;
          _statusMessage = items.isEmpty ? 'No matches found.' : null;
        } else if (items.isNotEmpty && _results.isEmpty) {
          _statusMessage = null;
          _hasSearchError = false;
        }
      });
    } catch (_) {
      if (!mounted || version != _searchVersion || kind == null) return;
      setState(() {
        _isSearching = false;
        _hasSearchError = true;
        _statusMessage = 'Could not load results.';
      });
    }
  }

  Widget _filter(String label, SoulSearchMode mode, [CatalogKind? kind]) =>
      Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(
        showCheckmark: false,
        selected: _searchMode == mode && _directory == kind,
        label: Text(label),
        onSelected: (_) => _chooseMode(mode, kind),
      ));
  YouTubeVideoItem? _activeVideo;
  List<String> _querySuggestions = [];
  List<YouTubeVideoItem> _trackSuggestions = [];
  List<YouTubeVideoItem> _results = [];
  LyricsResult _lyrics = const LyricsResult();

  @override
  void initState() {
    super.initState();
    _playerManager.addListener(_onPlayerManagerChanged);
    widget.searchRequest?.addListener(_onSearchRequest);
    _loadStoredSettings();
    if (kIsWeb) {
      _webLifecycle = AppLifecycleListener(
        onStateChange: (state) {
          if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused ||
              state == AppLifecycleState.detached) pauseVisibleWebVideo();
        },
      );
    }
    if (kIsWeb) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onPlayerManagerChanged();
    });
  }

  void _chooseMode(SoulSearchMode mode, [CatalogKind? kind]) {
    if (mode == _searchMode && kind == _directory) return;
    _searchDebounce?.cancel();
    _searchVersion++;
    setState(() {
      _searchMode = mode;
      _directory = kind;
      _querySuggestions = [];
      _trackSuggestions = [];
      _isSearching = false;
      _showSuggestions = false;
      _statusMessage = null;
      _hasSearchError = false;
      _results = [];
      _entries = [];
    });
    if (mode == SoulSearchMode.song && _inputController.text.trim().isNotEmpty) {
      _onQueryChanged(_inputController.text);
    } else {
      expandSearch();
    }
  }

  YoutubePlayerController _ensureYtController() {
    final existing = _ytController;
    if (existing != null) return existing;
    final created = YoutubePlayerController(
      params: const YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: true,
        enableCaption: true,
      ),
    );
    _ytController = created;
    _videoStateStream = created.videoStateStream;
    return created;
  }

  @override
  void dispose() {
    _webLifecycle?.dispose();
    _lyricsService.cancel();
    _searchDebounce?.cancel();
    widget.searchRequest?.removeListener(_onSearchRequest);
    _playerManager.removeListener(_onPlayerManagerChanged);
    _localFocus.dispose();
    _inputController.dispose();
    _ytController?.close();
    super.dispose();
  }

  void openBrowserVideoLink(String videoId) {
    if (!kIsWeb) return;
    final link = 'https://www.youtube.com/watch?v=$videoId';
    setState(() {
      _expanded = true;
      _directory = null;
      _searchMode = SoulSearchMode.song;
      _inputController.text = link;
    });
    unawaited(_handleSubmit(link, direct: true));
  }

  void _onSearchRequest() {
    final query = widget.searchRequest?.value;
    if (query == null) return;
    _expanded = true;
    _directory = null;
    _searchMode = SoulSearchMode.song;
    _inputController.text = query;
    _handleSubmit(query);
  }

  void pauseVisibleWebVideo() {
    if (kIsWeb) {
      final controller = _ytController;
      if (controller != null) unawaited(controller.pauseVideo().catchError((Object _) {}));
    }
  }

  void _onPlayerManagerChanged() {
    final requested = _playerManager.requestedYouTubeSong;
    if (requested != null && requested.isYouTube && mounted) {
      _playerManager.clearYouTubeRequest();
      final item = YouTubeVideoItem.fromSong(requested);
      if (item.isBlockedByCatalogPolicy) return;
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
    if (item.isBlockedByCatalogPolicy) return;
    if (_playerManager.isPlaying) {
      await _playerManager.togglePlayPause();
    }
    if (!mounted) return;
    if (recordInHistory) {
      _playerManager.recordYouTubePlay(item.toSong());
    }

    final ytController = _ensureYtController();
    setState(() {
      _activeVideo = item;
      _lyrics = const LyricsResult();
      _isLoadingLyrics = !kIsWeb;
    });

    if (kIsWeb) {
      // Keep official YouTube controls/branding and require a visible manual
      // Play action. Do not load extracted audio or start hidden playback.
      try {
        await ytController.cueVideoById(videoId: item.videoId);
      } catch (_) {
        if (mounted) setState(() => _statusMessage = 'Official player unavailable. Open this video on YouTube.');
      }
      return;
    }
    await ytController.loadVideoById(videoId: item.videoId);

    if (!mounted || _activeVideo?.videoId != item.videoId) return;
    final lyrics = await _lyricsService.fetchLyrics(
      videoId: item.videoId, album: item.album, duration: item.duration,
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

  void _onQueryChanged(String raw) {
    _searchDebounce?.cancel();
    final input = raw.trim();
    if (input.isEmpty) {
      _resultQuery = '';
      _searchVersion++;
      setState(() {
        _isSearching = false;
        _showSuggestions = false;
        _querySuggestions = [];
        _trackSuggestions = [];
        _results = [];
        _entries = [];
        _hasSearchError = false;
        _statusMessage = null;
      });
      return;
    }

    final version = ++_searchVersion;
    if (_searchMode != SoulSearchMode.song) {
      if (_isSearching) setState(() => _isSearching = false);
      return;
    }
    setState(() {
      _entries = [];
      _querySuggestions = [];
      _trackSuggestions = [];
      _results = [];
      _showSuggestions = _directory == null;
      _showLyrics = false;
      _isSearching = true;
      _hasSearchError = false;
      _statusMessage = null;
    });

    if (kIsWeb) {
      setState(() => _isSearching = false);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 280), () async {
      if (_directory != null) {
        await _loadEntries(input, version);
        return;
      }
      if (input.length > 1) unawaited(_loadEntries(input, version));
      publishSongSearch<YouTubeSearchResult, YouTubeSuggestionsResult>(
        searchSongs: () => _apiService.searchCatalog(input),
        searchSuggestions: () => _apiService.searchSuggestions(input),
        isCurrent: () => mounted && version == _searchVersion,
        onSongs: (result) {
          setState(() {
            _isSearching = false;
            _resultQuery = input;
            _results = result.items;
            _hasSearchError =
                result.items.isEmpty && _entries.isEmpty && result.error != null;
            _statusMessage = _hasSearchError ? ErrorHumor.nextFeedLine() : null;
          });
        },
        onSuggestions: (suggestions) {
          setState(() {
            _resultQuery = input;
            _querySuggestions = suggestions.queries;
            _trackSuggestions = suggestions.tracks;
          });
        },
      );
    });
  }

  Future<void> _handleSubmit(String rawInput, {bool direct = false}) async {
    _searchDebounce?.cancel();
    final input = rawInput.trim();
    if (input.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final version = ++_searchVersion;
    setState(() {
      _isSearching = true;
      _results = [];
      _trackSuggestions = [];
      _querySuggestions = [];
      _entries = [];
      _showSuggestions = false;
      _showLyrics = false;
      _hasSearchError = false;
      _statusMessage = null;
    });

    if (_directory != null) {
      await _loadEntries(input, version);
      return;
    }
    final mode = _searchMode;
    if (mode == SoulSearchMode.song) unawaited(_loadEntries(input, version));
    final listening = ListeningContext.instance;
    final artists = <String>{
      if (_playerManager.personalizedRecommendations) ...[
        ...listening.preferredArtists,
        for (final song in _playerManager.mostPlayedLovedSongs) song.artist,
      ],
    };
    final query = direct || mode == SoulSearchMode.song
        ? input
        : await listening.musicSearchQuery(input, mode, artists);
    if (!mounted || version != _searchVersion) return;
    var searchResult = await _apiService.searchCatalog(query);
    if (!direct && mode == SoulSearchMode.song && searchResult.items.isEmpty &&
        searchResult.error == null && mounted && version == _searchVersion) {
      final revised = await listening.musicSearchQuery(input, mode, artists);
      if (!mounted || version != _searchVersion) return;
      if (revised != input) searchResult = await _apiService.searchCatalog(revised);
    }
    if (!mounted || version != _searchVersion) return;

    setState(() {
      _isSearching = false;
      _resultQuery = input;
      _results = searchResult.items;
      _hasSearchError =
          searchResult.items.isEmpty && _entries.isEmpty && searchResult.error != null;
      _statusMessage = _hasSearchError
          ? (kIsWeb ? searchResult.error : ErrorHumor.nextFeedLine())
          : (searchResult.items.isEmpty && _entries.isEmpty ? 'No matching songs found.' : null);
    });
  }

  Future<void> _findByHumming() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final query = await showDialog<String>(
      context: context,
      builder: (_) => HummingSearchDialog(player: _playerManager),
    );
    if (!mounted || query == null) return;
    setState(() {
      _directory = null;
      _entries = [];
      _searchMode = SoulSearchMode.song;
      _inputController.text = query;
    });
    await _handleSubmit(query, direct: true);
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
    final keyboardOpen = View.of(context).viewInsets.bottom > 0;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text(
          'Search',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        backgroundColor: Colors.black,
        elevation: 0,
        leading: widget.onBack == null
            ? const Center(child: SoulStreamLogo(size: 32))
            : Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF18181D),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white12),
                ),
                child: BackButton(onPressed: () {
                  if (!dismissKeyboard()) widget.onBack?.call();
                }, color: Colors.white),
              ),
        actions: [
          if (!kIsWeb) IconButton(
            icon: const Icon(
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
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                child: LayoutBuilder(builder: (context, box) {
                  final reduced = MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
                  if (reduced && _focusAfterExpand) {
                    WidgetsBinding.instance.addPostFrameCallback((_) => _finishExpansion());
                  }
                  return Align(alignment: AlignmentDirectional.centerStart,
                    child: AnimatedContainer(
                      key: const ValueKey('search_width'),
                      duration: reduced ? Duration.zero : const Duration(milliseconds: 265),
                      curve: Curves.easeOutCubic,
                      width: _expanded ? box.maxWidth : 48,
                      height: 50,
                      onEnd: _finishExpansion,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999), color: const Color(0xff18181c)),
                      child: _expanded ? OverflowBox(
                        alignment: AlignmentDirectional.centerStart,
                        minWidth: box.maxWidth, maxWidth: box.maxWidth,
                        child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _inputController,
                  builder: (context, value, _) {
                    return TextField(
                      controller: _inputController,
                      focusNode: _focus,
                      style: const TextStyle(color: Colors.white),
                      textInputAction: TextInputAction.search,
                      onChanged: _onQueryChanged,
                      onSubmitted: _handleSubmit,
                      decoration: InputDecoration(
                        hintText: switch (_searchMode) {
                          SoulSearchMode.song => switch (_directory) {
                            CatalogKind.artist => 'Search artists',
                            CatalogKind.album => 'Search albums',
                            null => kIsWeb ? 'Songs or YouTube link' : 'Songs, artists and albums',
                          },
                          SoulSearchMode.activity => 'What are you doing?',
                          SoulSearchMode.mood => 'How are you feeling?',
                        },
                        hintStyle: const TextStyle(
                            color: Colors.white54, fontSize: 14),
                        prefixIcon: IconButton(
                          tooltip: 'Search',
                          icon: const Icon(Icons.search_rounded,
                              color: Colors.white70),
                          onPressed: () => _handleSubmit(value.text),
                        ),
                        suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (value.text.isNotEmpty)
                            IconButton(tooltip: 'Clear search', icon: const Icon(Icons.clear),
                              onPressed: () {
                                _inputController.clear();
                                _onQueryChanged('');
                                _focus.requestFocus();
                              })
                          else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                            IconButton(icon: const Icon(Icons.mic_none_rounded),
                              tooltip: 'Hum or sing a song', onPressed: _findByHumming),
                          IconButton(icon: const Icon(Icons.unfold_less_rounded),
                            tooltip: 'Collapse search', onPressed: _collapseInput),
                        ]),
                        filled: true,
                        fillColor: const Color(0xFF18181C),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                          borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.08)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                          borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.24)),
                        ),
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 12),
                      ),
                    );
                  },
                ),
                      ) : IconButton(
                        tooltip: 'Expand search',
                        onPressed: expandSearch,
                        icon: const Icon(Icons.search_rounded, color: Colors.white70),
                      ),
                    ),
                  );
                }),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    _filter('Songs', SoulSearchMode.song),
                    if (!kIsWeb) _filter('Artists', SoulSearchMode.song, CatalogKind.artist),
                    if (!kIsWeb) _filter('Albums', SoulSearchMode.song, CatalogKind.album),
                    _filter('Activity', SoulSearchMode.activity),
                    _filter('Mood', SoulSearchMode.mood),
                  ]),
                ),
              ),
              if (kIsWeb)
                const Padding(
                  padding: EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Text('YouTube • Browser playback uses the visible official video player. Paste a YouTube link or connect catalog search in Settings.',
                      style: TextStyle(color: Colors.white60, fontSize: 12)),
                ),
              if (_activeVideo != null && _ytController != null) ...[
                Offstage(
                  offstage: keyboardOpen && !kIsWeb,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: kIsWeb ? 500 : double.infinity),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: YoutubePlayer(
                          controller: _ytController!,
                          aspectRatio: kIsWeb ? 1.55 : 16 / 9,
                        ),
                      ),
                    )),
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
                      SweetHeartButton(
                        isFavorite: _playerManager.isFavorite(_activeVideo!.toSong()),
                        inactiveColor: Colors.white70,
                        onToggle: () =>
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
                if (_statusMessage != null && !_hasSearchError)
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
                if (_directory != null)
                  Expanded(child: _isSearching ? const Center(child: CircularProgressIndicator())
                      : _hasSearchError ? Center(child: TextButton(
                          onPressed: () => _handleSubmit(_inputController.text),
                          child: const Text('Retry search')))
                      : ListView(padding: const EdgeInsets.only(bottom: 185), children: [
                          if (_inputController.text.trim().isEmpty)
                            Center(child: Text(_directory == CatalogKind.artist ?
                                'Search for an artist' : 'Search for an album')),
                          for (final item in _entries) CatalogTile(item),
                        ]))
                else Expanded(
                  child: _isSearching && _entries.isEmpty && _results.isEmpty && _querySuggestions.isEmpty
                      ? const Center(
                          child: CircularProgressIndicator(color: Colors.redAccent),
                        )
                      : (_results.isEmpty && _entries.isEmpty &&
                              _querySuggestions.isEmpty &&
                              _trackSuggestions.isEmpty)
                          ? (_hasSearchError && _statusMessage != null
                              ? SoulStreamErrorState(
                                  message: _statusMessage!,
                                  onRetry: () =>
                                      _handleSubmit(_inputController.text),
                                )
                              : _playerManager.recentSearchPlays.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 28),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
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
                                          kIsWeb ? 'Type a song name and press Enter, or paste a YouTube link.' : 'Start typing for live YouTube Music suggestions & songs.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                              color: Colors.grey[400],
                                              fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : ListView(
                                  padding:
                                      const EdgeInsets.fromLTRB(12, 4, 12, 100),
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                          8, 6, 4, 8),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Text(
                                            'PLAYED FROM SEARCH',
                                            style: TextStyle(
                                              color: Colors.white54,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 1.0,
                                            ),
                                          ),
                                          TextButton(
                                            onPressed: _playerManager
                                                .clearSearchPlays,
                                            child: const Text(
                                              'Clear',
                                              style: TextStyle(
                                                  color: Colors.white54,
                                                  fontSize: 12),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    for (final song
                                        in _playerManager.recentSearchPlays)
                                      Container(
                                        margin:
                                            const EdgeInsets.only(bottom: 6),
                                        decoration: BoxDecoration(
                                          color:
                                              _playerManager.isCurrentSong(song)
                                                  ? Colors.white
                                                      .withValues(alpha: 0.1)
                                                  : const Color(0xFF141418),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                              color: Colors.white
                                                  .withValues(alpha: 0.06)),
                                        ),
                                        child: Material(
                                          type: MaterialType.transparency,
                                          child: ListTile(
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 8, vertical: 2),
                                            leading: ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              child: song.imageUrl
                                                      .startsWith('http')
                                                  ? Image.network(
                                                      song.imageUrl,
                                                      width: 52,
                                                      height: 52,
                                                      cacheWidth: 156,
                                                      cacheHeight: 156,
                                                      fit: BoxFit.cover,
                                                      errorBuilder:
                                                          (_, __, ___) =>
                                                              Container(
                                                        width: 52,
                                                        height: 52,
                                                        color: const Color(
                                                            0xFF18181D),
                                                        child: const Icon(
                                                            Icons
                                                                .music_note_rounded,
                                                            color:
                                                                Colors.white54),
                                                      ),
                                                    )
                                                  : Container(
                                                      width: 52,
                                                      height: 52,
                                                      color:
                                                          const Color(0xFF18181D),
                                                      child: const Icon(
                                                          Icons
                                                              .music_note_rounded,
                                                          color: Colors.white54),
                                                    ),
                                            ),
                                            title: Text(
                                              song.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            subtitle: Text(
                                              song.artist,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white54,
                                                fontSize: 12,
                                              ),
                                            ),
                                            trailing: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                SweetHeartButton(
                                                  compact: true,
                                                  size: 20,
                                                  isFavorite: _playerManager
                                                      .isFavorite(song),
                                                  inactiveColor: Colors.white54,
                                                  onToggle: () => _playerManager
                                                      .toggleFavorite(song),
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  icon: const Icon(
                                                    Icons.close_rounded,
                                                    color: Colors.white38,
                                                    size: 18,
                                                  ),
                                                  onPressed: () => _playerManager
                                                      .removeSearchPlay(song),
                                                ),
                                              ],
                                            ),
                                            onTap: () {
                                              FocusManager.instance.primaryFocus
                                                  ?.unfocus();
                                              _playerManager
                                                  .recordSearchPlay(song);
                                              _playerManager.playSong(song);
                                            },
                                          ),
                                        ),
                                      ),
                                  ],
                                ))
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 100),
                              children: [
                                if (_entries.isNotEmpty)
                                  CatalogTile(_entries.first),
                                if (_showSuggestions && _querySuggestions.isNotEmpty) ...[
                                  for (final suggestion in _querySuggestions.take(5))
                                    ListTile(
                                      dense: true,
                                      leading: const Icon(Icons.search_rounded,
                                          color: Colors.white60, size: 20),
                                      title: Text(
                                        suggestion,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white),
                                      ),
                                      trailing: IconButton(
                                        icon: const Icon(Icons.north_west,
                                            color: Colors.white54, size: 18),
                                        onPressed: () {
                                          _inputController.text = suggestion;
                                          _inputController.selection =
                                              TextSelection.fromPosition(
                                            TextPosition(offset: suggestion.length),
                                          );
                                          _onQueryChanged(suggestion);
                                        },
                                      ),
                                      onTap: () {
                                        _inputController.text = suggestion;
                                        _handleSubmit(suggestion);
                                      },
                                    ),
                                  const Divider(color: Colors.white12, height: 12),
                                ],
                                for (final item in (_results.isNotEmpty
                                    ? _results
                                    : _trackSuggestions))
                                  Builder(builder: (context) {
                                    final song = item.toSong();
                                    final isCurrent =
                                        _playerManager.isCurrentSong(song) ||
                                            _activeVideo?.videoId == item.videoId;

                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 6),
                                      decoration: BoxDecoration(
                                        color: isCurrent
                                            ? Colors.white.withValues(alpha: 0.1)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Material(
                                        type: MaterialType.transparency,
                                        child: ListTile(
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 8, vertical: 2),
                                          leading: ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            child: Image.network(
                                              item.defaultThumbnail,
                                              width: 52,
                                              height: 52,
                                              cacheWidth: 156,
                                              cacheHeight: 156,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  Container(
                                                width: 52,
                                                height: 52,
                                                color: const Color(0xFF18181D),
                                                child: const Icon(
                                                  Icons.music_note_rounded,
                                                  color: Colors.white54,
                                                ),
                                              ),
                                            ),
                                          ),
                                          title: Text(
                                            item.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: isCurrent
                                                  ? Colors.redAccent
                                                  : Colors.white,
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
                                          trailing: TrackActions(song: song),
                                          onTap: () {
                                            FocusManager.instance.primaryFocus
                                                ?.unfocus();
                                            _playerManager.recordSearchPlay(song);
                                            _playerManager.playSong(song, origin: _resultQuery.isEmpty
                                                ? null : PlaybackOrigin(OriginType.search, _resultQuery, mode: _searchMode.name));
                                          },
                                        ),
                                      ),
                                    );
                                  }),
                              ],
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
              LyricsCredit(_lyrics),
              if (_lyrics.isSynced && _videoStateStream != null)
                StreamBuilder<YoutubeVideoState>(
                  stream: _videoStateStream!,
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
