import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import '../models/lake_sky.dart';
import '../models/lake_weather.dart';
import '../services/app_preferences.dart';
import '../services/ai_catalog_policy.dart';
import '../services/analytics_events.dart';
import '../services/analytics_runtime.dart';
import '../services/diagnostics.dart';
import '../services/download_service.dart';
import '../services/home_recommendations.dart';
import '../services/home_feed_session.dart';
import '../services/seasonal_discovery.dart';
import '../services/seasonal_experience.dart';
import '../services/weak_network_budget.dart';
import '../services/listening_context.dart';
import '../services/recommendation_copy.dart';
import '../services/recommendation_filter.dart';
import '../services/original_recording_policy.dart';
import '../services/disliked_tracks.dart';
import '../services/weather_atmosphere.dart';
import '../services/weather_discovery.dart';
import '../services/session_discovery.dart' as discovery;
import '../widgets/design_effects.dart';
import '../widgets/cloudy_night.dart' show LakeSkyContinuation, lakeSceneSkyColors;
import '../widgets/home_recommendations.dart';
import '../widgets/seasonal_special_shelf.dart';
import '../widgets/home_lake_backdrop.dart';
import '../widgets/music_shelves.dart';
import '../widgets/samsung_weather_canvas.dart';
import '../widgets/song_tile.dart';
import '../widgets/soul_refresh_stage.dart';
import '../services/player_manager.dart';
import '../services/youtube_api_service.dart';
import '../services/youtube_music_auth.dart';
import 'explore_playlists_screen.dart';
import 'soul_chat_screen.dart';
import 'youtube_music_signin_screen.dart';

const indiaCollections = [
  (
    title: 'Bollywood',
    query: 'Bollywood Hindi hits',
    color: Color(0xFF762B41),
    icon: Icons.movie_outlined
  ),
  (
    title: 'Punjabi',
    query: 'Punjabi hits Diljit Dosanjh',
    color: Color(0xFF544099),
    icon: Icons.bolt_outlined
  ),
  (
    title: 'Tamil',
    query: 'Tamil hits Anirudh Ravichander',
    color: Color(0xFF284C81),
    icon: Icons.graphic_eq
  ),
  (
    title: 'Telugu',
    query: 'Telugu cinema hits',
    color: Color(0xFF875125),
    icon: Icons.theaters_outlined
  ),
  (
    title: 'Malayalam',
    query: 'Malayalam film songs',
    color: Color(0xFF176357),
    icon: Icons.audiotrack_outlined
  ),
  (
    title: 'Bengali',
    query: 'Bengali film songs',
    color: Color(0xFF63376F),
    icon: Icons.album_outlined
  ),
  (
    title: 'Marathi',
    query: 'Marathi film songs',
    color: Color(0xFF7B3F35),
    icon: Icons.music_note_outlined
  ),
  (
    title: 'Indian Indie',
    query: 'Indian indie Prateek Kuhad The Local Train',
    color: Color(0xFF32576B),
    icon: Icons.headphones
  ),
  (
    title: 'Lo-Fi Chill',
    query: 'Hindi lofi chill beats aesthetic',
    color: Color(0xFF3B4F6B),
    icon: Icons.nights_stay_outlined
  ),
  (
    title: 'Sufi & Soul',
    query: 'Sufi soulful Hindi songs Coke Studio',
    color: Color(0xFF6D4C2F),
    icon: Icons.self_improvement_outlined
  ),
  (
    title: 'Hip-Hop & Rap',
    query: 'Desi hip hop Indian rap Divine Krsna',
    color: Color(0xFF5F2B4E),
    icon: Icons.mic_external_on_outlined
  ),
  (
    title: '90s Retro',
    query: '90s Bollywood evergreen hits Kumar Sanu Udit Narayan',
    color: Color(0xFF834A2B),
    icon: Icons.radio_outlined
  ),
  (
    title: 'Acoustic',
    query: 'Hindi unplugged acoustic guitar sessions',
    color: Color(0xFF285F54),
    icon: Icons.music_video_outlined
  ),
  (
    title: 'Devotional',
    query: 'Indian devotional bhajan peaceful morning songs',
    color: Color(0xFF7E5A1B),
    icon: Icons.brightness_5_outlined
  ),
  (
    title: 'EDM & Dance',
    query: 'Bollywood EDM club remix electronic dance hits',
    color: Color(0xFF473789),
    icon: Icons.speaker_outlined
  ),
  (
    title: 'Global Pop',
    query: 'Top global pop hits English trending',
    color: Color(0xFF254D78),
    icon: Icons.public_outlined
  ),
];

enum _ListeningTime {
  morning('Good morning'),
  afternoon('Good afternoon'),
  evening('Good evening'),
  night('Good night');

  const _ListeningTime(this.greeting);
  final String greeting;

  static _ListeningTime now() => switch (DateTime.now().hour) {
        >= 5 && < 12 => morning,
        >= 12 && < 17 => afternoon,
        >= 17 && < 22 => evening,
        _ => night,
      };
}

class IndiaMusicScreen extends StatefulWidget {
  const IndiaMusicScreen({super.key, required this.onSearch});

  final VoidCallback onSearch;

  @override
  State<IndiaMusicScreen> createState() => IndiaMusicScreenState();
}

typedef _DiscoverPick = ({YouTubeVideoItem track, String seedTitle});

typedef _HomeShelves = ({
  List<YouTubeHomeShelf> ytmHome,
  List<YouTubeVideoItem> trendingForYou,
  List<YouTubeVideoItem> forgottenFavorites,
  List<YouTubePlaylist> songMixes,
  List<YouTubeVideoItem> quickPicks,
  List<YouTubeVideoItem> personal,
  List<_DiscoverPick> discover,
  List<YouTubeVideoItem> accountTaste,
});

const _HomeShelves _emptyHomeShelves = (
  ytmHome: [],
  trendingForYou: [],
  forgottenFavorites: [],
  songMixes: [],
  quickPicks: [],
  personal: [],
  discover: [],
  accountTaste: [],
);

class IndiaMusicScreenState extends State<IndiaMusicScreen> {
  final _homeSkyContinuation = LakeSkyContinuation();
  final _catalog = YouTubeApiService();
  final _player = PlayerManager();
  final _auth = YouTubeMusicAuth();
  final _listeningContext = ListeningContext.instance;
  late final AppLifecycleListener _lifecycle;
  YouTubeHomeShelf? _contextShelf;
  var _contextRequest = 0;
  DateTime? _contextSeedTime;
  (String, bool, bool, String)? _contextSeedKey;
  List<YouTubeVideoItem> _contextCandidates = const [];
  List<String> _contextArtists = const [];
  Set<String> _contextHeardTracks = const {};
  static const _cacheKey = 'home_shelves_cache_v6';
  static const _cacheFreshness = Duration(minutes: 15);
  static const _cacheMaxAge = Duration(hours: 24);
  static _HomeShelves? _memoryShelves;
  static bool? _memorySignedIn;
  static bool? _memoryPersonalized;
  static bool? _memoryOriginalRecordings;
  static DateTime? _memorySavedAt;

  late Future<_HomeShelves> _shelves;
  final _homeFeed = HomeFeedSession<_HomeShelves>(
    _feedKey,
    offerKeys: (visible, next) {
      final known = _recommendationIds(visible).toSet();
      return _recommendationIds(next)
          .where((id) => id.isNotEmpty && !known.contains(id));
    },
  );
  _HomeShelves? get _lastShelves => _homeFeed.visible;
  List<Song>? _visibleQuickPicks;
  YouTubeHomeShelf? _pendingContext;
  bool _hasPendingContext = false;
  DateTime _nextAutomaticFeedCheck = DateTime.now().add(_cacheFreshness);
  bool _checkingForNewFeed = false;
  int _seenAccountSession = 0;

  static Object _feedKey(_HomeShelves value) {
    List<String> trackIds(Iterable<YouTubeVideoItem> tracks) =>
        tracks.map((track) => track.videoId).toList(growable: false);
    return jsonEncode([
      for (final shelf in value.ytmHome) [shelf.title, trackIds(shelf.items)],
      trackIds(value.quickPicks),
      trackIds(value.trendingForYou),
      trackIds(value.forgottenFavorites),
      trackIds(value.personal),
      trackIds(value.accountTaste),
      for (final mix in value.songMixes) mix.id,
      for (final pick in value.discover) [pick.track.videoId, pick.seedTitle],
    ]);
  }

  static Iterable<String> _recommendationIds(_HomeShelves feed) sync* {
    yield* feed.quickPicks.map((track) => track.videoId);
    yield* feed.personal.map((track) => track.videoId);
    yield* feed.trendingForYou.map((track) => track.videoId);
    yield* feed.forgottenFavorites.map((track) => track.videoId);
    yield* feed.discover.map((pick) => pick.track.videoId);
    for (final shelf in feed.ytmHome) {
      yield* shelf.items.map((track) => track.videoId);
    }
    for (final mix in feed.songMixes) {
      yield 'mix:${mix.id}';
    }
  }

  static bool _sameContext(YouTubeHomeShelf? a, YouTubeHomeShelf? b) {
    if (a == null || b == null) return a == b;
    return a.title == b.title &&
        listEquals(a.items.map((song) => song.videoId).toList(growable: false),
            b.items.map((song) => song.videoId).toList(growable: false));
  }

  List<String> _artists = const [];
  (bool, int, String?, int)? _lastRecSig;
  var _time = _ListeningTime.now();
  late final Timer _clock;
  (String, int, String)? _weatherContext;
  bool _refreshing = false;
  var _request = 0;
  var _signedIn = false;
  late bool _personalized;
  late bool _preferOriginalRecordings;

  bool get _hasLocalTaste =>
      _personalized &&
      (_player.history.any((s) => s.isYouTubeMusic) ||
          _player.favorites.any((s) => s.isYouTubeMusic) ||
          _player.mostPlayedLovedSongs.any((s) => s.isYouTubeMusic));
  var _refreshCount = 0;
  var _visibleFeedEpoch = 0;
  var _recommendations = GlobalKey<HomeRecommendationsState>();
  bool canReturnToPicks(String id) =>
      _recommendations.currentState != null && HomeMood.values.asNameMap().containsKey(id);

  void returnToPicks(String id) {
    final mood = HomeMood.values.asNameMap()[id];
    if (mood != null) _recommendations.currentState?.returnToMood(mood);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _recommendations.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          alignment: 0.0,
        );
      }
    });
  }
  final _previousPicks = <HomeMood, List<Song>>{};
  List<Song> _offlineLocalSongs = const [];

  @override
  void initState() {
    super.initState();
    _artists = _recommendationArtists();
    _signedIn = _auth.isSignedIn;
    _seenAccountSession = _auth.sessionRevision;
    _personalized = _player.personalizedRecommendations;
    _preferOriginalRecordings = AppPreferences.instance.preferOriginalRecordings;
    final cached = _memoryShelves;
    final savedAt = _memorySavedAt;
    final matchesPreferences = _memorySignedIn == _signedIn &&
        _memoryPersonalized == _personalized &&
        _memoryOriginalRecordings == _preferOriginalRecordings && _hasMusic(cached);
    final isFresh = matchesPreferences &&
        savedAt != null &&
        DateTime.now().difference(savedAt) < _cacheFreshness;
    if (matchesPreferences) {
      _homeFeed.replace(cached!);
    }
    _shelves = isFresh ? Future.value(cached!) : _loadInitialShelves();
    _player.addListener(_updateRecommendations);
    DislikedTracks.instance.addListener(_hiddenRecommendationsChanged);
    _auth.addListener(_onAuthChanged);
    _listeningContext.addListener(_contextChanged);
    WeatherAtmosphere.instance.addListener(_onWeatherChanged);
    RecommendationCopy.instance.addListener(_copyChanged);
    AppPreferences.instance.addListener(_copyChanged);
    _lifecycle = AppLifecycleListener(onResume: () {
      unawaited(WeatherAtmosphere.instance.refresh());
    });
    _shelves.then((_) {
      if (mounted) {
        _warmLeadingTrack();
        _contextChanged();
      }
    });
    unawaited(_loadOfflineFallback());
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      _checkForNewFeed();
      final time = _ListeningTime.now();
      if (time == _time) return;
      setState(() {
        _time = time;
      });
      _contextChanged();
    });
  }

  @override
  void dispose() {
    _homeSkyContinuation.dispose();
    _clock.cancel();
    WeatherAtmosphere.instance.removeListener(_onWeatherChanged);
    _lifecycle.dispose();
    _listeningContext.removeListener(_contextChanged);
    AppPreferences.instance.removeListener(_copyChanged);
    RecommendationCopy.instance.removeListener(_copyChanged);
    _auth.removeListener(_onAuthChanged);
    _player.removeListener(_updateRecommendations);
    DislikedTracks.instance.removeListener(_hiddenRecommendationsChanged);
    super.dispose();
  }

  void _hiddenRecommendationsChanged() {
    if (mounted) setState(() => _visibleQuickPicks = null);
  }

  void _copyChanged() {
    if (!mounted) return;
    final prefer = AppPreferences.instance.preferOriginalRecordings;
    if (_preferOriginalRecordings != prefer) {
      setState(() {
        _preferOriginalRecordings = prefer;
        // Re-filter the current snapshot immediately and get fresh candidates
        // for the new policy. Keep the old feed usable if the network fails.
        final visible = _lastShelves;
        if (visible != null) _homeFeed.replace(visible);
        _visibleQuickPicks = null;
        _previousPicks.clear();
        _contextSeedTime = null;
        _contextSeedKey = null;
        _pendingContext = null;
        _hasPendingContext = false;
        _contextRequest++;
        _memoryShelves = null;
        _visibleFeedEpoch++;
        _shelves = _fetchShelves(userRefresh: true);
      });
      return;
    }
    setState(() {});
  }

  void _onAuthChanged() {
    if (!mounted ||
        (_signedIn == _auth.isSignedIn && _seenAccountSession == _auth.sessionRevision)) {
      return;
    }
    setState(() {
      _signedIn = _auth.isSignedIn;
      _seenAccountSession = _auth.sessionRevision;
      _resetFeedForAccountOrPrivacyChange();
      _shelves = _loadInitialShelves(allowCache: false);
    });
  }

  void _resetFeedForAccountOrPrivacyChange() {
    _previousPicks.clear();
    _recommendations = GlobalKey<HomeRecommendationsState>();
    _contextSeedTime = null;
    _contextSeedKey = null;
    _contextCandidates = const [];
    _contextArtists = const [];
    _contextHeardTracks = const {};
    _contextShelf = null;
    _pendingContext = null;
    _hasPendingContext = false;
    _contextRequest++;
    _homeFeed.clear();
    _visibleQuickPicks = null;
    _memoryShelves = null;
    _memorySignedIn = null;
    _memorySavedAt = null;
  }

  Future<void> _openSignIn() async {
    await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const YouTubeMusicSignInScreen()),
    );
  }

  List<String> _recommendationArtists() {
    if (!_player.personalizedRecommendations) return const [];
    final scores = <String, int>{};
    void count(Song song, int weight) {
      final artist = song.artist.trim();
      if (!song.isYouTubeMusic || !AiCatalogPolicy.allowsSong(song) ||
          artist.isEmpty || artist == 'YouTube Music') return;
      scores.update(artist, (score) => score + weight, ifAbsent: () => weight);
    }
    for (final song in _player.favorites.take(80)) { count(song, 6); }
    for (final song in _player.recentSearchPlays.take(6)) { count(song, 4); }
    for (final song in _player.history.take(15)) {
      count(song, _player.playCountFor(song).clamp(1, 3));
    }
    final artists = scores.keys.toList()
      ..sort((a, b) {
        final score = scores[b]!.compareTo(scores[a]!);
        return score == 0 ? a.compareTo(b) : score;
      });
    return artists.take(2).toList();
  }

  void _updateRecommendations() {
    final sig = (
      _player.personalizedRecommendations,
      _player.history.length,
      _player.history.firstOrNull?.id,
      _player.favorites.length,
    );
    if (_lastRecSig == sig) return;
    _lastRecSig = sig;
    final artists = _recommendationArtists();
    final artistsChanged = !listEquals(artists, _artists);
    if (artistsChanged) _artists = artists;
    if (!_player.personalizedRecommendations) {
      RecommendationCopy.instance.clear();
    }
    if (_personalized != sig.$1 && mounted) {
      setState(() {
        _personalized = sig.$1;
        _resetFeedForAccountOrPrivacyChange();
        _shelves = _loadInitialShelves(allowCache: false);
      });
      return;
    }

    // Playback updates taste for the next refresh but can't publish or prompt.
  }

  void _checkForNewFeed() {
    final now = DateTime.now();
    if (!mounted || _refreshing || _checkingForNewFeed ||
        _lastShelves == null || now.isBefore(_nextAutomaticFeedCheck) ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        !WeatherAtmosphere.instance.onHomeTab) {
      return;
    }
    _checkingForNewFeed = true;
    _nextAutomaticFeedCheck = now.add(_cacheFreshness);
    unawaited(_fetchShelves().whenComplete(() {
      _checkingForNewFeed = false;
    }));
  }

  void _onWeatherChanged() {
    final weather = WeatherAtmosphere.instance.effectiveWeather();
    final context = weather == null
        ? null
        : (weather.cityName, weather.weatherCode, weather.placeType.name);
    if (context == _weatherContext) return;
    _weatherContext = context;
    _contextSeedTime = null;
    _contextChanged();
  }

  Future<void> _refresh({bool rotate = false, bool requireMusic = false}) async {
    if (_refreshing) {
      if (requireMusic) throw StateError('Home is already refreshing.');
      return;
    }
    // Keep the existing snapshot (including mood) while the request runs.
    _nextAutomaticFeedCheck = DateTime.now().add(_cacheFreshness);
    setState(() => _refreshing = true);
    AnalyticsRuntime.instance.feature(AnalyticsFeature.quickPicks, AnalyticsAction.use);
    try {
      final nextShelves = _fetchShelves(userRefresh: true, rotate: rotate);
      setState(() => _shelves = nextShelves);
      final result = await nextShelves;
      if (requireMusic && !_hasMusic(result)) {
        throw StateError('No refreshed Home picks.');
      }
      AnalyticsRuntime.instance.feature(AnalyticsFeature.quickPicks,
          _hasMusic(result) ? AnalyticsAction.success : AnalyticsAction.error,
          failure: _hasMusic(result) ? null : AnalyticsFailure.unavailable);
      if (mounted) _warmLeadingTrack();
    } catch (_) {
      AnalyticsRuntime.instance.feature(AnalyticsFeature.quickPicks,
          AnalyticsAction.error, failure: AnalyticsFailure.unknown);
      rethrow;
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _rememberPreviousQuickPicks() {
    final current = _lastShelves;
    if (current != null) {
      _previousPicks[HomeMood.picks] = _quickPicks(current).take(9).toList();
    }
  }

  void _applyVisibleFeed(_HomeShelves feed, {required bool rotate}) {
    if (rotate) {
      _rememberPreviousQuickPicks();
      _refreshCount++;
    }
    _homeFeed.replace(feed);
    _visibleFeedEpoch++;
    if (_hasPendingContext) _contextShelf = _pendingContext;
    _pendingContext = null;
    _hasPendingContext = false;
    _visibleQuickPicks = null;
  }

  void _applyPendingRecommendations() {
    final feed = _homeFeed.pending;
    if (_refreshing || feed == null) return;
    AnalyticsRuntime.instance.feature(AnalyticsFeature.quickPicks, AnalyticsAction.use);
    _request++; // An older background fetch must not replace the accepted list.
    _contextRequest++;
    setState(() {
      _applyVisibleFeed(feed, rotate: false);
      _shelves = Future.value(feed);
    });
    _rememberShelves(feed, signedIn: _signedIn,
        personalized: _personalized, savedAt: DateTime.now());
    _warmLeadingTrack();
  }

  void _dismissPendingRecommendations() {
    if (_homeFeed.dismissPending()) setState(() {});
  }

  void _warmLeadingTrack() {
    final shelves = _lastShelves;
    if (shelves == null) return;
    final track = _quickPicks(shelves).firstOrNull;
    if (track != null) unawaited(_player.warmHomeTrack(track.youtubeVideoId));
  }

  bool _hasMusic(_HomeShelves? shelves) => shelves != null &&
      (shelves.ytmHome.isNotEmpty || shelves.trendingForYou.isNotEmpty ||
          shelves.forgottenFavorites.isNotEmpty || shelves.songMixes.isNotEmpty ||
          shelves.quickPicks.isNotEmpty || shelves.personal.isNotEmpty ||
          shelves.discover.isNotEmpty);

  void _rememberShelves(_HomeShelves shelves,
      {required bool signedIn, required bool personalized, required DateTime savedAt}) {
    _memoryShelves = shelves;
    _memorySignedIn = signedIn;
    _memoryPersonalized = personalized;
    _memoryOriginalRecordings = _preferOriginalRecordings;
    _memorySavedAt = savedAt;
  }

  List<Map<String, dynamic>> _encodeTracks(List<YouTubeVideoItem> tracks) =>
      tracks.map((track) => track.toSong().toJson()).toList();

  List<YouTubeVideoItem> _decodeTracks(Object? raw) {
    if (raw is! List) return const [];
    return RecommendationFilter.filterVideos(
      raw.whereType<Map>().map((item) => YouTubeVideoItem.fromSong(
          Song.fromJson(Map<String, dynamic>.from(item)))),
    );
  }

  Future<void> _loadOfflineFallback() async {
    try {
      await DownloadService().ready;
      // Only the Local Music screen may ask Android about MediaStore.
      // Home can always use SoulStream's own downloads, including as a guest.
      final downloads = DownloadService().downloads;
      if (mounted && downloads.isNotEmpty) {
        setState(() => _offlineLocalSongs = List.unmodifiable(downloads));
      }
    } catch (_) {}
  }

  Future<({_HomeShelves shelves, DateTime savedAt})?> _readCachedShelves(
      bool signedIn, bool personalized, bool hasLocalTaste) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['signedIn'] != signedIn ||
          (data['personalized'] ?? true) != personalized ||
          (data['preferOriginalRecordings'] ?? false) != _preferOriginalRecordings ||
          (data['hasLocalTaste'] ?? false) != hasLocalTaste) {
        return null;
      }
      final savedAt =
          DateTime.fromMillisecondsSinceEpoch(data['savedAt'] as int);
      if (DateTime.now().difference(savedAt) > _cacheMaxAge) return null;
      final ytmRaw = data['ytmHome'] as List? ?? const [];
      final ytmHome = ytmRaw
          .whereType<Map>()
          .map((shelf) => YouTubeHomeShelf(
                title: (shelf['title'] ?? '').toString(),
                items: _decodeTracks(shelf['items']),
              ))
          .where((shelf) => shelf.title.isNotEmpty && shelf.items.isNotEmpty)
          .toList(growable: false);
      final mixesRaw = data['songMixes'] as List? ?? const [];
      final songMixes = mixesRaw
          .whereType<Map>()
          .map<YouTubePlaylist>((mix) => (
                id: (mix['id'] ?? '').toString(),
                title: (mix['title'] ?? '').toString(),
                subtitle: (mix['subtitle'] ?? '').toString(),
                artwork: (mix['artwork'] ?? '').toString(),
              ))
          .where((mix) => mix.id.isNotEmpty && mix.title.isNotEmpty)
          .toList(growable: false);
      final discoverRaw = data['discover'] as List? ?? const [];
      final discover = discoverRaw
          .whereType<Map>()
          .map<_DiscoverPick>((entry) => (
                track: YouTubeVideoItem.fromSong(Song.fromJson(
                    Map<String, dynamic>.from(entry['track'] as Map))),
                seedTitle: (entry['seedTitle'] ?? '').toString(),
              ))
          .where((d) =>
              d.track.videoId.isNotEmpty &&
              RecommendationFilter.isEligibleVideo(d.track))
          .toList(growable: false);
      final _HomeShelves shelves = (
        ytmHome: ytmHome,
        trendingForYou: _decodeTracks(data['trendingForYou']),
        forgottenFavorites: _decodeTracks(data['forgottenFavorites']),
        songMixes: songMixes,
        quickPicks: _decodeTracks(data['quickPicks']),
        personal: _decodeTracks(data['personal']),
        discover: discover,
        accountTaste: const [],
      );
      if (!_hasMusic(shelves)) return null;
      return (shelves: shelves, savedAt: savedAt);
    } catch (_) {
      return null;
    }
  }

  Future<_HomeShelves> _loadInitialShelves({bool allowCache = true}) async {
    final request = ++_request;
    final signedIn = _signedIn;
    final personalized = _personalized;
    final hasLocalTaste = _hasLocalTaste;
    final cached = allowCache
        ? await _readCachedShelves(signedIn, personalized, hasLocalTaste)
        : null;
    if (cached != null && mounted && request == _request &&
        signedIn == _signedIn && _lastShelves == null) {
      _rememberShelves(cached.shelves, signedIn: signedIn,
          personalized: personalized, savedAt: cached.savedAt);
      setState(() => _homeFeed.replace(cached.shelves));
      if (DateTime.now().difference(cached.savedAt) < _cacheFreshness) {
        return cached.shelves;
      }
    }
    return _fetchShelves(existingRequest: request);
  }

  Future<_HomeShelves> _fetchShelves({
    int? existingRequest,
    bool userRefresh = false,
    bool rotate = false,
  }) async {
    final request = existingRequest ?? ++_request;
    if (request != _request || !mounted) return _emptyHomeShelves;
    final signedIn = _signedIn;
    final personalized = _personalized;
    final hasLocalTaste = _hasLocalTaste;
    // Calculate this pull's rotation without changing any visible mood or card.
    final _HomeShelves result;
    try {
      result = await _loadShelves(
        rotationOverride: _refreshCount + (userRefresh && rotate ? 1 : 0),
        onHomeReady: (_) {},
      );
    } catch (_) {
      if (mounted && request == _request) {
        Diagnostics.record(DiagnosticEvent.recommendations);
      }
      return _emptyHomeShelves;
    }
    if (!mounted || request != _request) return _emptyHomeShelves;
    if (!_hasMusic(result)) {
      Diagnostics.record(DiagnosticEvent.recommendations);
      return result;
    }
    final now = DateTime.now();
    if (userRefresh) {
      setState(() => _applyVisibleFeed(result, rotate: rotate));
    } else {
      final current = _lastShelves;
      final eligible = current == null || hasNewRecommendationIds(
          _recommendationIds(current), _recommendationIds(result));
      if (_homeFeed.offer(result, eligible: eligible)) {
        setState(() {});
      }
    }
    if (identical(_lastShelves, result)) {
      _rememberShelves(result, signedIn: signedIn,
          personalized: personalized, savedAt: now);
    }
    unawaited(_saveShelves(result, signedIn: signedIn,
        personalized: personalized, hasLocalTaste: hasLocalTaste,
        preferOriginalRecordings: _preferOriginalRecordings, savedAt: now));
    _contextSeedTime = null;
    _contextChanged();
    return result;
  }

  void _contextChanged() {
    if (!mounted) return;
    if (!_listeningContext.enabled) {
      _contextRequest++;
      if (_contextShelf != null || _hasPendingContext) {
        setState(() {
          _pendingContext = null;
          _hasPendingContext = _contextShelf != null;
        });
      }
      return;
    }
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    unawaited(_refreshContext());
  }

  Future<void> _refreshContext() async {
    final shelves = _lastShelves;
    if (shelves == null) return;
    final request = ++_contextRequest;
    final situation = await _listeningContext.readSituation();
    if (!mounted || request != _contextRequest || situation == null) return;
    final personalized = _player.personalizedRecommendations;
    final taste = personalized ? _listeningContext.preferredArtists : const <String>[];
    final seedKey = (situation.catalogHint, personalized, situation.powerSaver, taste.join(','));
    if (_contextSeedTime != null && _contextSeedKey == seedKey) return;
    {
      final accountHistory =
          personalized ? shelves.accountTaste : const <YouTubeVideoItem>[];
      final artistCounts = <String, int>{};
      final favorites = personalized
          ? _player.mostPlayedLovedSongs
              .take(10)
              .map(YouTubeVideoItem.fromSong)
              .toList()
          : const <YouTubeVideoItem>[];
      for (final track in [...favorites, ...accountHistory.take(20)]) {
        final artist = track.channelTitle.trim();
        if (artist.isNotEmpty && artist != 'YouTube Music') {
          artistCounts.update(artist, (count) => count + 1, ifAbsent: () => 1);
        }
      }
      final topArtists = artistCounts.keys.toList()
        ..sort((a, b) {
          final count = artistCounts[b]!.compareTo(artistCounts[a]!);
          return count == 0 ? a.compareTo(b) : count;
        });
      final artists = {...taste, ...topArtists.take(3), if (personalized) ..._artists}
          .take(4)
          .toList();
      final heard = {
        if (personalized) ..._player.history.map((song) => song.youtubeVideoId),
        ...accountHistory.map((track) => track.videoId),
      };
      final favoriteIds = favorites.map((track) => track.videoId).toSet();
      final discovered = [
        if (personalized) ...shelves.discover.map((pick) => pick.track),
        if (personalized) ...shelves.personal,
        ...shelves.trendingForYou,
      ];
      bool isNew(YouTubeVideoItem track) =>
          !heard.contains(track.videoId) &&
          !favoriteIds.contains(track.videoId);
      final seen = <String>{};
      final language = switch (WidgetsBinding.instance.platformDispatcher.locale.languageCode) {
        'bn' => 'Bengali',
        'gu' => 'Gujarati',
        'hi' => 'Hindi',
        'kn' => 'Kannada',
        'ml' => 'Malayalam',
        'mr' => 'Marathi',
        'or' => 'Odia',
        'pa' => 'Punjabi',
        'ta' => 'Tamil',
        'te' => 'Telugu',
        'ur' => 'Urdu',
        _ => 'Indian',
      };
      final query = [
        artists.firstOrNull ?? language,
        situation.catalogHint,
        'songs',
      ].join(' ');
      final search = situation.powerSaver
          ? const YouTubeSearchResult()
          : await _catalog.searchCatalog(query).timeout(
                const Duration(seconds: 3),
                onTimeout: () => const YouTubeSearchResult(),
              );
      if (!mounted ||
          request != _contextRequest ||
          personalized != _player.personalizedRecommendations) {
        return;
      }
      Iterable<YouTubeVideoItem> pick(
        Iterable<YouTubeVideoItem> tracks,
        int count,
      ) => tracks
          .where((track) => track.videoId.isNotEmpty && seen.add(track.videoId))
          .take(count);
      _contextCandidates = [
        ...pick(RecommendationFilter.filterVideos(search.items).where(isNew), 7),
        ...pick(RecommendationFilter.filterVideos(discovered).where(isNew), 8),
        ...pick(RecommendationFilter.filterVideos(favorites.followedBy(accountHistory)), 4),
        ...pick(RecommendationFilter.filterVideos(shelves.trendingForYou), 20 - seen.length),
      ];
      _contextArtists = artists;
      _contextHeardTracks = heard;
      _contextSeedTime = situation.now;
      _contextSeedKey = seedKey;
    }
    void showShelf(YouTubeHomeShelf? shelf) {
      if (!mounted ||
          request != _contextRequest ||
          personalized != _player.personalizedRecommendations) {
        return;
      }
      final changed = !_sameContext(_contextShelf, shelf);
      if (changed == _hasPendingContext &&
          (!changed || _sameContext(_pendingContext, shelf))) {
        return;
      }
      setState(() {
        _pendingContext = changed ? shelf : null;
        _hasPendingContext = changed;
      });
    }
    final shelf = await _listeningContext.recommend(
      _contextCandidates,
      _contextArtists,
      situation: situation,
      heardTracks: _contextHeardTracks,
      onLocal: showShelf,
    );
    showShelf(shelf);
  }

  Future<void> _saveShelves(_HomeShelves shelves,
      {required bool signedIn,
      required bool personalized,
      required bool hasLocalTaste,
      required bool preferOriginalRecordings,
      required DateTime savedAt}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cacheKey,
        jsonEncode({
          'savedAt': savedAt.millisecondsSinceEpoch,
          'signedIn': signedIn,
          'personalized': personalized,
          'preferOriginalRecordings': preferOriginalRecordings,
          'hasLocalTaste': hasLocalTaste,
          'ytmHome': shelves.ytmHome
              .map((shelf) => {
                    'title': shelf.title,
                    'items': _encodeTracks(shelf.items),
                  })
              .toList(),
          'trendingForYou': _encodeTracks(shelves.trendingForYou),
          'forgottenFavorites': _encodeTracks(shelves.forgottenFavorites),
          'songMixes': shelves.songMixes
              .map((mix) => {
                    'id': mix.id,
                    'title': mix.title,
                    'subtitle': mix.subtitle,
                    'artwork': mix.artwork,
                  })
              .toList(),
          'quickPicks': _encodeTracks(shelves.quickPicks),
          'personal': _encodeTracks(shelves.personal),
          'discover': shelves.discover
              .map((d) => {
                    'track': d.track.toSong().toJson(),
                    'seedTitle': d.seedTitle,
                  })
              .toList(),
        }),
      );
    } catch (_) {}
  }

  Future<_HomeShelves> _loadShelves({
    required ValueChanged<List<YouTubeHomeShelf>> onHomeReady,
    int? rotationOverride,
  }) async {
    final signedIn = _signedIn;
    final personalized = _personalized;
    final hasLocalTaste = _hasLocalTaste;
    final artistSeeds = _artists;
    final rotation = rotationOverride ?? _refreshCount;
    // Share radio responses between this refresh and Discover. Do not
    // retain requests across accounts, manual refreshes or privacy changes.
    final elapsed = Stopwatch()..start();
    final radios = <String, Future<List<YouTubeVideoItem>>>{};
    Future<List<YouTubeVideoItem>> radio(YouTubeVideoItem seed) =>
        radios.putIfAbsent(seed.videoId, () {
          // Weekly discovery shares the initial Home budget. Never stack
          // another four seconds of optional work on a stalled first page.
          final remaining = 5000 - elapsed.elapsedMilliseconds;
          if (remaining < 400) return Future.value(const <YouTubeVideoItem>[]);
          return boundedHomePart(
            _catalog.fetchUpNextMix(seed.videoId,
                fallbackQuery: '${seed.channelTitle} ${seed.title}'),
            const <YouTubeVideoItem>[],
            budget: Duration(milliseconds: min(4000, remaining)),
          );
        });
    final forgottenQuery = artistSeeds.isNotEmpty
        ? '${artistSeeds.last} classic hits'
        : 'evergreen Bollywood Hindi hits';
    if (!signedIn || !personalized) {
      if (!hasLocalTaste) {
        final mixesFuture = boundedHomePart(
          _catalog.explorePlaylists('Song mixes', 'Hindi English Punjabi song mix'),
          const <YouTubePlaylist>[], optional: true,
        );
        const guestSearches = [
          ['Hindi indie acoustic songs', 'English pop singles', 'Punjabi folk pop'],
          ['Hindi film songs', 'indie pop new artists', 'Punjabi dance songs'],
          ['Indian indie singles', 'English acoustic songs', 'Bengali indie pop'],
        ];
        final queries = guestSearches[rotation % guestSearches.length];
        final searchResults = await Future.wait([
          for (final query in queries)
            boundedHomePart(_catalog.searchCatalog(query), const YouTubeSearchResult()),
          boundedHomePart(_catalog.searchCatalog(forgottenQuery), const YouTubeSearchResult()),
        ]);
        final songMixes = await mixesFuture;
        final hindiItems = RecommendationFilter.filterVideos(searchResults[0].items);
        final englishItems = RecommendationFilter.filterVideos(searchResults[1].items);
        final regionalItems = RecommendationFilter.filterVideos(searchResults[2].items);
        final forgottenItems = RecommendationFilter.filterVideos(searchResults[3].items);
        final maxLen = [
          hindiItems.length,
          englishItems.length,
          regionalItems.length,
        ].reduce(max);
        final interleaved = <YouTubeVideoItem>[];
        final interleavedSeen = <String>{};
        for (var i = 0; i < maxLen; i++) {
          for (final list in [hindiItems, englishItems, regionalItems]) {
            if (i < list.length && interleavedSeen.add(list[i].videoId)) {
              interleaved.add(list[i]);
            }
          }
        }
        if (rotation > 0 && interleaved.length > 1) {
          final daily = DateTime.now().millisecondsSinceEpoch ~/
              const Duration(days: 1).inMilliseconds;
          interleaved.shuffle(Random(daily ^ rotation));
        }
        final quickPicks = interleaved.take(12).toList(growable: false);
        final quickSeen = quickPicks.map((t) => t.videoId).toSet();
        final trendingForYou =
            interleaved.skip(12).take(10).toList(growable: false);
        final forgottenSeen = <String>{
          ...quickSeen,
          for (final t in trendingForYou) t.videoId,
        };
        final forgottenFavorites = <YouTubeVideoItem>[
          for (final track in forgottenItems)
            if (forgottenSeen.add(track.videoId)) track,
        ].take(10).toList();
        final loveSeeds = <YouTubeVideoItem>[
          if (hindiItems.isNotEmpty) hindiItems.first,
          if (englishItems.isNotEmpty) englishItems.first,
          if (regionalItems.isNotEmpty) regionalItems.first,
        ];
        final discover = await _weeklyDiscover(
          'weekly_discover_starter_v2', radio,
          loveSeeds,
          {...quickSeen},
        );
        return (
          ytmHome: const <YouTubeHomeShelf>[],
          trendingForYou: trendingForYou,
          forgottenFavorites: forgottenFavorites,
          songMixes: songMixes,
          quickPicks: quickPicks,
          personal: const <YouTubeVideoItem>[],
          discover: discover,
          accountTaste: const <YouTubeVideoItem>[],
        );
      }

      final localSeeds = distinctSeeds([
        for (final song in [
          ..._player.recentSearchPlays.take(1),
          ..._player.favorites.take(8),
          ..._player.mostPlayedLovedSongs,
          ..._player.history,
        ])
          if (song.isYouTubeMusic) YouTubeVideoItem.fromSong(song),
      ], 3);
      final mixesFuture = boundedHomePart(
        _catalog.explorePlaylists(
          'Song mixes',
          artistSeeds.isNotEmpty
              ? '${artistSeeds.first} song mix'
              : 'Hindi English Punjabi song mix',
        ),
        const <YouTubePlaylist>[], optional: true,
      );
      final upNextFuture = Future.wait(localSeeds.take(_player.dataSaverMode ? 1 : 2).map(radio));
      final artistSearchFuture = boundedHomePart(
        _catalog.searchCatalog(artistSeeds.isNotEmpty
            ? '${artistSeeds.first} top songs'
            : 'Hindi English Punjabi hits'),
        const YouTubeSearchResult(),
      );
      final forgottenFuture = boundedHomePart(_catalog.searchCatalog(forgottenQuery), const YouTubeSearchResult());
      final upNextLists = await upNextFuture;
      final artistSearch = await artistSearchFuture;
      final forgottenSearch = await forgottenFuture;
      final songMixes = await mixesFuture;

      final relatedTracks = RecommendationFilter.filterVideos([
        for (var i = 0; i < 20; i++)
          for (final list in upNextLists)
            if (i < list.length) list[i],
      ]);
      final artistSearchItems = RecommendationFilter.filterVideos(artistSearch.items);
      final forgottenSearchItems = RecommendationFilter.filterVideos(forgottenSearch.items);
      final quickPicks = <YouTubeVideoItem>[];
      final quickSeen = <String>{};
      for (final song in _player.mostPlayedLovedSongs
          .where((s) => s.isYouTubeMusic)
          .take(4)) {
        if (quickPicks.length >= 12) break;
        final item = YouTubeVideoItem.fromSong(song);
        if (RecommendationFilter.isEligibleVideo(item) &&
            quickSeen.add(song.youtubeVideoId)) {
          quickPicks.add(item);
        }
      }
      for (final track in [...relatedTracks, ...artistSearchItems]) {
        if (quickPicks.length >= 12) break;
        if (quickSeen.add(track.videoId)) {
          quickPicks.add(track);
        }
      }
      final trendingSeen = <String>{...quickSeen};
      final trendingForYou = <YouTubeVideoItem>[];
      for (final track in [...relatedTracks, ...artistSearchItems]) {
        if (trendingForYou.length >= 10) break;
        if (trendingSeen.add(track.videoId)) {
          trendingForYou.add(track);
        }
      }
      final olderHistory = RecommendationFilter.filterVideos(
        _player.history
            .where((song) => song.isYouTubeMusic)
            .skip(4)
            .map(YouTubeVideoItem.fromSong),
      );
      final forgottenSeen = <String>{
        ...quickSeen,
        for (final t in trendingForYou) t.videoId,
      };
      final forgottenFavorites = <YouTubeVideoItem>[
        for (final track in olderHistory.followedBy(forgottenSearchItems))
          if (forgottenSeen.add(track.videoId)) track,
      ].take(10).toList();
      final heard = _player.history.map((song) => song.youtubeVideoId);
      final discover = await _weeklyDiscover(
        'weekly_discover_local_$personalized', radio,
        localSeeds,
        {...quickSeen, ...heard},
      );
      return (
        ytmHome: const <YouTubeHomeShelf>[],
        trendingForYou: trendingForYou,
        forgottenFavorites: forgottenFavorites,
        songMixes: songMixes,
        quickPicks: quickPicks,
        personal: const <YouTubeVideoItem>[],
        discover: discover,
        accountTaste: const <YouTubeVideoItem>[],
      );
    }
    final ytmHomeFuture = boundedHomePart(_catalog.fetchHomeShelves(),
        const <YouTubeHomeShelf>[]).then((home) {
      if (home.any((shelf) => shelf.items.isNotEmpty)) onHomeReady(home);
      return home;
    });
    final chartsFuture = boundedHomePart(_catalog.trendingTracks(),
        const YouTubeSearchResult(), optional: true);
    final ytmHistoryFuture = signedIn && personalized
        ? boundedHomePart(_catalog.fetchListeningHistory(),
            const <YouTubeVideoItem>[], optional: true)
        : Future.value(<YouTubeVideoItem>[]);
    final ytmLikedFuture = signedIn && personalized
        ? boundedHomePart(_catalog.fetchSignedInLikedSongs(),
            const <YouTubeVideoItem>[], optional: true)
        : Future.value(<YouTubeVideoItem>[]);
    final mixesFuture = boundedHomePart(
      _catalog.explorePlaylists('Song mixes', 'YouTube Music song mix'),
      const <YouTubePlaylist>[], optional: true,
    );
    final now = DateTime.now();
    const discovery = [
      'Bollywood latest hits India', 'Punjabi top hits India',
      'Tamil trending songs India', 'Telugu latest hit songs',
      'Indian pop trending songs', 'Malayalam trending songs',
    ];
    final daily = (now.millisecondsSinceEpoch ~/ const Duration(days: 1).inMilliseconds);
    final discoveryQuery = discovery[(daily + _time.index + rotation) % discovery.length];

    final searches = Future.wait([
      boundedHomePart(_catalog.searchCatalog(discoveryQuery), const YouTubeSearchResult()),
      boundedHomePart(_catalog.searchCatalog(forgottenQuery), const YouTubeSearchResult()),
    ]);
    final accountHistory = await ytmHistoryFuture;
    final accountLikes = await ytmLikedFuture;
    final results = await searches;
    final ytmHome = await ytmHomeFuture;
    final songMixes = await mixesFuture;
    final charts = await chartsFuture;
    final trendingShelf = ytmHome.where((shelf) =>
        RegExp(r'trending|chart|top songs|top hits', caseSensitive: false)
            .hasMatch(shelf.title)).firstOrNull;
    final recs = RecommendationFilter.filterVideos([
      ...(trendingShelf?.items ?? charts.items).take(20),
      ...results[0].items.take(12),
    ]);
    final trendingSeen = <String>{};
    final ranked = recs.where((track) => trendingSeen.add(track.videoId)).toList();
    if (rotation > 0 && ranked.length > 1) {
      ranked.shuffle(Random(daily ^ rotation));
    }
    final trendingForYou = ranked.take(10).toList(growable: false);
    final used =
        trendingForYou.take(10).map((track) => track.videoId).toSet();

    final quickShelf = ytmHome.where((shelf) =>
        shelf.title.trim().toLowerCase() == 'quick picks').firstOrNull;
    final quickSeen = <String>{};
    final quickPicks = RecommendationFilter.filterVideos([
      if (personalized)
        for (final song in _player.mostPlayedLovedSongs)
          if (quickSeen.add(song.youtubeVideoId)) YouTubeVideoItem.fromSong(song),
      for (final track in [...accountLikes, ...accountHistory])
        if (quickSeen.add(track.videoId)) track,
      for (final track in quickShelf?.items ?? const <YouTubeVideoItem>[])
        if (!used.contains(track.videoId) && quickSeen.add(track.videoId))
          track,
    ]).take(12).toList(growable: false);

    // Forgotten favorites: older history tracks + classic YouTube Music fallback.
    final olderHistory = personalized
        ? _player.history.where((song) => song.isYouTubeMusic)
            .skip(4).map(YouTubeVideoItem.fromSong)
        : const <YouTubeVideoItem>[];
    final forgottenSeen = <String>{...used};
    final forgottenFavorites = RecommendationFilter.filterVideos([
      for (final track in olderHistory.followedBy(results[1].items))
        if (forgottenSeen.add(track.videoId)) track,
    ]).take(10).toList();

    final heard = personalized
        ? _player.history.map((song) => song.youtubeVideoId)
        : const <String>[];
    final personalShelves = signedIn
        ? ytmHome.where((shelf) => _personalTitle.hasMatch(shelf.title)).toSet()
        : <YouTubeHomeShelf>{};
    final personalIds = <String>{};
    final personal = RecommendationFilter.filterVideos([
      for (final shelf in personalShelves)
        for (final track in shelf.items)
          if (personalIds.add(track.videoId)) track,
    ]).take(10).toList();

    final loveSeeds = RecommendationFilter.filterVideos([
      if (personalized)
        for (final song in [..._player.favorites, ..._player.mostPlayedLovedSongs])
          if (song.isYouTubeMusic) YouTubeVideoItem.fromSong(song),
      ...accountLikes.take(4),
      ...accountHistory.take(4),
      ...trendingForYou.take(2),
    ]);
    final discover = await _weeklyDiscover(
      'weekly_discover_${signedIn}_$personalized', radio,
      loveSeeds,
      {...quickSeen, ...heard},
    );

    return (
      ytmHome: ytmHome
          .where((shelf) => shelf != trendingShelf &&
              shelf != quickShelf &&
              !personalShelves.contains(shelf))
          .map((shelf) => YouTubeHomeShelf(
                title: shelf.title,
                items: RecommendationFilter.filterVideos(shelf.items),
              ))
          .where((shelf) => shelf.items.isNotEmpty)
          .take(8).toList(),
      trendingForYou: trendingForYou,
      forgottenFavorites: forgottenFavorites,
      songMixes: songMixes,
      quickPicks: quickPicks,
      personal: personal,
      discover: discover,
      accountTaste: {
        for (final track in accountLikes.take(8).followedBy(accountHistory))
          track.videoId: track,
      }.values.take(20).toList(growable: false),
    );
  }

  Future<List<_DiscoverPick>> _weeklyDiscover(
    String key,
    Future<List<YouTubeVideoItem>> Function(YouTubeVideoItem) radio,
    List<YouTubeVideoItem> seeds,
    Set<String> excluded,
  ) async {
    // Keep the cache for the optional original-only policy separate from
    // the ordinary weekly cache. Turning it off restores normal candidates.
    if (AppPreferences.instance.preferOriginalRecordings) key += '_original';
    SharedPreferences? prefs;
    var previous = <_DiscoverPick>[];
    try {
      prefs = await SharedPreferences.getInstance();
      final saved = jsonDecode(prefs.getString(key) ?? '{}') as Map;
      final entries = saved['tracks'];
      if (entries is List) {
        previous = [
          for (final entry in entries.whereType<Map>())
            (
              track: YouTubeVideoItem.fromSong(Song.fromJson(
                  Map<String, dynamic>.from(entry['track'] as Map))),
              seedTitle: entry['seed'] as String? ?? '',
            ),
        ].where((pick) => RecommendationFilter.isEligibleVideo(pick.track)).toList();
      }
      final timestamp = saved['savedAt'];
      if (timestamp is int && previous.isNotEmpty) {
        final age = DateTime.now().difference(
          DateTime.fromMillisecondsSinceEpoch(timestamp),
        );
        if (!age.isNegative && age < const Duration(days: 7)) return previous;
      }
    } catch (_) {
      previous = [];
    }

    final chosenSeeds = distinctSeeds(seeds, _player.dataSaverMode ? 1 : 3);
    final discoverSeen = {
      ...excluded,
      for (final pick in previous) pick.track.videoId,
    };
    final discover = <_DiscoverPick>[];
    if (chosenSeeds.isNotEmpty) {
      final similarLists = await Future.wait(chosenSeeds.map(radio));
      for (var s = 0; s < chosenSeeds.length; s++) {
        final seed = chosenSeeds[s];
        final list = RecommendationFilter.filterVideos(similarLists[s]);
        var picked = 0;
        for (final cand in list) {
          if (cand.videoId == seed.videoId || !discoverSeen.add(cand.videoId)) {
            continue;
          }
          discover.add((
            track: cand,
            seedTitle: seed.title,
          ));
          picked++;
          if (picked >= 4) break;
        }
      }
    }

    if (discover.isEmpty) return previous;
    try {
      await prefs?.setString(key, jsonEncode({
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'tracks': [
          for (final pick in discover)
            {'track': pick.track.toSong().toJson(), 'seed': pick.seedTitle},
        ],
      }));
    } catch (_) {}
    return discover;
  }

  static final _personalTitle = RegExp(
    r'^(?:made for you|recommended for you|mixed for you|because you (?:listened|like)|picked for you|your (?:mixes|supermix))',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: ListenableBuilder(
        listenable: WeatherAtmosphere.instance,
        builder: (context, _) {
          final atmosphere = WeatherAtmosphere.instance;
          final instant = DateTime.now();
          final clock = atmosphere.effectiveClock(instant);
          final report = atmosphere.effectiveWeather(instant);
          final sky = LakeSky.at(clock,
            coordinates: atmosphere.sceneCoordinates,
            sunrise: report?.sunrise,
            sunset: report?.sunset,
          );
          final weather = LakeWeather.forReport(report);
          final palette = HomeLakePalette.fromScene(sky, weather);
          Widget section(Widget child) => HomeLakeSection(palette: palette, child: child);
          return SoulRefreshWrapper(
            storySubject: 'your Home mix',
            musicNotes: true,
            homeSkyContinuation: _homeSkyContinuation,
            homeSkyEdgeColor: lakeSceneSkyColors(sky, weather, weather.haze).first,
            onRefresh: () => _refresh(rotate: true, requireMusic: true),
            child: FutureBuilder(
              future: _shelves,
              builder: (context, snapshot) {
                final shelves = _lastShelves;
                return HomeLakeFeedView(
                  palette: palette,
                  banner: SamsungWeatherBanner(
                    localLakeScene: true,
                    onSearch: widget.onSearch,
                    compactHomeHeader: true,
                    sceneClock: () => instant,
                    homeEdgeColor: palette.edge,
                    skyContinuation: _homeSkyContinuation,
                  ),
                  feed: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 175),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!AppPreferences.instance.hideTopPicks &&
                              shelves != null &&
                              _hasMusic(shelves))
                            section(HomeRecommendations(
                              key: _recommendations,
                              picks: _quickPicks(shelves),
                              refreshCount: _visibleFeedEpoch,
                              onApplyPending: _homeFeed.pending != null && !_refreshing
                                  ? _applyPendingRecommendations : null,
                              onDismissPending: _dismissPendingRecommendations,
                              loadMood: _loadMood,
                              program: weatherProgram(weather.conditions,
                                  hour: clock.hour, day: report?.isDaytimeAt(clock) ?? atmosphere.isDaytime(instant)),
                              loadWeather: _loadWeather,
                              unfamiliar: _unfamiliar,
                              onPlay: (song, queue, title, origin) => _player.playSong(
                                song, queue: queue, queueTitle: title, origin: origin,
                              ),
                              onMore: (song) => SongTile.showMenu(
                                context, song: song, playerManager: _player,
                              ),
                              onMoreAnchored: (song, anchor) => SongTile.showMenu(
                                context, song: song, playerManager: _player, anchor: anchor,
                              ),
                            )),
                          section(_seasonalSpecialShelf()),
                          if (shelves != null && _hasMusic(shelves) &&
                              (!AppPreferences.instance.hideFindYourMood || !AppPreferences.instance.hideRecents))
                            MusicShelves(tracks: _quickPicks(shelves),
                              showFeatured: !AppPreferences.instance.hideFindYourMood,
                              showRecents: !AppPreferences.instance.hideRecents,
                              hideVideos: AppPreferences.instance.hideVideosFromHome),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: OutlinedButton.icon(
                              onPressed: () => SoulChatScreen.open(context),
                              icon: const Icon(Icons.auto_awesome_rounded),
                              label: const Text('Find music for your mood'),
                            ),
                          ),
                          if (shelves == null && snapshot.connectionState == ConnectionState.waiting) ...[
                            if (_offlineLocalSongs.isNotEmpty)
                              _offlineSongShelf(context, _offlineLocalSongs),
                            const HomeSkeletonView(),
                          ] else if (shelves == null ||
                              (shelves.ytmHome.isEmpty &&
                                  shelves.trendingForYou.isEmpty &&
                                  shelves.forgottenFavorites.isEmpty &&
                                  shelves.songMixes.isEmpty &&
                                  shelves.quickPicks.isEmpty &&
                                  shelves.personal.isEmpty &&
                                  shelves.discover.isEmpty)) ...[
                            if (_offlineLocalSongs.isNotEmpty)
                              _offlineSongShelf(context, _offlineLocalSongs),
                            SoulStreamErrorState(
                              compact: _offlineLocalSongs.isNotEmpty,
                              message: ErrorHumor.nextFeedLine(),
                              onRetry: () => _refresh(rotate: true),
                            ),
                          ] else ...[
                            _shelf(context, 'Made for you', shelves.personal,
                                featured: shelves.quickPicks.isEmpty),
                            if (_contextShelf case final shelf?)
                              _shelf(context, shelf.title, shelf.items),
                            _discoverShelf(context, shelves.discover),
                            for (var i = 0; i < shelves.ytmHome.length; i++)
                              _shelf(
                                context,
                                shelves.ytmHome[i].title,
                                shelves.ytmHome[i].items,
                                featured: shelves.personal.isEmpty && i == 0,
                              ),
                            _shelf(context, 'Trending for you', shelves.trendingForYou),
                            if (!AppPreferences.instance.hideRecents)
                              _shelf(
                                context,
                                'Forgotten favorites',
                                shelves.forgottenFavorites,
                              ),
                            _mixShelf(context, 'Mix playlists', shelves.songMixes),
                          ],
                          if (!_auth.isSignedIn)
                            TextButton.icon(
                              onPressed: _openSignIn,
                              icon: const Icon(Icons.account_circle_outlined),
                              label: const Text('Sign in to YouTube Music'),
                            ),
                        ],
                      ),
                    ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  /// Seasonal discovery is additive and deliberately lazy. The seasonal chip
  /// is below Quick Picks; no Home fetch or recommendation state depends on it.
  Widget _seasonalSpecialShelf() => ListenableBuilder(
    listenable: SeasonalExperienceClock.instance,
    builder: (context, _) {
      final prefs = AppPreferences.instance;
      if (!prefs.seasonalExperience) return const SizedBox.shrink();
      final kind = SeasonalExperienceClock.instance.current.shelf;
      if (kind == null) return const SizedBox.shrink();
      // Match existing Home discovery's device-language input; MaterialApp
      // may fall back to English for untranslated UI strings.
      final locale = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
      bool eligible(Song song) => RecommendationFilter.isEligibleSong(song) &&
          (!AppPreferences.instance.hideVideosFromHome ||
            !PlayerManager.isLikelyMusicVideo(song));
      return SeasonalSpecialShelf(
        key: ValueKey(kind),
        kind: kind,
        requestKey: (_seenAccountSession, _personalized,
          prefs.preferOriginalRecordings, prefs.hideVideosFromHome, locale),
        isEligible: eligible,
        load: () async {
          final personalized = _player.personalizedRecommendations;
          final accountRevision = _auth.sessionRevision;
          final original = prefs.preferOriginalRecordings;
          final visible = _lastShelves;
          final catalog = SeasonalDiscovery(
            search: (query) async => (await _catalog.searchCatalog(query)).items,
          );
          final tracks = await catalog.load(
            kind: kind,
            languageCode: locale,
            personalized: personalized,
            dataSaver: _player.dataSaverMode,
            favorites: personalized ? _player.favorites.toList() : const [],
            history: personalized ? _player.history.toList() : const [],
            searches: personalized ? _player.recentSearchPlays.toList() : const [],
            preferredArtists: personalized ? [
              ..._artists,
              if (_listeningContext.enabled) ..._listeningContext.preferredArtists,
            ] : const [],
            knownCatalog: personalized && visible != null ? [
              ...visible.accountTaste,
              ...visible.personal,
              for (final shelf in visible.ytmHome) ...shelf.items,
            ] : const [],
            allowsDisplay: eligible,
          );
          if (!mounted || !prefs.seasonalExperience ||
              SeasonalExperienceClock.instance.current.shelf != kind ||
              _player.personalizedRecommendations != personalized ||
              _auth.sessionRevision != accountRevision ||
              prefs.preferOriginalRecordings != original) {
            return const [];
          }
          return tracks.where(eligible).toList(growable: false);
        },
        songRow: (context, song, shown) => SongTile(
          song: song,
          playerManager: _player,
          ownInkSurface: true,
          onPlay: () {
            final queue = shown.where(eligible).toList(growable: false);
            if (!queue.any((item) => item.id == song.id)) return;
            _player.playSong(song, queue: queue, queueTitle: kind.title);
          },
        ),
      );
    },
  );

  Set<String> _unfamiliar = const {};

  List<Song> _rank(
    List<List<YouTubeVideoItem>> sources, {
    HomeMood mood = HomeMood.picks,
  }) {
    final artists = <String>{
      if (_personalized) ...[
        if (_listeningContext.enabled) ..._listeningContext.preferredArtists,
        ..._artists,
        ..._player.favorites.take(5).map((song) => song.artist),
        ...?_lastShelves?.accountTaste.take(5).map((track) => track.channelTitle),
      ],
    };
    return homeRecommendations(
      sources,
      evidence: _personalized ? HomeEvidence(
        favorites: _player.favorites,
        searches: _player.recentSearchPlays,
        history: _player.history,
        related: _lastShelves?.discover.map((entry) => entry.track) ?? const [],
        personalized: _lastShelves?.personal ?? const [],
      ) : null,
      preferredArtists: artists,
      recentSongs: _personalized ? [
        ..._player.history.where((song) => song.isYouTubeMusic).take(36),
        ...?_lastShelves?.accountTaste.map((item) => item.toSong()),
      ] : const [],
      previousPicks: _previousPicks[mood] ?? const [],
      rotation: _refreshCount,
    );
  }

  List<Song> _rankQuickPicks(_HomeShelves shelves, YouTubeHomeShelf? context) {
    final ranked = _rank([
      shelves.quickPicks,
      if (context case final shelf?) shelf.items,
      if (_personalized) shelves.personal,
      shelves.discover.map((pick) => pick.track).toList(),
      shelves.trendingForYou,
      shelves.forgottenFavorites,
      for (final shelf in shelves.ytmHome.take(3)) shelf.items,
    ]);
    final familiar = <String>{
      if (_personalized) ...[
        for (final s in _player.favorites.followedBy(_player.history))
          ...discovery.credits(s.artist),
        for (final item in shelves.accountTaste) ...discovery.credits(item.channelTitle),
        if (_listeningContext.enabled)
          for (final artist in _listeningContext.preferredArtists) ...discovery.credits(artist),
      ],
    };
    _unfamiliar = {
      if (familiar.isNotEmpty)
        for (final song in ranked)
          if (discovery.credits(song.artist).isNotEmpty &&
              !discovery.credits(song.artist).any(familiar.contains)) song.id,
    };
    return ranked;
  }

  List<Song> _quickPicks(_HomeShelves shelves) {
    final ranked = (_visibleQuickPicks ??=
        List<Song>.unmodifiable(_rankQuickPicks(shelves, _contextShelf)))
        .where(RecommendationFilter.allowsAutomaticSong).toList(growable: false);
    if (AppPreferences.instance.hideVideosFromHome) {
      return ranked
          .where((song) => !PlayerManager.isLikelyMusicVideo(song))
          .toList(growable: false);
    }
    return ranked;
  }

  Future<List<Song>> _loadWeather(WeatherSound sound) async {
    final epoch = _visibleFeedEpoch;
    final session = _seenAccountSession;
    final personalized = _personalized;
    final matches = sound.complement(_visibleQuickPicks ?? const []);
    final result = await boundedHomePart(_catalog.searchCatalog(sound.query),
        const YouTubeSearchResult(), budget: const Duration(milliseconds: 2400));
    if (!mounted || session != _seenAccountSession || personalized != _personalized ||
        epoch != _visibleFeedEpoch) {
      return const [];
    }
    final songs = _rank([
      result.items,
      matches.map(YouTubeVideoItem.fromSong).toList(),
    ], mood: HomeMood.weather);
    return songs.where((song) => !AppPreferences.instance.hideVideosFromHome ||
        !PlayerManager.isLikelyMusicVideo(song)).toList();
  }

  Future<List<Song>> _loadMood(HomeMood mood) async {
    final epoch = _visibleFeedEpoch;
    final rotation = _refreshCount;
    final signedIn = _signedIn;
    final personalized = _personalized;
    final results = await Future.wait([
      for (final query in mood.searches(rotation, dataSaver: _player.dataSaverMode))
        boundedHomePart(_catalog.searchCatalog(query), const YouTubeSearchResult(), optional: true),
    ]);
    if (!mounted || epoch != _visibleFeedEpoch ||
        signedIn != _signedIn || personalized != _personalized) {
      return const [];
    }
    final ranked = _rank([for (final result in results) result.items], mood: mood);
    final tracks = AppPreferences.instance.hideVideosFromHome
        ? ranked.where((song) => !PlayerManager.isLikelyMusicVideo(song)).toList(growable: false)
        : ranked;
    if (tracks.isNotEmpty) _previousPicks[mood] = tracks.take(9).toList();
    return tracks;
  }

  Widget _homeCardArtwork({
    required String url,
    required Song song,
    double? width,
    double? height,
    IconData fallbackIcon = Icons.album_outlined,
    double fallbackIconSize = 40,
    String? seed,
  }) {
    final image = ProgressiveArtworkImage(
      url: url,
      width: width,
      height: height,
      fit: BoxFit.cover,
      fallbackIcon: fallbackIcon,
      fallbackIconSize: fallbackIconSize,
      seed: seed ?? '',
    );
    if (AppPreferences.instance.squareVideoThumbnails &&
        PlayerManager.isLikelyMusicVideo(song)) {
      return Center(
        child: AspectRatio(
          aspectRatio: 1.0,
          child: image,
        ),
      );
    }
    return image;
  }

  Widget _shelf(
      BuildContext context, String title, List<YouTubeVideoItem> tracks,
      {bool featured = false}) {
    final eligibleTracks = RecommendationFilter.filterVideos(tracks);
    final filteredTracks = AppPreferences.instance.hideVideosFromHome
        ? eligibleTracks
            .where((track) => !PlayerManager.isLikelyMusicVideo(track.toSong()))
            .toList(growable: false)
        : eligibleTracks;
    if (filteredTracks.isEmpty) return const SizedBox.shrink();
    final visibleTracks = filteredTracks.take(10).toList(growable: false);
    final width = featured ? 200.0 : 146.0;
    final height = featured ? 248.0 : 146.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _shelfHeading(context, title, () =>
              visibleTracks.map((track) => track.toSong()).toList()),
          const SizedBox(height: 12),
          SizedBox(
            height: featured ? height : height + 78,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: visibleTracks.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final track = visibleTracks[index];
                if (featured) {
                  return SizedBox(
                    width: width,
                    height: height,
                    child: WeatherSurfaceFrost(
                      borderRadius: 20,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => PlayerManager().playSong(track.toSong()),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _homeCardArtwork(
                                url: track.defaultThumbnail,
                                song: track.toSong(),
                                fallbackIcon: Icons.album_outlined,
                                fallbackIconSize: 48,
                                seed: track.title,
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.1)),
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      Colors.black.withValues(alpha: 0.2),
                                      Colors.black.withValues(alpha: 0.88),
                                    ],
                                    stops: const [0.42, 0.68, 1.0],
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 14,
                                right: 14,
                                bottom: 14,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      track.channelTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      RecommendationCopy.instance.track(
                                        track,
                                        index,
                                        shelf: title,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: Colors.white70, fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }
                return SizedBox(
                  width: width,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => PlayerManager().playSong(track.toSong()),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        WeatherSurfaceFrost(
                          borderRadius: 16,
                          strength: 0.85,
                          child: Container(
                            width: width,
                            height: height,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.08)),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: _homeCardArtwork(
                              url: track.defaultThumbnail,
                              song: track.toSong(),
                              width: width,
                              height: height,
                              fallbackIcon: Icons.album_outlined,
                              fallbackIconSize: 40,
                              seed: track.title,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            letterSpacing: -0.1,
                          ),
                        ),
                        Text(
                          track.channelTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          RecommendationCopy.instance.track(
                            track,
                            index,
                            shelf: title,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white60, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _offlineSongShelf(BuildContext context, List<Song> songs) {
    songs = songs.where((s) => !DislikedTracks.instance.hides(s)).toList();
    if (songs.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Downloaded & Local Songs',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: Colors.white,
                ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: songs.length.clamp(0, 12),
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final song = songs[index];
                return SizedBox(
                  width: 146,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => PlayerManager().playSong(song, queueTitle: 'Downloaded & Local Songs'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        WeatherSurfaceFrost(
                          borderRadius: 16,
                          strength: 0.8,
                          child: Container(
                            width: 146,
                            height: 146,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              color: const Color(0xFF18181D),
                            ),
                            child: ProgressiveArtworkImage(
                              url: song.imageUrl,
                              width: 146,
                              height: 146,
                              fallbackIcon: Icons.offline_pin_rounded,
                              seed: song.title,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _discoverShelf(BuildContext context, List<_DiscoverPick> picks) {
    final eligiblePicks = picks
        .where((pick) => RecommendationFilter.isEligibleVideo(pick.track))
        .toList(growable: false);
    final filteredPicks = AppPreferences.instance.hideVideosFromHome
        ? eligiblePicks
            .where((pick) => !PlayerManager.isLikelyMusicVideo(pick.track.toSong()))
            .toList(growable: false)
        : eligiblePicks;
    if (filteredPicks.isEmpty) return const SizedBox.shrink();
    final queue = filteredPicks.map((pick) => pick.track.toSong()).toList(growable: false);
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _shelfHeading(context, 'Discover', () => queue),
          const SizedBox(height: 12),
          SizedBox(
            height: 222,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: filteredPicks.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final pick = filteredPicks[index];
                return SizedBox(
                  width: 152,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => PlayerManager().playSong(
                      pick.track.toSong(),
                      queueTitle: 'Discover',
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        WeatherSurfaceFrost(
                          borderRadius: 16,
                          strength: 0.85,
                          child: Container(
                            width: 152,
                            height: 146,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.08)),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: _homeCardArtwork(
                              url: pick.track.defaultThumbnail,
                              song: pick.track.toSong(),
                              width: 152,
                              height: 146,
                              seed: pick.track.title,
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          pick.track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            letterSpacing: -0.1,
                          ),
                        ),
                        Text(
                          pick.track.channelTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 11.5),
                        ),
                        Text(
                          RecommendationCopy.instance.track(
                            pick.track,
                            index,
                            shelf: 'Discover',
                            seed: _player.personalizedRecommendations ? pick.seedTitle : '',
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF9AD4FF),
                            fontSize: 10.8,
                            fontWeight: FontWeight.w600,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _shelfHeading(
      BuildContext context, String title, List<Song> Function() songs) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: Colors.white,
                ),
          ),
        ),
        TextButton(
          onPressed: () {
            final queue = songs().where(RecommendationFilter.allowsAutomaticSong).toList();
            if (queue.isEmpty) return;
            _player.playSong(queue.first, queue: queue, queueTitle: title);
          },
          child: const Text('Play all'),
        ),
      ],
    );
  }

  Widget _mixShelf(
      BuildContext context, String title, List<YouTubePlaylist> mixes) {
    if (AppPreferences.instance.preferOriginalRecordings) {
      mixes = mixes.where((mix) => !OriginalRecordingPolicy.isExplicitAlternate(
          title: mix.title, album: mix.title)).toList();
    }
    if (mixes.isEmpty) return const SizedBox.shrink();
    const size = 150.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: Colors.white,
                ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: size + 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: mixes.length.clamp(0, 10),
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final mix = mixes[index];
                return SizedBox(
                  width: size,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PlaylistTracksScreen(
                          catalog: _catalog,
                          playlist: mix,
                          isMix: true,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        WeatherSurfaceFrost(
                          borderRadius: 16,
                          strength: 0.8,
                          child: Container(
                            width: size,
                            height: size,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.08)),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: ProgressiveArtworkImage(
                              url: mix.artwork,
                              width: size,
                              height: size,
                              fallbackIcon: Icons.queue_music_rounded,
                              fallbackIconSize: 40,
                              seed: mix.title,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          mix.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class IndiaExploreScreen extends StatefulWidget {
  const IndiaExploreScreen({super.key});

  @override
  State<IndiaExploreScreen> createState() => _IndiaExploreScreenState();
}

class _IndiaExploreScreenState extends State<IndiaExploreScreen> {
  final _catalog = YouTubeApiService();

  void _open(BuildContext context, String title, String query) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) =>
          ExplorePlaylistsScreen(catalog: _catalog, title: title, query: query),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final mergedCategories = [
      (
        title: 'Chill',
        query: 'chill Hindi acoustic',
        icon: Icons.nights_stay_outlined,
        color: const Color(0xFF4F78B8)
      ),
      (
        title: 'Romance',
        query: 'Bollywood romantic songs',
        icon: Icons.favorite_border,
        color: const Color(0xFFAD2B38)
      ),
      (
        title: 'Party',
        query: 'Punjabi Bollywood dance hits',
        icon: Icons.celebration_outlined,
        color: const Color(0xFF8C5AD6)
      ),
      (
        title: 'Workout',
        query: 'high energy Hindi workout songs',
        icon: Icons.fitness_center,
        color: const Color(0xFFC47B1B)
      ),
      (
        title: 'Focus',
        query: 'Indian instrumental focus music',
        icon: Icons.center_focus_strong,
        color: const Color(0xFF4B6B65)
      ),
      (
        title: 'Commute',
        query: 'Hindi feel good road trip songs',
        icon: Icons.directions_car_outlined,
        color: const Color(0xFFC68A12)
      ),
      (
        title: 'Feel good',
        query: 'feel good Hindi pop songs',
        icon: Icons.wb_sunny_outlined,
        color: const Color(0xFF4CA85D)
      ),
      (
        title: 'Sleep',
        query: 'soft Indian instrumental sleeping music',
        icon: Icons.bedtime_outlined,
        color: const Color(0xFF4D4380)
      ),
      ...indiaCollections,
    ];

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: SoulRefreshWrapper(
          storySubject: 'moods and genres',
          onRefresh: _catalog.refreshExploreCategories,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
            children: [
            Text(
              'Explore',
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                    color: Colors.white,
                  ),
            ),
            const SizedBox(height: 16),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 205,
                mainAxisExtent: 102,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: mergedCategories.length,
              itemBuilder: (context, index) {
                final item = mergedCategories[index];
                return WeatherSurfaceFrost(
                  borderRadius: 18,
                  strength: 0.7,
                  child: _SplitToneCard(
                    label: item.title,
                    color: item.color,
                    icon: item.icon,
                    onTap: () => _open(context, item.title, item.query),
                  ),
                );
              },
            ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SplitToneCard extends StatelessWidget {
  const _SplitToneCard({
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final deeper = Color.lerp(color, Colors.black, 0.45)!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Material(
        color: deeper,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned.fill(
                child: Row(
                  children: [
                    Expanded(
                      flex: 38,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              color,
                              Color.lerp(color, Colors.black, 0.18)!,
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 62,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color.lerp(color, Colors.black, 0.35)!,
                              Color.lerp(color, Colors.black, 0.65)!,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 8,
                bottom: 6,
                child: Icon(
                  icon,
                  color: Colors.white.withValues(alpha: 0.16),
                  size: 46,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(13),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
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
