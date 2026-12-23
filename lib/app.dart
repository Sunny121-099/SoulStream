import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/foundation.dart';

import 'models/song.dart';
import 'models/playback_origin.dart';
import 'screens/auto_tab_screen.dart';
import 'screens/india_music_screen.dart';
import 'screens/library_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/shared_song_screen.dart';
import 'screens/spotify_account_stub.dart'
    if (dart.library.js_interop) 'screens/spotify_account_web.dart'
    show resumeSpotifyBrowserSignIn;
import 'screens/youtube_screen.dart';
import 'services/app_haptics.dart';
import 'services/analytics_events.dart';
import 'services/analytics_runtime.dart';
import 'services/app_preferences.dart';
import 'services/soul_color_mode.dart';
import 'services/scroll_frame_budget.dart';
import 'services/foreground_update_scheduler.dart';
import 'services/player_manager.dart';
import 'services/soulmate_firebase_transport.dart';
import 'widgets/soulmate_entry.dart';
import 'widgets/soulmate_approval_prompt.dart';
import 'services/song_share_link.dart';
import 'services/player_sheet_controller.dart';
import 'services/weather_atmosphere.dart';
import 'widgets/analytics_consent_card.dart';
import 'widgets/design_effects.dart';
import 'widgets/app_update_tile.dart';
import 'widgets/expandable_player.dart';
import 'widgets/liquid_glass.dart';
import 'widgets/samsung_weather_canvas.dart';

class _DepthObserver extends NavigatorObserver {
  _DepthObserver(this.onChanged);

  final ValueChanged<int> onChanged;
  int _depth = 0;

  void _notify() {
    WidgetsBinding.instance.addPostFrameCallback((_) => onChanged(_depth));
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) {
      _depth++;
      _notify();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute && _depth > 0) {
      _depth--;
      _notify();
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute && _depth > 0) {
      _depth--;
      _notify();
    }
  }
}

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>();
final ValueNotifier<int> _rootPageDepth = ValueNotifier<int>(1);
final NavigatorObserver _rootNavObserver =
    _DepthObserver((depth) => _rootPageDepth.value = depth);

class SoulStreamApp extends StatelessWidget {
  const SoulStreamApp({super.key, this.soulmateConfig});

  /// Inject only in a separately approved private Soulmate test build.
  final SoulmateFirebaseConfig? soulmateConfig;

  @override
  Widget build(BuildContext context) {
    return SoulmateConfigScope(config: soulmateConfig, child: ValueListenableBuilder<SoulColorMode>(
      valueListenable: SoulColorPreference.instance,
      builder: (context, mode, _) => MaterialApp(
      title: 'SoulStream',
      debugShowCheckedModeBanner: false,
      navigatorKey: _rootNavigatorKey,
      navigatorObservers: [_rootNavObserver],
      builder: (context, child) => SoulmateApprovalPrompt(
        navigatorKey: _rootNavigatorKey,
        controller: SoulmateConfigScope.maybeControllerOf(context),
        child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarIconBrightness: Brightness.light,
          systemNavigationBarContrastEnforced: false,
        ),
        child: _PlaybackErrorOverlay(
          child: WeatherAtmosphereOverlay(
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      )),
      themeAnimationDuration: Duration.zero,
      theme: SoulPalette.apply(ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: Colors.black,
        colorScheme: const ColorScheme.dark(
          primary: Colors.white,
          secondary: Color(0xFF9E9EA8),
          surface: Color(0xFF141418),
          surfaceContainerHigh: Color(0xFF16161B),
          onSurfaceVariant: Color(0xFF8E8E98),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.black,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Color(0xEC1B1C24),
          contentTextStyle: TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
          ),
          actionTextColor: Color(0xFF90D5FF),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
          behavior: SnackBarBehavior.floating,
          elevation: 8,
        ),
        dividerColor: Colors.white12,
      ), mode),
      home: const AnalyticsConsentPrompt(child: MainNavigationScreen()),
    )));
  }
}

/// Global floating error notice matching SoulStreamErrorState styling,
/// auto-dismissing after 4 seconds with Retry and zero external brand strings.
class _PlaybackErrorOverlay extends StatefulWidget {
  const _PlaybackErrorOverlay({required this.child});

  final Widget child;

  @override
  State<_PlaybackErrorOverlay> createState() => _PlaybackErrorOverlayState();
}

class _PlaybackErrorOverlayState extends State<_PlaybackErrorOverlay> {
  final PlayerManager _playerManager = PlayerManager();
  String? _visibleError;
  int _errorSeq = 0;
  Song? _failedSong;
  List<Song> _failedQueue = const [];
  String? _failedQueueTitle;
  Timer? _dismissTimer;
  late final Zone _widgetZone;

  @override
  void initState() {
    super.initState();
    _widgetZone = Zone.current;
    _playerManager.addListener(_onPlayerUpdate);
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _playerManager.removeListener(_onPlayerUpdate);
    super.dispose();
  }

  void _onPlayerUpdate() {
    final error = _playerManager.playbackError;
    if (error != null && mounted) {
      _dismissTimer?.cancel();
      _failedSong = _playerManager.lastFailedSong ?? _playerManager.currentSong;
      _failedQueue = List<Song>.from(_playerManager.queue);
      _failedQueueTitle = _playerManager.queueTitle;
      _errorSeq++;
      setState(() => _visibleError = error);
      // The player may notify from an async source in another zone. Keep
      // widget-owned timers in the lifecycle zone, including fake-clock tests.
      _dismissTimer = _widgetZone.run(() => Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _visibleError = null);
      }));
      _playerManager.acknowledgeError();
    } else if (mounted &&
        _visibleError != null &&
        (_playerManager.isLoadingTrack || _playerManager.isPlaying)) {
      _dismissTimer?.cancel();
      setState(() => _visibleError = null);
    }
  }

  void _dismiss() {
    _dismissTimer?.cancel();
    if (_visibleError != null && mounted) {
      setState(() => _visibleError = null);
    }
  }

  void _retry() {
    final failed =
        _failedSong ?? _playerManager.lastFailedSong ?? _playerManager.currentSong;
    final queue =
        _failedQueue.isNotEmpty ? _failedQueue : _playerManager.queue;
    final queueTitle = _failedQueueTitle ?? _playerManager.queueTitle;
    _dismiss();
    if (failed != null) {
      unawaited(_playerManager.playSong(
        failed,
        queue: queue,
        queueTitle: queueTitle,
      ));
    } else {
      unawaited(_playerManager.togglePlayPause());
    }
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned(
          top: topPad + 12,
          left: 16,
          right: 16,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) => SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, -0.35),
                end: Offset.zero,
              ).animate(anim),
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: _visibleError == null
                ? const SizedBox.shrink()
                : PlaybackErrorToast(
                    key: ValueKey('err_${_errorSeq}_$_visibleError'),
                    message: _visibleError!,
                    onRetry: _retry,
                    onDismiss: _dismiss,
                  ),
          ),
        ),
      ],
    );
  }
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen>
    with TickerProviderStateMixin {
  int _currentIndex = 0;
  int? _previousIndex;
  int? _tabDragTarget;
  final _visitedTabs = <int>{0};
  double _tabSwipeDistance = 0;
  final _dockPosition = ValueNotifier<double?>(null);
  final PlayerManager _playerManager = PlayerManager();
  static const _sharedTrackChannel = MethodChannel('com.soulstream.app/shared_track');
  bool _sharedTrackOpen = false;
  Future<void> _openPendingSharedTrack() async {
    if (!mounted || _sharedTrackOpen) return;
    _sharedTrackOpen = true;
    bool consumed = false;
    try {
      final id = await _sharedTrackChannel.invokeMethod<String>('takePendingSharedTrack');
      if (!mounted || id == null || !SongShareLink.validVideoId(id)) return;
      consumed = true;
      final song = await resolveSharedSong(id);
      if (!mounted) return;
      if (song != null && _playerManager.cueSharedTrack(song)) {
        // Existing Now Playing, not a separate intermediate song page.
        if (_searchOpen) _closeSearch();
        _expandPlayer();
        return;
      }
      // A recording that could not be verified (or a guest-controlled
      // session) keeps the existing safe manual/retry route.
      await Navigator.of(context, rootNavigator:true).push(MaterialPageRoute<void>(
        settings: const RouteSettings(name:'soulstream/shared-song'),
        builder: (_) => SharedSongScreen(videoId:id),
      ));
    } on MissingPluginException {
      // No native handler on non-Android builds.
    } on PlatformException {
      // Optional share route must never block the rest of the app.
    } finally {
      _sharedTrackOpen = false;
      if (consumed && mounted) unawaited(_openPendingSharedTrack());
    }
  }


  bool _searchOpen = false;
  bool _searchMounted = false;
  int _homePageDepth = 1;
  final _searchFocus = FocusNode();
  final _searchScreen = GlobalKey<YouTubeScreenState>();
  final _musicScreen = GlobalKey<IndiaMusicScreenState>();
  final _soulActive = ValueNotifier<bool>(false);
  final _homeNav = GlobalKey<NavigatorState>();
  final _exploreNav = GlobalKey<NavigatorState>();
  final _autoNav = GlobalKey<NavigatorState>();
  final _libraryNav = GlobalKey<NavigatorState>();
  final List<ScrollController> _tabScrollControllers =
      List.generate(5, (_) => ScrollController());
  late final _homeNavObserver = _DepthObserver((depth) {
    _homePageDepth = depth;
    _syncAtmosphereSurface();
  });

  late final AnimationController _tabPortalCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && _previousIndex != null) {
        setState(() => _previousIndex = null);
      }
      _syncAtmosphereSurface();
    });

  late final AnimationController _searchPortalCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );

  late final AnimationController _playerExpandCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 440),
  )
    ..addListener(_onPlayerExpandTick)
    ..addStatusListener((_) => _syncAtmosphereSurface());

  bool _playerExpanded = false;
  final _automaticUpdatePrompt = AutomaticAppUpdatePrompt();
  late final ForegroundUpdateScheduler _updateScheduler = ForegroundUpdateScheduler(
    enabled: _automaticUpdatePrompt.enabled,
    attempt: () => _automaticUpdatePrompt.attempt(
      context,
      isForeground: () => _updateScheduler.isForeground,
      canPrompt: () => _canPresentUpdate,
    ),
  );
  final _scrollBudget = ScrollFrameBudget();
  final _scrollClock = Stopwatch()..start();
  Duration? _lastVerticalScroll;
  double _displayRate = 60;

  bool _recordVerticalScroll(ScrollUpdateNotification notification) {
    if (!kDebugMode && notification.metrics.axis == Axis.vertical &&
        notification.scrollDelta != null && notification.scrollDelta != 0) {
      _lastVerticalScroll = _scrollClock.elapsed;
      _displayRate = View.of(context).display.refreshRate;
    }
    return false;
  }

  void _sampleScrollFrames(List<FrameTiming> timings) {
    final lastScroll = _lastVerticalScroll;
    if (!mounted || lastScroll == null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        _scrollClock.elapsed - lastScroll > const Duration(milliseconds: 450)) {
      _scrollBudget.clearSamples();
      return;
    }
    for (final timing in timings) {
      if (_scrollBudget.record(timing.buildDuration, timing.rasterDuration,
          refreshRate: _displayRate)) {
        AppPreferences.instance.useLighterGlassForSession();
        SchedulerBinding.instance.removeTimingsCallback(_sampleScrollFrames);
        break;
      }
    }
  }
  late final AppLifecycleListener _updateLifecycle;

  bool get _canPresentUpdate =>
      mounted && _currentIndex == 0 && _homePageDepth <= 1 &&
      !_searchOpen && !_playerExpanded && _tabDragTarget == null &&
      !_tabPortalCtrl.isAnimating && !_playerExpandCtrl.isAnimating &&
      !_searchPortalCtrl.isAnimating &&
      !AnalyticsConsentPrompt.isPresenting &&
      _rootPageDepth.value == 1 &&
      ModalRoute.of(context)?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _checkPendingUpdate() {
    if (_canPresentUpdate) _updateScheduler.nudgeIfWaitingForUi();
  }

  void _onPlayerExpandTick() {
    final sheet = PlayerSheetController.instance;
    sheet.updateProgress(_playerExpandCtrl.value);
    final expanded = _playerExpandCtrl.value >= 0.5;
    if (expanded != _playerExpanded) {
      _playerExpanded = expanded;
      if (expanded) AnalyticsRuntime.instance.feature(AnalyticsFeature.player, AnalyticsAction.open);
      _syncAtmosphereSurface();
      if (!kIsWeb) {
        if (expanded && AppPreferences.instance.hideStatusBarInPlayer) {
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        } else if (!expanded) {
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        }
      }
      if (mounted) setState(() {});
    }
  }

  void _expandPlayer() {
    if (!mounted || _playerManager.currentSong == null) return;
    final reduced =
        MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
    _playerExpandCtrl.animateTo(
      1.0,
      duration: Duration(milliseconds: reduced ? 140 : 440),
      curve: Curves.easeOutExpo,
    );
  }

  void _collapsePlayer() {
    if (!mounted) return;
    final reduced =
        MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
    _playerExpandCtrl.animateTo(
      0.0,
      duration: Duration(milliseconds: reduced ? 120 : 380),
      curve: Curves.easeOutQuart,
    );
  }

  void _syncAtmosphereSurface() {
    final full = _currentIndex == 0 &&
        _tabDragTarget == null &&
        !_searchOpen &&
        !_playerExpanded &&
        _homePageDepth <= 1 &&
        _rootPageDepth.value <= 1;
    final atmosphere = WeatherAtmosphere.instance;
    atmosphere.setOnHomeTab(full);
    atmosphere.setOverlayPaused(
      _tabDragTarget != null || _tabPortalCtrl.isAnimating ||
          _playerExpandCtrl.isAnimating ||
          _playerExpanded ||
          _searchOpen,
    );
    PlayerSheetController.instance.canExpandInPlace = _rootPageDepth.value <= 1;
    _checkPendingUpdate();
  }

  void _scrollTabToTop(int index) {
    if (index < 0 || index >= _tabScrollControllers.length) return;
    final controller = _tabScrollControllers[index];
    if (!controller.hasClients || controller.offset <= 2) return;
    controller.animateTo(
      0,
      duration: AppHaptics().uiDuration,
      curve: Curves.easeOutCubic,
    );
  }

  void _selectTab(int index) {
    _cancelTabPreview();
    if (index == _currentIndex && !_searchOpen) {
      final nav = switch (index) {
        0 => _homeNav,
        1 => _exploreNav,
        2 => _autoNav,
        3 => _libraryNav,
        _ => null,
      };
      nav?.currentState?.popUntil((route) => route.isFirst);
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _scrollTabToTop(index));
      return;
    }

    final reduced =
        MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;

    if (index == _currentIndex) {
      _closeSearch();
      return;
    }

    setState(() {
      _previousIndex = _currentIndex;
      _currentIndex = index;
      _visitedTabs.add(index);
      if (_searchOpen) {
        _searchOpen = false;
        _searchFocus.unfocus();
        _searchPortalCtrl.reverse();
      }
    });
    _soulActive.value = index == 2;
    final analyticsFeature = switch (index) {
      0 => AnalyticsFeature.home,
      1 => AnalyticsFeature.discovery,
      2 => AnalyticsFeature.recommendations,
      3 => AnalyticsFeature.library,
      4 => AnalyticsFeature.settings,
      _ => null,
    };
    if (analyticsFeature != null) AnalyticsRuntime.instance.feature(analyticsFeature, AnalyticsAction.open);

    if (reduced) {
      _tabPortalCtrl.value = 1.0;
      setState(() => _previousIndex = null);
    } else {
      _tabPortalCtrl.forward(from: 0.0);
    }

    _syncAtmosphereSurface();
  }

  Widget _swipeBetweenTabs(Widget child) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: (_) {
        if (_searchOpen || _playerExpanded) return;
        _cancelTabPreview();
        if (_previousIndex != null) _tabPortalCtrl.value = 1;
        _tabSwipeDistance = 0;
      },
      onHorizontalDragUpdate: (details) {
        if (_searchOpen || _playerExpanded) return;
        _tabSwipeDistance += details.primaryDelta ?? 0;
        final next = _currentIndex + (_tabSwipeDistance < 0 ? 1 : -1);
        final target =
            _tabSwipeDistance != 0 &&
                next >= 0 &&
                next < _tabScrollControllers.length
            ? next
            : null;
        if (_tabDragTarget != target) {
          setState(() {
            _tabDragTarget = target;
            if (target != null) _visitedTabs.add(target);
          });
          _syncAtmosphereSurface();
        }
        _tabPortalCtrl.value = target == null
            ? 0
            : (_tabSwipeDistance.abs() / MediaQuery.sizeOf(context).width)
                  .clamp(0.0, 0.999);
      },
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        final flick =
            velocity.abs() >= 380 && velocity.sign == _tabSwipeDistance.sign;
        unawaited(_settleTabSwipe(flick || _tabPortalCtrl.value >= 0.28));
      },
      onHorizontalDragCancel: () => unawaited(_settleTabSwipe(false)),
      child: child,
    );
  }

  Widget _scrubbableDock() => LayoutBuilder(
    builder: (context, constraints) {
      final direction = Directionality.of(context);
      void move(double x) {
        final count = _GlassNavDock._tabs.length;
        final width = math.max(1, constraints.maxWidth - 2 * _GlassNavDock.horizontalPadding);
        final slot = (x - _GlassNavDock.horizontalPadding) /
            width * count - 0.5;
        final index = direction == TextDirection.rtl ? count - 1 - slot : slot;
        _dockPosition.value = index.clamp(0.0, (count - 1).toDouble());
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (details) {
          _cancelTabPreview();
          move(details.localPosition.dx);
        },
        onHorizontalDragUpdate: (details) => move(details.localPosition.dx),
        onHorizontalDragCancel: () => _dockPosition.value = null,
        onHorizontalDragEnd: (_) {
          final index = _dockPosition.value?.round();
          _dockPosition.value = null;
          if (index != null && index != _currentIndex) {
            AppHaptics().tabTap();
            _selectTab(index);
          }
        },
        child: ListenableBuilder(
          listenable: Listenable.merge([_dockPosition, _tabPortalCtrl]),
          builder: (context, _) => _GlassNavDock(
            selectedIndex: _currentIndex,
            previewIndex: _dockPosition.value ??
                (_tabDragTarget == null ? null : lerpDouble(
                  _currentIndex, _tabDragTarget, _tabPortalCtrl.value,
                )),
            onSelected: _selectTab,
          ),
        ),
      );
    },
  );

  Future<void> _settleTabSwipe(bool commit) async {
    final target = _tabDragTarget;
    if (target == null) return;
    try {
      await _tabPortalCtrl
          .animateTo(
            commit ? 1 : 0,
            duration: const Duration(milliseconds: 210),
            curve: Curves.easeOutCubic,
          )
          .orCancel;
    } on TickerCanceled {
      return;
    }
    if (!mounted || _tabDragTarget != target) return;
    setState(() {
      if (commit) _currentIndex = target;
      _tabDragTarget = null;
    });
    if (commit) _soulActive.value = target == 2;
    _syncAtmosphereSurface();
  }

  void _cancelTabPreview() {
    if (_tabDragTarget == null) return;
    _tabPortalCtrl.stop();
    setState(() => _tabDragTarget = null);
    _syncAtmosphereSurface();
  }

  bool _canReturn(PlaybackOrigin source) => mounted && source.valid && switch (source.type) {
    OriginType.search => true,
    OriginType.quickPicks => _musicScreen.currentState?.canReturnToPicks(source.id) ?? false,
    _ => false,
  };

  void _returnTo(PlaybackOrigin source) {
    if (!_canReturn(source)) return;
    _collapsePlayer();
    if (source.type == OriginType.search) {
      _openSearch();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _searchOpen) _searchScreen.currentState?.returnToResults(source);
      });
    } else {
      _homeNav.currentState?.popUntil((route) => route.isFirst);
      if (_currentIndex != 0 || _searchOpen) _selectTab(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _musicScreen.currentState?.returnToPicks(source.id);
      });
    }
  }

  void _openSearch({bool showKeyboard = false}) {
    _cancelTabPreview();
    if (showKeyboard) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _searchOpen) _searchScreen.currentState?.expandSearch();
      });
    }
    if (_searchOpen) return;
    AnalyticsRuntime.instance.feature(AnalyticsFeature.search, AnalyticsAction.open);
    setState(() {
      _searchMounted = true;
      _searchOpen = true;
    });
    final reduced =
        MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
    if (reduced) {
      _searchPortalCtrl.value = 1.0;
    } else {
      _searchPortalCtrl.forward(from: 0.0);
    }
    _syncAtmosphereSurface();
  }

  void _closeSearch() {
    if (!_searchOpen) return;
    _searchScreen.currentState?.dismissKeyboard();
    setState(() => _searchOpen = false);
    final reduced =
        MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
    if (reduced) {
      _searchPortalCtrl.value = 0.0;
    } else {
      _searchPortalCtrl.reverse();
    }
    _syncAtmosphereSurface();
  }

  @override
  void initState() {
    super.initState();
    if (!kDebugMode) {
      SchedulerBinding.instance.addTimingsCallback(_sampleScrollFrames);
    }
    PlayerSheetController.instance.attach(
      canReturn: _canReturn,
      onReturn: _returnTo,
      onExpand: _expandPlayer,
      onCollapse: _collapsePlayer,
    );
    _playerManager.addListener(_onPlayerUpdate);
    _rootPageDepth.addListener(_syncAtmosphereSurface);
    _sharedTrackChannel.setMethodCallHandler((call) async {
      if (call.method == 'sharedTrackPending') {
        unawaited(_openPendingSharedTrack());
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncAtmosphereSurface();
      unawaited(resumeSpotifyBrowserSignIn(context));
      unawaited(_openPendingSharedTrack());
    });
    _updateLifecycle = AppLifecycleListener(onStateChange: (state) {
      if (state == AppLifecycleState.resumed) {
        _updateScheduler.resume();
        _checkPendingUpdate();
      } else {
        _updateScheduler.pause();
      }
    });
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _updateScheduler.resume();
    }
  }

  void _onPlayerUpdate() {
    final ytSong = _playerManager.requestedYouTubeSong;
    if (ytSong != null && mounted && !_searchOpen) {
      _openSearch();
    }
  }

  @override
  void dispose() {
    _sharedTrackChannel.setMethodCallHandler(null);
    if (!kDebugMode) {
      SchedulerBinding.instance.removeTimingsCallback(_sampleScrollFrames);
    }
    _updateScheduler.dispose();
    _updateLifecycle.dispose();
    PlayerSheetController.instance.detach(
      onExpand: _expandPlayer,
      onCollapse: _collapsePlayer,
    );
    _tabPortalCtrl.dispose();
    _searchPortalCtrl.dispose();
    _playerExpandCtrl.dispose();
    _rootPageDepth.removeListener(_syncAtmosphereSurface);
    _playerManager.removeListener(_onPlayerUpdate);
    _searchFocus.dispose();
    _dockPosition.dispose();
    _soulActive.dispose();
    for (final c in _tabScrollControllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabChildren = [
      _tabNavigator(
        0,
        _homeNav,
        PrimaryScrollController(
          controller: _tabScrollControllers[0],
          child: IndiaMusicScreen(
            key: _musicScreen,
            onSearch: () => _openSearch(showKeyboard: true),
          ),
        ),
        observer: _homeNavObserver,
      ),
      _tabNavigator(
        1,
        _exploreNav,
        PrimaryScrollController(
          controller: _tabScrollControllers[1],
          child: const IndiaExploreScreen(),
        ),
      ),
      _tabNavigator(
        2,
        _autoNav,
        PrimaryScrollController(
          controller: _tabScrollControllers[2],
          child: SoulTabScreen(active: _soulActive),
        ),
      ),
      _tabNavigator(
        3,
        _libraryNav,
        PrimaryScrollController(
          controller: _tabScrollControllers[3],
          child: LibraryScreen(onOpenAccountTab: () => _selectTab(4)),
        ),
      ),
      PrimaryScrollController(
        controller: _tabScrollControllers[4],
        child: const SettingsScreen(),
      ),
    ];

    final accentColor = _playerManager.artworkColors.primary;

    return PopScope(
      canPop: !_searchOpen && !_playerExpanded,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_playerExpanded) {
          _collapsePlayer();
        } else if (_searchOpen) {
          if (_searchScreen.currentState?.dismissKeyboard() != true) _closeSearch();
        }
      },
      child: Scaffold(
        backgroundColor: SoulPalette.page(context),
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (SoulPalette.enabled(context))
              const DecoratedBox(decoration: BoxDecoration(gradient: SoulPalette.aura)),
            // Dimensional 3D Tab Deck + Lazy Search wrapped in Background depth scale during Player morph
            AnimatedBuilder(
              animation: _playerExpandCtrl,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _swipeBetweenTabs(_DimensionalTabDeck(
                    currentIndex: _currentIndex,
                    previousIndex: _previousIndex,
                    swipeTarget: _tabDragTarget,
                    animation: _tabPortalCtrl,
                    accentColor: accentColor,
                    paused: _playerExpanded || _searchOpen,
                    children: [
                      for (var index = 0; index < tabChildren.length; index++)
                        _visitedTabs.contains(index)
                            ? NotificationListener<ScrollUpdateNotification>(
                                onNotification: _recordVerticalScroll,
                                child: tabChildren[index],
                              )
                            : const SizedBox.shrink(),
                    ],
                  )),
                  if (_searchMounted)
                    AnimatedBuilder(
                      animation: _searchPortalCtrl,
                      child: RepaintBoundary(
                        child: YouTubeScreen(
                          key: _searchScreen,
                          searchFocus: _searchFocus,
                          onBack: _closeSearch,
                        ),
                      ),
                      builder: (context, searchChild) {
                        final v = _searchPortalCtrl.value;
                        final visible = v > 0.001;
                        final curved = Curves.easeOutQuart.transform(v);
                        final scale = lerpDouble(0.88, 1.0, curved)!;
                        return Offstage(
                          offstage: !visible,
                          child: TickerMode(
                            enabled: visible,
                            child: IgnorePointer(
                              ignoring: !_searchOpen,
                              child: Opacity(
                                opacity: curved,
                                child: Transform(
                                  alignment: Alignment.center,
                                  transform: Matrix4.identity()
                                    ..setEntry(3, 2, 0.0014)
                                    ..multiply(Matrix4.diagonal3Values(
                                        scale, scale, 1.0)),
                                  child: searchChild,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
              builder: (context, deckChild) {
                final t = _playerExpandCtrl.value;
                final morphing = t > 0.001;
                final bgScale = morphing ? lerpDouble(1.0, 0.91, t)! : 1.0;
                final bgRadius = morphing ? lerpDouble(0.0, 26.0, t)! : 0.0;
                final bgDim = morphing ? (t * 0.88).clamp(0.0, 0.88) : 0.0;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Transform.scale(
                      scale: bgScale,
                      child: ClipRRect(
                        clipBehavior:
                            morphing ? Clip.antiAlias : Clip.none,
                        borderRadius: BorderRadius.circular(bgRadius),
                        child: deckChild,
                      ),
                    ),
                    if (bgDim > 0.005)
                      IgnorePointer(
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: bgDim),
                        ),
                      ),
                  ],
                );
              },
            ),

            // Bottom Floating Glass Nav Dock (slides/fades out symmetrically as player expands or search opens)
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.paddingOf(context).bottom + 10,
              child: AnimatedBuilder(
                animation: Listenable.merge(
                  [_playerExpandCtrl, _searchPortalCtrl],
                ),
                child: RepaintBoundary(
                  child: WeatherSurfaceFrost(
                    borderRadius: 999,
                    strength: 0.75,
                    child: _scrubbableDock(),
                  ),
                ),
                builder: (context, dockChild) {
                  final t = math.max(
                    _playerExpandCtrl.value,
                    _searchPortalCtrl.value,
                  );
                  final dockOpacity = (1.0 - t * 2.6).clamp(0.0, 1.0);
                  final dockShift = t * 92.0;
                  final dockScale =
                      lerpDouble(1.0, 0.92, (t * 1.8).clamp(0.0, 1.0))!;
                  return Offstage(
                    offstage: dockOpacity <= 0.005,
                    child: IgnorePointer(
                      ignoring: t > 0.12 || _searchOpen,
                      child: Opacity(
                        opacity: dockOpacity,
                        child: Transform.translate(
                          offset: Offset(0, dockShift),
                          child: Transform.scale(
                            scale: dockScale,
                            child: dockChild,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // Synchronized Morphing Mini <-> Full-Screen Music Player
            AnimatedBuilder(
              animation: _searchPortalCtrl,
              builder: (context, _) {
                final searchT =
                    Curves.easeOutQuart.transform(_searchPortalCtrl.value);
                return ExpandableMusicPlayer(
                  playerManager: _playerManager,
                  controller: _playerExpandCtrl,
                  onExpand: _expandPlayer,
                  onCollapse: _collapsePlayer,
                  bottomOffset: lerpDouble(80.0, 12.0, searchT)!,
                  lightFrostedHome: _currentIndex == 0 && !_searchOpen &&
                      _tabDragTarget == null && _homePageDepth <= 1 &&
                      _rootPageDepth.value <= 1,
                  hidden:
                      _searchOpen && MediaQuery.viewInsetsOf(context).bottom > 0,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabNavigator(int index, GlobalKey<NavigatorState> key, Widget root,
      {NavigatorObserver? observer}) {
    return NavigatorPopHandler<Object?>(
      enabled: _currentIndex == index && !_searchOpen && !_playerExpanded,
      onPopWithResult: (result) => key.currentState?.maybePop(result),
      child: Navigator(
        key: key,
        observers: observer != null ? [observer] : const [],
        onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => root),
      ),
    );
  }
}

/// Renders tabs with a 3D multi-plane dimensional portal transition using an
/// invariant wrapper tree so tab navigators, scroll positions, and routes
/// NEVER reparent or reset while offscreen tabs pause via [TickerMode] & [Offstage].
class _DimensionalTabDeck extends StatelessWidget {
  const _DimensionalTabDeck({
    required this.currentIndex,
    required this.previousIndex,
    required this.swipeTarget,
    required this.animation,
    required this.accentColor,
    required this.paused,
    required this.children,
  });

  final int currentIndex;
  final int? previousIndex;
  final int? swipeTarget;
  final Animation<double> animation;
  final Color accentColor;
  final bool paused;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final sliding = swipeTarget != null;
        final transitioning = !sliding && previousIndex != null &&
            previousIndex != currentIndex &&
            animation.isAnimating;
        final rawT = transitioning ? animation.value : 1.0;
        final ease = Curves.easeOutQuart.transform(rawT);
        final dist = transitioning
            ? (currentIndex - previousIndex!).abs().clamp(1, 4)
            : 1;
        final dir = transitioning
            ? (currentIndex - previousIndex!).sign.toDouble()
            : 1.0;
        final veilAlpha =
            transitioning ? math.sin(rawT * math.pi) * 0.24 : 0.0;

        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < children.length; i++)
              _buildLayer(
                index: i,
                transitioning: transitioning,
                slideProgress: sliding ? animation.value : null,
                ease: ease,
                dir: dir,
                dist: dist,
                screenW: screenW,
              ),
            if (veilAlpha > 0.005)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(dir * (1.0 - ease * 2.0), -0.1),
                      radius: 1.3,
                      colors: [
                        Color.lerp(accentColor, const Color(0xFF7B8BFF), 0.5)!
                            .withValues(alpha: veilAlpha),
                        const Color(0xFF4CC9F0)
                            .withValues(alpha: veilAlpha * 0.45),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.42, 1.0],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildLayer({
    required int index,
    required bool transitioning,
    required double? slideProgress,
    required double ease,
    required double dir,
    required int dist,
    required double screenW,
  }) {
    final isIncoming = index == (swipeTarget ?? currentIndex);
    final isOutgoing = slideProgress == null
        ? transitioning && index == previousIndex
        : index == currentIndex;
    final visible = isIncoming || isOutgoing;
    final interactive = isIncoming && !paused && swipeTarget == null;

    Matrix4 matrix = Matrix4.identity();
    double opacity = visible ? 1.0 : 0.0;

    if (slideProgress != null && visible) {
      final direction = (swipeTarget! - currentIndex).sign;
      final x = isIncoming ? 1 - slideProgress : -slideProgress;
      matrix = Matrix4.translationValues(direction * screenW * x, 0, 0);
    } else if (transitioning) {
      final rotAmp = 0.28 + dist * 0.045;
      if (isOutgoing) {
        final scale = lerpDouble(1.0, 0.76, ease)!;
        final tx = -dir * screenW * 0.28 * ease;
        final rotY = -dir * rotAmp * ease;
        final rotX = 0.045 * ease;
        opacity = (1.0 - ease * 1.3).clamp(0.0, 1.0);
        matrix = Matrix4.identity()
          ..setEntry(3, 2, 0.0018)
          ..multiply(Matrix4.translationValues(tx, 0.0, 0.0))
          ..rotateY(rotY)
          ..rotateX(rotX)
          ..multiply(Matrix4.diagonal3Values(scale, scale, 1.0));
      } else if (isIncoming) {
        final scale = lerpDouble(0.82, 1.0, ease)!;
        final tx = dir * screenW * 0.32 * (1.0 - ease);
        final rotY = dir * (rotAmp + 0.04) * (1.0 - ease);
        final rotX = -0.03 * (1.0 - ease);
        opacity = (ease * 1.45).clamp(0.0, 1.0);
        matrix = Matrix4.identity()
          ..setEntry(3, 2, 0.0018)
          ..multiply(Matrix4.translationValues(tx, 0.0, 0.0))
          ..rotateY(rotY)
          ..rotateX(rotX)
          ..multiply(Matrix4.diagonal3Values(scale, scale, 1.0));
      }
    }

    return Offstage(
      key: ValueKey('tab_layer_$index'),
      offstage: !visible,
      child: IgnorePointer(
        ignoring: !interactive,
        child: Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: Opacity(
            opacity: opacity,
            child: RepaintBoundary(
              child: TickerMode(
                enabled: visible && !paused,
                child: children[index],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassNavDock extends StatelessWidget {
  const _GlassNavDock({
    required this.selectedIndex,
    this.previewIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final double? previewIndex;
  final ValueChanged<int> onSelected;
  static const double horizontalPadding = 8;

  static const _tabs = [
    (
      label: 'Home',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
    ),
    (
      label: 'Explore',
      icon: Icons.grid_view_outlined,
      activeIcon: Icons.grid_view_rounded,
    ),
    (
      label: 'Soul',
      icon: Icons.auto_awesome_outlined,
      activeIcon: Icons.auto_awesome_rounded,
    ),
    (
      label: 'Library',
      icon: Icons.library_music_outlined,
      activeIcon: Icons.library_music_rounded,
    ),
    (
      label: 'Account',
      icon: Icons.account_circle_outlined,
      activeIcon: Icons.account_circle_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppPreferences.instance,
        builder: (context, _) => _buildDock(context),
      );

  Widget _buildDock(BuildContext context) {
    final glass = LiquidGlassTreatment.of(context);
    final prefs = AppPreferences.instance;
    final shownIndex = previewIndex ?? selectedIndex;
    final pillAlignX = -1.0 + (2.0 * shownIndex / (_tabs.length - 1));
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: LiquidGlassBackdrop(
          treatment: glass,
          performance: prefs.effectiveGlassPerformance,
          progressive: prefs.glassProgressiveBlur,
          sigma: 6,
          originalSigma: 10,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Container(
                height: 60,
                padding: const EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 6),
                decoration: BoxDecoration(
                  color: switch (glass) {
                    LiquidGlassTreatment.glass => null,
                    LiquidGlassTreatment.opaque => SoulPalette.tone(context, const Color(0xFF181820), SoulPalette.elevated),
                    LiquidGlassTreatment.original => SoulPalette.tone(context, const Color(0xC2141418), const Color(0xF01D243A)),
                  },
                  gradient: glass == LiquidGlassTreatment.glass
                      ? LiquidGlassTreatment.dockSurface(
                          performance: prefs.effectiveGlassPerformance,
                        )
                      : null,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white.withValues(
                    alpha: switch (glass) {
                      LiquidGlassTreatment.original => 0.14,
                      LiquidGlassTreatment.opaque => 0.26,
                      LiquidGlassTreatment.glass => 0.08,
                    },
                  )),
                ),
                child: Stack(
                  children: [
                    AnimatedAlign(
                      alignment: AlignmentDirectional(pillAlignX, 0),
                      duration: previewIndex == null ? AppHaptics().uiDuration : Duration.zero,
                      curve: Curves.easeOutExpo,
                      child: FractionallySizedBox(
                        widthFactor: 1 / _tabs.length,
                        heightFactor: 1,
                        child: Container(
                          decoration: BoxDecoration(
                            color: SoulPalette.tone(context, Colors.white.withValues(alpha: 0.16), const Color(0xFF383E61)),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var index = 0; index < _tabs.length; index++)
                          Expanded(
                            child: Semantics(
                              label: _tabs[index].label,
                              selected: selectedIndex == index,
                              button: true,
                              child: Tooltip(
                                message: _tabs[index].label,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () {
                                    AppHaptics().tabTap();
                                    onSelected(index);
                                  },
                                  child: Center(
                                    child: AnimatedScale(
                                      scale: selectedIndex == index ? 1.08 : 0.96,
                                      duration: AppHaptics().uiDuration,
                                      curve: Curves.easeOutExpo,
                                      child: index == 2
                                          ? RelaxSoulIcon(
                                              active: selectedIndex == index,
                                              size: 25,
                                            )
                                          : Icon(
                                              selectedIndex == index
                                                  ? _tabs[index].activeIcon
                                                  : _tabs[index].icon,
                                              color: selectedIndex == index
                                                  ? Colors.white
                                                  : Colors.white54,
                                              size: 25,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (glass == LiquidGlassTreatment.glass)
                const Positioned.fill(child: LiquidGlassRim(radius: 999)),
            ],
          ),
        ),
      ),
    );
  }
}
