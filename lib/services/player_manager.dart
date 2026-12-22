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
import 'app_preferences.dart';
import 'weak_network_budget.dart';
import 'artwork_palette.dart';
import 'audio_sources.dart';
import 'diagnostics.dart';
import 'download_service.dart';
import 'lyrics_service.dart';
import 'music_request_order.dart';
import 'playback_cache.dart';
import 'playback_artwork.dart';
import 'playback_engine_config.dart';
import 'recommendation_filter.dart';
import 'session_discovery.dart';
import 'scrobble_service.dart';
import 'usage_tracker.dart';
import 'youtube_api_service.dart';
import 'youtube_music_auth.dart';
import 'youtube_public_client.dart' show normalizationGain;
import 'lossless_upgrade.dart';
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
  int? streamBitrate;
  String? streamCodec;
  String? streamSource;
  int? streamBitDepth;
  int? streamSampleRate;

  final DownloadService _downloadService = DownloadService();
  final _playbackCache = PlaybackCache.instance;
  Uri? _cachedSource;
  bool _downloadsReady = false;
  bool _audioSourcesReady = false;
  AudioQuality? _loadedStreamQuality;
  Duration? _resumePosition;
  final _checkpointClock = Stopwatch()..start();
  Future<void> _checkpointWrite = Future.value();
  late final AppLifecycleListener _playbackLifecycle;
  final YouTubeApiService _youtube = YouTubeApiService();
  final _shuffleCycle = ShuffleCycle();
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
  bool _isLoadingTrack = false;
  bool get isLoadingTrack => _isLoadingTrack;
  bool get isBuffering =>
      _isLoadingTrack ||
      (_isPlaying &&
          _audioPlayer.processingState == ProcessingState.buffering);
  bool _hasLoadedTrack = false;
  Timer? _retryTimer;
  bool get isWaitingToRetry => _retryTimer != null;
  Timer? _bufferTimer;
  int _retryAttempt = 0;
  bool _recordedCurrentTrack = false;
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
  bool get hasUpcomingSongs => _currentIndex + 1 < _queue.length;
  bool get upcomingIsAutoPlay => hasUpcomingSongs &&
      _queue.skip(_currentIndex + 1).every(_autoPlayTracks.contains);
  bool get canSkipToNext => _queue.isNotEmpty &&
      (hasUpcomingSongs || (_isShuffling && _queue.length > 1) ||
       _loopMode == LoopModeOption.all);

  void retryAutoPlay() {
    final seed = _currentSong;
    if (_extendMix && seed != null && seed.isYouTubeMusic &&
        !hasUpcomingSongs && !isFindingAutoPlay) {
      unawaited(_appendUpNextMix(_playbackRequest, seed));
    }
  }

  void toggleAutoPlayMix() => setAutoPlayMix(!_extendMix);

  void setAutoPlayMix(bool enabled) {
    if (_extendMix == enabled) return;
    _extendMix = enabled;
    // A rapid off/on must start a new request and never revive the old picks.
    _autoPlayGeneration++;
    _autoPlayLoadingRequest = null;
    _autoPlayPending = null;
    _autoPlayRetriedRequest = null;
    if (!enabled) {
      _clearRadioMemory();
      _removeAutoPlayTracks();
    }
    final seed = _currentSong;
    if (_extendMix && seed != null && seed.isYouTubeMusic) {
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
  List<Song> get favorites => List.unmodifiable(_favorites.where(AiCatalogPolicy.allowsSong));

  bool _personalizedRecommendations = true;
  bool get personalizedRecommendations => _personalizedRecommendations;

  Future<void> setPersonalizedRecommendations(bool enabled) async {
    _personalizedRecommendations = enabled;
    if (!enabled) _clearRadioMemory();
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
      List.unmodifiable(_recentSearchPlays.where(AiCatalogPolicy.allowsSong));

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

  PlayerManager._internal() {
    lossless.addListener(() {
      notifyListeners();
      unawaited(syncPlaybackEngine());
    });
    artwork.addListener(_artworkChanged);
    _downloadService.ready.whenComplete(() => _downloadsReady = true);
    AudioSources.instance.ready.whenComplete(() => _audioSourcesReady = true);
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

  void _onPreferencesChanged() {
    unawaited(syncPlaybackEngine());
  }

  void _onYouTubeAuthChanged() {
    if (YouTubeMusicAuth().isSignedIn) {
      unawaited(syncYouTubeLibrary());
    } else if (_ytmPlaylists.isNotEmpty) {
      _ytmPlaylists = [];
      notifyListeners();
    }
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
    _playerListeners.add(player.androidAudioSessionIdStream.distinct().listen((_) {
      if (identical(player, _audioPlayer) && _hasLoadedTrack) unawaited(syncPlaybackEngine());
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
        UsageTracker().setPlaying(state.playing);
        if (state.processingState == ProcessingState.completed) {
          _handleTrackCompleted();
        }
        notifyListeners();
      }),
    );

    _playerListeners.add(
      player.bufferedPositionStream.listen((duration) {
        if (identical(player, _audioPlayer) && _hasLoadedTrack) {
          _buffered.value = duration;
        }
      }),
    );
    _playerListeners.add(
      player.positionStream.listen((position) {
        if (!identical(player, _audioPlayer) || !_hasLoadedTrack) return;
        _position.value = position;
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
          retryAutoPlay();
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
          notifyListeners();
        }
      }),
    );
  }

  bool _hasNextTrackForAdvance() {
    if (_queue.isEmpty) return false;
    if (_isShuffling && _queue.length > 1) return true;
    if (_currentIndex + 1 < _queue.length) return true;
    return _loopMode == LoopModeOption.all;
  }

  int _nextAdvanceIndex() {
    if (_queue.isEmpty) return -1;
    if (_isShuffling && _queue.length > 1) {
      return _shuffleCycle.next(_queue, _currentIndex,
          automatic: _autoPlayTracks, pinned: _pinnedNext);
    }
    if (_currentIndex + 1 < _queue.length) {
      return _currentIndex + 1;
    }
    if (_loopMode == LoopModeOption.all) {
      return 0;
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
      final first = _audioInterruptions.isEmpty;
      if (!_audioInterruptions.add(source)) return;
      if (first &&
          (_audioPlayer.playing || _isLoadingTrack || isWaitingToRetry)) {
        _resumeAfterInterruption = _playbackRequest;
      }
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
        _hasLoadedTrack) {
      unawaited(_startPlayback(request, song));
    }
  }

  Future<void> pausePlayback() async {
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
    await _audioPlayer.pause();
    if (request == _playbackRequest) await _savePlayback();
  }

  Future<void> resumePlayback() async {
    _playWhenReady = true;
    _cancelSleepFade();
    if (!_isCrossfading) {
      try {
        await _audioPlayer.setVolume(1.0);
      } catch (_) {}
    }
    final song = _currentSong;
    if (song == null) return;
    if (_hasLoadedTrack) {
      await _startPlayback(_playbackRequest, song);
    } else {
      await playSong(song, queue: _queue);
    }
  }

  Future<void> _handleTrackCompleted() async {
    final song = _currentSong;
    if (_isLoadingTrack || !_hasLoadedTrack || song == null) return;
    final position = _audioPlayer.position;
    final stoppedShort = position > Duration.zero &&
        position + const Duration(seconds: 8) < _duration;
    if (song.isYouTubeMusic &&
        (_looksTruncated(song, _duration) || stoppedShort) &&
        _downloadService.resolveLocalPath(song) == null) {
      _handlePlaybackFailure(_playbackRequest, song);
      return;
    }
    if (_stopAfterTrack) {
      _stopAfterTrack = false;
      await _audioPlayer.pause();
      await seek(Duration.zero);
      notifyListeners();
      return;
    }
    if (_loopMode == LoopModeOption.one) {
      await _audioPlayer.seek(Duration.zero);
      await _audioPlayer.play();
      return;
    }
    if (_extendMix && song.isYouTubeMusic && !hasUpcomingSongs &&
        _loopMode == LoopModeOption.off && _playWhenReady) {
      final request = _playbackRequest;
      if (_autoPlayWaitingAtEnd == request) return;
      _autoPlayWaitingAtEnd = request;
      try {
        await _appendUpNextMix(request, song).timeout(
          const Duration(seconds: 6),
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
      await _audioPlayer.pause();
      await seek(Duration.zero);
    }
  }

  bool _looksTruncated(Song song, Duration? duration) =>
      duration != null &&
      duration > Duration.zero &&
      duration + const Duration(seconds: 12) < song.duration &&
      duration.inMilliseconds < song.duration.inMilliseconds * 0.8;

  Future<void> _loadLibraryData() async {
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
          if (AiCatalogPolicy.allowsSong(song)) {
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
            if (savedQueue is List) {
              final savedAuto = data['autoPlayIndexes'];
              final autoIndexes = savedAuto is List
                  ? savedAuto.whereType<int>().toSet()
                  : <int>{};
              for (var index = 0; index < savedQueue.length; index++) {
                try {
                  final restored = Song.fromJson(savedQueue[index]);
                  if (AiCatalogPolicy.allowsSong(restored)) {
                    _queue.add(restored);
                    if (autoIndexes.contains(index)) _autoPlayTracks.add(restored);
                  }
                } catch (_) {}
              }
            }
            _currentIndex = _queue.indexWhere((item) => _matchesSong(item, song));
            if (_currentIndex < 0) {
              _queue.insert(0, song);
              _currentIndex = 0;
            }
            _queueTitle =
                data['queueTitle'] is String ? data['queueTitle'] : 'Up next';
            _origin = PlaybackOrigin.read(data['origin']);
            if (data['playedOrder'] case final List history) {
              for (final index in history.whereType<int>()) {
                if (savedQueue is List && index >= 0 && index < savedQueue.length &&
                    savedQueue[index] is Map<String, dynamic>) {
                  final prior = Song.fromJson(savedQueue[index] as Map<String, dynamic>);
                  if (AiCatalogPolicy.allowsSong(prior)) {
                    final restoredIndex =
                        _queue.indexWhere((item) => _matchesSong(item, prior));
                    if (restoredIndex >= 0) _playedOrder.add(_queue[restoredIndex]);
                  }
                }
              }
            }

            if (!_extendMix) _removeAutoPlayTracks();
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
      }
    } catch (_) {}
  }

  Future<void> syncYouTubeLibrary() async {
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    if (!auth.isSignedIn || _isSyncingLibrary) return;

    _isSyncingLibrary = true;
    notifyListeners();
    try {
      final results = await Future.wait([
        _youtube.fetchSignedInLikedSongs(),
        _youtube.fetchSignedInPlaylists(),
      ]);
      final remoteLikes = (results[0] as List<YouTubeVideoItem>)
          .map((item) => item.toSong())
          .toList();
      final remotePlaylists = results[1] as List<YouTubePlaylist>;

      var favChanged = false;
      for (final liked in remoteLikes.reversed) {
        if (!_favorites.any((existing) => _matchesSong(existing, liked))) {
          _favorites.insert(0, liked);
          favChanged = true;
        }
      }
      if (favChanged) {
        await _saveList(_favKey, _favorites.map((s) => s.toJson()).toList());
      }
      _ytmPlaylists = remotePlaylists;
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
    final song = _currentSong;
    if (song == null || _isLoadingTrack) return _checkpointWrite;
    _checkpointClock.reset();
    final snapshot = jsonEncode({
      'song': song.toJson(),
      'position':
          _validResumePosition(song, position ?? _checkpointPosition)
              .inMilliseconds,
      'duration': _duration.inMilliseconds,
      'queue': _queue.map((track) => track.toJson()).toList(),
      'queueTitle': _queueTitle,
      'autoPlayIndexes': [
        for (var index = 0; index < _queue.length; index++)
          if (_autoPlayTracks.contains(_queue[index])) index,
      ],
      'playedOrder': _playedOrder.map(_queue.indexOf).where((i) => i >= 0).toList(),
      if (_origin != null) 'origin': _origin!.toJson(),
      'extendMix': _extendMix,
    });
    _checkpointWrite = _checkpointWrite.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_lastPlayedKey, snapshot);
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
    return _favorites.any((item) => _matchesSong(item, song));
  }

  final _likeWrites = <String, Future<void>>{};

  void toggleFavorite(Song song) {
    if (!AiCatalogPolicy.allowsSong(song)) return;
    final bool nowLiked;
    if (isFavorite(song)) {
      _favorites.removeWhere((item) => _matchesSong(item, song));
      nowLiked = false;
    } else {
      _favorites.insert(0, song);
      nowLiked = true;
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
      final pending = _likeWrites[id] ?? Future<void>.value();
      final write = pending.then((_) async {
        if (isFavorite(song) == nowLiked) {
          await _youtube.setVideoLikeStatus(id, liked: nowLiked);
        }
      }).catchError((Object _) {});
      _likeWrites[id] = write;
      unawaited(write.whenComplete(() {
        if (_likeWrites[id] == write) _likeWrites.remove(id);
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
    UsageTracker().recordPlay();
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
    if (!AiCatalogPolicy.allowsSong(song)) return;
    if (_queue.isEmpty) {
      playSong(song);
      return;
    }
    final insertIdx = (_currentIndex + 1).clamp(0, _queue.length);
    final item = _manualItem(song);
    _pinnedNext.add(item);
    _queue.insert(insertIdx, item);
    unawaited(_savePlayback());
    notifyListeners();
  }

  void addToQueue(Song song) {
    if (!AiCatalogPolicy.allowsSong(song)) return;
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
    unawaited(_savePlayback());
    notifyListeners();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    _cancelCrossfade();
    if (newIndex > oldIndex) newIndex--;
    if (newIndex < 0 || newIndex >= _queue.length) return;

    final moved = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, moved);
    // A deliberately placed suggestion is now owned by the listener.
    _autoPlayTracks.remove(moved);
    _pinnedNext.remove(moved);
    if (_currentSong != null) {
      final exact = _queue.indexOf(_currentSong!);
      _currentIndex = exact >= 0 ? exact : _queue.indexWhere((s) => _matchesSong(s, _currentSong!));
      if (newIndex == _currentIndex + 1) _pinnedNext.add(moved);
    }
    unawaited(_savePlayback());
    notifyListeners();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    _cancelCrossfade();
    final removedCurrent = index == _currentIndex;
    final removed = _queue.removeAt(index);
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
          await _audioPlayer.pause();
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
          final wasAutomatic = _autoPlayTracks.remove(_queue[nextIndex]);
          if (_pinnedNext.remove(_queue[nextIndex])) _pinnedNext.add(replacement);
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
      PlaybackOrigin? origin}) =>
      _playSong(song, queue: queue, queueTitle: queueTitle, origin: origin);

  Future<void> playQueueItem(int index) async {
    if (index < 0 || index >= _queue.length) return;
    await _playSong(_queue[index], queue: _queue, queueTitle: _queueTitle);
  }

  final lossless = LosslessUpgrade();
  Future<void> upgradeCurrent(Song song) async {
    if (!isCurrentSong(song) || !_dataSaverMode) return;
    final current = _audioPlayer;
    await lossless.start(
      song: song,
      session: _hasLoadedTrack ? current.androidAudioSessionId ?? 0 : 0,
      duration: _duration,
      allowed: song.isYouTubeMusic && streamSource == 'YouTube Music' && !_isCrossfading,
      candidates: () => AudioSources.instance.candidates(song, AudioQuality.lossless,
          strictRecording: true, lookupBudget: const Duration(seconds: 12)),
    );
  }

  Future<void> changeStreamingQuality(AudioQuality quality) async {
    final sources = AudioSources.instance;
    await sources.ready;
    if (sources.streamQuality == quality) return;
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
  }) async {
    if (!AiCatalogPolicy.allowsSong(song)) return;
    if (queue != null && queue.any((item) => !AiCatalogPolicy.allowsSong(item))) {
      queue = queue.where(AiCatalogPolicy.allowsSong).toList();
    }
    final startPosition = startAt ??
        (!_hasLoadedTrack && isCurrentSong(song) ? _resumePosition : null);
    if (!crossfadeIncoming) {
      _cancelCrossfade();
    }
    _cancelSleepFade();
    if (_hasLoadedTrack) unawaited(_savePlayback());
    _retryTimer?.cancel();
    _retryTimer = null;
    _bufferTimer?.cancel();
    _bufferTimer = null;
    lossless.cancel();
    final request = ++_playbackRequest;
    if (song.isYouTube && !song.isYouTubeMusic) {
      if (_audioPlayer.playing) {
        await _audioPlayer.pause();
      }
      _recordHistory(song);
      _requestedYouTubeSong = song;
      notifyListeners();
      return;
    }

    final sameQueue = identical(queue, _queue);
    if (sameQueue && !steppingBack && retryAttempt == 0 && !reuseCurrent &&
        _hasLoadedTrack && _currentSong != null && !_matchesSong(_currentSong!, song)) {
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

    _currentSong = song;
    _pinnedNext.remove(song);
    _sought = startPosition != null || retryAttempt != 0 || reuseCurrent;
    _resumePosition = startPosition;
    _duration = song.duration;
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
    unawaited(syncPlaybackEngine());
    _retryAttempt = retryAttempt;
    if (retryAttempt == 0 && !reuseCurrent) {
      _recordedCurrentTrack = false;
      _lyrics = const LyricsResult();
      _isLoadingLyrics = !song.isAsset && !song.isLiveRadio;
      artwork.select(song);
      unawaited(_loadLyrics(song));
    }
    notifyListeners();

    if (retryAttempt == 0 &&
        !reuseCurrent &&
        _extendMix &&
        song.isYouTubeMusic &&
        (!hasUpcomingSongs ||
            (_queue.length - _currentIndex == 2 && upcomingIsAutoPlay))) {
      unawaited(_appendUpNextMix(request, song));
    }

    try {
      if (!crossfadeIncoming && song.isYouTubeMusic && _audioPlayer.playing) {
        await _audioPlayer.pause();
      }
      if (request != _playbackRequest) return;
      if (!_downloadsReady) {
        await _downloadService.ready;
      }
      if (request != _playbackRequest) return;
      final localOverride = _downloadService.resolveLocalPath(song);

      final mediaItem = MediaItem(
        id: song.id.isNotEmpty ? song.id : song.audioUrl,
        title: song.title,
        artist: song.artist,
        album: song.album.isNotEmpty ? song.album : song.displaySource,
        duration: song.duration > Duration.zero ? song.duration : null,
        artUri:
            song.imageUrl.startsWith('http') ? Uri.tryParse(song.imageUrl) : null,
      );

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
              song, variant, mediaItem, startPosition, request);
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
      } else if (cached == null) {
        final effectiveUrl = localOverride ?? song.audioUrl;
        final AudioSource source;
        if (song.isAsset && localOverride == null) {
          source = AudioSource.asset(effectiveUrl, tag: mediaItem);
        } else if (effectiveUrl.startsWith('/')) {
          source = AudioSource.file(effectiveUrl, tag: mediaItem);
        } else {
          source = AudioSource.uri(Uri.parse(effectiveUrl), tag: mediaItem);
        }
        await _audioPlayer.setAudioSource(source, initialPosition: startPosition);
        if (request != _playbackRequest) return;
        if (localOverride != null) {
          final saved = _downloadService.downloads
              .where((item) => item.id == song.id)
              .firstOrNull;
          streamSource = saved?.displaySource;
          streamCodec = saved?.localAudioFormat.isNotEmpty == true
              ? saved!.localAudioFormat
              : localOverride.startsWith('/')
                  ? localOverride.split('.').last.toUpperCase()
                  : null;
        } else if (variant != null) {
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
      artwork.recoverIfMissing(song);
      _buffered.value = _audioPlayer.bufferedPosition;
      _isLoadingTrack = false;
      _resumePosition = null;
      unawaited(_savePlayback(position: startPosition));
      unawaited(syncPlaybackEngine());
      if (_playWhenReady) unawaited(_startPlayback(request, song));
      if (cached == null &&
          selected != null &&
          variant != null &&
          !_dataSaverMode) {
        unawaited(_playbackCache.remember(song, variant, selected));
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
      await _audioPlayer.pause();
      if (request == _playbackRequest) {
        _handlePlaybackFailure(request, song, resumeAt: startPosition);
      }
    }
  }

  Future<void> _startPlayback(int request, Song song) async {
    if (request != _playbackRequest) return;
    if (_audioInterruptions.isNotEmpty) {
      _resumeAfterInterruption = request;
      return;
    }
    try {
      await _audioPlayer.play();
    } catch (_) {
      if (_hasLoadedTrack) _handlePlaybackFailure(request, song);
    }
  }

  void _handlePlaybackFailure(int request, Song song, {Duration? resumeAt}) {
    if (request != _playbackRequest || _retryTimer != null) return;
    final position = resumeAt ?? (_hasLoadedTrack ? _audioPlayer.position : null);
    _resumePosition = position;
    final cached = _cachedSource;
    if (_hasLoadedTrack && cached != null) {
      _playbackCache.discard(cached);
      _useCachedSource(null);
    }
    if (!song.isYouTubeMusic || _downloadService.resolveLocalPath(song) != null) {
      _reportPlaybackError(song);
      return;
    }
    _youtube.invalidateAudio(song.youtubeVideoId,
        lowQuality: _dataSaverMode ||
            AudioSources.instance.streamQuality == AudioQuality.low);
    final attempt = _retryAttempt + 1;
    final delay = Duration(seconds: min(30, 1 << min(attempt, 5)));
    _retryTimer = Timer(delay, () {
      if (request != _playbackRequest) return;
      unawaited(_playSong(
        song,
        queue: _queue,
        retryAttempt: attempt,
        startPlaying: _playWhenReady,
        startAt: position,
      ));
    });
    if (_audioPlayer.playing) {
      unawaited(_audioPlayer.pause().catchError((Object _) {}));
    }
    _reportPlaybackError(song);
  }

  Future<void> _appendUpNextMix(int request, Song seed) {
    if (!_extendMix || request != _playbackRequest || !seed.isYouTubeMusic ||
        (hasUpcomingSongs && !upcomingIsAutoPlay)) return Future.value();
    if (_autoPlayLoadingRequest == request) {
      return _autoPlayPending ?? Future.value();
    }
    _autoPlayLoadingRequest = request;
    final generation = _autoPlayGeneration;
    final pending =
        _fetchAndAppendUpNext(request, generation, seed).whenComplete(() {
      if (_autoPlayLoadingRequest != request ||
          generation != _autoPlayGeneration) return;
      _autoPlayLoadingRequest = null;
      _autoPlayPending = null;
      if (request == _playbackRequest) notifyListeners();
    });
    _autoPlayPending = pending;
    notifyListeners();
    return pending;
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
    bool current() => _extendMix &&
        request == _playbackRequest &&
        generation == _autoPlayGeneration;
    // A reserve is valid for one refill of this same radio only. It
    // can bridge slow networks without turning search hits into radio.
    final reserve = _autoPlayTracks.contains(seed) ? _radioReserve : const <YouTubeVideoItem>[];
    final radio = _personalizedRecommendations ? _discovery.radioSeed(seed) : seed;
    final artist = radio.artist.split(RegExp(r'[,;&]')).first.trim();
    final existing = _queue.map(recordingKey).toSet();
    final ids = {for (final song in _queue) song.youtubeVideoId, for (final song in _queue) song.id};
    bool queued(YouTubeVideoItem item) => ids.contains(item.videoId) ||
        ids.contains('yt_${item.videoId}') || existing.contains(recordingKey(item.toSong()));
    final picks = await RecommendationFilter.autoPlayCandidates(
      seed: seed,
      keepRadioOrder: true,
      mix: () async {
        if (_dataSaverMode && reserve.isNotEmpty) return reserve;
        final fresh = await boundedHomePart(
            autoPlayMixLoaderForTesting?.call(radio) ??
                _youtube.fetchUpNextMix(radio.youtubeVideoId),
            const <YouTubeVideoItem>[],
            budget: const Duration(milliseconds: 3600));
        if (!current()) return const [];
        return [...fresh, ...reserve];
      },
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
      candidates: picks.map((item) => item.toSong()),
      trail: _playedOrder.reversed.take(4).toList().reversed,
      history: _personalizedRecommendations ? _history : const [],
      favorites: _personalizedRecommendations ? _favorites : const [],
      limit: 4,
    );
    // Data saver consumes a single result page in small batches. No
    // candidate lives across more than one subsequent refill.
    final used = planned.map((song) => song.youtubeVideoId).toSet();
    _radioReserve = picks.where((item) =>
        !used.contains(item.videoId) && !previous.contains(item.videoId)).take(12).toList();
    var added = false;
    for (final next in planned) {
      if (!_isQueuedAutoPlayItem(YouTubeVideoItem.fromSong(next))) {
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

  void _reportPlaybackError(Song song) {
    Diagnostics.record(DiagnosticEvent.playback);
    _isLoadingTrack = false;
    _hasLoadedTrack = false;
    _lastFailedSong = song;
    _playbackError = ErrorHumor.nextPlaybackLine(song.title);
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
    final fetched = await _lyricsService.fetchLyrics(
      title: song.title,
      artist: song.artist,
      album: song.album,
      duration: _duration > Duration.zero ? _duration : song.duration,
      videoId: song.youtubeVideoId,
      rankByRecording: true,
      refresh: refresh,
    );
    if (request != _lyricsRequest || !identical(_currentSong, song)) return;
    _lyrics = fetched;
    _isLoadingLyrics = false;
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    final song = _currentSong;
    if (_isLoadingTrack || song == null) return;
    if (_audioInterruptions.isNotEmpty && _resumeAfterInterruption != null) {
      await pausePlayback();
      return;
    }
    if (_retryTimer != null) {
      _retryTimer?.cancel();
      _retryTimer = null;
      clearError();
      return;
    }
    if (!_hasLoadedTrack) {
      await playSong(song, queue: _queue);
    } else if (_audioPlayer.playing) {
      await pausePlayback();
    } else if (song.isYouTubeMusic &&
        _downloadService.resolveLocalPath(song) == null &&
        _loadedStreamQuality != AudioSources.instance.streamQuality) {
      await _playSong(song,
          queue: _queue,
          reuseCurrent: true,
          startAt: _audioPlayer.position);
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
    if (_isLoadingTrack || _currentSong == null) return;
    _sought = true;
    _cancelCrossfade();
    final request = _playbackRequest;
    if (position.isNegative) position = Duration.zero;
    if (_duration > Duration.zero && position > _duration) position = _duration;
    if (_hasLoadedTrack) {
      await _audioPlayer.seek(position);
      if (request == _playbackRequest) _position.value = _audioPlayer.position;
    } else {
      _resumePosition = _validResumePosition(_currentSong!, position);
      _position.value = _resumePosition!;
    }
    if (request == _playbackRequest) await _savePlayback();
  }

  Future<void> stopPlayback({bool keepSelection = false}) async {
    _outputRefresh?.cancel();
    lossless.cancel();
    _playWhenReady = false;
    final checkpoint = _savePlayback();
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
    _buffered.value = Duration.zero;
    _position.value = keepSelection ? position : Duration.zero;
    if (!keepSelection) {
      _lyricsRequest++;
      _lyricsService.cancel();
      _lyrics = const LyricsResult();
      _isLoadingLyrics = false;
      _currentSong = null;
      artwork.select(null);
      _queue = [];
      _newSession();
      _autoPlayTracks.clear();
      _playedOrder.clear();
      _origin = null;
      _currentIndex = -1;
      _duration = Duration.zero;
    }
    _playbackError = null;
    _lastFailedSong = null;
    cancelSleepTimer();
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
    if (song == null || !_personalizedRecommendations || !_extendMix ||
        !song.isYouTubeMusic || !_hasLoadedTrack || _sought) return;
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
    if (_queue.isEmpty) return;
    _cancelCrossfade();
    _cancelSleepFade();
    if (!_hasNextTrackForAdvance()) return;
    _rememberTransition(manualNext: manualNext);
    final index = _nextAdvanceIndex();
    if (index >= 0) await playSong(_queue[index], queue: _queue);
  }

  // Serialize transport presses so a second tap sees the completed seek.
  Future<void> playPrevious() {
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
      final playing = _isLoadingTrack ? _playWhenReady : _audioPlayer.playing;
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
    _lyricsRequest++;
    _lyricsService.cancel();
    _outputRefresh?.cancel();
    artwork.dispose();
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
    _beatTimer?.cancel();
    _sleepTicker?.cancel();
    _audioPlayer.dispose();
    super.dispose();
  }
}
