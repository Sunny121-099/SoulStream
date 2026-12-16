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
import 'app_preferences.dart';
import 'artwork_palette.dart';
import 'audio_sources.dart';
import 'diagnostics.dart';
import 'download_service.dart';
import 'lyrics_service.dart';
import 'music_request_order.dart';
import 'playback_cache.dart';
import 'playback_engine_config.dart';
import 'scrobble_service.dart';
import 'usage_tracker.dart';
import 'youtube_api_service.dart';
import 'youtube_music_auth.dart';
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
  final Random _random = Random();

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
  bool _extendMix = false;
  bool get autoPlayMix => _extendMix;

  void toggleAutoPlayMix() {
    final seed = _currentSong;
    if (seed == null || !seed.isYouTubeMusic) return;
    _extendMix = !_extendMix;
    if (_extendMix) unawaited(_appendUpNextMix(_playbackRequest, seed));
    unawaited(_savePlayback());
    notifyListeners();
  }

  List<Song> _queue = [];
  List<Song> get queue => List.unmodifiable(_queue);
  PlaybackOrigin? _origin;
  PlaybackOrigin? get origin => _origin;
  String _queueTitle = 'Up next';
  String get queueTitle => _queueTitle;
  int _currentIndex = -1;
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
  List<Song> get favorites => List.unmodifiable(_favorites);

  bool _personalizedRecommendations = true;
  bool get personalizedRecommendations => _personalizedRecommendations;

  Future<void> setPersonalizedRecommendations(bool enabled) async {
    _personalizedRecommendations = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('personalized_recommendations', enabled);
  }

  List<Song> _history = [];
  List<Song> get history => List.unmodifiable(_history);

  List<UserPlaylist> _playlists = [];
  List<UserPlaylist> get playlists => List.unmodifiable(_playlists);

  List<YouTubePlaylist> _ytmPlaylists = [];
  List<YouTubePlaylist> get ytmPlaylists => List.unmodifiable(_ytmPlaylists);

  List<Song> _recentSearchPlays = [];
  List<Song> get recentSearchPlays => List.unmodifiable(_recentSearchPlays);

  final Map<String, int> _playCounts = {};

  int playCountFor(Song song) => _playCounts[song.id] ?? 0;

  /// Returns local favorites & history ranked by replay love frequency.
  List<Song> get mostPlayedLovedSongs {
    final seen = <String>{};
    final pool = <Song>[
      for (final song in [..._history, ..._favorites])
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
  static const String _fadeOutKey = 'fade_out_on_pause';
  bool _fadeOutOnPause = false;
  bool get fadeOutOnPause => _fadeOutOnPause;

  Future<void> setFadeOutOnPause(bool value) async {
    if (_fadeOutOnPause == value) return;
    _fadeOutOnPause = value;
    unawaited(syncPlaybackEngine());
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_fadeOutKey, value);
    } catch (_) {}
  }

  static const int _maxHistoryItems = 200;
  static const int maxRecentSearchPlays = 10;

  PlayerManager._internal() {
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

  Future<void> syncPlaybackEngine() async {
    final prefs = AppPreferences.instance;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final caps = await _platformChannel.invokeMethod<dynamic>(
          'getAudioCapabilities',
          {'preferUsbDac': prefs.preferUsbDac},
        );
        if (caps is Map) {
          _audioRoute = _parseAudioRoute(caps);
        }
      } catch (_) {}
    }

    final requestedPrecision = prefs.outputPrecision == 'float32'
        ? OutputPrecision.float32
        : OutputPrecision.pcm16;

    final effective = PlaybackConflictResolver.resolve(
      route: _audioRoute,
      requestedOutputPrecision: requestedPrecision,
      bitPerfectRequested: prefs.bitPerfectOutput,
      spatialAudioRequested: prefs.spatialAudio,
      dolbyAtmosRequested: prefs.dolbyAtmos,
      eqEnabled: prefs.eqEnabled,
      loudnessEnabled: prefs.loudnessNormalization,
      disableOnSpeaker: prefs.disableLoudnessOnSpeaker,
      skipSilenceEnabled: _skipSilence,
      fadesEnabled: _fadeOutOnPause,
      manualCrossfadeSeconds: _crossfadeSeconds.toDouble(),
      automixEnabled: prefs.automixEnabled,
      automixModelInstalled: false,
      beatConfidence: 0.0,
    );
    _effectivePlaybackState = effective;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        if (effective.bitPerfectState == BitPerfectState.active) {
          await _platformChannel.invokeMethod<dynamic>('setBitPerfectOutput', {
            'enabled': true,
            'sampleRateHz': _audioRoute.verifiedSampleRateHz,
            'encoding': _audioRoute.verifiedEncoding,
          });
        } else {
          await _platformChannel.invokeMethod<dynamic>('setBitPerfectOutput', {
            'enabled': false,
          });
        }
      } catch (_) {}

      try {
        final suspendAll =
            effective.bitPerfectState == BitPerfectState.active ||
                effective.dolbyAtmosState == DolbyAtmosState.active;
        final eqConfig = SevenBandEqConfig(
          bandsDb: prefs.eqBandsDb,
          bassDb: prefs.eqBassDb,
          trebleDb: prefs.eqTrebleDb,
          balance: prefs.eqBalance,
          presetName: prefs.eqPreset,
        );
        final bandGainsDb = effective.eqActive
            ? eqConfig.effectiveBandGainsDb()
            : List<double>.filled(
                SevenBandEqConfig.centerFrequenciesHz.length,
                0.0,
              );
        final balance = effective.eqActive ? eqConfig.clampedBalance : 0.0;
        final loudnessGainDb = effective.loudnessActive
            ? LoudnessNormalizer.computeGainDb()
            : 0.0;
        await _platformChannel.invokeMethod<dynamic>('applySevenBandDsp', {
          'audioSessionId': _audioPlayer.androidAudioSessionId ?? 0,
          'enabled': effective.eqActive || effective.loudnessActive,
          'bandGainsDb': bandGainsDb,
          'balance': balance,
          'loudnessGainDb': loudnessGainDb,
          'suspendAll': suspendAll,
        });
      } catch (_) {}

      try {
        await _platformChannel.invokeMethod<dynamic>('setSpatialAudio', {
          'enabled': effective.spatialAudioState == SpatialAudioState.active,
        });
      } catch (_) {}
    }

    try {
      await _audioPlayer.setSkipSilenceEnabled(effective.skipSilenceActive);
    } catch (_) {}

    notifyListeners();
  }

  void _bindActivePlayerListeners() {
    for (final sub in _playerListeners) {
      unawaited(sub.cancel());
    }
    _playerListeners.clear();

    final player = _audioPlayer;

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
      return _random.nextInt(_queue.length);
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
    if (_queue.length > 1 && _isShuffling) {
      _currentIndex = _random.nextInt(_queue.length);
      await playSong(_queue[_currentIndex], queue: _queue);
      return;
    }
    if (_queue.isNotEmpty && _currentIndex + 1 < _queue.length) {
      await playNext();
    } else if (_loopMode == LoopModeOption.all && _queue.isNotEmpty) {
      _currentIndex = 0;
      await playSong(_queue[0], queue: _queue);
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

      final lastPlayedStr = prefs.getString(_lastPlayedKey);
      if (lastPlayedStr != null && _playbackRequest == 0) {
        try {
          final data = jsonDecode(lastPlayedStr) as Map<String, dynamic>;
          final song = Song.fromJson(data['song']);
          final duration =
              Duration(milliseconds: (data['duration'] as num?)?.toInt() ?? 0);
          final position =
              Duration(milliseconds: (data['position'] as num?)?.toInt() ?? 0);
          _currentSong = song;
          _duration = duration > Duration.zero ? duration : song.duration;
          _resumePosition = _validResumePosition(song, position);
          _position.value = _resumePosition!;
          final savedQueue = data['queue'];
          if (savedQueue is List) {
            for (final item in savedQueue.whereType<Map<String, dynamic>>()) {
              try {
                _queue.add(Song.fromJson(item));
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
          _extendMix = data['extendMix'] == true;
          notifyListeners();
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
    if (!song.isYouTubeMusic || !YouTubeMusicAuth().isSignedIn) return false;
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
    if (_queue.isEmpty) {
      playSong(song);
      return;
    }
    final insertIdx = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insert(insertIdx, song);
    unawaited(_savePlayback());
    notifyListeners();
  }

  void addToQueue(Song song) {
    if (_queue.isEmpty) {
      playSong(song);
      return;
    }
    _queue.add(song);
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
    if (_currentSong != null) {
      _currentIndex = _queue.indexWhere((s) => _matchesSong(s, _currentSong!));
    }
    unawaited(_savePlayback());
    notifyListeners();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    _cancelCrossfade();
    final removedCurrent = index == _currentIndex;
    _queue.removeAt(index);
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
    _isShuffling = !_isShuffling;
    notifyListeners();
  }

  Future<void> toggleSkipSilence() async {
    _skipSilence = !_skipSilence;
    await syncPlaybackEngine();
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    _crossfadeSeconds = seconds.clamp(0, 8);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_crossfadeKey, _crossfadeSeconds);
    } catch (_) {}
    await syncPlaybackEngine();
  }

  Future<void> toggleDataSaverMode() async {
    _dataSaverMode = !_dataSaverMode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_dataSaverKey, _dataSaverMode);
    } catch (_) {}
    notifyListeners();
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

  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed.clamp(0.5, 2.0);
    try {
      await _audioPlayer.setSpeed(_playbackSpeed);
    } catch (_) {}
    notifyListeners();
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
          _queue[nextIndex] = candidate.toSong();
          if (!_dataSaverMode) {
            unawaited(_youtube.warmPreviewStream(
              candidate.videoId,
              lowQuality: AudioSources.instance.streamQuality == AudioQuality.low,
            ));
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
    await _youtube.warmPreviewStream(videoId,
        lowQuality: sources.streamQuality == AudioQuality.low);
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
  }) async {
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

    if (!identical(queue, _queue)) {
      _extendMix = (queue == null || queue.isEmpty) && song.isYouTubeMusic;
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
      _queue = List<Song>.from(queue);
      _currentIndex = _queue.indexWhere((s) => _matchesSong(s, song));
      if (_currentIndex == -1) {
        _queue.add(song);
        _currentIndex = _queue.length - 1;
      }
    } else {
      _queue = [song];
      _currentIndex = 0;
    }

    _currentSong = song;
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
    _retryAttempt = retryAttempt;
    if (retryAttempt == 0 && !reuseCurrent) {
      _recordedCurrentTrack = false;
      _lyrics = const LyricsResult();
      _isLoadingLyrics = !song.isAsset && !song.isLiveRadio;
      unawaited(_refreshArtworkAndLyrics(song));
    }
    notifyListeners();

    if (retryAttempt == 0 &&
        !reuseCurrent &&
        _extendMix &&
        song.isYouTubeMusic &&
        _queue.length - _currentIndex < 3) {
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
      _buffered.value = _audioPlayer.bufferedPosition;
      _isLoadingTrack = false;
      _resumePosition = null;
      unawaited(_savePlayback(position: startPosition));
      unawaited(syncPlaybackEngine());
      unawaited(_startPlayback(request, song));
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
      if (!_dataSaverMode && !_isShuffling && nextIndex < _queue.length) {
        final next = _queue[nextIndex];
        if (next.isYouTubeMusic) {
          unawaited(_youtube.warmPreviewStream(next.youtubeVideoId,
              lowQuality: audioSources.streamQuality == AudioQuality.low));
        }
      }
      if (AppPreferences.instance.preferMusicOnlyVersion &&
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
        startAt: position,
      ));
    });
    if (_audioPlayer.playing) {
      unawaited(_audioPlayer.pause().catchError((Object _) {}));
    }
    _reportPlaybackError(song);
  }

  Future<void> _appendUpNextMix(int request, Song seed) async {
    final mixItems = await _youtube.fetchUpNextMix(
      seed.youtubeVideoId,
      fallbackQuery: '${seed.artist} ${seed.title}',
    );
    if (!_extendMix || request != _playbackRequest || mixItems.isEmpty) return;
    var added = false;
    for (final item in mixItems) {
      final song = item.toSong();
      if (!_queue.any((existing) => _matchesSong(existing, song))) {
        _queue.add(song);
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
          next?.isYouTubeMusic == true) {
        unawaited(_youtube.warmPreviewStream(next!.youtubeVideoId,
            lowQuality: AudioSources.instance.streamQuality == AudioQuality.low));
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

  Future<void> _refreshArtworkAndLyrics(Song song) async {
    unawaited(_loadLyrics(song));
    final colors = await ArtworkPaletteService.extractFromUrl(song.imageUrl);
    if (_currentSong != null && _matchesSong(_currentSong!, song)) {
      _artworkColors = colors;
      notifyListeners();
    }
  }

  Future<bool> reloadLyrics(LyricsProvider? source) async {
    final song = _currentSong;
    if (song == null || song.isLiveRadio || song.isAsset) return false;
    _isLoadingLyrics = true;
    notifyListeners();
    return _loadLyrics(song, only: source, refresh: true);
  }

  Future<bool> _loadLyrics(Song song,
      {LyricsProvider? only, bool refresh = false}) async {
    final request = ++_lyricsRequest;
    if (song.isLiveRadio || song.isAsset) {
      _lyricsService.cancel();
      return false;
    }
    final fetched = await _lyricsService.fetchLyrics(
      title: song.title,
      artist: song.artist,
      album: song.album,
      duration: song.duration > Duration.zero ? song.duration : _duration,
      videoId: song.youtubeVideoId,
      only: only,
      refresh: refresh,
    );
    if (request != _lyricsRequest ||
        _currentSong == null ||
        !_matchesSong(_currentSong!, song)) {
      return false;
    }
    if (!refresh || !fetched.isEmpty) _lyrics = fetched;
    _isLoadingLyrics = false;
    notifyListeners();
    return !fetched.isEmpty;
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
      _currentSong = null;
      _queue = [];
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
      notifyListeners();
    }
    await checkpoint;
  }

  Future<void> playNext() async {
    if (_queue.isEmpty) return;
    _cancelCrossfade();
    _cancelSleepFade();
    if (_isShuffling && _queue.length > 1) {
      _currentIndex = _random.nextInt(_queue.length);
      await playSong(_queue[_currentIndex], queue: _queue);
      return;
    }
    if (_currentIndex + 1 < _queue.length) {
      _currentIndex++;
      await playSong(_queue[_currentIndex], queue: _queue);
    } else if (_loopMode == LoopModeOption.all) {
      _currentIndex = 0;
      await playSong(_queue[0], queue: _queue);
    }
  }

  Future<void> playPrevious() async {
    _cancelCrossfade();
    _cancelSleepFade();
    if (_queue.isNotEmpty && _currentIndex - 1 >= 0) {
      _currentIndex--;
      await playSong(_queue[_currentIndex], queue: _queue);
    }
  }

  @override
  void dispose() {
    _lyricsRequest++;
    _lyricsService.cancel();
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
