import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'screens/india_music_screen.dart';
import 'screens/library_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/youtube_screen.dart';
import 'services/app_haptics.dart';
import 'services/player_manager.dart';
import 'widgets/mini_player.dart';

class SoulStreamApp extends StatelessWidget {
  const SoulStreamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SoulStream',
      debugShowCheckedModeBanner: false,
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
        dividerColor: Colors.white12,
      ),
      home: const MainNavigationScreen(),
    );
  }
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;
  final PlayerManager _playerManager = PlayerManager();

  static const _searchIndex = 4;
  int _lastTab = 0;
  final _searchRequest = ValueNotifier<String?>(null);

  void _browse([String? query]) {
    _searchRequest.value = null;
    _searchRequest.value = query;
    if (_currentIndex == _searchIndex) return;
    setState(() {
      _lastTab = _currentIndex;
      _currentIndex = _searchIndex;
    });
  }

  @override
  void initState() {
    super.initState();
    _playerManager.addListener(_onPlayerUpdate);
  }

  void _onPlayerUpdate() {
    final ytSong = _playerManager.requestedYouTubeSong;
    if (ytSong != null && mounted && _currentIndex != _searchIndex) {
      _browse();
    }

    final error = _playerManager.playbackError;
    if (error != null && mounted) {
      final song = _playerManager.currentSong;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(error),
          action: song?.isYouTubeMusic == true
              ? SnackBarAction(
                  label: 'YouTube Music',
                  onPressed: () => launchUrl(
                    Uri.parse(song!.audioUrl),
                    mode: LaunchMode.externalApplication,
                  ),
                )
              : null,
        ));
      _playerManager.clearError();
    }
  }

  @override
  void dispose() {
    _playerManager.removeListener(_onPlayerUpdate);
    _searchRequest.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _currentIndex != _searchIndex,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentIndex == _searchIndex) {
          setState(() => _currentIndex = _lastTab);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        extendBody: true,
        body: IndexedStack(
          index: _currentIndex,
          children: [
            IndiaMusicScreen(onSearch: _browse),
            const IndiaExploreScreen(),
            const LibraryScreen(),
            const SettingsScreen(),
            YouTubeScreen(
              searchRequest: _searchRequest,
              onBack: () => setState(() => _currentIndex = _lastTab),
            ),
          ],
        ),
        bottomNavigationBar: _currentIndex == _searchIndex
            ? null
            : SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const MiniPlayer(),
                    _GlassNavDock(
                      selectedIndex: _currentIndex == _searchIndex
                          ? _lastTab
                          : _currentIndex,
                      onSelected: (index) {
                        setState(() {
                          _currentIndex = index;
                        });
                      },
                    ),
                  ],
                ),
              ),
      ),
    );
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
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xC2141418),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: Row(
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
                          child: AnimatedContainer(
                            duration: AppHaptics().uiDuration,
                            curve: Curves.easeOutExpo,
                            height: double.infinity,
                            decoration: BoxDecoration(
                              color: selectedIndex == index
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: AnimatedScale(
                              scale: selectedIndex == index ? 1.06 : 0.96,
                              duration: AppHaptics().uiDuration,
                              curve: Curves.easeOutExpo,
                              child: Icon(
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
          ),
        ),
      ),
    );
  }
}
