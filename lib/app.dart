import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'screens/auto_tab_screen.dart';
import 'screens/downloads_screen.dart';
import 'screens/india_music_screen.dart';
import 'screens/library_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/youtube_screen.dart';
import 'services/app_haptics.dart';
import 'services/download_service.dart';
import 'services/local_audio_service.dart';
import 'services/player_manager.dart';
import 'services/player_sheet_controller.dart';
import 'services/weather_atmosphere.dart';
import 'widgets/design_effects.dart';
import 'widgets/expandable_player.dart';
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

final ValueNotifier<int> _rootPageDepth = ValueNotifier<int>(1);
final NavigatorObserver _rootNavObserver =
    _DepthObserver((depth) => _rootPageDepth.value = depth);

class SoulStreamApp extends StatelessWidget {
  const SoulStreamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SoulStream',
      debugShowCheckedModeBanner: false,
      navigatorObservers: [_rootNavObserver],
      builder: (_, child) => _PlaybackErrorOverlay(
        child: WeatherAtmosphereOverlay(
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      theme: ThemeData.dark(useMaterial3: true).copyWith(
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
      ),
      home: const MainNavigationScreen(),
    );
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
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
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
      setState(() => _visibleError = error);
      _dismissTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _visibleError = null);
      });
      _playerManager.clearError();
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
    final failed = _playerManager.lastFailedSong ?? _playerManager.currentSong;
    _dismiss();
    if (failed != null) {
      unawaited(_playerManager.playSong(failed, queue: _playerManager.queue));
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
                    key: ValueKey(_visibleError),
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
  final PlayerManager _playerManager = PlayerManager();

  bool _searchOpen = false;
  bool _searchMounted = false;
  int _homePageDepth = 1;
  final _searchRequest = ValueNotifier<String?>(null);
  final _soulActivation = ValueNotifier<int>(0);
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
    duration: const Duration(milliseconds: 460),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _previousIndex = null);
      }
    });

  late final AnimationController _searchPortalCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );

  late final AnimationController _playerExpandCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  )..addListener(_onPlayerExpandTick);

  bool _checkedOfflineLaunch = false;
  bool _playerExpanded = false;

  void _onPlayerExpandTick() {
    final sheet = PlayerSheetController.instance;
    sheet.updateProgress(_playerExpandCtrl.value);
    final expanded = _playerExpandCtrl.value >= 0.5;
    if (expanded != _playerExpanded) {
      _playerExpanded = expanded;
      _syncAtmosphereSurface();
      if (mounted) setState(() {});
    }
  }

  void _expandPlayer() {
    if (!mounted || _playerManager.currentSong == null) return;
    final reduced =
        MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
    _playerExpandCtrl.animateTo(
      1.0,
      duration: Duration(milliseconds: reduced ? 140 : 420),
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
        !_searchOpen &&
        !_playerExpanded &&
        _homePageDepth <= 1 &&
        _rootPageDepth.value <= 1;
    WeatherAtmosphere.instance.setOnHomeTab(full);
    PlayerSheetController.instance.canExpandInPlace = _rootPageDepth.value <= 1;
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

    if (index == 2) {
      _soulActivation.value++;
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
      if (_searchOpen) {
        _searchOpen = false;
        _searchPortalCtrl.reverse();
      }
    });

    if (reduced) {
      _tabPortalCtrl.value = 1.0;
      setState(() => _previousIndex = null);
    } else {
      _tabPortalCtrl.forward(from: 0.0);
    }

    _syncAtmosphereSurface();
  }

  void _openSearch([String? query]) {
    _searchRequest.value = null;
    _searchRequest.value = query;
    if (_searchOpen) return;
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

  Future<void> _checkOfflineLaunch() async {
    if (_checkedOfflineLaunch || kIsWeb) return;
    _checkedOfflineLaunch = true;
    var offline = false;
    try {
      final result = await InternetAddress.lookup('music.youtube.com')
          .timeout(const Duration(seconds: 2));
      offline = result.isEmpty;
    } catch (_) {
      offline = true;
    }
    if (!offline || !mounted) return;
    final downloads = DownloadService();
    await downloads.ready;
    if (!mounted) return;
    setState(() {
      _currentIndex = 3; // Library tab housing Downloads & Local Music
    });
    _syncAtmosphereSurface();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (downloads.downloads.isNotEmpty) {
        _libraryNav.currentState?.push(
          MaterialPageRoute<void>(builder: (_) => const DownloadsScreen()),
        );
        return;
      }
      final local = await LocalAudioService().scanDeviceMusic();
      if (local.songs.isNotEmpty && mounted) {
        _libraryNav.currentState?.push(
          MaterialPageRoute<void>(builder: (_) => const LocalMusicScreen()),
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    PlayerSheetController.instance.attach(
      onExpand: _expandPlayer,
      onCollapse: _collapsePlayer,
    );
    _playerManager.addListener(_onPlayerUpdate);
    _rootPageDepth.addListener(_syncAtmosphereSurface);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _syncAtmosphereSurface());
    unawaited(_checkOfflineLaunch());
  }

  void _onPlayerUpdate() {
    final ytSong = _playerManager.requestedYouTubeSong;
    if (ytSong != null && mounted && !_searchOpen) {
      _openSearch();
    }
  }

  @override
  void dispose() {
    PlayerSheetController.instance.detach(
      onExpand: _expandPlayer,
      onCollapse: _collapsePlayer,
    );
    _tabPortalCtrl.dispose();
    _searchPortalCtrl.dispose();
    _playerExpandCtrl.dispose();
    _rootPageDepth.removeListener(_syncAtmosphereSurface);
    _playerManager.removeListener(_onPlayerUpdate);
    _searchRequest.dispose();
    _soulActivation.dispose();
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
          child: IndiaMusicScreen(onSearch: () => _openSearch()),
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
          child: SoulTabScreen(activationTrigger: _soulActivation),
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
          _closeSearch();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Dimensional 3D Tab Deck + Background depth scale during Player morph
            AnimatedBuilder(
              animation: _playerExpandCtrl,
              child: _DimensionalTabDeck(
                currentIndex: _currentIndex,
                previousIndex: _previousIndex,
                animation: _tabPortalCtrl,
                accentColor: accentColor,
                paused: _playerExpanded || _searchOpen,
                children: tabChildren,
              ),
              builder: (context, deckChild) {
                final t = _playerExpandCtrl.value;
                if (t <= 0.001) return deckChild!;
                final bgScale = lerpDouble(1.0, 0.92, t)!;
                final bgRadius = lerpDouble(0.0, 26.0, t)!;
                final bgDim = (t * 0.78).clamp(0.0, 0.78);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Transform.scale(
                      scale: bgScale,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(bgRadius),
                        child: deckChild,
                      ),
                    ),
                    IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: bgDim),
                      ),
                    ),
                  ],
                );
              },
            ),

            // Lazy Dimensional Search Overlay
            if (_searchMounted)
              AnimatedBuilder(
                animation: _searchPortalCtrl,
                child: YouTubeScreen(
                  searchRequest: _searchRequest,
                  onBack: _closeSearch,
                ),
                builder: (context, searchChild) {
                  final v = _searchPortalCtrl.value;
                  if (v <= 0.001) return const SizedBox.shrink();
                  final curved = Curves.easeOutQuart.transform(v);
                  final scale = lerpDouble(0.92, 1.0, curved)!;
                  return IgnorePointer(
                    ignoring: !_searchOpen,
                    child: Opacity(
                      opacity: curved,
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0012)
                          ..multiply(Matrix4.diagonal3Values(scale, scale, 1.0)),
                        child: searchChild,
                      ),
                    ),
                  );
                },
              ),

            // Bottom Floating Glass Nav Dock (slides/fades out symmetrically as player expands)
            if (!_searchOpen)
              Positioned(
                left: 16,
                right: 16,
                bottom: MediaQuery.paddingOf(context).bottom + 10,
                child: AnimatedBuilder(
                  animation: _playerExpandCtrl,
                  child: WeatherSurfaceFrost(
                    borderRadius: 999,
                    strength: 0.75,
                    child: _GlassNavDock(
                      selectedIndex: _currentIndex,
                      onSelected: _selectTab,
                    ),
                  ),
                  builder: (context, dockChild) {
                    final t = _playerExpandCtrl.value;
                    final dockOpacity = (1.0 - t * 2.4).clamp(0.0, 1.0);
                    if (dockOpacity <= 0.005) return const SizedBox.shrink();
                    final dockShift = t * 92.0;
                    final dockScale =
                        lerpDouble(1.0, 0.92, (t * 1.8).clamp(0.0, 1.0))!;
                    return IgnorePointer(
                      ignoring: t > 0.12,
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
                    );
                  },
                ),
              ),

            // Synchronized Morphing Mini <-> Full-Screen Music Player
            if (!_searchOpen)
              ExpandableMusicPlayer(
                playerManager: _playerManager,
                controller: _playerExpandCtrl,
                onExpand: _expandPlayer,
                onCollapse: _collapsePlayer,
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

/// Renders tabs with a 3D multi-plane dimensional portal transition while
/// keeping offscreen tabs paused via [TickerMode] & [Offstage].
class _DimensionalTabDeck extends StatelessWidget {
  const _DimensionalTabDeck({
    required this.currentIndex,
    required this.previousIndex,
    required this.animation,
    required this.accentColor,
    required this.paused,
    required this.children,
  });

  final int currentIndex;
  final int? previousIndex;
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
        final transitioning =
            previousIndex != null && previousIndex != currentIndex && animation.isAnimating;
        final rawT = transitioning ? animation.value : 1.0;
        final t = Curves.easeOutQuart.transform(rawT);
        final dir = transitioning
            ? (currentIndex - previousIndex!).sign.toDouble()
            : 1.0;
        final veilAlpha =
            transitioning ? math.sin(rawT * math.pi) * 0.16 : 0.0;

        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < children.length; i++)
              _buildLayer(
                index: i,
                transitioning: transitioning,
                t: t,
                dir: dir,
                screenW: screenW,
              ),
            if (veilAlpha > 0.005)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(dir * (1.0 - t * 2.0), -0.15),
                      radius: 1.15,
                      colors: [
                        Color.lerp(accentColor, const Color(0xFF7B8BFF), 0.45)!
                            .withValues(alpha: veilAlpha),
                        Colors.transparent,
                      ],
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
    required double t,
    required double dir,
    required double screenW,
  }) {
    final isIncoming = index == currentIndex;
    final isOutgoing = transitioning && index == previousIndex;
    final visible = isIncoming || isOutgoing;

    Widget content = RepaintBoundary(
      child: TickerMode(
        enabled: visible && !paused,
        child: children[index],
      ),
    );

    if (!visible) {
      return Offstage(offstage: true, child: content);
    }

    if (transitioning) {
      if (isOutgoing) {
        final scale = lerpDouble(1.0, 0.84, t)!;
        final tx = -dir * screenW * 0.22 * t;
        final rotY = -dir * 0.20 * t;
        final opacity = (1.0 - t * 1.15).clamp(0.0, 1.0);
        content = IgnorePointer(
          child: Opacity(
            opacity: opacity,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0014)
                ..multiply(Matrix4.translationValues(tx, 0.0, 0.0))
                ..rotateY(rotY)
                ..multiply(Matrix4.diagonal3Values(scale, scale, 1.0)),
              child: content,
            ),
          ),
        );
      } else if (isIncoming) {
        final scale = lerpDouble(1.12, 1.0, t)!;
        final tx = dir * screenW * 0.24 * (1.0 - t);
        final rotY = dir * 0.20 * (1.0 - t);
        final opacity = (t * 1.3).clamp(0.0, 1.0);
        content = Opacity(
          opacity: opacity,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0014)
              ..multiply(Matrix4.translationValues(tx, 0.0, 0.0))
              ..rotateY(rotY)
              ..multiply(Matrix4.diagonal3Values(scale, scale, 1.0)),
            child: content,
          ),
        );
      }
    }

    return content;
  }
}

class _GlassNavDock extends StatelessWidget {
  const _GlassNavDock({
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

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
  Widget build(BuildContext context) {
    final pillAlignX = -1.0 + (2.0 * selectedIndex / (_tabs.length - 1));
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xC2141418),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: Stack(
              children: [
                AnimatedAlign(
                  alignment: Alignment(pillAlignX, 0),
                  duration: AppHaptics().uiDuration,
                  curve: Curves.easeOutExpo,
                  child: FractionallySizedBox(
                    widthFactor: 1 / _tabs.length,
                    heightFactor: 1,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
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
        ),
      ),
    );
  }
}
