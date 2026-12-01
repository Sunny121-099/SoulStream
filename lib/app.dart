import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'screens/india_music_screen.dart';
import 'screens/library_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/youtube_screen.dart';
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
        scaffoldBackgroundColor: const Color(0xFF06060A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF7C4DFF),
          secondary: Color(0xFF4ECDC4),
          surface: Color(0xFF0E0E14),
        ),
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
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(12, 0, 12, 9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MiniPlayer(),
              Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0xFF171622),
                  borderRadius: BorderRadius.circular(27),
                  border: Border.all(color: Colors.white10),
                ),
                child: NavigationBar(
                  selectedIndex:
                      _currentIndex == _searchIndex ? _lastTab : _currentIndex,
                  onDestinationSelected: (index) {
                    setState(() {
                      _currentIndex = index;
                    });
                  },
                  backgroundColor: Colors.transparent,
                  height: 62,
                  elevation: 0,
                  indicatorColor: const Color(0xFF3D2B66),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home_rounded),
                      label: 'Home',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.explore_outlined),
                      selectedIcon: Icon(Icons.explore),
                      label: 'Explore',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.library_music_outlined),
                      selectedIcon: Icon(Icons.library_music),
                      label: 'Library',
                    ),
                    NavigationDestination(
                        icon: Icon(Icons.settings_outlined), label: 'Settings'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
