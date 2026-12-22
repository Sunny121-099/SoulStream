import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_haptics.dart';
import '../services/app_preferences.dart';
import '../services/disliked_tracks.dart';
import '../services/listening_context.dart';
import '../services/player_manager.dart';
import '../services/soul/catalog.dart';
import '../services/soul/listening_memory.dart';
import '../services/soul/ranking.dart';
import '../services/soul/taste.dart';
import '../services/weather_atmosphere.dart';
import '../services/youtube_api_service.dart';
import '../services/youtube_music_auth.dart';
import '../widgets/design_effects.dart';
import '../widgets/soul_discovery_view.dart';
import '../widgets/soul_refresh_stage.dart';
import '../widgets/track_actions.dart';
import 'soul_chat_screen.dart';

typedef AutoTabScreen = SoulTabScreen;

class SoulTabScreen extends StatefulWidget {
  const SoulTabScreen({super.key, this.active, this.fetch});
  final ValueListenable<bool>? active;
  @visibleForTesting
  final SoulFetch? fetch;

  @override
  State<SoulTabScreen> createState() => _SoulTabScreenState();
}

class _SoulTabScreenState extends State<SoulTabScreen> with WidgetsBindingObserver {
  final _player = PlayerManager();
  final _listening = ListeningContext.instance;
  final _atmosphere = WeatherAtmosphere.instance;
  final _auth = YouTubeMusicAuth();
  final _memory = ListeningMemory();
  late final _observer = ListenObserver(_memory);
  late final _loader = SoulLoader(widget.fetch ?? SoulCatalog(YouTubeApiService()).fetch);
  var _page = const SoulPage({});
  var _moment = SoulMoment(DateTime.now());
  int _ticket = 0, _turn = 0;
  bool _ready = false, _loading = true, _foreground = true, _hadHistory = false;
  bool _permissionChecked = false;
  bool _locating = false;
  bool _refreshLocationOnResume = false;
  String? _locationError;
  late int _session;
  late bool _personal, _original;
  String _preferences = '';
  bool get _active => _foreground && (widget.active?.value ?? true);
  bool get _permitted => _player.personalizedRecommendations && _listening.enabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _player.addListener(_playerChanged);
    _player.positionListenable.addListener(_sample);
    _auth.addListener(_policy);
    _listening.addListener(_policy);
    AppPreferences.instance.addListener(_policy);
    DislikedTracks.instance.addListener(_hidden);
    _atmosphere.addListener(_environment);
    widget.active?.addListener(_visibility);
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      await Future.wait([_listening.ready, DislikedTracks.instance.ready, _auth.ensureLoaded()]);
      if (!mounted) return;
      await _memory.load(await SharedPreferences.getInstance());
    } catch (_) {
      // The platform may have no writable preference store.
    }
    if (!mounted) return;
    _session = _auth.sessionRevision;
    _personal = _permitted;
    _original = AppPreferences.instance.preferOriginalRecordings;
    _preferences = _preferenceKey;
    if (!_personal) _memory.clear();
    _ready = true;
    _visibility();
  }

  @override
  void didUpdateWidget(covariant SoulTabScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      oldWidget.active?.removeListener(_visibility);
      widget.active?.addListener(_visibility);
      _visibility();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed;
    if (visible == _foreground) return;
    _foreground = visible;
    _visibility();
  }

  @override
  void dispose() {
    _ticket++;
    _loader.cancel(purge: true);
    WidgetsBinding.instance.removeObserver(this);
    widget.active?.removeListener(_visibility);
    _player.removeListener(_playerChanged);
    _player.positionListenable.removeListener(_sample);
    _auth.removeListener(_policy);
    _listening.removeListener(_policy);
    AppPreferences.instance.removeListener(_policy);
    DislikedTracks.instance.removeListener(_hidden);
    _atmosphere.removeListener(_environment);
    super.dispose();
  }

  // Observe the existing player. Never call a transport method, edit its
  // queue or record the shared session as a guest's personal choice.
  void _sample() {
    if (!_ready || !_personal || !_permitted || _player.isSoulmateGuest) {
      _observer.reset();
      return;
    }
    final song = _player.currentSong;
    if (song == null ||
        song.isLiveRadio ||
        _player.isWaitingToRetry ||
        _player.playbackError != null ||
        _player.isCrossfading) {
      _observer.reset();
      return;
    }
    final state = _player.audioPlayer.processingState;
    _observer.sample(
      id: songId(song),
      now: DateTime.now(),
      position: _player.positionListenable.value,
      duration: _player.duration,
      healthy: _player.isPlaying && !_player.isBuffering && state == ProcessingState.ready,
      ended: state == ProcessingState.completed,
    );
  }

  void _playerChanged() {
    if (!_ready) return;
    if (_permitted != _personal) {
      _policy();
      return;
    }
    _sample();
    if (!_personal) return;
    if (_hadHistory && _player.history.isEmpty) {
      _hadHistory = false;
      _memory.clear();
      _observer.reset();
      _invalidate(purge: true);
    }
  }

  String get _preferenceKey => [
    _listening.enabled,
    _listening.useLocation,
    if (_permitted) ..._listening.preferredArtists,
  ].join('\u0000');

  void _policy() {
    if (!_ready) return;
    final identity = _auth.sessionRevision != _session || _personal != _permitted;
    final original = AppPreferences.instance.preferOriginalRecordings;
    if (!identity && original == _original && _preferences == _preferenceKey) return;
    if (identity) {
      _memory.clear();
      _observer.reset();
      _hadHistory = false;
    }
    _personal = _permitted;
    _original = original;
    _preferences = _preferenceKey;
    _session = _auth.sessionRevision;
    _invalidate(purge: identity);
  }

  void _hidden() {
    if (_ready) _invalidate(purge: false);
  }

  void _invalidate({required bool purge}) {
    _ticket++;
    _loader.cancel(purge: purge);
    _turn = 0;
    if (!mounted) return;
    setState(() {
      _page = const SoulPage({});
      _moment = _now();
      _loading = true;
    });
    if (_active) unawaited(_load(checkPermission: true));
  }

  SoulMoment _now() => SoulMoment(
    DateTime.now(),
    report: _atmosphere.liveWeather,
    permitted:
        _personal &&
        _permissionChecked &&
        _listening.useLocation &&
        _atmosphere.locationActive &&
        _atmosphere.preset == WeatherScenePreset.live,
  );

  void _environment() {
    if (!_ready || !_active) return;
    final m = _now();
    if (m.part != _moment.part || m.weather != _moment.weather) {
      _invalidate(purge: false);
    }
  }

  void _visibility() {
    if (!_ready) return;
    _ticket++;
    _loader.cancel();
    _permissionChecked = false;
    if (!_active) {
      if (_moment.weather != null) {
        setState(() {
          _moment = SoulMoment(DateTime.now());
          _page = const SoulPage({});
        });
      }
      return;
    }
    unawaited(_load(checkPermission: true));
    if (_refreshLocationOnResume) {
      _refreshLocationOnResume = false;
      if (_permitted && _listening.useLocation) unawaited(_locationAction());
    }
  }

  Future<void> _locationAction() async {
    if (!_ready || !_active || _locating) return;
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      // Explicit, separately labelled actions preserve the user's opt-outs.
      if (!_listening.enabled) {
        await _listening.setEnabled(true);
        return;
      }
      if (!_player.personalizedRecommendations) {
        await _player.setPersonalizedRecommendations(true);
        return;
      }
      // Even a refresh rechecks Android permission before requesting weather.
      final allowed = await _listening.setUseLocation(true);
      if (!mounted) return;
      if (!allowed) {
        await _listening.refreshLocationPermission();
        if (mounted) {
          setState(() => _locationError =
              'Location unavailable. Turn on device location and allow SoulStream access, then retry.');
        }
        return;
      }
      if (!_permitted) return;
      if (!_active) {
        _refreshLocationOnResume = true;
        return;
      }
      await _atmosphere.refresh(promptPermission: false, force: true);
      if (mounted && _active && _permitted) {
        if (!_atmosphere.locationActive || _atmosphere.liveWeather == null) {
          setState(() => _locationError =
              'Could not fetch current weather. Check your connection and refresh again.');
        }
        unawaited(_load(checkPermission: true));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _locationError = 'Location unavailable. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _load({bool refresh = false, bool checkPermission = false}) async {
    if (!_active || !_ready || !mounted) return;
    final token = ++_ticket;
    bool current() => mounted && _active && _ticket == token;
    if (checkPermission && _personal) {
      try {
        await _listening.refreshLocationPermission().timeout(const Duration(milliseconds: 700));
        if (!current()) return;
        _permissionChecked = true;
        if (_listening.useLocation && _atmosphere.liveWeather != null) {
          _locationError = null;
        }
      } catch (_) {
        if (!current()) return;
        _permissionChecked = false;
      }
    }
    final m = _now();
    if (!_listening.enabled) {
      setState(() {
        _page = const SoulPage({});
        _moment = m;
        _loading = false;
      });
      return;
    }
    final history = _personal ? _player.history : null;
    if (history != null) {
      _hadHistory = history.isNotEmpty;
      _memory.retain(history.map(songId).toSet());
    }
    final taste = SoulTaste(
      enabled: _personal,
      part: m.part,
      memory: _memory,
      history: history ?? const [],
      favorites: _personal ? _player.favorites : const [],
      searches: _personal ? _player.recentSearchPlays : const [],
      artists: _personal ? _listening.preferredArtists : const [],
      count: _player.playCountFor,
    );
    final last = <String>{
      if (refresh)
        for (final row in _page.rows.values)
          for (final pick in row) recordingKey(pick.item.toSong()),
    };
    final rank = SoulRanking(taste, m, lastPage: last);
    setState(() {
      _moment = m;
      _loading = true;
    });
    SoulPage? pending;
    if (refresh) _turn++;
    await _loader.load(
      taste,
      (batches) {
        if (!current()) return;
        final next = rank.build(batches);
        pending = next;
        if (_page.empty && !next.empty) {
          setState(() => _page = next);
        }
      },
      saver: _player.dataSaverMode,
      refresh: refresh,
      turn: _turn,
    );
    if (!current()) return;
    setState(() {
      if (pending != null && (!pending!.empty || _page.empty)) _page = pending!;
      _loading = false;
    });
  }

  void _play(SoulShelf kind, SoulPick? selection) {
    if (!_ready || !_active || _personal != _permitted || !_listening.enabled) return;
    final hidden = hiddenVersions();
    if (selection != null) {
      if (usable(selection.item, hidden)) unawaited(_player.playSong(selection.item.toSong()));
      return;
    }
    final songs = [
      for (final p in _page[kind])
        if (usable(p.item, hidden)) p.item.toSong(),
    ];
    if (songs.isEmpty) return;
    AppHaptics().tabTap();
    unawaited(_player.playSong(songs.first, queue: songs));
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
    Future<void> refresh() => _load(refresh: true, checkPermission: true);
    final view = SoulDiscoveryView(
      moment: _moment,
      page: _page,
      loading: _loading,
      reduced: reduced,
      enabled: !_ready || _listening.enabled,
      play: _play,
      menu: (p) => TrackActions(song: p.item.toSong()),
      artwork: (p, size) => ProgressiveArtworkImage(
        url: p.item.defaultThumbnail,
        width: size,
        height: size,
        seed: p.item.videoId,
      ),
      chat: () => SoulChatScreen.open(context),
      retry: refresh,
      locate: _ready ? _locationAction : null,
      locationEnabled: _ready && _personal && _listening.useLocation,
      locationBusy: _locating,
      locationError: _locationError,
      locationLabel: !_ready || _listening.enabled
          ? (_ready && !_player.personalizedRecommendations
                ? 'Enable personalized recommendations'
                : 'Enable location')
          : 'Enable Soul recommendations',
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: reduced
            ? RefreshIndicator(onRefresh: refresh, child: view)
            : SoulRefreshWrapper(storySubject: 'Soul picks', onRefresh: refresh, child: view),
      ),
    );
  }
}
