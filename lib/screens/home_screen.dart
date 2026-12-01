import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';
import '../models/weather_mood.dart';
import '../services/download_service.dart';
import '../services/music_service.dart';
import '../services/player_manager.dart';
import '../services/usage_tracker.dart';
import '../services/weather_service.dart';
import '../widgets/song_tile.dart';
import '../widgets/soulstream_logo.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final WeatherService _weatherService = WeatherService();
  final MusicService _musicService = MusicService();
  final TextEditingController _searchController = TextEditingController();
  final UsageTracker _usageTracker = UsageTracker();

  WeatherData? _weatherData;
  static const _locationPreference = 'weather_location_enabled';
  bool _locationEnabled = false;
  bool _locationReady = false;
  bool _isLoadingWeather = false;
  int _weatherRequest = 0;
  int _musicRequest = 0;
  bool _isLoadingMusic = false;
  bool _isOfflineFallback = false;
  List<Song> _songs = [];
  String _activeMood = 'Trending';

  static const List<Map<String, String>> _moodFilters = [
    {'label': 'Weather Pick', 'query': ''},
    {'label': 'Trending', 'query': '__trending__'},
    {'label': 'Offline Pack', 'query': '__offline__'},
    {'label': 'Sunny & Upbeat', 'query': 'upbeat feel good hits'},
    {'label': 'Rainy Day Acoustic', 'query': 'rainy day romantic acoustic'},
    {'label': 'Chill Vibes', 'query': 'indie chill acoustic'},
    {'label': 'Ambient & Lo-Fi', 'query': 'lofi chill beats'},
    {'label': 'Electric Energy', 'query': 'synthwave electronic'},
    {'label': 'Cozy Warmth', 'query': 'cozy winter piano'},
  ];

  @override
  void initState() {
    super.initState();
    _restoreLocationPreference();
    _fetchSongs('__trending__');
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _restoreLocationPreference() async {
    var enabled = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled = prefs.getBool(_locationPreference) ?? false;
    } catch (_) {
      // Keep weather picks off when preferences are unavailable.
    }
    if (!mounted) return;
    setState(() {
      _locationEnabled = enabled;
      _locationReady = true;
    });
    if (_locationEnabled) await _loadWeather();
  }

  Future<void> _setLocationEnabled(bool enabled) async {
    setState(() {
      _locationReady = false;
      _locationEnabled = enabled;
      if (!enabled) {
        _weatherRequest++;
        _weatherData = null;
        _isLoadingWeather = false;
      }
    });
    if (!enabled && _activeMood == 'Weather Pick') {
      _onMoodSelected('Trending', '__trending__');
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool(_locationPreference, enabled)) {
        throw StateError('Location preference could not be saved');
      }
      if (mounted && enabled) await _loadWeather(requestPermission: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _locationEnabled = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the location setting.')),
      );
    } finally {
      if (mounted) setState(() => _locationReady = true);
    }
  }

  Future<void> _loadWeather({bool requestPermission = false}) async {
    if (!_locationEnabled) return;
    final request = ++_weatherRequest;
    bool isCurrent() => mounted && _locationEnabled && request == _weatherRequest;
    setState(() => _isLoadingWeather = true);
    final weather = await _weatherService.getCurrentWeather(
      requestPermission: requestPermission,
      isEnabled: isCurrent,
    );
    if (!isCurrent()) return;
    setState(() {
      _weatherData = weather;
      _isLoadingWeather = false;
    });
    if (_activeMood == 'Weather Pick') {
      if (weather != null) {
        await _fetchSongs(weather.searchQuery);
      } else {
        _onMoodSelected('Trending', '__trending__');
      }
    }
  }

  Future<void> _refresh() async {
    final moodBeforeRefresh = _activeMood;
    await _loadWeather();
    if (!mounted ||
        moodBeforeRefresh != _activeMood ||
        _activeMood == 'Weather Pick') {
      return;
    }
    if (_activeMood == 'Search') {
      await _fetchSongs(_searchController.text.trim());
      return;
    }
    final mood = _moodFilters.firstWhere((m) => m['label'] == _activeMood);
    await _fetchSongs(mood['query']!);
  }

  void _loadOfflinePack([String query = '']) {
    _musicRequest++;
    setState(() {
      _songs = _musicService.getOfflineSongs(query);
      _isOfflineFallback = true;
      _isLoadingMusic = false;
    });
  }

  Future<void> _fetchSongs(String query) async {
    if (query == '__offline__') {
      _loadOfflinePack(_weatherData?.recommendedMood ?? '');
      return;
    }

    final request = ++_musicRequest;
    setState(() {
      _isLoadingMusic = true;
    });

    late final MusicSearchResult result;
    if (query == '__trending__') {
      result = await _musicService.getTrendingSongs(
        queryFallback: _weatherData?.recommendedMood ?? '',
      );
    } else {
      result = await _musicService.searchWithFallback(query);
    }

    if (!mounted || request != _musicRequest) return;

    setState(() {
      _songs = result.songs;
      _isOfflineFallback = result.isOfflineFallback;
      _isLoadingMusic = false;
    });
  }

  void _onMoodSelected(String label, String query) {
    setState(() {
      _activeMood = label;
    });

    if (label == 'Weather Pick') {
      if (_weatherData != null) {
        _fetchSongs(_weatherData!.searchQuery);
      }
    } else if (label == 'Offline Pack') {
      _loadOfflinePack(_weatherData?.recommendedMood ?? '');
    } else {
      _fetchSongs(query);
    }
  }

  void _onSearchSubmitted(String query) {
    if (query.trim().isNotEmpty) {
      setState(() {
        _activeMood = 'Search';
      });
      _fetchSongs(query.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibleMoods = _moodFilters
        .where((mood) => mood['label'] != 'Weather Pick' || _weatherData != null)
        .toList();
    return Scaffold(
      backgroundColor: const Color(0xFF10101B),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: Column(
            children: [
              // Header + App Usage Timer
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'About SoulStream',
                          icon: const SoulStreamLogo(size: 30),
                          onPressed: () => showAboutDialog(
                            context: context,
                            applicationName: 'SoulStream',
                            applicationIcon: const SoulStreamLogo(size: 40),
                            children: const [Text('Created by Sunny Das')],
                          ),
                        ),
                        const Text(
                          'SoulStream',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    ListenableBuilder(
                      listenable: _usageTracker,
                      builder: (context, _) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.grey[900],
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.deepPurpleAccent.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.timer_outlined,
                                size: 14,
                                color: Colors.deepPurpleAccent,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Today ${_usageTracker.formattedListeningTime}',
                                style: TextStyle(
                                  color: Colors.grey[300],
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),

              // Search Bar
              Padding(
                padding: const EdgeInsets.all(12.0),
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _searchController,
                  builder: (context, value, _) {
                    return TextField(
                      controller: _searchController,
                      style: const TextStyle(color: Colors.white),
                      textInputAction: TextInputAction.search,
                      onSubmitted: _onSearchSubmitted,
                      decoration: InputDecoration(
                        hintText: 'Search songs or artists...',
                        hintStyle: TextStyle(color: Colors.grey[500]),
                        prefixIcon: const Icon(Icons.search, color: Colors.grey),
                        suffixIcon: value.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, color: Colors.grey),
                                onPressed: () {
                                  _searchController.clear();
                                  _onMoodSelected('Trending', '__trending__');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: Colors.grey[900],
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    );
                  },
                ),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF303059), Color(0xFF183943)],
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.cloud_outlined),
                        title: const Text('Weather picks'),
                        subtitle: Text(
                          _isLoadingWeather
                              ? 'Finding your local weather…'
                              : _weatherData == null
                                  ? _locationEnabled
                                      ? 'Location or weather unavailable'
                                      : 'Use your location to match music to the weather'
                                  : '${_weatherData!.conditionName} · '
                                      '${_weatherData!.temperature.toStringAsFixed(0)}°C',
                        ),
                        value: _locationEnabled,
                        onChanged: _locationReady ? _setLocationEnabled : null,
                      ),
                      if (_locationEnabled &&
                          !_isLoadingWeather &&
                          _weatherData == null)
                        TextButton(
                          onPressed: _locationReady
                              ? () => _loadWeather(requestPermission: true)
                              : null,
                          child: const Text('Retry location'),
                        ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 8),

              // Horizontal Mood Filter Chips
              SizedBox(
                height: 40,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: visibleMoods.length,
                  itemBuilder: (context, index) {
                    final mood = visibleMoods[index];
                    final isSelected = _activeMood == mood['label'];

                    return Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: ChoiceChip(
                        label: Text(mood['label']!),
                        selected: isSelected,
                        onSelected: (_) =>
                            _onMoodSelected(mood['label']!, mood['query']!),
                        selectedColor: Colors.deepPurpleAccent,
                        backgroundColor: Colors.grey[900],
                        labelStyle: TextStyle(
                          color: isSelected ? Colors.white : Colors.grey[400],
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        ),
                        side: BorderSide.none,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                    );
                  },
                ),
              ),

              if (_isOfflineFallback)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(
                    children: [
                      Icon(Icons.offline_bolt, size: 14, color: Colors.amber[300]),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Playing bundled Offline Vibe Pack (no external API needed)',
                          style: TextStyle(color: Colors.amber[200], fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 8),

              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _activeMood == 'Search' ? 'Search results' : _activeMood,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
              Expanded(
                child: _isLoadingMusic
                    ? const Center(
                        child: CircularProgressIndicator(color: Colors.deepPurpleAccent),
                      )
                    : _songs.isEmpty
                        ? const Center(
                            child: Text(
                              'No songs found. Try another search!',
                              style: TextStyle(color: Colors.grey),
                            ),
                          )
                        : ListenableBuilder(
                            listenable: Listenable.merge([PlayerManager(), DownloadService()]),
                            builder: (context, _) {
                              final playerManager = PlayerManager();

                              return ListView.builder(
                                physics: const AlwaysScrollableScrollPhysics(),
                                itemCount: _songs.length,
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 165),
                                itemBuilder: (context, index) {
                                  return SongTile(
                                    song: _songs[index],
                                    queue: _songs,
                                    playerManager: playerManager,
                                  );
                                },
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
