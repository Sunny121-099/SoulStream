import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:just_audio/just_audio.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../models/playback_origin.dart';
import 'ai_catalog_policy.dart';
import 'analytics_events.dart';
import 'analytics_runtime.dart';
import 'app_preferences.dart';
import 'weak_network_budget.dart';
import 'artwork_palette.dart';
import 'audio_sources.dart';
import 'diagnostics.dart';
import 'download_service.dart';
import 'download_lyrics_store.dart';
import 'lyrics_service.dart';
import 'lyrics_meaning.dart';
import 'music_request_order.dart';
import 'playback_cache.dart';
import 'playback_artwork.dart';
import 'playback_engine_config.dart';
import 'recommendation_filter.dart';
import 'disliked_tracks.dart';
import 'session_discovery.dart';
import 'list_autoplay_session.dart';
import 'scrobble_service.dart';
import 'usage_tracker.dart';
import 'youtube_api_service.dart';
import 'youtube_music_auth.dart';
import 'youtube_history_sync.dart';
import 'liked_song_identity.dart';
import 'youtube_public_client.dart' show normalizationGain, ResolvedAudio, resolveYouTubeUpgradeFormats;
import 'lossless_upgrade.dart';
import 'higher_lossy_upgrade.dart';
import 'manual_quality_upgrade.dart';
import '../widgets/design_effects.dart';

enum LoopModeOption { off, all, one }

class PlayerManager extends ChangeNotifier {
  static final PlayerManager _instance = PlayerManager._internal();
  factory PlayerManager() => _instance;

  static AudioPlayer _createAudioPlayer() => AudioPlayer(
        handleInterruptions: false,
        audioLoadConfiguration: const AudioLoadConfiguration(
          androidLoadControl: AndroidLoadControl(
            bufferForPlaybackDuration: Duration(milliseconds: 1000),
            // Keep compressed samples on this Media3 source only. The sample
            // queue checks the actual retained range on each seek and falls
            // back to loading gaps. This never writes to the downloads cache.
            backBufferDuration: Duration(seconds: 45),
          ),
        ),
      );

  AudioPlayer _audioPlayer = _createAudioPlayer();
  AudioPlayer? _fadeOutPlayer;
  final _playerListeners = <StreamSubscription<dynamic>>[];
  final _audioSubscriptions = <StreamSubscription<dynamic>>[];
  final _audioInterruptions = <String>{};
  int? _resumeAfterInterruption;
  double? _volumeBeforeDuck;
  final LyricsService _lyricsService = LyricsService();
  final ScrobbleService _scrobbleService = ScrobbleService();
  int? _streamBitrate;
  String? _streamCodec;
  int? get streamBitrate => higherLossy.bitrate ?? _streamBitrate;
  set streamBitrate(int? value) => _streamBitrate = value;
  String? get streamCodec => higherLossy.codec ?? _streamCodec;
  set streamCodec(String? value) => _streamCodec = value;
  String? streamSource;
  int? streamBitDepth;
  int? streamSampleRate;

  final DownloadService _downloadService = DownloadService();
  final _playbackCache = PlaybackCache.instance;
  Uri? _cachedSource;
  String? _readySeekVariant;
  bool _localSeekable = false;

  bool get _entireTrackAvailable =>
      _localSeekable ||
      (_readySeekVariant != null && _playbackCache.limitMb > 0);

  void _publishBuffered(Duration nativePosition) {
    _buffered.value = _entireTrackAvailable && _duration > Duration.zero
        ? _duration
        : nativePosition;
  }

  void _cacheSettingsChanged() {
    if (_playbackCache.limitMb == 0 && _readySeekVariant != null) {
      _readySeekVariant = null;
      if (_cachedSource == null) _playbackCache.keepInUse(null);
    }
    if (_hasLoadedTrack) _publishBuffered(_audioPlayer.bufferedPosition);
  }

  Future<void> _cacheForCurrentSeek(
      Song song, String variant, ProviderAudio audio, int request) async {
    await _playbackCache.remember(song, variant, audio);
    if (request != _playbackRequest || !_hasLoadedTrack) return;
    final cached = await _playbackCache.find(song, variant);
    if (request != _playbackRequest || !_hasLoadedTrack ||
        cached == null || _playbackCache.limitMb == 0) {
      return;
    }
    // Keep the verified full recording available while the current stream plays.
    _playbackCache.keepInUse(cached.uri);
    _readySeekVariant = variant;
    _publishBuffered(_audioPlayer.bufferedPosition);
  }
  bool _downloadsReady = false;
  bool _playingDownload = false;
  bool _audioSourcesReady = false;
  AudioQuality? _loadedStreamQuality;
  Duration? _resumePosition;
  final _checkpointClock = Stopwatch()..start();
  Future<void> _checkpointWrite = Future.value();
  late final AppLifecycleListener _playbackLifecycle;
  final YouTubeApiService _youtube;
  final _shuffleCycle = ShuffleCycle();
  final _listAutoPlay = ListAutoPlaySession();
  final _autoPlayBudget = AutoPlayAttemptBudget();
  final _pinnedNext = Set<Song>.identity();
  final _discovery = SessionDiscovery();
  bool _sought = false;
  List<YouTubeVideoItem> _radioReserve = const [];

  void _clearRadioMemory() {
    _discovery.reset();
    _radioReserve = const [];
  }

  void _newSession() {
    _clearRadioMemory();
    _shuffleCycle.reset();
    _pinnedNext.clear();
    _listAutoPlay.clear();
  }

  static const MethodChannel _platformChannel =
      MethodChannel('com.soulstream.app/local_audio');

  AudioRouteSnapshot _audioRoute = const AudioRouteSnapshot.unknown();
  AudioRouteSnapshot get audioRoute => _audioRoute;

  EffectivePlaybackState _effectivePlaybackState =
      PlaybackConflictResolver.resolve(
    route: const AudioRouteSnapshot.unknown(),
  );
  EffectivePlaybackState get effectivePlaybackState => _effectivePlaybackState;

  bool _isCrossfading = false;
  bool get isCrossfading => _isCrossfading;
  Timer? _crossfadeTimer;

  AutomixModelInfo get automixModelInfo => AutomixModelInfo.defaultPinned;

  bool _isSleepFading = false;

  AudioPlayer get audioPlayer => _audioPlayer;

  Song? _currentSong;
  Song? get currentSong => _currentSong;
  int _playbackRequest = 0;
  AnalyticsMeasurement? _analyticsStartup;
  AnalyticsMeasurement? _analyticsBuffer;
  bool _analyticsReady = false;
  bool _analyticsRecommended = false;
  bool _analyticsRecommendationStarted = false;
  bool _analyticsRecommendationLiked = false;
  int _analyticsRecommendationGeneration = -1;

  AnalyticsPlaybackOrigin _analyticsOriginOf(Song song, PlaybackOrigin? origin,
      String? queueTitle, bool automatic) {
    if (automatic) return AnalyticsPlaybackOrigin.autoplay;
    if (queueTitle == 'Downloads' || song.isLocalDevice && _downloadService.isDownloaded(song)) {
      return AnalyticsPlaybackOrigin.downloads;
    }
    if (song.isLiveRadio) return AnalyticsPlaybackOrigin.radio;
    return switch (origin?.type) {
      OriginType.quickPicks => AnalyticsPlaybackOrigin.home,
      OriginType.search => AnalyticsPlaybackOrigin.search,
      OriginType.playlist || OriginType.catalogPlaylist => AnalyticsPlaybackOrigin.playlist,
      OriginType.album => AnalyticsPlaybackOrigin.album,
      OriginType.artist => AnalyticsPlaybackOrigin.artist,
      OriginType.mix || OriginType.catalogMix => AnalyticsPlaybackOrigin.mix,
      null => AnalyticsPlaybackOrigin.manual,
    };
  }

  bool get _analyticsIsCurrentRecommendation => _analyticsRecommended &&
      _analyticsRecommendationStarted &&
      _analyticsRecommendationGeneration == AnalyticsRuntime.instance.generation;

  void _analyticsEndRecommendation({bool completed = false, bool skipped = false}) {
    if (_analyticsIsCurrentRecommendation) {
      if (completed) {
        AnalyticsRuntime.instance.recommendation(AnalyticsRecommendationAction.completed);
      } else if (skipped && _audioPlayer.position < const Duration(seconds: 30)) {
        AnalyticsRuntime.instance.recommendation(AnalyticsRecommendationAction.earlySkip);
      }
    }
    _analyticsRecommended = false;
    _analyticsRecommendationStarted = false;
    _analyticsRecommendationLiked = false;
  }

  void _analyticsAudioReady() {
    _analyticsStartup?.finish(success: true);
    _analyticsStartup = null;
    _analyticsBuffer?.finish(success: true);
    _analyticsBuffer = null;
    _analyticsReady = true;
    if (_analyticsRecommended && !_analyticsRecommendationStarted &&
        _analyticsRecommendationGeneration == AnalyticsRuntime.instance.generation) {
      _analyticsRecommendationStarted = true;
      AnalyticsRuntime.instance.recommendation(AnalyticsRecommendationAction.started);
    }
  }

  bool _isLoadingTrack = false;
  bool get isLoadingTrack => _isLoadingTrack;
  // Actual rendering and the media session's play intent are different:
  // internally pausing the old source must not demote Android's foreground
  // service while the user still expects the next track to play.
  bool get mediaPlaybackRequested =>
      _currentSong != null && _playWhenReady && _audioInterruptions.isEmpty;
  bool get mediaPlaybackOpening => mediaPlaybackRequested &&
      (_isLoadingTrack || isWaitingToRetry || !_audioPlayer.playing ||
          _audioPlayer.processingState == ProcessingState.idle ||
          _audioPlayer.processingState == ProcessingState.completed);
  bool get isBuffering =>
      _isLoadingTrack ||
      (_isPlaying &&
          _audioPlayer.processingState == ProcessingState.buffering);
  final _youtubeHistorySync = YouTubeHistorySync();
  final _youtubeListenGate = YouTubeListenGate();
  final _youtubeListenClock = Stopwatch()..start();
  bool _hasLoadedTrack = false;
  Timer? _retryTimer;
  bool get isWaitingToRetry => _retryTimer != null;
  Timer? _bufferTimer;
  int _retryAttempt = 0;
  static const _maxPlaybackRetries = 3;
  bool _recordedCurrentTrack = false;
  bool _soulmateGuest = false;
  ({
    Song? song, List<Song> queue, String queueTitle, Duration position,
    List<Song> playedOrder, Set<Song> autoPlayTracks, Set<Song> pinnedNext,
    Set<Song> shuffleVisited, PlaybackOrigin? origin,
    Map<String, dynamic>? listAutoPlay,
  })? _soulmateBackup;
  bool get isSoulmateGuest => _soulmateGuest;
  // Explicit guest UI intents only; internal reconciliation uses dedicated
  // methods and never echoes commands back to the room.
  Future<void> Function(String action, {Song? song, Duration? position})? soulmateGuestCommand;


  Future<void> beginSoulmateGuest() async {
    if (_soulmateGuest) throw StateError('Already in Soulmate');
    await _savePlayback();
    _soulmateBackup = (song: _currentSong, queue: List<Song>.of(_queue),
      queueTitle: _queueTitle, position: _checkpointPosition,
      playedOrder: List<Song>.of(_playedOrder),
      autoPlayTracks: Set<Song>.identity()..addAll(_autoPlayTracks),
      pinnedNext: Set<Song>.identity()..addAll(_pinnedNext),
      shuffleVisited: _shuffleCycle.snapshot(),
      origin: _origin, listAutoPlay: _listAutoPlay.snapshot(_queue));
    _soulmateGuest = true;
    manualQuality.cancel();
    higherLossy.cancel();
    lossless.cancel();
    _autoPlayGeneration++;
    _autoPlayLoadingRequest = null;
    _autoPlayPending = null;
    _cancelCrossfade();
    await pausePlayback();
    notifyListeners();
  }

  Future<void> loadSoulmateGuestTrack(Song song, Duration position) async {
    if (!_soulmateGuest || !song.isYouTubeMusic ||
        !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(song.youtubeVideoId) ||
        !AiCatalogPolicy.allowsSong(song)) throw StateError('Unsupported room track');
    await _playSong(song, queue: [song], queueTitle: 'Soulmate',
      startPlaying: false, startAt: position);
  }

  Future<void> seekSoulmateGuest(Duration position) async {
    if (!_soulmateGuest) return;
    await _seekInternal(position);
  }

  /// A room's play command returns after dispatch (just_audio.play itself
  /// completes only when playback ends or is paused). Capture the request
  /// before awaiting volume to prevent a late command starting restored audio.
  Future<void> resumeSoulmateGuest() async {
    if (!_soulmateGuest || !_hasLoadedTrack) return;
    final request = _playbackRequest;
    final song = _currentSong;
    if (song == null) return;
    _playWhenReady = true;
    _cancelSleepFade();
    try { await _audioPlayer.setVolume(1.0); } catch (_) {}
    if (!_soulmateGuest || request != _playbackRequest || !_playWhenReady) return;
    unawaited(_startPlayback(request, song));
  }

  /// Host-side reconciliation must not await just_audio.play() for the
  /// lifetime of the song. Dispatch an actual engine resume and keep the
  /// room free to receive the next guest pause/seek/track revision.
  Future<void> resumeSoulmateHost({required bool Function() stillCurrent}) async {
    if (_soulmateGuest || _isLoadingTrack || !stillCurrent()) return;
    final request = _playbackRequest;
    final song = _currentSong;
    if (song == null) return;
    _playWhenReady = true;
    // Room transport must preserve this device's volume. No extra volume
    // writes or waits are needed to dispatch a shared Play.
    _cancelSleepFade(restoreVolume: false);
    // A newer room command or manual pause/selection must win; never dispatch
    // a stale Play or restart an already superseded local source.
    if (_soulmateGuest || request != _playbackRequest ||
        !_playWhenReady || !stillCurrent()) return;
    if (_hasLoadedTrack) {
      unawaited(_startPlayback(request, song));
    } else if (!_isLoadingTrack) {
      await _playSong(song, queue: _queue);
    }
  }

  Future<void> leaveSoulmateGuest() async {
    final backup = _soulmateBackup;
    if (!_soulmateGuest || backup == null) return;
    _soulmateBackup = null;
    soulmateGuestCommand = null;
    // Keep suppression on while disposing the room's audio/checkpoint.
    await stopPlayback();
    final original = backup.song;
    if (original != null) {
      await _playSong(original, queue: backup.queue, queueTitle: backup.queueTitle,
        origin: backup.origin, startPlaying: false, startAt: backup.position);
      _playedOrder..clear()..addAll(backup.playedOrder);
      _autoPlayTracks..clear()..addAll(backup.autoPlayTracks);
      _pinnedNext..clear()..addAll(backup.pinnedNext.where(_queue.contains));
      _shuffleCycle.restore(backup.shuffleVisited);
      _listAutoPlay.restore(backup.listAutoPlay,
          {for (var i = 0; i < backup.queue.length; i++) i: backup.queue[i]},
          AiCatalogPolicy.allowsPlayback);
    }
    _soulmateGuest = false;
    if (original != null) await _savePlayback(position: backup.position);
    notifyListeners();
  }

  bool _extendMix = true;
  bool get autoPlayMix => _extendMix;
  @visibleForTesting
  Future<List<YouTubeVideoItem>> Function(Song)? autoPlayMixLoaderForTesting;
  int _autoPlayGeneration = 0;
  int? _autoPlayLoadingRequest;
  Future<void>? _autoPlayPending;
  int? _autoPlayRetriedRequest;
  int? _autoPlayWaitingAtEnd;
  bool get isFindingAutoPlay => _autoPlayLoadingRequest == _playbackRequest;
  bool get hasListAutoPlayContext => _listAutoPlay.active &&
      _currentSong != null && !_soulmateGuest;
  ListAutoPlayMode get listAutoPlayMode => _listAutoPlay.mode;
  bool _canAutoPlaySeed(Song song) => song.isYouTubeMusic ||
      (hasListAutoPlayContext && !song.isLiveRadio && song.isLocalDevice);
  bool get autoPlayAvailable {
    final song = _currentSong;
    return song != null && !_soulmateGuest && _canAutoPlaySeed(song);
  }

  bool get _finiteListShuffle => _isShuffling && _listAutoPlay.active &&
      _extendMix && _loopMode == LoopModeOption.off;

  Iterable<Song> get _pendingAutoPlayQueue {
    if (_finiteListShuffle) {
      final visited = _shuffleCycle.snapshot()..addAll(_playedOrder);
      final current = _currentIndex >= 0 && _currentIndex < _queue.length
          ? _queue[_currentIndex] : null;
      return _queue.where((song) => !identical(song, current) &&
          !visited.contains(song) && _canAdvanceTo(song));
    }
    return _queue.skip((_currentIndex + 1).clamp(0, _queue.length).toInt())
        .where(_canAdvanceTo);
  }

  bool get hasUpcomingSongs => _pendingAutoPlayQueue.isNotEmpty;
  bool get upcomingIsAutoPlay => hasUpcomingSongs &&
      _pendingAutoPlayQueue.every(_autoPlayTracks.contains);
  bool get canSkipToNext => _hasNextTrackForAdvance() ||
      (autoPlayAvailable && _extendMix && !_autoPlayBudget.exhausted(_playbackRequest, _autoPlayGeneration));

  void _cancelPendingAutoPlay() {
    _autoPlayGeneration++;
    _autoPlayLoadingRequest = null;
    _autoPlayPending = null;
    _autoPlayRetriedRequest = null;
  }

  void setListAutoPlayMode(ListAutoPlayMode mode) {
    if (!_extendMix || !hasListAutoPlayContext || !autoPlayAvailable ||
        _listAutoPlay.mode == mode || _currentIndex < 0) return;
    final seed = _currentSong!;
    _cancelPendingAutoPlay();
    _clearRadioMemory();
    _cancelCrossfade();
    if (mode == ListAutoPlayMode.similarSongs) {
      _currentIndex = _listAutoPlay.park(_queue, _currentIndex,
          shuffling: _isShuffling, visited: _shuffleCycle.snapshot(), played: _playedOrder);
      // Discard speculative unplayed radio tracks from an earlier list end.
      // Previous and explicit additions are not touched.
      for (var i = _queue.length - 1; i > _currentIndex; i--) {
        if (_autoPlayTracks.contains(_queue[i]) && !_playedOrder.contains(_queue[i])) {
          _autoPlayTracks.remove(_queue.removeAt(i));
        }
      }
      unawaited(_appendUpNextMix(_playbackRequest, seed));
    } else {
      _restoreList();
      if (!hasUpcomingSongs) unawaited(_appendUpNextMix(_playbackRequest, seed));
    }
    unawaited(_savePlayback());
    notifyListeners();
  }

  void _restoreList({bool automaticFallback = false}) {
    _currentIndex = _listAutoPlay.resume(_queue, _currentIndex,
      automatic: _autoPlayTracks, played: _playedOrder, shuffling: _isShuffling,
      visited: _shuffleCycle.snapshot(), allowed: (song) => !DislikedTracks.instance.hides(song) &&
          AiCatalogPolicy.allowsPlayback(song, automatic: automaticFallback) &&
          (!automaticFallback || RecommendationFilter.allowsAutomaticSong(song)));
  }

  void retryAutoPlay() {
    final seed = _currentSong;
    if (_extendMix && seed != null && _canAutoPlaySeed(seed) &&
        !hasUpcomingSongs && !isFindingAutoPlay) {
      if (_autoPlayBudget.exhausted(_playbackRequest, _autoPlayGeneration)) {
        _cancelPendingAutoPlay(); // An explicit retry may open a fresh budget.
      }
      unawaited(_appendUpNextMix(_playbackRequest, seed));
    }
  }

  void toggleAutoPlayMix() => setAutoPlayMix(!_extendMix);

  void setAutoPlayMix(bool enabled) {
    if (_extendMix == enabled) return;
    AnalyticsRuntime.instance.feature(AnalyticsFeature.recommendations, AnalyticsAction.use);
    _extendMix = enabled;
    // A rapid off/on must start a new request and never revive the old picks.
    _cancelPendingAutoPlay();
    if (!enabled) {
      _clearRadioMemory();
      if (_listAutoPlay.mode == ListAutoPlayMode.similarSongs) _restoreList();
      _removeAutoPlayTracks();
    }
    final seed = _currentSong;
    if (_extendMix && seed != null && _canAutoPlaySeed(seed)) {
      unawaited(_appendUpNextMix(_playbackRequest, seed));
    }
    unawaited(_saveAutoPlayPref(enabled));
    unawaited(_savePlayback());
    notifyListeners();
  }

  Future<void> _saveAutoPlayPref(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoPlayPrefKey, enabled);
    } catch (_) {}
  }

  List<Song> _queue = [];
  final Set<Song> _autoPlayTracks = Set<Song>.identity();

  void _removeAutoPlayTracks() {
    for (var i = _queue.length - 1; i >= 0; i--) {
      if (i == _currentIndex || !_autoPlayTracks.contains(_queue[i])) continue;
      final removed = _queue.removeAt(i);
      _autoPlayTracks.remove(removed);
      _playedOrder.removeWhere((item) => identical(item, removed));
      if (i < _currentIndex) _currentIndex--;
    }
    // The playing item is now user-visible playback, not a future suggestion.
    _autoPlayTracks.clear();
  }

  // Background recommendation filtering never removes an explicitly selected
  // manual item. An explicit dislike action separately evicts its recording
  // from the active queue, without changing the saved library.
  bool _pruneHiddenAutomaticQueue({bool cancelTransition = false}) {
    bool hidden(Song song) => !RecommendationFilter.allowsAutomaticSong(song);
    final before = _queue.length;
    if (cancelTransition && _queue.asMap().entries.any((entry) =>
          entry.key != _currentIndex && _autoPlayTracks.contains(entry.value) &&
          hidden(entry.value))) {
      _cancelCrossfade();
    }
    _currentIndex = pruneHiddenAutomaticTracks(
      queue: _queue,
      automatic: _autoPlayTracks,
      currentIndex: _currentIndex,
      hidden: hidden,
      removed: (song) => _playedOrder.removeWhere((item) => identical(item, song)),
    );
    return before != _queue.length;
  }

  void _onHiddenRecommendationsChanged() {
    if (_pruneHiddenAutomaticQueue(cancelTransition: true)) {
      unawaited(_savePlayback());
      notifyListeners();
    }
  }

  Future<bool?> toggleRecommendationDislike(Song song) async {
    final request = _playbackRequest;
    final key = DislikedTracks.recordingKey(song);
    final store = DislikedTracks.instance;
    final hidden = await store.toggle(song);
    if (hidden != true || key == null || request != _playbackRequest ||
        _soulmateGuest || !store.hides(song)) return hidden;

    // This explicit action is distinct from passive recommendation filtering.
    // Match the actual recording, not a similar title/artist or a queue object.
    bool matches(Song candidate) => DislikedTracks.recordingKey(candidate) == key;
    final removedParked = _listAutoPlay.forgetWhere(matches);
    final removesCurrent = _currentSong != null && matches(_currentSong!);
    if (!removesCurrent && !_queue.any(matches)) {
      if (removedParked) await _savePlayback();
      return hidden;
    }
    _clearRadioMemory();
    _cancelCrossfade();

    Song? next;
    final playing = _playWhenReady;
    if (removesCurrent) {
      bool eligible(Song candidate) => !matches(candidate) &&
          !store.hides(candidate) && AiCatalogPolicy.allowsPlayback(candidate,
              automatic: _autoPlayTracks.contains(candidate)) &&
          (!_autoPlayTracks.contains(candidate) ||
              RecommendationFilter.allowsAutomaticSong(candidate)) &&
          (!candidate.isYouTube || candidate.isYouTubeMusic);
      final after = (_currentIndex + 1).clamp(0, _queue.length).toInt();
      final nextIndex = _queue.indexWhere(eligible, after);
      if (nextIndex >= 0) {
        next = _queue[nextIndex];
      } else if (_loopMode == LoopModeOption.all || _isShuffling) {
        // Repeat-one never resurrects the disliked current recording. Only
        // repeat-all/shuffle may continue with a remaining earlier item.
        final earlier = _queue.indexWhere(eligible);
        if (earlier >= 0 && earlier < after) next = _queue[earlier];
      }
    }

    // Mutate only the active queue, including duplicate/manual/offline copies.
    // Do not call any library, playlist, favorites or download deletion APIs.
    for (var i = _queue.length - 1; i >= 0; i--) {
      if (!matches(_queue[i])) continue;
      final removed = _queue.removeAt(i);
      _autoPlayTracks.remove(removed);
      _pinnedNext.remove(removed);
      if (i < _currentIndex) _currentIndex--;
    }
    _playedOrder.removeWhere(matches);
    if (!removesCurrent) {
      notifyListeners();
      await _savePlayback();
      return hidden;
    }

    _currentIndex = -1;
    if (next != null) {
      // Invalidate the old persisted selection so a failed/newly delayed
      // audio load cannot restore the recording that was explicitly removed.
      unawaited(_discardPlaybackCheckpoint());
      await _playSong(next, queue: _queue, startAt: Duration.zero,
          startPlaying: playing, discardOutgoing: true);
    } else {
      // No eligible next track is ready. Do not wait on autoplay networking
      // or keep the disliked song selected/paused. Preserve the remaining
      // active queue where applicable and keep the autoplay preference.
      await _stopPlayback(retainQueue: true, discardOutgoing: true);
    }
    return hidden;
  }

  Song _manualItem(Song song) =>
      _queue.contains(song) ? Song.fromJson(song.toJson()) : song;
  List<Song> get queue => List.unmodifiable(_queue);
  PlaybackOrigin? _origin;
  PlaybackOrigin? get origin => _origin;
  String _queueTitle = 'Up next';
  String get queueTitle => _queueTitle;
  int _currentIndex = -1;
  final _playedOrder = <Song>[];
  Future<void>? _previousPending;
  bool _playWhenReady = false;
  int get currentIndex => _currentIndex;

  bool _isPlaying = false;
  bool get isPlaying => _isPlaying;

  LoopModeOption _loopMode = LoopModeOption.off;
  LoopModeOption get loopMode => _loopMode;
  bool get isLooping => _loopMode == LoopModeOption.one;

  bool _isShuffling = false;
  bool get isShuffling => _isShuffling;

  bool _skipSilence = false;
  bool get skipSilence => _skipSilence;

  int _crossfadeSeconds = 0;
  int get crossfadeSeconds => _crossfadeSeconds;

  bool _dataSaverMode = false;
  bool get dataSaverMode => _dataSaverMode;
  bool _beatWaves = false;
  bool get beatWaves => _beatWaves;
  double _beatWaveLevel = 0;
  double get beatWaveLevel => _beatWaveLevel;
  Timer? _beatTimer;
  bool _readingBeat = false;
  bool _beatSessionActive = false;

  double _playbackSpeed = 1.0;
  double get playbackSpeed => _playbackSpeed;

  final _buffered = ValueNotifier(Duration.zero);
  ValueListenable<Duration> get bufferedListenable => _buffered;
  final _position = ValueNotifier(Duration.zero);
  ValueListenable<Duration> get positionListenable => _position;

  Duration _duration = Duration.zero;
  Duration get duration => _duration;

  final artwork = PlaybackArtwork();
  ArtworkColors _artworkColors = ArtworkColors.defaultTheme;
  ArtworkColors get artworkColors => _artworkColors;

  LyricsResult _lyrics = const LyricsResult();
  LyricsResult get lyrics => _lyrics;

  bool _isLoadingLyrics = false;
  bool get isLoadingLyrics => _isLoadingLyrics;

  Duration? _sleepRemaining;
  Duration? get sleepRemaining => _sleepRemaining;
  bool _stopAfterTrack = false;
  bool get stopAfterTrack => _stopAfterTrack;
  Timer? _sleepTicker;

  String? _playbackError;
  String? get playbackError => _playbackError;
  Song? _lastFailedSong;
  Song? get lastFailedSong => _lastFailedSong;

  Song? _requestedYouTubeSong;
  Song? get requestedYouTubeSong => _requestedYouTubeSong;

  List<Song> _favorites = [];
  // Account likes are kept separate from device-owned favorites, and discarded
  // immediately on logout, account change or revoked read permission.
  List<Song> _ytmLikes = [];
  int _ytmLikesSession = -1;
  int _ytmLikesGeneration = 0;
  bool _ytmLikesLoaded = false;
  bool _ytmLikesLoading = false;
  String? _ytmLikesError;
  LikedSongsImportStats? _ytmLikesStats;

  bool get _validYouTubeLikesScope => YouTubeMusicAuth().likedSongsImportEnabled &&
      YouTubeMusicAuth().sessionRevision == _ytmLikesSession;
  List<Song> get _visibleYouTubeLikes => _validYouTubeLikesScope ? _ytmLikes : const [];
  bool get isSyncingYouTubeLikes => _validYouTubeLikesScope && _ytmLikesLoading;
  bool get hasSyncedYouTubeLikes => _validYouTubeLikesScope && _ytmLikesLoaded;
  String? get youtubeLikesError => _validYouTubeLikesScope ? _ytmLikesError : null;
  String? get youtubeLikesDiagnostics => _validYouTubeLikesScope ? _ytmLikesStats?.summary : null;
  int get youtubeLikesUnavailableCount =>
      _validYouTubeLikesScope && _ytmLikesStats?.stopReason == 'end of playlist'
          ? _ytmLikesStats!.unavailable : 0;
  int get youtubeLikesExcludedCount =>
      _validYouTubeLikesScope && _ytmLikesStats?.stopReason == 'end of playlist'
          ? _ytmLikesStats!.excluded : 0;

  List<Song> get favorites => List.unmodifiable(
      mergeLikedSongs(_favorites, _visibleYouTubeLikes).where(AiCatalogPolicy.allowsSong));

  void _reconcileYouTubeLikesScope() {
    final auth = YouTubeMusicAuth();
    if (_ytmLikesSession != auth.sessionRevision || !auth.likedSongsImportEnabled) {
      _ytmLikesGeneration++;
      _ytmLikesSession = auth.sessionRevision;
      _ytmLikes = [];
      _ytmLikesLoaded = false;
      _ytmLikesLoading = false;
      _ytmLikesError = null;
      _ytmLikesStats = null;
    }
  }

  Future<void> syncYouTubeLikes() async {
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    _reconcileYouTubeLikesScope();
    if (!_validYouTubeLikesScope || _ytmLikesLoading || _likeWrites.isNotEmpty) return;
    final generation = ++_ytmLikesGeneration;
    final stats = LikedSongsImportStats();
    _ytmLikesStats = null;
    _ytmLikesLoading = true;
    _ytmLikesError = null;
    notifyListeners();
    bool current() => _validYouTubeLikesScope && generation == _ytmLikesGeneration;
    try {
      final remote = await _youtube.fetchSignedInLikedSongs(stats: stats, accountView: true);
      if (!current()) return;
      // Only a complete successful read may replace the snapshot.
      _ytmLikes = remote.map((item) => item.toSong()).toList(growable: false);
      _ytmLikesLoaded = true;
    } catch (_) {
      if (current()) {
        _ytmLikesError = 'YouTube Music liked songs could not be refreshed.';
        if (stats.stopReason == 'not started') stats.stopReason = 'request failed';
      }
    } finally {
      if (current()) {
        _ytmLikesStats = stats;
        _ytmLikesLoading = false;
        notifyListeners();
      }
    }
  }

  bool _personalizedRecommendations = true;
  bool get personalizedRecommendations => _personalizedRecommendations;

  Future<void> setPersonalizedRecommendations(bool enabled) async {
    final changed = _personalizedRecommendations != enabled;
    _personalizedRecommendations = enabled;
    if (!enabled) {
      _clearRadioMemory();
      if (changed) {
        _autoPlayGeneration++;
        _autoPlayLoadingRequest = null;
        _autoPlayPending = null;
      }
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('personalized_recommendations', enabled);
  }

  List<Song> _history = [];
  List<Song> get history => List.unmodifiable(_history.where(AiCatalogPolicy.allowsSong));

  List<UserPlaylist> _playlists = [];
  List<UserPlaylist> get playlists => List.unmodifiable(_playlists.map((playlist) {
        final songs = playlist.songs.where(AiCatalogPolicy.allowsSong).toList();
        return songs.length == playlist.songs.length
            ? playlist : playlist.copyWith(songs: songs);
      }));

  List<YouTubePlaylist> _ytmPlaylists = [];
  List<YouTubePlaylist> get ytmPlaylists => List.unmodifiable(_ytmPlaylists);

  List<Song> _recentSearchPlays = [];
  List<Song> get recentSearchPlays =>
      List.unmodifiable(_recentSearchPlays.where((song) => AiCatalogPolicy.allowsPlayback(song)));

  final Map<String, int> _playCounts = {};

  int playCountFor(Song song) => _playCounts[song.id] ?? 0;

  /// Returns local favorites & history ranked by replay love frequency.
  List<Song> get mostPlayedLovedSongs {
    final seen = <String>{};
    final pool = <Song>[
      for (final song in [...history, ...favorites])
        if (song.isYouTubeMusic && seen.add(song.id)) song,
    ];
    pool.sort((a, b) {
      final sa = (_playCounts[a.id] ?? 1) * 2 + (isFavorite(a) ? 3 : 0);
      final sb = (_playCounts[b.id] ?? 1) * 2 + (isFavorite(b) ? 3 : 0);
      return sb.compareTo(sa);
    });
    return pool;
  }

  bool _isSyncingLibrary = false;
  bool get isSyncingLibrary => _isSyncingLibrary;

  static const String _favKey = 'favorite_songs';
  static const String _historyKey = 'listening_history';
  static const String _lastPlayedKey = 'last_played_song_v1';
  static const String _playCountsKey = 'track_play_counts_v1';
  static const String _searchPlaysKey = 'recent_search_plays_v1';
  static const String _playlistsKey = 'user_playlists';
  static const String _crossfadeKey = 'crossfade_seconds';
  static const String _dataSaverKey = 'data_saver_mode';
  static const _skipKey = 'playback_skip_silence_v1';
  static const _speedKey = 'playback_speed_v1';
  static const String _fadeOutKey = 'fade_out_on_pause';
    static const String _autoPlayPrefKey = 'autoplay_mix_enabled_v1';
  bool _fadeOutOnPause = false;
  bool get fadeOutOnPause => _fadeOutOnPause;

  final _saves = <String, int>{};
  Future<void> _persist(String key, Future<bool> Function(SharedPreferences) save,
      void Function() rollback) async {
    final version = (_saves[key] ?? 0) + 1;
    _saves[key] = version;
    settingsError = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_saves[key] != version) return;
      if (await save(prefs)) return;
      await prefs.reload();
    } catch (_) {
      // Reconcile only the latest change to this setting.
    }
    if (_saves[key] != version) return;
    rollback();
    settingsError = 'Could not save the change. The previous setting was restored.';
    notifyListeners();
    unawaited(syncPlaybackEngine());
  }

  Future<void> setFadeOutOnPause(bool value) async {
    if (_fadeOutOnPause == value) return;
    final previous = _fadeOutOnPause;
    _fadeOutOnPause = value;
    if (!value) _cancelSleepFade();
    await _persist(_fadeOutKey, (p) => p.setBool(_fadeOutKey, value),
        () => _fadeOutOnPause = previous);
    await syncPlaybackEngine();
  }

  static const int _maxHistoryItems = 200;
  static const int maxRecentSearchPlays = 10;

  @visibleForTesting
  factory PlayerManager.testing(YouTubeApiService youtube) =>
      PlayerManager._internal(youtube: youtube);

  PlayerManager._internal({YouTubeApiService? youtube})
      : _youtube = youtube ?? YouTubeApiService() {
    higherLossy.addListener(notifyListeners);
    manualQuality.addListener(notifyListeners);
    lossless.addListener(() {
      notifyListeners();
      unawaited(syncPlaybackEngine());
    });
    artwork.addListener(_artworkChanged);
    _playbackCache.addListener(_cacheSettingsChanged);
    DislikedTracks.instance.addListener(_onHiddenRecommendationsChanged);
    _downloadService.ready.whenComplete(() => _downloadsReady = true);
    AudioSources.instance.ready.whenComplete(() => _audioSourcesReady = true);
    AudioSources.instance.addListener(_losslessSourceChanged);
    _bindActivePlayerListeners();
    _playbackLifecycle = AppLifecycleListener(
      onHide: () => unawaited(_savePlayback()),
      onDetach: () => unawaited(_savePlayback()),
    );
    AppPreferences.instance.addListener(_onPreferencesChanged);
    if (!kIsWeb) unawaited(_listenForInterruptions());
    _loadLibraryData();
    YouTubeMusicAuth().addListener(_onYouTubeAuthChanged);
  }

  bool _lastPreferOriginalRecordings = AppPreferences.instance.preferOriginalRecordings;

  void _onPreferencesChanged() {
    final prefer = AppPreferences.instance.preferOriginalRecordings;
    if (_lastPreferOriginalRecordings != prefer) {
      _lastPreferOriginalRecordings = prefer;
      // Prune future AutoPlay entries only, preserving the active recording
      // and manual copies. New in-flight picks are checked again at append.
      if (prefer && _pruneHiddenAutomaticQueue(cancelTransition: true)) {
        unawaited(_savePlayback());
        notifyListeners();
      }
    }
    unawaited(syncPlaybackEngine());
  }

  void _onYouTubeAuthChanged() {
    _reconcileYouTubeLikesScope();
    if (YouTubeMusicAuth().isSignedIn) {
      unawaited(syncYouTubeLibrary());
      if (_validYouTubeLikesScope && !_ytmLikesLoaded) unawaited(syncYouTubeLikes());
    } else if (_ytmPlaylists.isNotEmpty) {
      _ytmPlaylists = [];
    }
    notifyListeners();
  }

  AudioRouteSnapshot _parseAudioRoute(dynamic raw) {
    if (raw is! Map) return const AudioRouteSnapshot.unknown();
    final routeStr = (raw['routeType'] as String? ?? 'unknown').toLowerCase();
    final routeType = switch (routeStr) {
      'speaker' => AudioRouteType.speaker,
      'bluetooth' => AudioRouteType.bluetooth,
      'wired' => AudioRouteType.wired,
      'usb_dac' || 'usb' => AudioRouteType.usb,
      _ => AudioRouteType.unknown,
    };
    return AudioRouteSnapshot(
      deviceName: raw['deviceName'] as String? ?? 'Unknown',
      routeType: routeType,
      isPhoneSpeaker: raw['isPhoneSpeaker'] == true,
      isUsbDac: raw['isUsbDac'] == true,
      verifiedSampleRateHz: (raw['verifiedSampleRateHz'] as num?)?.toInt(),
      verifiedEncoding: raw['verifiedEncoding'] as String?,
      supportsFloat32Pcm: raw['supportsFloat32Pcm'] == true,
      supportsBitPerfect: raw['supportsBitPerfect'] == true,
      supportsSpatializer: raw['supportsSpatializer'] == true,
      supportsAtmosDecoder: raw['supportsAtmosDecoder'] == true,
      supportsAtmosPassthrough: raw['supportsAtmosPassthrough'] == true,
    );
  }

  int _engineRevision = 0;
  Future<void>? _engineSync;
  bool get applyingSettings => _engineSync != null || _settingSpeed;
  String? settingsError;
  String? usbStatus;
  String precisionStatus = 'Waiting for output information';
  Timer? _outputRefresh;

  // Apply one snapshot at a time. A changed session or preference schedules
  // another pass and prevents late platform responses becoming current.
  Future<void> syncPlaybackEngine() {
    _engineRevision++;
    if (_engineSync != null) return _engineSync!;
    final pending = _syncLatest();
    _engineSync = pending;
    scheduleMicrotask(() {
      if (_engineSync == pending) notifyListeners();
    });
    return pending;
  }

  Future<void> _syncLatest() async {
    await Future<void>.value();
    try {
      while (true) {
        final revision = _engineRevision;
        try {
          await _applyOutput(revision);
        } catch (_) {
          settingsError = 'Could not verify current audio effects. Playback continues.';
        }
        if (revision == _engineRevision) break;
      }
    } finally {
      _engineSync = null;
      notifyListeners();
    }
  }

  Future<Map> _engineCall(String method, Map<String, Object?> arguments) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final operation = _platformChannel.invokeMethod<dynamic>(method, arguments);
        final value = await (_hasLoadedTrack
            ? operation.timeout(const Duration(seconds: 3)) : operation);
        if (value is Map) return value;
      } catch (_) {
        return const {'reason': 'Android could not apply this setting'};
      }
    }
    return const {'reason': 'Unavailable on this device'};
  }

  Future<void> _applyOutput(int revision) async {
    final prefs = AppPreferences.instance;
    final audio = _audioPlayer;
    final session = _hasLoadedTrack ? audio.androidAudioSessionId ?? 0 : 0;
    final live = session > 0 && audio.playing && audio.processingState == ProcessingState.ready;
    final caps = await _engineCall('getAudioCapabilities', {});
    if (revision != _engineRevision) return;
    final route = _parseAudioRoute(caps);
    final floating = prefs.outputPrecision == 'float32';
    final output = await _engineCall('configureOutput', {
      'session': session, 'usb': prefs.preferUsbDac,
      'float': floating && route.supportsFloat32Pcm,
      'spatial': prefs.spatialAudio,
    });
    if (revision != _engineRevision) return;
    final rate = output['rate'];
    final encoding = switch (output['encoding']) { 2 => 'pcm16', 4 => 'float32', _ => null };
    final verified = live && rate is int && rate > 0 && encoding != null &&
        output['offload'] == false;
    final requestMixer = verified && prefs.bitPerfectOutput && route.isUsbDac &&
        route.supportsBitPerfect && audio.speed == 1 && audio.volume == 1 &&
        output['inputPcm'] == output['encoding'] && output['inputRate'] == rate &&
        output['stereo'] == true && output['channels'] == 2;
    final mixer = await _engineCall('setBitPerfectOutput', {
      'enabled': requestMixer, 'sampleRateHz': rate, 'encoding': encoding,
    });
    if (revision != _engineRevision) return;
    final direct = requestMixer && mixer['state'] == 'active' && mixer['sampleRateHz'] == rate;
    final spatial = await _engineCall('setSpatialAudio', {
      'enabled': live && prefs.spatialAudio && !direct,
      'channels': output['channels'], 'sampleRate': rate,
    });
    if (revision != _engineRevision) return;
    final gain = streamSource == 'YouTube Music' && !lossless.active
        ? normalizationGain(_currentSong?.youtubeVideoId ?? '') : null;
    final suppressLoudness = prefs.disableLoudnessOnSpeaker &&
        (route.isPhoneSpeaker || route.routeType == AudioRouteType.unknown);
    final normalize = live && !direct && !suppressLoudness &&
        prefs.loudnessNormalization && gain != null;
    final eq = live && prefs.eqEnabled && !direct;
    final config = SevenBandEqConfig(
      bandsDb: prefs.eqBandsDb, bassDb: prefs.eqBassDb,
      trebleDb: prefs.eqTrebleDb, balance: prefs.eqBalance, presetName: prefs.eqPreset,
    );
    final dsp = await _engineCall('applySevenBandDsp', {
      'audioSessionId': session, 'enabled': eq || normalize,
      'bandGainsDb': eq ? config.effectiveBandGainsDb() : List<double>.filled(7, 0),
      'balance': eq ? config.clampedBalance : 0.0,
      'loudnessGainDb': normalize ? gain : 0.0, 'suspendAll': direct,
    });
    if (revision != _engineRevision) return;
    String? silenceFailure;
    final skip = _skipSilence && !direct;
    if (_hasLoadedTrack && audio.skipSilenceEnabled != skip) {
      try {
        await audio.setSkipSilenceEnabled(skip);
      } catch (_) {
        silenceFailure = 'Skip silence could not be applied to this stream';
        if (revision == _engineRevision) {
          _skipSilence = !skip && !direct;
          await _persist(_skipKey, (p) => p.setBool(_skipKey, _skipSilence), () {});
          settingsError = silenceFailure;
        }
      }
    }
    if (revision != _engineRevision || audio != _audioPlayer) return;
    _audioRoute = route;
    usbStatus = !prefs.preferUsbDac ? null
        : route.isUsbDac ? 'USB output · ${route.deviceName}'
        : session <= 0 ? 'Saved · waiting for playback'
        : output['usbRequested'] == true ? 'USB requested · route not confirmed'
        : 'USB DAC unavailable on this output';
    precisionStatus = verified
        ? 'Android track · ${encoding == 'float32' ? '32-bit float' : '16-bit PCM'} · $rate Hz'
            '${floating && encoding != 'float32' ? '. Float needs a compatible high-resolution source and output.' : ''}'
        : 'Waiting for a verified Android output format';
    final waiting = !live ? 'Waiting for active playback' : null;
    final dspFailure = waiting ?? (dsp['active'] == true ? null :
        'Audio processing unavailable on this session');
    _effectivePlaybackState = PlaybackConflictResolver.resolve(
      route: route,
      requestedOutputPrecision: floating ? OutputPrecision.float32 : OutputPrecision.pcm16,
      bitPerfectRequested: prefs.bitPerfectOutput, bitPerfectConfirmed: direct,
      outputFailure: waiting ?? (mixer['reason'] as String?) ??
          'Requires a matching Android 14+ USB mixer, native format and normal speed',
      spatialAudioRequested: prefs.spatialAudio,
      spatialConfirmed: verified && spatial['state'] == 'active',
      spatialFailure: waiting ?? spatial['reason'] as String?,
      dolbyAtmosRequested: prefs.dolbyAtmos,
      // No current provider attests to an authorized immersive presentation.
      // A decoder, codec name or a system spatializer cannot establish this.
      atmosFailure: waiting ?? (streamCodec == null ? 'Couldn’t verify' : 'Not available for this track'),
      eqEnabled: prefs.eqEnabled, eqFailure: dspFailure,
      loudnessEnabled: prefs.loudnessNormalization,
      loudnessFailure: waiting ?? (gain == null ? 'No loudness measurement for this track'
          : suppressLoudness ? 'Couldn’t verify speaker route' : dspFailure),
      disableOnSpeaker: prefs.disableLoudnessOnSpeaker,
      skipSilenceEnabled: _skipSilence, silenceFailure: silenceFailure ?? waiting,
      fadesEnabled: _fadeOutOnPause, manualCrossfadeSeconds: _crossfadeSeconds.toDouble(),
      automixEnabled: prefs.automixEnabled,
    );
    if (!_effectivePlaybackState.fadesActive) _cancelSleepFade();
    if (!_effectivePlaybackState.crossfadeActive && _isCrossfading) _cancelCrossfade();
  }


  void _bindActivePlayerListeners() {
    for (final sub in _playerListeners) {
      unawaited(sub.cancel());
    }
    _playerListeners.clear();

    final player = _audioPlayer;
    _playerListeners.add(player.androidAudioSessionIdStream.distinct().listen((session) {
      if (identical(player, _audioPlayer) && _hasLoadedTrack) {
        if (higherLossy.session != null && higherLossy.session != session) {
          manualQuality.cancel();
          higherLossy.cancel();
        }
        if (lossless.session != null && lossless.session != session) {
          manualQuality.cancel();
          _automaticUpgrade = false;
          lossless.cancel();
          notifyListeners();
        }
        unawaited(syncPlaybackEngine());
      }
    }));

    _playerListeners.add(
      player.playbackEventStream.listen((_) {}, onError: (Object _) {
        if (!identical(player, _audioPlayer)) return;
        final song = _currentSong;
        if (_hasLoadedTrack && song != null) {
          _handlePlaybackFailure(_playbackRequest, song);
        }
      }),
    );

    _playerListeners.add(
      player.playerStateStream.listen((state) {
        if (!identical(player, _audioPlayer)) return;
        _isPlaying = state.playing;
        if (!state.playing || state.processingState != ProcessingState.ready) {
          manualQuality.cancel();
          higherLossy.cancel();
        }
        if (_hasLoadedTrack && state.playing && state.processingState == ProcessingState.ready) {
          _analyticsAudioReady();
        } else if (_hasLoadedTrack && state.playing && _analyticsReady &&
            state.processingState == ProcessingState.buffering) {
          _analyticsBuffer ??= AnalyticsRuntime.instance.bufferStart();
        } else if (!state.playing && _analyticsBuffer != null) {
          _analyticsBuffer?.finish(success: false);
          _analyticsBuffer = null;
        }
        if (_hasLoadedTrack) {
          unawaited(syncPlaybackEngine());
          _outputRefresh?.cancel();
          if (state.playing && state.processingState == ProcessingState.ready) {
            // The renderer can report the actual AudioTrack after ready.
            _outputRefresh = Timer(const Duration(milliseconds: 450), () {
              if (_hasLoadedTrack && identical(player, _audioPlayer)) unawaited(syncPlaybackEngine());
            });
          }
        }
        _syncBeatWaves();
        final song = _currentSong;
        if (_hasLoadedTrack &&
            state.playing &&
            state.processingState == ProcessingState.buffering &&
            song != null &&
            song.isYouTubeMusic) {
          final request = _playbackRequest;
          _bufferTimer ??= Timer(const Duration(seconds: 20), () {
            _bufferTimer = null;
            _handlePlaybackFailure(request, song);
          });
        } else {
          _bufferTimer?.cancel();
          _bufferTimer = null;
        }
        UsageTracker().setPlaying(state.playing && state.processingState == ProcessingState.ready, song: song);
        if (state.processingState == ProcessingState.completed) {
          _handleTrackCompleted();
        }
        notifyListeners();
      }),
    );

    _playerListeners.add(
      player.bufferedPositionStream.listen((duration) {
        if (identical(player, _audioPlayer) && _hasLoadedTrack) {
          _publishBuffered(duration);
        }
      }),
    );
    _playerListeners.add(
      player.positionStream.listen((position) {
        if (!identical(player, _audioPlayer) || !_hasLoadedTrack) return;
        _position.value = position;
        final auth = YouTubeMusicAuth();
        final current = _currentSong;
        if (!_soulmateGuest && !_playingDownload && !lossless.active &&
            streamSource == 'YouTube Music' && auth.historySyncEnabled && current != null &&
            current.isYouTubeMusic && current.youtubeVideoId.isNotEmpty &&
            !current.isLiveRadio && player.playing &&
            player.processingState == ProcessingState.ready) {
          final session = auth.sessionRevision;
          final consent = auth.historyConsentRevision;
          final videoId = current.youtubeVideoId;
          if (_youtubeListenGate.sample(
            key: (session, consent, _playbackRequest, videoId),
            elapsed: _youtubeListenClock.elapsed,
            position: position,
            speed: player.speed,
          )) {
            unawaited(_youtubeHistorySync.submit(videoId, session, consent));
          }
        } else {
          _youtubeListenGate.clear();
        }

        final playingSong = _currentSong;
        if (playingSong != null && AudioSources.instance.streamQuality == AudioQuality.lossless) {
          checkLosslessOffer(playingSong, roomConnected: false);
        }
        if (playingSong != null) _checkHigherLossy(playingSong);
        if (_isPlaying &&
            _checkpointClock.elapsed >= const Duration(seconds: 4)) {
          unawaited(_savePlayback(position: position));
        }
        final remaining = _duration - position;
        if (_isPlaying && _extendMix && !hasUpcomingSongs &&
            !_stopAfterTrack && _loopMode == LoopModeOption.off &&
            remaining > Duration.zero && remaining <= const Duration(seconds: 90) &&
            !isFindingAutoPlay && _autoPlayRetriedRequest != _playbackRequest) {
          _autoPlayRetriedRequest = _playbackRequest;
          final seed = _currentSong;
          if (seed != null) unawaited(_appendUpNextMix(_playbackRequest, seed));
        }
        final crossfadeSec =
            _effectivePlaybackState.effectiveCrossfadeSeconds;
        if (crossfadeSec > 0 &&
            _isPlaying &&
            player.playing &&
            !_isCrossfading &&
            !_stopAfterTrack &&
            _loopMode != LoopModeOption.one &&
            _duration > Duration.zero &&
            _hasNextTrackForAdvance()) {
          final remainingMs = _duration.inMilliseconds - position.inMilliseconds;
          final crossfadeMs = (crossfadeSec * 1000).round();
          if (remainingMs > 0 && remainingMs <= crossfadeMs) {
            unawaited(_triggerCrossfadeAdvance(crossfadeSec));
          }
        }
      }),
    );

    _playerListeners.add(
      player.durationStream.listen((dur) {
        if (!identical(player, _audioPlayer)) return;
        if (dur != null && (_hasLoadedTrack || _isLoadingTrack)) {
          _duration = dur;
          if (_hasLoadedTrack) _publishBuffered(player.bufferedPosition);
          notifyListeners();
        }
      }),
    );
  }

  bool _hasNextTrackForAdvance() {
    if (_queue.isEmpty) return false;
    if (_finiteListShuffle) return hasUpcomingSongs;
    if (_isShuffling && _queue.length > 1) return true;
    if (_currentIndex + 1 < _queue.length) return true;
    return _loopMode == LoopModeOption.all;
  }

  bool _canAdvanceTo(Song song) {
    final automatic = _autoPlayTracks.contains(song);
    return AiCatalogPolicy.allowsPlayback(song, automatic: automatic) &&
        (!automatic || RecommendationFilter.allowsAutomaticSong(song));
  }

  int _nextAdvanceIndex() {
    if (_queue.isEmpty) return -1;
    if (_currentIndex < 0 || _currentIndex >= _queue.length) {
      return _queue.indexWhere(_canAdvanceTo);
    }
    if (_isShuffling && _queue.length > 1) {
      final current = _queue[_currentIndex];
      final eligible = _queue.where((song) => identical(song, current) ||
          (_canAdvanceTo(song) && (!_finiteListShuffle || !_playedOrder.contains(song)))).toList();
      if (eligible.length < 2) return -1;
      final next = _shuffleCycle.next(eligible, eligible.indexOf(current),
          automatic: _autoPlayTracks, pinned: _pinnedNext,
          allowRepeat: !_finiteListShuffle);
      return next < 0 ? -1 : _queue.indexOf(eligible[next]);
    }
    for (var i = _currentIndex + 1; i < _queue.length; i++) {
      if (_canAdvanceTo(_queue[i])) return i;
    }
    if (_loopMode == LoopModeOption.all) {
      for (var i = 0; i <= _currentIndex; i++) {
        if (_canAdvanceTo(_queue[i])) return i;
      }
    }
    return -1;
  }

  void _cancelCrossfade({bool restoreVolume = true}) {
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    final outgoing = _fadeOutPlayer;
    _fadeOutPlayer = null;
    if (outgoing != null) {
      unawaited(
        outgoing.stop().then((_) => outgoing.dispose()).catchError((Object _) {}),
      );
    }
    if (_isCrossfading) {
      _isCrossfading = false;
      if (restoreVolume && !_isSleepFading) {
        unawaited(_audioPlayer.setVolume(1.0).catchError((Object _) {}));
      }
      notifyListeners();
    }
  }

  Future<void> _triggerCrossfadeAdvance(double crossfadeSeconds) async {
    if (_isCrossfading || !_audioPlayer.playing) return;
    final nextIdx = _nextAdvanceIndex();
    if (nextIdx < 0 || nextIdx >= _queue.length) return;

    manualQuality.cancel();
    higherLossy.cancel();
    _cancelCrossfade(restoreVolume: false);
    final outgoing = _audioPlayer;
    _fadeOutPlayer = outgoing;
    _audioPlayer = _createAudioPlayer();
    _bindActivePlayerListeners();
    _isCrossfading = true;
    _rememberTransition(manualNext: false);
    _currentIndex = nextIdx;
    notifyListeners();

    final totalMs = max(250, (crossfadeSeconds * 1000).round());
    final clock = Stopwatch()..start();
    _crossfadeTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (!_isCrossfading) {
        timer.cancel();
        return;
      }
      final t = (clock.elapsedMilliseconds / totalMs).clamp(0.0, 1.0);
      final gains = EqualPowerCrossfade.gains(t);
      unawaited(outgoing.setVolume(gains.outgoing).catchError((Object _) {}));
      unawaited(_audioPlayer.setVolume(gains.incoming).catchError((Object _) {}));
      if (t >= 1.0) {
        timer.cancel();
        _crossfadeTimer = null;
        if (identical(_fadeOutPlayer, outgoing)) {
          _fadeOutPlayer = null;
        }
        _isCrossfading = false;
        unawaited(
          outgoing.stop().then((_) => outgoing.dispose()).catchError((Object _) {}),
        );
        if (!_isSleepFading) {
          unawaited(_audioPlayer.setVolume(1.0).catchError((Object _) {}));
        }
        notifyListeners();
      }
    });

    await _playSong(
      _queue[nextIdx],
      queue: _queue,
      queueTitle: _queueTitle,
      crossfadeIncoming: true,
    );
  }

  void _cancelSleepFade({bool restoreVolume = true}) {
    if (!_isSleepFading) return;
    _isSleepFading = false;
    if (restoreVolume && !_isCrossfading) {
      unawaited(_audioPlayer.setVolume(1.0).catchError((Object _) {}));
    }
  }

  Future<void> _listenForInterruptions() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        const channel = EventChannel('com.soulstream.app/call_mode');
        _audioSubscriptions.add(channel
            .receiveBroadcastStream()
            .where((event) => event is bool)
            .listen((event) => _setInterruption('call', event == true),
                onError: (Object _) {}));
      } catch (_) {}

      try {
        const routeChannel = EventChannel('com.soulstream.app/audio_route');
        _audioSubscriptions.add(
          routeChannel.receiveBroadcastStream().listen(
            (event) {
              _audioRoute = _parseAudioRoute(event);
              unawaited(syncPlaybackEngine());
            },
            onError: (Object _) {},
          ),
        );
      } catch (_) {}
    }
    try {
      final session = await AudioSession.instance;
      _audioSubscriptions.add(session.becomingNoisyEventStream.listen((_) {
        unawaited(pausePlayback());
      }));
      _audioSubscriptions.add(session.interruptionEventStream.listen((event) {
        switch (event.type) {
          case AudioInterruptionType.pause:
            _setInterruption('audio focus', event.begin);
          case AudioInterruptionType.unknown:
            if (event.begin && !_audioInterruptions.contains('call')) {
              unawaited(pausePlayback());
            }
            _audioInterruptions.remove('audio focus');
          case AudioInterruptionType.duck:
            if (event.begin && _volumeBeforeDuck == null) {
              manualQuality.cancel();
              higherLossy.cancel();
              _volumeBeforeDuck = _audioPlayer.volume;
              unawaited(_audioPlayer.setVolume(_audioPlayer.volume * 0.5));
            } else if (!event.begin) {
              if (_volumeBeforeDuck case final volume?) {
                _volumeBeforeDuck = null;
                unawaited(_audioPlayer.setVolume(volume));
              }
            }
        }
      }));
    } catch (_) {
      // Older hosts can continue using their system audio routing.
    }
  }

  void _setInterruption(String source, bool active) {
    if (active) {
      manualQuality.cancel();
      higherLossy.cancel();
      final first = _audioInterruptions.isEmpty;
      if (!_audioInterruptions.add(source)) return;
      if (first && _playWhenReady && _currentSong != null) {
        _resumeAfterInterruption = _playbackRequest;
      }
      // Suspend a pending retry instead of starting another network/source
      // open under a call or other audio-focus interruption.
      _retryTimer?.cancel();
      _retryTimer = null;
      _bufferTimer?.cancel();
      _bufferTimer = null;
      notifyListeners();
      if (_audioPlayer.playing) {
        unawaited(_savePlayback());
        unawaited(_audioPlayer.pause());
      }
      return;
    }
    if (!_audioInterruptions.remove(source) || _audioInterruptions.isNotEmpty) {
      return;
    }
    final request = _resumeAfterInterruption;
    _resumeAfterInterruption = null;
    final song = _currentSong;
    if (request != null &&
        request == _playbackRequest &&
        song != null &&
        _playWhenReady) {
      if (_hasLoadedTrack) {
        if (_audioPlayer.processingState == ProcessingState.completed) {
          unawaited(_handleTrackCompleted());
        } else {
          unawaited(_startPlayback(request, song));
        }
      } else if (!_isLoadingTrack) {
        _schedulePlaybackRetry(request, song, _resumePosition);
      }
    }
    notifyListeners();
  }

  Future<void> pausePlayback() async {
    manualQuality.cancel();
    higherLossy.cancel();
    _playWhenReady = false;
    final request = _playbackRequest;
    _resumeAfterInterruption = null;
    _cancelCrossfade();
    _cancelSleepFade();
    if (_retryTimer != null) {
      _retryTimer?.cancel();
      _retryTimer = null;
      clearError();
    }
    _bufferTimer?.cancel();
    _bufferTimer = null;
    notifyListeners();
    await _audioPlayer.pause();
    if (request == _playbackRequest) await _savePlayback();
  }

  Future<void> resumePlayback() async {
    final song = _currentSong;
    if (song == null) return;
    final request = _playbackRequest;
    _playWhenReady = true;
    notifyListeners();
    if (_audioInterruptions.isNotEmpty) {
      _resumeAfterInterruption = request;
      notifyListeners();
      return;
    }
    if (_isLoadingTrack || isWaitingToRetry) {
      notifyListeners();
      return;
    }
    _cancelSleepFade();
    if (!_isCrossfading) {
      try {
        await _audioPlayer.setVolume(1.0);
      } catch (_) {}
    }
    if (request != _playbackRequest || !_playWhenReady) return;
    if (!_hasLoadedTrack) {
      await playSong(song, queue: _queue);
    } else if (song.isYouTubeMusic &&
        _downloadService.resolveLocalPath(song) == null &&
        _loadedStreamQuality != AudioSources.instance.streamQuality) {
      await _playSong(song, queue: _queue, reuseCurrent: true,
          startAt: _audioPlayer.position);
    } else if (_audioPlayer.processingState == ProcessingState.completed) {
      await _handleTrackCompleted();
    } else {
      await _startPlayback(request, song);
    }
  }

  Future<void> _handleTrackCompleted() async {
    final song = _currentSong;
    if (!mediaPlaybackRequested || _isLoadingTrack ||
        !_hasLoadedTrack || song == null) return;
    final position = _audioPlayer.position;
    final stoppedShort = position > Duration.zero &&
        position + const Duration(seconds: 8) < _duration;
    if (song.isYouTubeMusic &&
        (_looksTruncated(song, _duration) || stoppedShort) &&
        _downloadService.resolveLocalPath(song) == null) {
      _handlePlaybackFailure(_playbackRequest, song);
      return;
    }
    if (_soulmateGuest) {
      await pausePlayback();
      return;
    }
    _analyticsEndRecommendation(completed: true);
    if (_stopAfterTrack) {
      _stopAfterTrack = false;
      await pausePlayback();
      await seek(Duration.zero);
      notifyListeners();
      return;
    }
    if (_loopMode == LoopModeOption.one) {
      final request = _playbackRequest;
      await _audioPlayer.seek(Duration.zero);
      if (request == _playbackRequest && mediaPlaybackRequested) {
        await _startPlayback(request, song);
      }
      return;
    }
    if (_extendMix && _canAutoPlaySeed(song) && !hasUpcomingSongs &&
        _loopMode == LoopModeOption.off && _playWhenReady) {
      final request = _playbackRequest;
      if (_autoPlayWaitingAtEnd == request) return;
      _autoPlayWaitingAtEnd = request;
      try {
        await _appendUpNextMix(request, song).timeout(
          const Duration(seconds: 12),
          onTimeout: () {},
        );
      } finally {
        if (_autoPlayWaitingAtEnd == request) _autoPlayWaitingAtEnd = null;
      }
      if (request != _playbackRequest || !_playWhenReady ||
          _audioPlayer.processingState != ProcessingState.completed) {
        return;
      }
    }
    if (_hasNextTrackForAdvance()) {
      await _advance(manualNext: false);
    } else {
      await pausePlayback();
      await seek(Duration.zero);
    }
  }

  bool _looksTruncated(Song song, Duration? duration) =>
      duration != null &&
      duration > Duration.zero &&
      duration + const Duration(seconds: 12) < song.duration &&
      duration.inMilliseconds < song.duration.inMilliseconds * 0.8;

  Future<void> _loadLibraryData() async {
    await DislikedTracks.instance.ready;
    try {
      final prefs = await SharedPreferences.getInstance();
      _fadeOutOnPause = prefs.getBool(_fadeOutKey) ?? false;
      if (_autoPlayGeneration == 0) {
        _extendMix = prefs.getBool(_autoPlayPrefKey) ?? true;
      }
      _skipSilence = prefs.getBool(_skipKey) ?? false;
      _playbackSpeed = (prefs.getDouble(_speedKey) ?? 1.0).clamp(0.5, 2.0);

      final lastPlayedStr = prefs.getString(_lastPlayedKey);
      if (lastPlayedStr != null && _playbackRequest == 0) {
        try {
          final data = jsonDecode(lastPlayedStr) as Map<String, dynamic>;
          final song = Song.fromJson(data['song']);
          if (AiCatalogPolicy.allowsPlayback(song)) {
            final duration =
                Duration(milliseconds: (data['duration'] as num?)?.toInt() ?? 0);
            final position =
                Duration(milliseconds: (data['position'] as num?)?.toInt() ?? 0);
            _currentSong = song;
            artwork.select(song);
            _duration = duration > Duration.zero ? duration : song.duration;
            _resumePosition = _validResumePosition(song, position);
            _position.value = _resumePosition!;
            final savedQueue = data['queue'];
            final restoredByIndex = <int, Song>{};
            if (savedQueue is List) {
              final savedAuto = data['autoPlayIndexes'];
              final autoIndexes = savedAuto is List
                  ? savedAuto.whereType<int>().toSet()
                  : <int>{};
              for (var index = 0; index < savedQueue.length; index++) {
                try {
                  final restored = Song.fromJson(savedQueue[index]);
                  if (AiCatalogPolicy.allowsPlayback(restored,
                      automatic: autoIndexes.contains(index))) {
                    _queue.add(restored);
                    restoredByIndex[index] = restored;
                    if (autoIndexes.contains(index)) _autoPlayTracks.add(restored);
                  }
                } catch (_) {}
              }
            }
            // Preserve the selected occurrence, not just its recording ID:
            // an explicit repeat may occupy more than one queue position.
            final savedIndex = data['currentIndex'];
            final savedItem = savedIndex is int ? restoredByIndex[savedIndex] : null;
            if (savedIndex is int && savedItem != null && _matchesSong(savedItem, song)) {
              _currentIndex = _queue.indexOf(savedItem);
              // Make the restored selection itself the queue object so an
              // explicit Play cannot jump back to the first duplicate.
              _queue[_currentIndex] = song;
              restoredByIndex[savedIndex] = song;
              if (_autoPlayTracks.remove(savedItem)) _autoPlayTracks.add(song);
            } else {
              // Backward compatibility with older checkpoints and filtered
              // queue rows which are no longer eligible.
              _currentIndex = _queue.indexWhere((item) => _matchesSong(item, song));
            }
            if (_currentIndex < 0) {
              _queue.insert(0, song);
              _currentIndex = 0;
            }
            _queueTitle =
                data['queueTitle'] is String ? data['queueTitle'] : 'Up next';
            _origin = PlaybackOrigin.read(data['origin']);
            _listAutoPlay.restore(data['listAutoPlay'], restoredByIndex,
                AiCatalogPolicy.allowsPlayback);
            if (!_extendMix && _listAutoPlay.mode == ListAutoPlayMode.similarSongs) {
              _restoreList();
            }
            if (data['playedOrder'] case final List history) {
              for (final index in history.whereType<int>()) {
                if (savedQueue is List && index >= 0 && index < savedQueue.length &&
                    savedQueue[index] is Map<String, dynamic>) {
                  final prior = Song.fromJson(savedQueue[index] as Map<String, dynamic>);
                  if (AiCatalogPolicy.allowsPlayback(prior, automatic:
                      data['autoPlayIndexes'] is List &&
                          (data['autoPlayIndexes'] as List).contains(index))) {
                    final restoredIndex =
                        _queue.indexWhere((item) => _matchesSong(item, prior));
                    if (restoredIndex >= 0) _playedOrder.add(_queue[restoredIndex]);
                  }
                }
              }
            }

            if (!_extendMix) _removeAutoPlayTracks();
            _pruneHiddenAutomaticQueue();
            notifyListeners();
          }
        } catch (_) {}
      }

      _personalizedRecommendations =
          prefs.getBool('personalized_recommendations') ?? true;

      final favStr = prefs.getString(_favKey);
      if (favStr != null) {
        final List list = jsonDecode(favStr);
        _favorites = list
            .map((item) => Song.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
      }

      final histStr = prefs.getString(_historyKey);
      if (histStr != null) {
        final List list = jsonDecode(histStr);
        _history = list
            .map((item) => Song.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
      }

      final countsStr = prefs.getString(_playCountsKey);
      if (countsStr != null) {
        final map = jsonDecode(countsStr) as Map<String, dynamic>;
        _playCounts.clear();
        for (final entry in map.entries) {
          final count = (entry.value as num?)?.toInt() ?? 0;
          if (count > 0) _playCounts[entry.key] = count;
        }
      }

      final plStr = prefs.getString(_playlistsKey);
      if (plStr != null) {
        final List list = jsonDecode(plStr);
        _playlists = list
            .map((item) =>
                UserPlaylist.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
      }

      final searchStr = prefs.getString(_searchPlaysKey);
      if (searchStr != null) {
        final List list = jsonDecode(searchStr);
        _recentSearchPlays = list
            .map((item) => Song.fromJson(Map<String, dynamic>.from(item as Map)))
            .take(maxRecentSearchPlays)
            .toList();
      }

      _crossfadeSeconds = prefs.getInt(_crossfadeKey) ?? 0;
      _dataSaverMode = prefs.getBool(_dataSaverKey) ?? false;
      _beatWaves = prefs.getBool('beat_waves') ?? false;
      _syncBeatWaves();

      await syncPlaybackEngine();
      notifyListeners();
      await YouTubeMusicAuth().ensureLoaded();
      if (YouTubeMusicAuth().isSignedIn) {
        unawaited(syncYouTubeLibrary());
        if (YouTubeMusicAuth().likedSongsImportEnabled) unawaited(syncYouTubeLikes());
      }
    } catch (_) {}
  }

  Future<void> syncYouTubeLibrary() async {
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    if (!auth.isSignedIn || _isSyncingLibrary) return;

    _isSyncingLibrary = true;
    final revision = auth.sessionRevision;
    notifyListeners();
    try {
      final remotePlaylists = await _youtube.fetchSignedInPlaylists();
      if (auth.isSignedIn && auth.sessionRevision == revision) {
        _ytmPlaylists = remotePlaylists;
      }
      if (auth.likedSongsImportEnabled) unawaited(syncYouTubeLikes());
    } catch (_) {
      // Keep local library available if network fails.
    } finally {
      _isSyncingLibrary = false;
      notifyListeners();
    }
  }

  Future<void> _saveList(String key, List<Map<String, dynamic>> data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(data));
    } catch (_) {}
  }

  Duration get _checkpointPosition =>
      _hasLoadedTrack ? _audioPlayer.position : _resumePosition ?? Duration.zero;

  Duration _validResumePosition(Song song, Duration position) {
    if (song.isLiveRadio ||
        position.isNegative ||
        (_duration > Duration.zero && position >= _duration)) {
      return Duration.zero;
    }
    return position;
  }

  Future<void> _savePlayback({Duration? position}) {
    if (_soulmateGuest) return _checkpointWrite;
    final song = _currentSong;
    if (song == null) return _checkpointWrite;
    // Even before native audio opens, the selected track, intended start
    // position and queue are valid user state. _checkpointPosition reads
    // _resumePosition (never the outgoing player's position) until loaded.
    // Cold startup still restores a paused selection, not a loaded source.
    _checkpointClock.reset();
    final snapshot = jsonEncode({
      'song': song.toJson(),
      'position':
          _validResumePosition(song, position ?? _checkpointPosition)
              .inMilliseconds,
      'duration': _duration.inMilliseconds,
      'queue': _queue.map((track) => track.toJson()).toList(),
      'currentIndex': _currentIndex,
      'queueTitle': _queueTitle,
      'autoPlayIndexes': [
        for (var index = 0; index < _queue.length; index++)
          if (_autoPlayTracks.contains(_queue[index])) index,
      ],
      'playedOrder': _playedOrder.map(_queue.indexOf).where((i) => i >= 0).toList(),
      if (_origin != null) 'origin': _origin!.toJson(),
      'extendMix': _extendMix,
      if (_listAutoPlay.active) 'listAutoPlay': _listAutoPlay.snapshot(_queue),
    });
    _checkpointWrite = _checkpointWrite.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_lastPlayedKey, snapshot);
      } catch (_) {}
    });
    return _checkpointWrite;
  }

  Future<void> _discardPlaybackCheckpoint() {
    _checkpointWrite = _checkpointWrite.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_lastPlayedKey);
      } catch (_) {}
    });
    return _checkpointWrite;
  }

  bool _matchesSong(Song a, Song b) {
    if (a.id.isNotEmpty && b.id.isNotEmpty) {
      return a.id == b.id;
    }
    return a.title == b.title && a.artist == b.artist;
  }

  bool isCurrentSong(Song song) {
    final current = _currentSong;
    return current != null && _matchesSong(current, song);
  }

  bool isFavorite(Song song) {
    return [..._favorites, ..._visibleYouTubeLikes]
        .any((item) => _matchesSong(item, song) || matchesLikedSong(item, song));
  }

  final _likeWrites = <String, Future<void>>{};

  void toggleFavorite(Song song) {
    if (!AiCatalogPolicy.allowsSong(song)) return;
    final bool nowLiked;
    if (isFavorite(song)) {
      _favorites.removeWhere((item) => _matchesSong(item, song) || matchesLikedSong(item, song));
      // This is an explicit heart tap, not an automatic remote edit.
      if (_validYouTubeLikesScope) {
        _ytmLikes = _ytmLikes.where((item) =>
            !matchesLikedSong(item, song) && !_matchesSong(item, song)).toList(growable: false);
      }
      nowLiked = false;
    } else {
      _favorites.insert(0, song);
      nowLiked = true;
    }
    if (nowLiked && _analyticsIsCurrentRecommendation &&
        !_analyticsRecommendationLiked && isCurrentSong(song)) {
      _analyticsRecommendationLiked = true;
      AnalyticsRuntime.instance.recommendation(AnalyticsRecommendationAction.liked);
    }
    _saveList(_favKey, _favorites.map((s) => s.toJson()).toList());
    notifyListeners();
    if (nowLiked &&
        _downloadService.downloadLiked &&
        _downloadService.canSaveTrack(song)) {
      unawaited(_downloadService.downloadSong(song));
    }
    if (song.isYouTubeMusic && YouTubeMusicAuth().isSignedIn) {
      // Preserve tap order per recording even if the network is slow.
      final id = song.youtubeVideoId;
      final auth = YouTubeMusicAuth();
      final revision = auth.sessionRevision;
      // Do not let a response started before this explicit tap restore a
      // pre-tap snapshot; refresh only after the newest write concludes.
      if (_validYouTubeLikesScope) {
        _ytmLikesGeneration++;
        _ytmLikesLoading = false;
      }
      final pending = _likeWrites[id] ?? Future<void>.value();
      final write = pending.then((_) async {
        if (auth.isSignedIn && auth.sessionRevision == revision &&
            isFavorite(song) == nowLiked) {
          final saved = await _youtube.setVideoLikeStatus(id, liked: nowLiked,
              expectedSessionRevision: revision);
          if (auth.sessionRevision == revision && _validYouTubeLikesScope && !saved) {
            _ytmLikesError = 'YouTube Music did not confirm the heart change. Refresh to check.';
            notifyListeners();
          }
        }
      }).catchError((Object _) {});
      _likeWrites[id] = write;
      unawaited(write.whenComplete(() {
        if (_likeWrites[id] == write) {
          _likeWrites.remove(id);
          if (auth.sessionRevision == revision && _validYouTubeLikesScope &&
              _likeWrites.isEmpty) unawaited(syncYouTubeLikes());
        }
      }));
    }
  }

  void _recordHistory(Song song) {
    _history.removeWhere((item) => _matchesSong(item, song));
    _history.insert(0, song);
    if (_history.length > _maxHistoryItems) {
      _history = _history.sublist(0, _maxHistoryItems);
    }
    if (song.id.isNotEmpty) {
      _playCounts.update(song.id, (c) => c + 1, ifAbsent: () => 1);
      unawaited(_savePlayCounts());
    }
    UsageTracker().recordPlay(song);
    _saveList(_historyKey, _history.map((s) => s.toJson()).toList());
  }

  Future<void> _savePlayCounts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_playCountsKey, jsonEncode(_playCounts));
    } catch (_) {}
  }

  void clearHistory() {
    _history.clear();
    UsageTracker().clearListeningDetails();
    _clearRadioMemory();
    _saveList(_historyKey, const []);
    notifyListeners();
  }

  void recordSearchPlay(Song song) {
    _recentSearchPlays.removeWhere((item) => _matchesSong(item, song));
    _recentSearchPlays.insert(0, song);
    if (_recentSearchPlays.length > maxRecentSearchPlays) {
      _recentSearchPlays =
          _recentSearchPlays.sublist(0, maxRecentSearchPlays);
    }
    _saveList(
      _searchPlaysKey,
      _recentSearchPlays.map((s) => s.toJson()).toList(),
    );
    notifyListeners();
  }

  void removeSearchPlay(Song song) {
    _recentSearchPlays.removeWhere((item) => _matchesSong(item, song));
    _saveList(
      _searchPlaysKey,
      _recentSearchPlays.map((s) => s.toJson()).toList(),
    );
    notifyListeners();
  }

  void clearSearchPlays() {
    _recentSearchPlays.clear();
    _saveList(_searchPlaysKey, const []);
    notifyListeners();
  }

  UserPlaylist createPlaylist(String name) {
    final trimmed = name.trim().isEmpty ? 'My Playlist' : name.trim();
    final playlist = UserPlaylist(
      id: 'pl_${DateTime.now().millisecondsSinceEpoch}',
      name: trimmed,
      createdAt: DateTime.now(),
    );
    _playlists.insert(0, playlist);
    _saveList(_playlistsKey, _playlists.map((p) => p.toJson()).toList());
    notifyListeners();
    if (YouTubeMusicAuth().isSignedIn) {
      unawaited(_syncCreatedPlaylist(playlist.id, trimmed));
    }
    return playlist;
  }

  Future<void> _syncCreatedPlaylist(String localId, String title) async {
    final remoteId = await _youtube.createYouTubePlaylist(title);
    if (remoteId == null || remoteId.isEmpty) return;
    final idx = _playlists.indexWhere((p) => p.id == localId);
    if (idx == -1) return;
    final current = _playlists[idx];
    _playlists[idx] = current.copyWith(youtubePlaylistId: remoteId);
    await _saveList(_playlistsKey, _playlists.map((p) => p.toJson()).toList());
    for (final song in current.songs) {
      if (song.isYouTubeMusic) {
        await _youtube.editYouTubePlaylist(
          playlistId: remoteId,
          videoId: song.youtubeVideoId,
          add: true,
        );
      }
    }
    unawaited(syncYouTubeLibrary());
    notifyListeners();
  }

  void deletePlaylist(String playlistId) {
    _playlists.removeWhere((p) => p.id == playlistId);
    _saveList(_playlistsKey, _playlists.map((p) => p.toJson()).toList());
    notifyListeners();
  }

  void addSongToPlaylist(String playlistId, Song song) {
    if (!AiCatalogPolicy.allowsSong(song)) return;
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final pl = _playlists[idx];
    if (pl.songs.any((s) => _matchesSong(s, song))) return;
    _playlists[idx] = pl.copyWith(songs: [...pl.songs, song]);
    _saveList(_playlistsKey, _playlists.map((p) => p.toJson()).toList());
    notifyListeners();
    if (pl.youtubePlaylistId.isNotEmpty &&
        song.isYouTubeMusic &&
        YouTubeMusicAuth().isSignedIn) {
      unawaited(_youtube.editYouTubePlaylist(
        playlistId: pl.youtubePlaylistId,
        videoId: song.youtubeVideoId,
        add: true,
      ));
    }
  }

  Future<bool> addSongToYouTubePlaylist(String ytPlaylistId, Song song) async {
    if (!AiCatalogPolicy.allowsSong(song) ||
        !song.isYouTubeMusic || !YouTubeMusicAuth().isSignedIn) {
      return false;
    }
    return _youtube.editYouTubePlaylist(
      playlistId: ytPlaylistId,
      videoId: song.youtubeVideoId,
      add: true,
    );
  }

  void removeSongFromPlaylist(String playlistId, Song song) {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final pl = _playlists[idx];
    _playlists[idx] = pl.copyWith(
      songs: pl.songs.where((s) => !_matchesSong(s, song)).toList(),
    );
    _saveList(_playlistsKey, _playlists.map((p) => p.toJson()).toList());
    notifyListeners();
    if (pl.youtubePlaylistId.isNotEmpty &&
        song.isYouTubeMusic &&
        YouTubeMusicAuth().isSignedIn) {
      unawaited(_youtube.editYouTubePlaylist(
        playlistId: pl.youtubePlaylistId,
        videoId: song.youtubeVideoId,
        add: false,
      ));
    }
  }

  void playNextInQueue(Song song) {
    if (_soulmateGuest) return;
    if (!AiCatalogPolicy.allowsPlayback(song)) return;
    if (_queue.isEmpty) {
      playSong(song);
      return;
    }
    final insertIdx = (_currentIndex + 1).clamp(0, _queue.length);
    final item = _manualItem(song);
    _pinnedNext.add(item);
    _queue.insert(insertIdx, item);
    AnalyticsRuntime.instance.feature(AnalyticsFeature.queue, AnalyticsAction.use);
    unawaited(_savePlayback());
    notifyListeners();
  }

  void addToQueue(Song song) {
    if (_soulmateGuest) return;
    if (!AiCatalogPolicy.allowsPlayback(song)) return;
    if (_queue.isEmpty) {
      playSong(song);
      return;
    }
    // Append to the user's queue, ahead of any speculative radio tail.
    var insert = _queue.length;
    while (insert > _currentIndex + 1 && _autoPlayTracks.contains(_queue[insert - 1])) {
      insert--;
    }
    _queue.insert(insert, _manualItem(song));
    AnalyticsRuntime.instance.feature(AnalyticsFeature.queue, AnalyticsAction.use);
    unawaited(_savePlayback());
    notifyListeners();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    _cancelCrossfade();
    if (newIndex > oldIndex) newIndex--;
    if (newIndex < 0 || newIndex >= _queue.length) return;

    final moved = _queue.removeAt(oldIndex);
    _listAutoPlay.forget(moved); // Explicit reordering transfers ownership to the listener.
    _queue.insert(newIndex, moved);
    // A deliberately placed suggestion is now owned by the listener.
    _autoPlayTracks.remove(moved);
    _pinnedNext.remove(moved);
    AnalyticsRuntime.instance.feature(AnalyticsFeature.queue, AnalyticsAction.use);
    if (_currentSong != null) {
      final exact = _queue.indexOf(_currentSong!);
      _currentIndex = exact >= 0 ? exact : _queue.indexWhere((s) => _matchesSong(s, _currentSong!));
      if (newIndex == _currentIndex + 1) _pinnedNext.add(moved);
    }
    unawaited(_savePlayback());
    notifyListeners();
  }

  void removeFromQueue(int index) {
    if (_soulmateGuest) return;
    if (index < 0 || index >= _queue.length) return;
    _cancelCrossfade();
    final removedCurrent = index == _currentIndex;
    final removed = _queue.removeAt(index);
    _listAutoPlay.forget(removed);
    _pinnedNext.remove(removed);
    _autoPlayTracks.remove(removed);
    if (index < _currentIndex) {
      _currentIndex--;
    } else if (removedCurrent) {
      if (_queue.isEmpty) {
        _currentIndex = -1;
      } else {
        _currentIndex = _currentIndex.clamp(0, _queue.length - 1);
      }
    }
    unawaited(_savePlayback());
    notifyListeners();
  }

  void cycleLoopMode() {
    switch (_loopMode) {
      case LoopModeOption.off:
        _loopMode = LoopModeOption.all;
        break;
      case LoopModeOption.all:
        _loopMode = LoopModeOption.one;
        break;
      case LoopModeOption.one:
        _loopMode = LoopModeOption.off;
        break;
    }
    notifyListeners();
  }

  void toggleLooping() => cycleLoopMode();

  void toggleShuffle() {
    _cancelCrossfade();
    _shuffleCycle.reset();
    _isShuffling = !_isShuffling;
    notifyListeners();
  }

  Future<void> toggleSkipSilence() async {
    final previous = _skipSilence;
    _skipSilence = !previous;
    await _persist(_skipKey, (p) => p.setBool(_skipKey, !previous),
        () => _skipSilence = previous);
    await syncPlaybackEngine();
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    final previous = _crossfadeSeconds;
    _crossfadeSeconds = seconds.clamp(0, 8);
    await _persist(_crossfadeKey, (p) => p.setInt(_crossfadeKey, _crossfadeSeconds),
        () => _crossfadeSeconds = previous);
    await syncPlaybackEngine();
  }

  Future<void> toggleDataSaverMode() async {
    final previous = _dataSaverMode;
    _dataSaverMode = !previous;
    if (_dataSaverMode) {
      manualQuality.cancel();
      higherLossy.cancel();
      cancelLosslessOffer();
    }
    await _persist(_dataSaverKey, (p) => p.setBool(_dataSaverKey, !previous),
        () => _dataSaverMode = previous);
  }

  /// Opens Android's built-in system equalizer bound to this player's audio session.
  Future<bool> openSystemEqualizer() async {
    try {
      final sessionId = _audioPlayer.androidAudioSessionId ?? 0;
      final ok = await _platformChannel.invokeMethod<bool>(
        'openEqualizer',
        {'audioSessionId': sessionId},
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  int _speedRevision = 0;
  bool _settingSpeed = false;
  Future<void> setPlaybackSpeed(double speed) async {
    final next = speed.clamp(.5, 2.0);
    final previous = _playbackSpeed;
    final revision = ++_speedRevision;
    final audio = _audioPlayer;
    _playbackSpeed = next;
    _settingSpeed = true;
    notifyListeners();
    try {
      if (_currentSong?.isLiveRadio != true) await audio.setSpeed(next);
      if (_speedRevision != revision) return;
      await _persist(_speedKey, (p) => p.setDouble(_speedKey, next), () {
        _playbackSpeed = previous;
        unawaited(_audioPlayer.setSpeed(previous).catchError((Object _) {}));
      });
    } catch (_) {
      if (_speedRevision != revision) return;
      _playbackSpeed = previous;
      settingsError = 'Playback speed could not be applied. Restored the previous speed.';
      try { await audio.setSpeed(previous); } catch (_) {}
    } finally {
      if (revision == _speedRevision) {
        _settingSpeed = false;
        notifyListeners();
        unawaited(syncPlaybackEngine());
      }
    }
  }

  void setSleepTimer(Duration? duration) {
    _cancelSleepFade();
    _sleepTicker?.cancel();
    _stopAfterTrack = false;
    _sleepRemaining = duration;
    if (duration != null) {
      _sleepTicker = Timer.periodic(const Duration(seconds: 1), (_) async {
        final current = _sleepRemaining;
        if (current == null) return;
        if (current <= const Duration(seconds: 1)) {
          _sleepTicker?.cancel();
          _sleepRemaining = null;
          _isSleepFading = false;
          await pausePlayback();
          try {
            await _audioPlayer.setVolume(1.0);
          } catch (_) {}
          notifyListeners();
        } else {
          final nextRemaining = current - const Duration(seconds: 1);
          _sleepRemaining = nextRemaining;
          if (_fadeOutOnPause &&
              _effectivePlaybackState.fadesActive &&
              nextRemaining <= const Duration(seconds: 30)) {
            _isSleepFading = true;
            final gain = SleepTimerFade.gainForRemaining(nextRemaining);
            try {
              await _audioPlayer.setVolume(gain);
            } catch (_) {}
          }
          notifyListeners();
        }
      });
    }
    notifyListeners();
  }

  void toggleStopAfterTrack() {
    _cancelSleepFade();
    _sleepTicker?.cancel();
    _sleepRemaining = null;
    _stopAfterTrack = !_stopAfterTrack;
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTicker?.cancel();
    _sleepRemaining = null;
    _stopAfterTrack = false;
    _cancelSleepFade();
    notifyListeners();
  }

  /// Clears the visible banner error without erasing [lastFailedSong] or
  /// firing a re-entrant [notifyListeners] during listener callbacks.
  void acknowledgeError() {
    _playbackError = null;
  }

  void clearError() {
    if (_playbackError != null || _lastFailedSong != null) {
      _playbackError = null;
      _lastFailedSong = null;
      notifyListeners();
    }
  }

  void clearYouTubeRequest() {
    if (_requestedYouTubeSong != null) {
      _requestedYouTubeSong = null;
      notifyListeners();
    }
  }

  /// Records a YouTube track in listening history without touching the audio player.
  void recordYouTubePlay(Song song) {
    _recordHistory(song);
    notifyListeners();
  }

  static final RegExp _musicVideoPattern = RegExp(
    r'(\b(official\s+(music\s+)?video|music\s+video|m/v|mv|lyric\s+video|lyrics\s+video|visuali[sz]er)\b)',
    caseSensitive: false,
  );

  static final List<RegExp> _variantTokenPatterns = <RegExp>[
    RegExp(r'\blive\b', caseSensitive: false),
    RegExp(r'\bremix\b', caseSensitive: false),
    RegExp(r'\bacoustic\b', caseSensitive: false),
    RegExp(r'\bcover\b', caseSensitive: false),
    RegExp(r'\bslowed\b', caseSensitive: false),
    RegExp(r'\bkaraoke\b', caseSensitive: false),
  ];

  static String _normalizeTrackTitle(String title) {
    return title
        .toLowerCase()
        .replaceAll(
          RegExp(
            r'[\(\[\{].*?(official|video|audio|lyric|lyrics|hd|4k|mv|m/v|visuali[sz]er).*?[\)\]\}]',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static bool isLikelyMusicVideo(Song song) {
    if (!song.isYouTube) return false;
    if (!song.isYouTubeMusic) return true;
    return _musicVideoPattern.hasMatch(song.title);
  }

  static bool isSafeAudioVersionMatch(Song video, YouTubeVideoItem candidate) {
    if (candidate.videoId.isEmpty ||
        candidate.videoId == video.youtubeVideoId) {
      return false;
    }
    if (_musicVideoPattern.hasMatch(candidate.title)) {
      return false;
    }
    for (final pattern in _variantTokenPatterns) {
      final inVideo = pattern.hasMatch(video.title);
      final inCandidate = pattern.hasMatch(candidate.title);
      if (inVideo != inCandidate) {
        return false;
      }
    }
    final normVideo = _normalizeTrackTitle(video.title);
    final normCandidate = _normalizeTrackTitle(candidate.title);
    if (normVideo.isEmpty || normCandidate.isEmpty) return false;
    if (normCandidate != normVideo &&
        !normCandidate.contains(normVideo) &&
        !normVideo.contains(normCandidate)) {
      return false;
    }
    final videoArtist = video.artist.trim().toLowerCase();
    final candidateArtist = candidate.channelTitle.trim().toLowerCase();
    if (videoArtist.isNotEmpty && candidateArtist.isNotEmpty) {
      final artistMatches = candidateArtist.contains(videoArtist) ||
          videoArtist.contains(candidateArtist) ||
          videoArtist
              .split(RegExp(r'[\s,&]+'))
              .where((t) => t.length >= 3)
              .any(candidateArtist.contains);
      if (!artistMatches) return false;
    }
    if (video.duration > Duration.zero && candidate.duration > Duration.zero) {
      final diff = (video.duration - candidate.duration).abs();
      if (diff > const Duration(seconds: 45)) return false;
    }
    return true;
  }

  Future<void> _prepareNextMusicOnlyVersion(int request, int nextIndex) async {
    if (!AppPreferences.instance.preferMusicOnlyVersion) return;
    if (request != _playbackRequest ||
        nextIndex < 0 ||
        nextIndex >= _queue.length) {
      return;
    }
    final next = _queue[nextIndex];
    if (!isLikelyMusicVideo(next)) return;
    try {
      final cleanTitle = _normalizeTrackTitle(next.title);
      final query = '${next.artist} $cleanTitle'.trim();
      if (query.isEmpty) return;
      final result = await _youtube.searchCatalog(query);
      if (request != _playbackRequest ||
          nextIndex >= _queue.length ||
          !_matchesSong(_queue[nextIndex], next)) {
        return;
      }
      for (final candidate in result.items) {
        if (isSafeAudioVersionMatch(next, candidate)) {
          final replacement = candidate.toSong();
          if (_autoPlayTracks.contains(_queue[nextIndex]) &&
              !RecommendationFilter.allowsAutomaticSong(replacement)) continue;
          final wasAutomatic = _autoPlayTracks.remove(_queue[nextIndex]);
          if (_pinnedNext.remove(_queue[nextIndex])) _pinnedNext.add(replacement);
          _listAutoPlay.replace(_queue[nextIndex], replacement);
          _queue[nextIndex] = replacement;
          if (wasAutomatic) _autoPlayTracks.add(replacement);
          if (!_dataSaverMode) {
            unawaited(warmHomeTrack(candidate.videoId));
          }
          notifyListeners();
          return;
        }
      }
    } catch (_) {
      // Non-blocking: keep original queue item if no matching audio rendition exists.
    }
  }

  Future<void> playSong(Song song, {List<Song>? queue, String? queueTitle,
      PlaybackOrigin? origin}) => _soulmateGuest
      ? (soulmateGuestCommand?.call('track', song: song) ?? Future<void>.value())
      : _playSong(song, queue: queue, queueTitle: queueTitle, origin: origin);

  /// An external verified link selects its exact recording in the existing
  /// player, but never starts audio or overrides a Soulmate guest session.
  bool cueSharedTrack(Song song) {
    if (_soulmateGuest || !song.isYouTubeMusic ||
        !AiCatalogPolicy.allowsSong(song)) return false;
    unawaited(_playSong(song, queue: [song], queueTitle: 'Shared song',
        startAt: Duration.zero, startPlaying: false));
    return true;
  }

  Future<void> playQueueItem(int index) async {
    if (_soulmateGuest) return;
    if (index < 0 || index >= _queue.length) return;
    await _playSong(_queue[index], queue: _queue, queueTitle: _queueTitle);
  }

  final lossless = LosslessUpgrade();
  final higherLossy = HigherLossyUpgrade();
  late final manualQuality = ManualQualityUpgrade(lossless, higherLossy);
  int? _higherLossyAttempt;
  int? _offerAttempt;
  bool _automaticUpgrade = false;
  final _soulmateLosslessBlocks = Set<Object>.identity();

  // Room lifetime owns this marker, not a transient UI route. A stale bridge
  // closing cannot unblock a newer active room.
  void blockSoulmateLossless(Object owner, bool blocked) {
    if (blocked) {
      _soulmateLosslessBlocks.add(owner);
      manualQuality.cancel();
      higherLossy.cancel();
      lossless.cancel();
    } else {
      _soulmateLosslessBlocks.remove(owner);
    }
    notifyListeners();
  }
  String? _offerSettings;
  String _offerKey() {
    final sources = AudioSources.instance;
    return '${sources.streamQuality.name}:${AudioEndpoint.values.map(sources.endpoint).join(',')}';
  }

  bool _eligibleUpgrade(Song song) => isCurrentSong(song) && !kIsWeb &&
      !_soulmateGuest && _soulmateLosslessBlocks.isEmpty && _queueTitle != 'Soulmate' && song.isYouTubeMusic &&
      streamSource == 'YouTube Music' && !_isCrossfading && _hasLoadedTrack;


  /// Automatic checks run only from the loaded player's position stream;
  /// explicit actions reuse the same safe route after playback has started.
  void _checkHigherLossy(Song song) {
    if (!manualQuality.busy) unawaited(_startHigherLossy(song));
  }

  Future<void> _startHigherLossy(Song song, {bool manual = false,
      bool Function()? current, Future<ResolvedAudio> Function(String)? resolve}) async {
    final request = _playbackRequest;
    final player = _audioPlayer;
    final sources = AudioSources.instance;
    final original = _streamBitrate;
    final session = player.androidAudioSessionId ?? 0;
    bool eligible() => request == _playbackRequest && identical(player, _audioPlayer) &&
        _eligibleUpgrade(song) && !_playingDownload && _cachedSource == null &&
        (manual || (!_dataSaverMode && _loadedStreamQuality != AudioQuality.low &&
          sources.streamQuality != AudioQuality.low)) &&
        (current?.call() ?? true) && _audioInterruptions.isEmpty &&
        _volumeBeforeDuck == null && !_isSleepFading && _playWhenReady &&
        player.playing && player.processingState == ProcessingState.ready &&
        player.androidAudioSessionId == session && !lossless.active &&
        !lossless.preparing && !lossless.available && !lossless.probing &&
        _duration <= const Duration(minutes: 4) &&
        (higherLossy.codec != null || player.bufferedPosition - player.position >= const Duration(seconds: 3));
    if ((!manual && _higherLossyAttempt == request) || higherLossy.busy || session <= 0 ||
        original == null || original <= 0 || !eligible() ||
        player.position < const Duration(seconds: 2) ||
        _duration - player.position <= const Duration(seconds: 20) ||
        !hasNextTrackWarmupHeadroom(buffered: player.bufferedPosition,
          position: player.position, buffering: isBuffering)) return;
    // Let a configured automatic true-lossless lookup finish first.
    if (!manual && sources.streamQuality == AudioQuality.lossless &&
        AudioEndpoint.values.any((type) => sources.endpoint(type) != null) &&
        _offerAttempt != request) return;
    _higherLossyAttempt = request;
    await higherLossy.start(videoId: song.youtubeVideoId, session: session,
      originalBitrate: original, eligible: eligible, resolve: resolve,
      resolveBudget: manual ? const Duration(seconds: 8) : const Duration(seconds: 3));
  }

  void _losslessSourceChanged() {
    if (AudioSources.instance.streamQuality == AudioQuality.low) {
      manualQuality.cancel();
      higherLossy.cancel();
    }
    if (_offerSettings != null && _offerSettings != _offerKey()) {
      cancelLosslessOffer();
      _offerAttempt = null;
      _offerSettings = null;
    }
  }

  void cancelLosslessOffer() {
    if (lossless.probing || lossless.available || _automaticUpgrade) {
      _automaticUpgrade = false;
      lossless.cancel();
      notifyListeners();
    }
  }

  /// Called for Lossless playback or by the full player in High mode. Startup is
  /// still YouTube Music; the check only runs with buffer headroom, opted-in
  /// configured sources and an unmetered route (validated by native code).
  void checkLosslessOffer(Song song, {required bool roomConnected}) {
    if (manualQuality.busy || higherLossy.busy) return;
    final sources = AudioSources.instance;
    if (roomConnected || _dataSaverMode || !_eligibleUpgrade(song) ||
        sources.streamQuality == AudioQuality.low ||
        !AudioEndpoint.values.any((type) => sources.endpoint(type) != null)) {
      cancelLosslessOffer();
      return;
    }
    final key = _offerKey();
    if (_offerSettings != null && _offerSettings != key) {
      cancelLosslessOffer();
      _offerAttempt = null;
    }
    if (_offerAttempt == _playbackRequest || lossless.preparing || lossless.active ||
        lossless.available || lossless.probing || !_audioPlayer.playing ||
        _audioPlayer.position < const Duration(seconds: 2) ||
        !hasNextTrackWarmupHeadroom(buffered: _audioPlayer.bufferedPosition,
          position: _audioPlayer.position, buffering: isBuffering)) return;
    final session = _audioPlayer.androidAudioSessionId ?? 0;
    if (session <= 0) return;
    _offerAttempt = _playbackRequest;
    _offerSettings = key;
    final request = _playbackRequest;
    final automatic = sources.streamQuality == AudioQuality.lossless;
    unawaited(() async {
      await lossless.offer(song: song, session: session, duration: _duration,
        allowed: true,
        candidates: () => sources.candidates(song, AudioQuality.lossless,
            strictRecording: true, lookupBudget: const Duration(seconds: 5),
            lookupTimeout: const Duration(seconds: 2)));
      if (request != _playbackRequest || !lossless.available || manualQuality.busy) return;
      if (_dataSaverMode || !_eligibleUpgrade(song) || key != _offerKey()) {
        cancelLosslessOffer();
      } else if (automatic) {
        // Explicit Lossless preference upgrades this track automatically;
        // High can offer the same validated candidate but requires a tap.
        _automaticUpgrade = true;
        await lossless.acceptOffer(automatic: true);
      }
    }());
  }

  Future<QualityUpgradeResult> upgradeCurrent(Song song) {
    if (!isCurrentSong(song)) {
      return Future.value(QualityUpgradeResult.cancelled);
    }
    if (!_eligibleUpgrade(song)) {
      return Future.value(QualityUpgradeResult.unavailable);
    }
    final request = _playbackRequest;
    final currentPlayer = _audioPlayer;
    final sources = AudioSources.instance;
    final original = _streamBitrate;
    final session = currentPlayer.androidAudioSessionId;
    List<ResolvedAudio>? candidates;
    return manualQuality.start(
      isCurrent: () => request == _playbackRequest &&
          identical(currentPlayer, _audioPlayer) &&
          currentPlayer.androidAudioSessionId == session && _eligibleUpgrade(song),
      currentChanges: this,
      runLossless: (current) async {
        await sources.ready.timeout(const Duration(seconds: 5));
        if (!current() || lossless.active || lossless.preparing) return;
        if (!AudioEndpoint.values.any((type) => sources.endpoint(type) != null)) return;
        _automaticUpgrade = false;
        if (lossless.available) {
          await lossless.acceptOffer();
          return;
        }
        await lossless.start(
          song: song,
          session: currentPlayer.androidAudioSessionId ?? 0,
          duration: _duration,
          allowed: current(),
          candidates: () => sources.candidates(song, AudioQuality.lossless,
              strictRecording: true, lookupBudget: const Duration(seconds: 12)),
        );
      },
      runHigher: (current, index) async {
        if (original == null || original <= 0 || !current() ||
            (index > 0 && (candidates?.length ?? 0) <= index)) return false;
        var attempted = false;
        await _startHigherLossy(song, manual: true, current: current,
          resolve: (id) async {
            // This runs only after the existing native route/headroom gate.
            candidates ??= await resolveYouTubeUpgradeFormats(id,
                originalBitrate: original);
            if (!current() || candidates!.length <= index) {
              throw StateError('No higher compatible direct format');
            }
            attempted = true;
            return candidates![index];
          });
        return attempted;
      },
    );
  }

  Future<void> changeStreamingQuality(AudioQuality quality) async {
    final sources = AudioSources.instance;
    await sources.ready;
    if (sources.streamQuality == quality) return;
    manualQuality.cancel();
    higherLossy.cancel();
    cancelLosslessOffer();
    final request = _playbackRequest;
    await sources.setQuality(quality, forDownloads: false);
    final song = _currentSong;
    if (request == _playbackRequest &&
        song != null &&
        song.isYouTubeMusic &&
        _downloadService.resolveLocalPath(song) == null &&
        (_isPlaying || _isLoadingTrack || isWaitingToRetry)) {
      await _playSong(song,
          queue: _queue,
          reuseCurrent: true,
          startAt: _hasLoadedTrack ? _audioPlayer.position : _resumePosition);
    }
  }

  Future<void> warmHomeTrack(String videoId) async {
    if (_dataSaverMode || kIsWeb) return;
    final sources = AudioSources.instance;
    if (!_audioSourcesReady) await sources.ready;
    if (_dataSaverMode) return;
    final quality = sources.streamQuality;
    if (PlaybackCache.supported &&
        await _playbackCache.hasCompleteVideo(
          videoId,
          _cacheVariant(quality, sources),
        )) {
      return;
    }
    if (_dataSaverMode || sources.streamQuality != quality) return;
    await _youtube.warmPreviewStream(videoId,
        lowQuality: quality == AudioQuality.low);
  }

  String _cacheVariant(AudioQuality quality, AudioSources sources) {
    if (quality != AudioQuality.lossless) return quality.name;
    final endpoints = AudioEndpoint.values.map(sources.endpoint).join(',');
    return '${quality.name}:$endpoints';
  }

  void _useCachedSource(Uri? uri) {
    _cachedSource = uri;
    _playbackCache.keepInUse(uri);
  }

  Future<ProviderAudio?> _loadCachedAudio(
    Song song,
    String variant,
    MediaItem item,
    Duration? position,
    int request,
  ) async {
    final cached = await _playbackCache.find(song, variant);
    if (cached == null || request != _playbackRequest) return null;
    _useCachedSource(cached.uri);
    try {
      final duration = await _audioPlayer
          .setAudioSource(
            AudioSource.uri(cached.uri, tag: item),
            initialPosition: position,
          )
          .timeout(const Duration(seconds: 4));
      if (request != _playbackRequest) return null;
      if (!_looksTruncated(song, duration)) return cached;
    } catch (_) {
      if (request != _playbackRequest) return null;
    }
    _playbackCache.discard(cached.uri);
    _useCachedSource(null);
    return null;
  }

  Future<void> _playSong(
    Song song, {
    List<Song>? queue,
    String? queueTitle,
    PlaybackOrigin? origin,
    int retryAttempt = 0,
    Duration? startAt,
    bool reuseCurrent = false,
    bool crossfadeIncoming = false,
    bool steppingBack = false,
    bool startPlaying = true,
    String? seekCacheVariant,
    bool discardOutgoing = false,
  }) async {
    bool allowed(Song item) => AiCatalogPolicy.allowsPlayback(item,
        automatic: _autoPlayTracks.contains(item) ||
            origin?.type == OriginType.quickPicks ||
            origin?.type == OriginType.mix || origin?.type == OriginType.catalogMix);
    if (!allowed(song)) return;
    if (queue != null && queue.any((item) => !allowed(item))) {
      queue = queue.where(allowed).toList();
    }
    final startPosition = startAt ??
        (!_hasLoadedTrack && isCurrentSong(song) ? _resumePosition : null);
    if (!crossfadeIncoming) {
      _cancelCrossfade();
    }
    _cancelSleepFade();
    if (_hasLoadedTrack && !discardOutgoing) unawaited(_savePlayback());
    _retryTimer?.cancel();
    _retryTimer = null;
    _bufferTimer?.cancel();
    _bufferTimer = null;
    manualQuality.cancel();
    higherLossy.cancel();
    lossless.cancel();
    _automaticUpgrade = false;
    final request = ++_playbackRequest;
    if (song.isYouTube && !song.isYouTubeMusic) {
      await pausePlayback();
      if (request != _playbackRequest) return;
      _recordHistory(song);
      _requestedYouTubeSong = song;
      notifyListeners();
      return;
    }

    final sameQueue = identical(queue, _queue);
    final automatic = sameQueue && _autoPlayTracks.contains(song);
    if (retryAttempt == 0 && !reuseCurrent) {
      _analyticsStartup?.cancel();
      _analyticsBuffer?.finish(success: false);
      _analyticsBuffer = null;
      _analyticsReady = false;
      final switched = _currentSong != null && !_matchesSong(_currentSong!, song);
      _analyticsEndRecommendation(skipped: switched && !sameQueue && !crossfadeIncoming);
      if (startPlaying) {
        final runtime = AnalyticsRuntime.instance;
        final selectedOrigin = _analyticsOriginOf(song, origin, queueTitle, automatic);
        runtime.selectedTrack(selectedOrigin);
        if (selectedOrigin == AnalyticsPlaybackOrigin.home) {
          runtime.feature(AnalyticsFeature.quickPicks, AnalyticsAction.use);
        } else if (selectedOrigin == AnalyticsPlaybackOrigin.playlist) {
          runtime.feature(AnalyticsFeature.playlist, AnalyticsAction.use);
        }
        _analyticsStartup = runtime.start(AnalyticsOperation.playback);
        _analyticsRecommended = runtime.active && (automatic || origin?.type == OriginType.quickPicks);
        _analyticsRecommendationGeneration = runtime.generation;
      }
    } else if (reuseCurrent) {
      _analyticsBuffer?.finish(success: false);
      _analyticsBuffer = null;
    }
    if (sameQueue && !steppingBack && !discardOutgoing &&
        retryAttempt == 0 && !reuseCurrent && _hasLoadedTrack &&
        _currentSong != null && !_matchesSong(_currentSong!, song)) {
      _playedOrder.add(_currentSong!);
      if (_playedOrder.length > 200) _playedOrder.removeAt(0);
    }
    _playWhenReady = startPlaying;
    if (!sameQueue) {
      _newSession();
      _autoPlayTracks.clear();
      _playedOrder.clear();
   
      _origin = origin ?? (_extendMix ? PlaybackOrigin(OriginType.mix, song.id) : null);
      _queueTitle = queueTitle?.trim().isNotEmpty == true
          ? queueTitle!.trim()
          : (queue == null || queue.length <= 1) && song.isYouTubeMusic
              ? '${song.title} Mix'
              : song.isLiveRadio
                  ? song.title
                  : 'Up next';
    }
    if (queue != null && queue.isNotEmpty) {
      if (!sameQueue) _queue = List<Song>.from(queue);
      _currentIndex = _queue.indexOf(song);
      if (_currentIndex == -1) _currentIndex = _queue.indexWhere((s) => _matchesSong(s, song));
      if (_currentIndex == -1) {
        _queue.add(song);
        _currentIndex = _queue.length - 1;
      }
    } else {
      _queue = [song];
      _currentIndex = 0;
    }

    if (!sameQueue) {
      _listAutoPlay.start(_queue,
          listOrigin: ListAutoPlaySession.isListOrigin(queue, queueTitle, origin));
    }
    _currentSong = song;
    _pruneHiddenAutomaticQueue();
    _pinnedNext.remove(song);
    _sought = startPosition != null || retryAttempt != 0 || reuseCurrent;
    _resumePosition = startPosition;
    _duration = song.duration;
    _readySeekVariant = null;
    _localSeekable = false;
    _buffered.value = Duration.zero;
    _position.value = startPosition ?? Duration.zero;
    streamBitrate = null;
    streamCodec = null;
    streamSource = null;
    streamBitDepth = null;
    streamSampleRate = null;
    _playbackError = null;
    _lastFailedSong = null;
    _isLoadingTrack = true;
    _hasLoadedTrack = false;
    _playingDownload = false;
    unawaited(syncPlaybackEngine());
    _retryAttempt = retryAttempt;
    if (retryAttempt == 0 && !reuseCurrent) {
      _recordedCurrentTrack = false;
      _lyrics = const LyricsResult();
      LyricsMeaningService.instance.invalidateTrack();
      // With all providers disabled, only a saved offline lyric can be loaded.
      // Do not show an indefinite spinner while independently opening audio.
      _isLoadingLyrics = !song.isAsset && !song.isLiveRadio &&
          (LyricsSourcesConfig.instance.enabled.isNotEmpty ||
              !_downloadsReady || _downloadService.downloadedSongForLyrics(song) != null);
      // Soulmate's verified remote metadata may come from oEmbed, which
      // returns video thumbnails instead of the recording's album cover.
      // Artwork selection never blocks opening or synchronizing audio.
      artwork.select(song, preferMusicCatalog: _queueTitle == 'Soulmate');
      // Release old-track lyric work while the new audio source opens.
      _lyricsRequest++;
      _lyricsService.cancel();
    }
    // Write the newly chosen track and its queue before opening any source.
    // A lifecycle/force-stop during a slow lookup must not leave only the
    // outgoing track on disk. Writes are serialized, so newer choices win.
    final selectionCheckpoint = _savePlayback(position: startPosition);
    notifyListeners();

    try {
      if (!crossfadeIncoming && (song.isYouTubeMusic || discardOutgoing) &&
          _audioPlayer.playing) {
        await _audioPlayer.pause();
      }
      if (request != _playbackRequest) return;
      // Normally the local write finishes before source selection. A stalled
      // preference store must not turn this into an unbounded audio load;
      // leave its serialized checkpoint queued rather than reordering writes.
      await selectionCheckpoint.timeout(const Duration(seconds: 1),
          onTimeout: () {});
      if (request != _playbackRequest) return;
      if (!_downloadsReady) {
        await _downloadService.ready;
      }
      if (request != _playbackRequest) return;
      final savedDownload = _downloadService.downloadedSongFor(song);
      var localOverride = savedDownload?.audioUrl;

      final mediaItem = MediaItem(
        id: song.id.isNotEmpty ? song.id : song.audioUrl,
        title: song.title,
        artist: song.artist,
        album: song.album.isNotEmpty ? song.album : song.displaySource,
        duration: song.duration > Duration.zero ? song.duration : null,
        artUri:
            song.imageUrl.startsWith('http') ? Uri.tryParse(song.imageUrl) : null,
      );

      // A validated catalog entry is opened directly. The native source open
      // is the validity check; no per-tap network or file existence probe.
      if (localOverride != null) {
        final localSource = localOverride.startsWith('/')
            ? AudioSource.file(localOverride, tag: mediaItem)
            : AudioSource.uri(Uri.parse(localOverride), tag: mediaItem);
        try {
          await _audioPlayer.setAudioSource(localSource, initialPosition: startPosition);
          if (request != _playbackRequest) return;
          _playingDownload = true;
          streamSource = 'Downloaded Offline';
          final format = savedDownload?.localAudioQualityLabel.isNotEmpty == true
              ? savedDownload!.localAudioFormat
              : '';
          streamBitDepth = savedDownload?.localAudioBitDepth;
          streamBitrate = savedDownload?.localAudioBitrate;
          streamSampleRate = savedDownload?.localAudioSampleRate;
          streamCodec = format.isNotEmpty
              ? format
              : null;
        } catch (_) {
          if (request != _playbackRequest) return;
          // Missing/unreadable files may still be present in metadata. For
          // online selections retain their normal source fallback, without
          // deleting or relabeling a user's saved file.
          if (song.isLocalDevice) rethrow;
          localOverride = null;
        }
      }

      final audioSources = AudioSources.instance;
      final needsMusicStream = song.isYouTubeMusic && localOverride == null;
      if (needsMusicStream) {
        if (!_audioSourcesReady) await audioSources.ready;
        if (request != _playbackRequest) return;
        _loadedStreamQuality = audioSources.streamQuality;
      }
      final lowQuality =
          _dataSaverMode || _loadedStreamQuality == AudioQuality.low;
      final variant = localOverride != null ||
              song.isAsset ||
              song.isLiveRadio ||
              song.isLocalDevice
          ? null
          : needsMusicStream
              ? _cacheVariant(
                  lowQuality ? AudioQuality.low : audioSources.streamQuality,
                  audioSources)
              : 'stream';
      final cached = variant == null || !PlaybackCache.supported
          ? null
          : await _loadCachedAudio(
              song, seekCacheVariant ?? variant, mediaItem, startPosition, request);
      if (request != _playbackRequest) return;
      ProviderAudio? selected = cached;

      if (needsMusicStream && cached == null) {
        Future<ProviderAudio?> loadYouTube() async {
          await for (final stream in _youtube.songAudioFormats(
            song.youtubeVideoId,
            lowQuality: lowQuality,
          )) {
            if (request != _playbackRequest) return null;
            try {
              final loading = _audioPlayer.setAudioSource(
                AudioSource.uri(stream.uri, tag: mediaItem),
                initialPosition: startPosition,
              );
              final length = await (kIsWeb
                  ? loading
                  : loading.timeout(const Duration(seconds: 12)));
              if (request != _playbackRequest) return null;
              if (_looksTruncated(song, length)) {
                _youtube.invalidateAudio(song.youtubeVideoId,
                    lowQuality: lowQuality);
                continue;
              }
            } catch (_) {
              if (request != _playbackRequest) return null;
              _youtube.invalidateAudio(song.youtubeVideoId,
                  lowQuality: lowQuality);
              continue;
            }
            return (
              uri: stream.uri,
              source: 'YouTube Music',
              codec: stream.codec ?? '',
              bitrate: stream.bitrate,
              bitDepth: null,
              sampleRate: null,
            );
          }
          return null;
        }

        Future<ProviderAudio?> loadLosslessFallback() async {
          // Personal Navidrome is explicit opt-in and follows the original
          // YouTube-first policy. It never enters the credential-free URL,
          // native seamless upgrade, download, or persistent cache pipeline.
          if (audioSources.supportsPersonalLossless &&
              audioSources.navidrome.connected) {
            try {
              final recording = await audioSources.navidrome.find(song)
                  .timeout(const Duration(seconds: 5), onTimeout: () => null);
              if (request != _playbackRequest) return null;
              if (recording != null) {
                final length = await _audioPlayer.setAudioSource(
                  recording.audioSource(tag: mediaItem),
                  initialPosition: startPosition,
                ).timeout(const Duration(seconds: 4));
                if (request != _playbackRequest) return null;
                if (!_looksTruncated(song, length)) {
                  return (
                    uri: recording.opaqueUri,
                    source: 'Navidrome (personal library)',
                    codec: 'FLAC',
                    bitrate: recording.bitrate,
                    bitDepth: recording.bitDepth,
                    sampleRate: recording.sampleRate,
                  );
                }
              }
            } catch (_) {
              if (request != _playbackRequest) return null;
            }
          }
          await for (final audio in audioSources.candidates(
            song,
            AudioQuality.lossless,
            lookupTimeout: const Duration(milliseconds: 1800),
            lookupBudget: const Duration(seconds: 5),
          )) {
            if (request != _playbackRequest) return null;
            try {
              final length = await _audioPlayer
                  .setAudioSource(
                    AudioSource.uri(audio.uri, tag: mediaItem),
                    initialPosition: startPosition,
                  )
                  .timeout(const Duration(seconds: 4));
              if (request != _playbackRequest) return null;
              if (_looksTruncated(song, length)) continue;
              return audio;
            } catch (_) {
              if (request != _playbackRequest) return null;
            }
          }
          return null;
        }

        selected = await loadPreferredAudio<ProviderAudio>(
          youtube: loadYouTube,
          fallback: !lowQuality && _loadedStreamQuality == AudioQuality.lossless
              ? loadLosslessFallback
              : null,
          isCurrent: () => request == _playbackRequest,
        );
        if (request != _playbackRequest) return;
        if (selected == null) {
          throw StateError('No usable audio stream was available');
        }
      } else if (cached == null && localOverride == null) {
        final effectiveUrl = song.audioUrl;
        final AudioSource source;
        if (song.isAsset) {
          source = AudioSource.asset(effectiveUrl, tag: mediaItem);
        } else if (effectiveUrl.startsWith('/')) {
          source = AudioSource.file(effectiveUrl, tag: mediaItem);
        } else {
          source = AudioSource.uri(Uri.parse(effectiveUrl), tag: mediaItem);
        }
        await _audioPlayer.setAudioSource(source, initialPosition: startPosition);
        if (request != _playbackRequest) return;
        if (variant != null) {
          selected = (
            uri: Uri.parse(effectiveUrl),
            source: song.displaySource,
            codec: '',
            bitrate: null,
            bitDepth: null,
            sampleRate: null,
          );
        }
      }

      if (request != _playbackRequest) return;
      _useCachedSource(cached?.uri);
      if (selected != null) {
        streamSource = selected.source;
        streamCodec = selected.codec.isEmpty ? null : selected.codec;
        streamBitrate = selected.bitrate;
        streamBitDepth = selected.bitDepth;
        streamSampleRate = selected.sampleRate;
      }
      final startVolume = crossfadeIncoming ? 0.0 : 1.0;
      if ((!song.isLiveRadio && _audioPlayer.speed != _playbackSpeed) ||
          _audioPlayer.volume != startVolume) {
        await Future.wait([
          if (!song.isLiveRadio && _audioPlayer.speed != _playbackSpeed)
            _audioPlayer.setSpeed(_playbackSpeed),
          if (_audioPlayer.volume != startVolume)
            _audioPlayer.setVolume(startVolume),
        ]);
      }
      if (request != _playbackRequest) return;
      _hasLoadedTrack = true;
      if (_audioPlayer.playing && _audioPlayer.processingState == ProcessingState.ready) {
        _analyticsAudioReady();
      }
      _localSeekable = cached != null || localOverride != null ||
          song.isAsset || song.isLocalDevice;
      artwork.recoverIfMissing(song);
      _publishBuffered(_audioPlayer.bufferedPosition);
      _isLoadingTrack = false;
      _resumePosition = null;
      unawaited(_savePlayback(position: startPosition));
      unawaited(syncPlaybackEngine());
      if (_playWhenReady) unawaited(_startPlayback(request, song));
      if (cached == null &&
          selected != null &&
          selected.uri.scheme != 'navidrome' &&
          variant != null &&
          !_dataSaverMode) {
        unawaited(_cacheForCurrentSeek(song, variant, selected, request));
      }
      if (!_recordedCurrentTrack) {
        _recordedCurrentTrack = true;
        _recordHistory(song);
        unawaited(_scrobbleService.submitListen(song));
      }
      notifyListeners();
      final nextIndex = _currentIndex + 1;
      final canWarmNext = hasNextTrackWarmupHeadroom(
        buffered: _audioPlayer.bufferedPosition,
        position: _audioPlayer.position,
        buffering: _audioPlayer.processingState == ProcessingState.buffering,
      );
      if (canWarmNext &&
          !_dataSaverMode &&
          !_isShuffling &&
          nextIndex < _queue.length) {
        final next = _queue[nextIndex];
        if (next.isYouTubeMusic) {
          unawaited(warmHomeTrack(next.youtubeVideoId));
        }
      }
      if (canWarmNext &&
          AppPreferences.instance.preferMusicOnlyVersion &&
          !_dataSaverMode &&
          !_isShuffling &&
          nextIndex < _queue.length) {
        unawaited(_prepareNextMusicOnlyVersion(request, nextIndex));
      }
    } catch (e) {
      if (request != _playbackRequest) return;
      if (crossfadeIncoming) {
        _cancelCrossfade();
      }
      // Schedule recovery even if the failed native source cannot pause.
      // The failure handler owns the best-effort outgoing pause.
      _handlePlaybackFailure(request, song, resumeAt: startPosition);
    } finally {
      // Optional network work must not compete with opening the audio source.
      // On a failed first attempt it still starts, even if playback retries.
      if (request == _playbackRequest && retryAttempt == 0 && !reuseCurrent) {
        unawaited(_loadLyrics(song));
        if (!_soulmateGuest && _extendMix &&
            _canAutoPlaySeed(song) &&
            (!hasUpcomingSongs ||
                (_queue.length - _currentIndex == 2 && upcomingIsAutoPlay))) {
          unawaited(_appendUpNextMix(request, song));
        }
      }
    }
  }

  Future<void> _startPlayback(int request, Song song) async {
    if (request != _playbackRequest || !_playWhenReady) return;
    if (_audioInterruptions.isNotEmpty) {
      _resumeAfterInterruption = request;
      return;
    }
    try {
      await _audioPlayer.play();
      // Audio activation can return without starting native playback.
      if (request == _playbackRequest && mediaPlaybackRequested &&
          _hasLoadedTrack && !_audioPlayer.playing &&
          _audioPlayer.processingState != ProcessingState.completed) {
        _handlePlaybackFailure(request, song);
      }
    } catch (_) {
      if (request == _playbackRequest && mediaPlaybackRequested &&
          _hasLoadedTrack) {
        _handlePlaybackFailure(request, song);
      }
    }
  }

  void _handlePlaybackFailure(int request, Song song, {Duration? resumeAt}) {
    if (request != _playbackRequest || _retryTimer != null) return;
    _analyticsStartup?.finish(success: false, failure: AnalyticsFailure.unknown);
    _analyticsStartup = null;
    _analyticsBuffer?.finish(success: false);
    _analyticsBuffer = null;
    final position = resumeAt ?? (_hasLoadedTrack ? _audioPlayer.position : null);
    _resumePosition = position;
    if (position != null) _position.value = position;
    final cached = _cachedSource;
    if (_hasLoadedTrack && cached != null) {
      _playbackCache.discard(cached);
      _useCachedSource(null);
    }
    // A failed cue or an explicit pause is never permission to restart.
    final retry = _playWhenReady && song.isYouTubeMusic && !_playingDownload &&
        _retryAttempt < _maxPlaybackRetries;
    if (retry) {
      _youtube.invalidateAudio(song.youtubeVideoId,
          lowQuality: _dataSaverMode ||
              AudioSources.instance.streamQuality == AudioQuality.low);
      if (_audioInterruptions.isNotEmpty) {
        _resumeAfterInterruption = request;
      } else {
        _schedulePlaybackRetry(request, song, position);
      }
    } else {
      _playWhenReady = false;
      _resumeAfterInterruption = null;
    }
    _bufferTimer?.cancel();
    _bufferTimer = null;
    _reportPlaybackError(song, retrying: retry);
    if (_audioPlayer.playing) {
      unawaited(_audioPlayer.pause().catchError((Object _) {}));
    }
  }

  void _schedulePlaybackRetry(int request, Song song, Duration? position) {
    if (request != _playbackRequest || !_playWhenReady ||
        _audioInterruptions.isNotEmpty || _retryTimer != null) return;
    final attempt = _retryAttempt + 1;
    if (attempt > _maxPlaybackRetries) {
      _playWhenReady = false;
      _reportPlaybackError(song);
      return;
    }
    final delay = Duration(seconds: 1 << attempt);
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (request != _playbackRequest || !_playWhenReady) return;
      if (_audioInterruptions.isNotEmpty) {
        _resumeAfterInterruption = request;
        return;
      }
      unawaited(_playSong(song, queue: _queue, retryAttempt: attempt,
          startAt: position));
    });
  }

  Future<void> _appendUpNextMix(int request, Song seed) {
    if (_soulmateGuest || !_extendMix || request != _playbackRequest || !_canAutoPlaySeed(seed) ||
        (hasUpcomingSongs && !upcomingIsAutoPlay &&
          _listAutoPlay.mode != ListAutoPlayMode.similarSongs)) {
      return Future.value();
    }
    if (_autoPlayLoadingRequest == request) {
      return _autoPlayPending ?? Future.value();
    }
    final generation = _autoPlayGeneration;
    if (_autoPlayBudget.exhausted(request, generation)) return Future.value();
    _autoPlayLoadingRequest = request;
    final pending =
        _fillAutoPlay(request, generation, seed).whenComplete(() {
      if (_autoPlayLoadingRequest != request ||
          generation != _autoPlayGeneration) {
        return;
      }
      _autoPlayLoadingRequest = null;
      _autoPlayPending = null;
      if (request == _playbackRequest) notifyListeners();
    });
    _autoPlayPending = pending;
    notifyListeners();
    return pending;
  }

  Future<void> _fillAutoPlay(int request, int generation, Song seed) async {
    bool current() => !_soulmateGuest && _extendMix &&
        request == _playbackRequest && generation == _autoPlayGeneration;
    while (current() && _autoPlayBudget.reserve(request, generation)) {
      try {
        await _fetchAndAppendUpNext(request, generation, seed);
      } catch (_) {
        // Catalog outages must not abort the ongoing audio.
      }
      if (!current() || hasUpcomingSongs) return;
      if (!_autoPlayBudget.exhausted(request, generation)) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    }
    if (current() && !hasUpcomingSongs && _listAutoPlay.mode == ListAutoPlayMode.similarSongs &&
        _listAutoPlay.hasParked) {
      // Radio has no eligible related tracks; continue the remaining source
      // list without a blocking Retry dialog. No replay or audio reload.
      _restoreList(automaticFallback: true);
      unawaited(_savePlayback());
    }
  }

  bool _isQueuedAutoPlayItem(YouTubeVideoItem item) {
    final song = item.toSong();
    return _queue.any((existing) =>
        _matchesSong(existing, song) ||
        (item.videoId.isNotEmpty &&
            (existing.youtubeVideoId == item.videoId || existing.id == item.videoId)));
  }

  Future<void> _fetchAndAppendUpNext(
      int request, int generation, Song seed) async {
    bool current() => !_soulmateGuest && _extendMix &&
        request == _playbackRequest &&
        generation == _autoPlayGeneration;
    // A reserve is valid for one refill of this same radio only. It
    // can bridge slow networks without turning search hits into radio.
    final preferredSeed = _personalizedRecommendations ? _discovery.radioSeed(seed) : seed;
    final radio = identical(preferredSeed, seed) ||
        RecommendationFilter.allowsAutomaticSong(preferredSeed) ? preferredSeed : seed;
    final artist = radio.artist.split(RegExp(r'[,;&]')).first.trim();
    final existing = _queue.map(recordingKey).toSet();
    final ids = {for (final song in _queue) song.youtubeVideoId, for (final song in _queue) song.id};
    bool queued(YouTubeVideoItem item) => ids.contains(item.videoId) ||
        ids.contains('yt_${item.videoId}') || existing.contains(recordingKey(item.toSong()));
    final reserve = _autoPlayTracks.contains(seed)
        ? _radioReserve.where((item) => RecommendationFilter.allowsAutomaticVideo(item) &&
            !queued(item)).toList(growable: false)
        : const <YouTubeVideoItem>[];
    final picks = await RecommendationFilter.autoPlayCandidates(
      seed: seed,
      keepRadioOrder: true,
      mix: () => radio.isYouTubeMusic || autoPlayMixLoaderForTesting != null
          ? radioPage(
        load: () => autoPlayMixLoaderForTesting?.call(radio) ??
            _youtube.fetchUpNextMix(radio.youtubeVideoId),
        reserve: reserve,
        dataSaver: _dataSaverMode,
        isCurrent: current,
      ) : Future.value(const <YouTubeVideoItem>[]),
      fallback: () async {
        if (!current() || artist.isEmpty || artist == 'YouTube Music') {
          return const [];
        }
        return (await boundedHomePart(_youtube.searchCatalog(artist),
            const YouTubeSearchResult(), budget: const Duration(milliseconds: 1600))).items;
      },
      isQueued: queued,
    );
    if (!current()) return;
    final previous = reserve.map((item) => item.videoId).toSet();
    final planned = _discovery.plan(
      seed: seed,
      candidates: picks.where(RecommendationFilter.allowsAutomaticVideo)
          .map((item) => item.toSong()),
      exclude: _queue,
      trail: _playedOrder.reversed.take(4).toList().reversed,
      history: _personalizedRecommendations ? _history : const [],
      favorites: _personalizedRecommendations ? _favorites : const [],
      limit: 4,
    );
    // Data saver consumes a single result page in small batches. No
    // candidate lives across more than one subsequent refill.
    final used = planned.map((song) => song.youtubeVideoId).toSet();
    _radioReserve = picks.where((item) => RecommendationFilter.allowsAutomaticVideo(item) &&
        !used.contains(item.videoId) && !previous.contains(item.videoId)).take(12).toList();
    var added = false;
    for (final next in planned) {
      if (RecommendationFilter.allowsAutomaticSong(next) &&
          !_isQueuedAutoPlayItem(YouTubeVideoItem.fromSong(next)) &&
          !_queue.any((song) => recordingKey(song) == recordingKey(next))) {
        _queue.add(next);
        _autoPlayTracks.add(next);
        added = true;
      }
    }
    if (added) {
      unawaited(_savePlayback());
      notifyListeners();
      final next = _queue.elementAtOrNull(_currentIndex + 1);
      if (!_dataSaverMode &&
          !_isShuffling &&
          _hasLoadedTrack &&
          hasNextTrackWarmupHeadroom(buffered: _audioPlayer.bufferedPosition,
              position: _audioPlayer.position, buffering: isBuffering) &&
          next?.isYouTubeMusic == true) {
        unawaited(warmHomeTrack(next!.youtubeVideoId));
      }
    }
  }

  void _reportPlaybackError(Song song, {bool retrying = false}) {
    Diagnostics.record(DiagnosticEvent.playback);
    _isLoadingTrack = false;
    _hasLoadedTrack = false;
    _readySeekVariant = null;
    _localSeekable = false;
    _buffered.value = Duration.zero;
    if (_cachedSource == null) _playbackCache.keepInUse(null);
    _lastFailedSong = retrying ? null : song;
    _playbackError = retrying ? null : ErrorHumor.nextPlaybackLine(song.title);
    unawaited(_savePlayback());
    notifyListeners();
  }

  int _lyricsRequest = 0;

  void _artworkChanged() {
    final song = _currentSong;
    final url = artwork.resolvedUrl;
    if (song == null || url == null) {
      _artworkColors = ArtworkColors.defaultTheme;
      return;
    }
    unawaited(ArtworkPaletteService.extractFromUrl(url, provider: artwork.forSong(song)).then((colors) {
      if (identical(_currentSong, song) && artwork.resolvedUrl == url) {
        _artworkColors = colors;
        notifyListeners();
      }
    }));
  }

  bool get canRetryCurrentLyrics {
    final song = _currentSong;
    return song != null && !song.isLiveRadio && !song.isAsset &&
        !_isLoadingLyrics && _lyrics.isEmpty;
  }

  Future<void> retryCurrentLyrics() async {
    final song = _currentSong;
    if (song == null || !canRetryCurrentLyrics) return;
    _isLoadingLyrics = true;
    notifyListeners();
    await _loadLyrics(song, refresh: true);
  }

  Future<void> _loadLyrics(Song song, {bool refresh = false}) async {
    if (!identical(_currentSong, song)) return;
    final request = ++_lyricsRequest;
    if (song.isLiveRadio || song.isAsset) {
      _lyricsService.cancel();
      return;
    }
    final downloaded = _downloadService.downloadedSongForLyrics(song);
    final stored = downloaded == null || refresh
        ? null
        : await DownloadLyricsStore.instance.read(downloaded);
    if (request != _lyricsRequest || !identical(_currentSong, song)) return;
    if (stored != null) {
      _lyrics = stored;
      _isLoadingLyrics = false;
      notifyListeners();
      return;
    }
    final fetched = await _lyricsService.fetchLyrics(
      title: song.title,
      artist: song.artist,
      album: song.album,
      duration: _duration > Duration.zero ? _duration : song.duration,
      videoId: song.youtubeVideoId,
      rankByRecording: true,
      refresh: refresh,
      retryTransient: true,
      shouldRetry: () => identical(_currentSong, song) &&
          (WidgetsBinding.instance.lifecycleState == null ||
              WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed),
    );
    if (request != _lyricsRequest || !identical(_currentSong, song)) return;
    _lyrics = fetched;
    if (downloaded != null) {
      final store = DownloadLyricsStore.instance;
      bool stillDownloaded() =>
          _downloadService.downloadedSongForLyrics(song)?.id == downloaded.id;
      if (fetched.provider == LyricsProvider.lrclib && !fetched.isEmpty) {
        unawaited(store.save(downloaded, fetched, stillDownloaded: stillDownloaded));
      } else if (refresh || !fetched.isEmpty) {
        unawaited(store.prefetch(downloaded, stillDownloaded: stillDownloaded));
      }
    }
    _isLoadingLyrics = false;
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    if (_soulmateGuest) {
      await soulmateGuestCommand?.call(isPlaying ? 'pause' : 'play');
      return;
    }
    final song = _currentSong;
    if (song == null) return;
    if (_isLoadingTrack) {
      if (_playWhenReady) {
        await pausePlayback();
      } else {
        await resumePlayback();
      }
      return;
    }
    if (_audioInterruptions.isNotEmpty && _resumeAfterInterruption != null) {
      await pausePlayback();
      return;
    }
    if (_retryTimer != null) {
      await pausePlayback();
      return;
    }
    if (!_hasLoadedTrack) {
      await playSong(song, queue: _queue);
    } else if (_audioPlayer.playing) {
      await pausePlayback();
    } else {
      await resumePlayback();
    }
  }

  Future<bool> setBeatWaves(bool enabled) async {
    try {
      if (enabled &&
          await _platformChannel.invokeMethod<bool>('allowPlaybackPulse') !=
              true) {
        return false;
      }
      _beatWaves = enabled;
      _syncBeatWaves();
      notifyListeners();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('beat_waves', enabled);
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  void _syncBeatWaves() {
    if (_beatWaves && _isPlaying) {
      _beatTimer ??= Timer.periodic(const Duration(milliseconds: 55), (_) {
        unawaited(_sampleBeat());
      });
    } else if (_beatTimer != null) {
      _beatTimer?.cancel();
      _beatTimer = null;
      unawaited(_sampleBeat());
    }
  }

  Future<void> _sampleBeat() async {
    if (_readingBeat) return;
    final visible =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    final session = _beatWaves && _isPlaying && visible
        ? _audioPlayer.androidAudioSessionId ?? 0
        : 0;
    if (session == 0 && !_beatSessionActive) return;
    _readingBeat = true;
    try {
      final level = await _platformChannel.invokeMethod<double>(
        'playbackPulse',
        {'sessionId': session},
      );
      _beatSessionActive = session > 0;
      _beatWaveLevel = session == 0
          ? 0
          : _beatWaveLevel * 0.54 + (level ?? 0) * 0.46;
    } on PlatformException {
      _beatWaveLevel = 0;
    } on MissingPluginException {
      _beatWaveLevel = 0;
    } finally {
      _readingBeat = false;
      if (session > 0 && (!_isPlaying || !_beatWaves)) unawaited(_sampleBeat());
    }
  }

  Future<void> seek(Duration position) async {
    if (_soulmateGuest) {
      await soulmateGuestCommand?.call('seek', position: position);
      return;
    }
    await _seekInternal(position);
  }

  Future<void> _seekInternal(Duration position) async {
    if (_isLoadingTrack || _currentSong == null) return;
    manualQuality.cancel();
    higherLossy.cancel();
    if (!_soulmateGuest) _sought = true;
    _cancelCrossfade();
    final request = _playbackRequest;
    if (position.isNegative) position = Duration.zero;
    if (_duration > Duration.zero && position > _duration) position = _duration;
    if (_hasLoadedTrack) {
      final readyVariant = _readySeekVariant;
      if (readyVariant != null && _playbackCache.limitMb > 0 && !lossless.active) {
        // Switch on an explicit seek, not during uninterrupted playback.
        await _playSong(_currentSong!, queue: _queue, startAt: position,
            reuseCurrent: true, startPlaying: _playWhenReady,
            seekCacheVariant: readyVariant);
        return;
      }
      await _audioPlayer.seek(position);
      if (request == _playbackRequest) _position.value = _audioPlayer.position;
    } else {
      _resumePosition = _validResumePosition(_currentSong!, position);
      _position.value = _resumePosition!;
    }
    if (request == _playbackRequest) await _savePlayback();
  }

  Future<void> stopPlayback({bool keepSelection = false}) =>
      _stopPlayback(keepSelection: keepSelection);

  Future<void> _stopPlayback({bool keepSelection = false,
      bool retainQueue = false, bool discardOutgoing = false}) async {
    _analyticsStartup?.cancel();
    _analyticsStartup = null;
    _analyticsBuffer?.finish(success: false);
    _analyticsBuffer = null;
    _analyticsReady = false;
    _analyticsEndRecommendation();
    _outputRefresh?.cancel();
    manualQuality.cancel();
    higherLossy.cancel();
    lossless.cancel();
    _playWhenReady = false;
    final checkpoint = discardOutgoing
        ? _discardPlaybackCheckpoint()
        : _savePlayback();
    final song = _currentSong;
    final position = song == null
        ? Duration.zero
        : _validResumePosition(song, _checkpointPosition);
    _cancelCrossfade();
    _cancelSleepFade();
    _resumeAfterInterruption = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _bufferTimer?.cancel();
    _bufferTimer = null;
    final request = ++_playbackRequest;
    _hasLoadedTrack = false;
    _isLoadingTrack = false;
    _requestedYouTubeSong = null;
    _resumePosition = keepSelection ? position : null;
    _readySeekVariant = null;
    _localSeekable = false;
    _buffered.value = Duration.zero;
    _position.value = keepSelection ? position : Duration.zero;
    if (!keepSelection) {
      _lyricsRequest++;
      _lyricsService.cancel();
      _lyrics = const LyricsResult();
      LyricsMeaningService.instance.invalidateTrack();
      _isLoadingLyrics = false;
      _currentSong = null;
      artwork.select(null);
      if (!retainQueue || _queue.isEmpty) {
        _queue = [];
        _newSession();
        _autoPlayTracks.clear();
        _origin = null;
      } else {
        _clearRadioMemory();
        _shuffleCycle.reset();
        _pinnedNext.removeWhere((item) => !_queue.contains(item));
      }
      _playedOrder.clear();
      _currentIndex = -1;
      _duration = Duration.zero;
    }
    _playbackError = null;
    _lastFailedSong = null;
    cancelSleepTimer();
    if (discardOutgoing) notifyListeners();
    await _audioPlayer.stop();
    if (request == _playbackRequest) {
      _useCachedSource(null);
      unawaited(syncPlaybackEngine());
      notifyListeners();
    }
    await checkpoint;
  }

  void _rememberTransition({required bool manualNext}) {
    final song = _currentSong;
    if (_soulmateGuest || song == null || _currentIndex < 0 || !_personalizedRecommendations || !_extendMix ||
        !song.isYouTubeMusic || !_hasLoadedTrack || _sought) {
      return;
    }
    final skipped = _discovery.leave(song,
        automatic: _autoPlayTracks.contains(song),
        manualNext: manualNext,
        position: manualNext ? _checkpointPosition : _duration,
        duration: _duration,
        healthy: !manualNext ||
            (_audioPlayer.playing && _audioPlayer.processingState == ProcessingState.ready));
    if (!skipped || _isShuffling || !upcomingIsAutoPlay) return;
    // Only reorder an untouched, generated suffix, never any user entry.
    final start = _currentIndex + 1;
    final tail = _queue.sublist(start);
    if (tail.length < 2 || tail.length > 6) return;
    final replanned = _discovery.plan(seed: song, candidates: tail,
        trail: _playedOrder.reversed.take(4).toList().reversed,
        favorites: _favorites, history: _history, limit: tail.length);
    if (replanned.length == tail.length) _queue.setAll(start, replanned);
  }

  Future<void> playNext() => _advance(manualNext: true);

  Future<void> _advance({required bool manualNext}) async {
    if (_soulmateGuest) return;
    if (_queue.isEmpty || (!manualNext && !mediaPlaybackRequested)) return;
    _cancelCrossfade();
    _cancelSleepFade();
    if (_pruneHiddenAutomaticQueue()) {
      unawaited(_savePlayback());
      notifyListeners();
    }
    _rememberTransition(manualNext: manualNext);
    var index = _nextAdvanceIndex();
    final seed = _currentSong;
    if (manualNext && index < 0 && _extendMix && seed != null && _canAutoPlaySeed(seed)) {
      final request = _playbackRequest;
      final generation = _autoPlayGeneration;
      await _appendUpNextMix(request, seed).timeout(const Duration(seconds: 12), onTimeout: () {});
      if (request != _playbackRequest || generation != _autoPlayGeneration || _soulmateGuest) return;
      index = _nextAdvanceIndex();
    }
    if (index >= 0) {
      if (manualNext) _analyticsEndRecommendation(skipped: true);
      await playSong(_queue[index], queue: _queue);
    } else if (!manualNext) {
      await pausePlayback();
      await seek(Duration.zero);
    }
  }

  // Serialize transport presses so a second tap sees the completed seek.
  Future<void> playPrevious() {
    if (_soulmateGuest) return Future<void>.value();
    final request = _playbackRequest;
    final pending = _previousPending ?? Future<void>.value();
    final action = pending.then((_) async {
      if (request != _playbackRequest || _currentSong == null) return;
      if (_checkpointPosition > const Duration(seconds: 3)) {
        await seek(Duration.zero);
        return;
      }
      int prior = -1;
      while (_playedOrder.isNotEmpty && prior < 0) {
        final track = _playedOrder.removeLast();
        prior = _queue.indexOf(track);
      }
      if (prior < 0 && !_isShuffling) prior = _currentIndex - 1;
      if (prior < 0 || prior >= _queue.length) {
        await seek(Duration.zero);
        return;
      }
      final playing = _playWhenReady;
      await _playSong(_queue[prior], queue: _queue, steppingBack: true,
          startAt: Duration.zero, startPlaying: playing);
    });
    _previousPending = action;
    return action.whenComplete(() {
      if (identical(_previousPending, action)) _previousPending = null;
    });
  }

  @override
  void dispose() {
    _cancelPendingAutoPlay();
    _lyricsRequest++;
    _lyricsService.cancel();
    _outputRefresh?.cancel();
    _playbackCache.removeListener(_cacheSettingsChanged);
    DislikedTracks.instance.removeListener(_onHiddenRecommendationsChanged);
    artwork.dispose();
    AudioSources.instance.removeListener(_losslessSourceChanged);
    manualQuality.removeListener(notifyListeners);
    manualQuality.dispose();
    higherLossy.dispose();
    lossless.dispose();
    _playbackLifecycle.dispose();
    AppPreferences.instance.removeListener(_onPreferencesChanged);
    _cancelCrossfade(restoreVolume: false);
    for (final sub in _playerListeners) {
      unawaited(sub.cancel());
    }
    _playerListeners.clear();
    for (final subscription in _audioSubscriptions) {
      unawaited(subscription.cancel());
    }
    _retryTimer?.cancel();
    _bufferTimer?.cancel();
    YouTubeMusicAuth().removeListener(_onYouTubeAuthChanged);
    _beatTimer?.cancel();
    _sleepTicker?.cancel();
    _audioPlayer.dispose();
    super.dispose();
  }
}
