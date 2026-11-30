import 'dart:ui';
import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'screens/library_screen.dart';
import 'screens/radio_screen.dart';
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

  final List<Widget> _screens = const [
    HomeScreen(),
    RadioScreen(),
    YouTubeScreen(),
    LibraryScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _playerManager.addListener(_onPlayerUpdate);
  }

  void _onPlayerUpdate() {
    final ytSong = _playerManager.requestedYouTubeSong;
    if (ytSong != null && mounted && _currentIndex != 2) {
      setState(() {
        _currentIndex = 2;
      });
    }

    final error = _playerManager.playbackError;
    if (error != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
      _playerManager.clearError();
    }
  }

  @override
  void dispose() {
    _playerManager.removeListener(_onPlayerUpdate);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: _playerManager,
        builder: (context, _) {
          final accent = _playerManager.artworkColors.primary;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MiniPlayer(),
              ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B0B11).withValues(alpha: 0.72),
                      border: Border(
                        top: BorderSide(
                          color: Colors.white.withValues(alpha: 0.08),
                        ),
                      ),
                    ),
                    child: NavigationBar(
                      selectedIndex: _currentIndex,
                      onDestinationSelected: (index) {
                        setState(() {
                          _currentIndex = index;
                        });
                      },
                      backgroundColor: Colors.transparent,
                      elevation: 0,
                      indicatorColor: accent.withValues(alpha: 0.25),
                      destinations: [
                        NavigationDestination(
                          icon: const Icon(Icons.cloud_queue),
                          selectedIcon: Icon(Icons.cloud, color: accent),
                          label: 'Discover',
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.radio_outlined),
                          selectedIcon: Icon(Icons.radio, color: accent),
                          label: 'Radio',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.smart_display_outlined),
                          selectedIcon: Icon(Icons.smart_display, color: Colors.redAccent),
                          label: 'YouTube',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.library_music_outlined),
                          selectedIcon: Icon(Icons.library_music, color: Colors.redAccent),
                          label: 'Library',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
