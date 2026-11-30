import 'package:flutter/material.dart';
import '../models/song.dart';
import '../models/weather_mood.dart';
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
  bool _isLoadingWeather = true;
  bool _isLoadingMusic = false;
  bool _isOfflineFallback = false;
  List<Song> _songs = [];
  String _activeMood = 'Weather Pick';

  static const List<Map<String, String>> _moodFilters = [
    {'label': 'Weather Pick', 'query': ''},
    {'label': 'Trending', 'query': '__trending__'},
    {'label': 'Free Archive', 'query': '__archive__'},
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
    _loadWeatherAndMusic();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadWeatherAndMusic() async {
    setState(() {
      _isLoadingWeather = true;
    });

    final weather = await _weatherService.getCurrentWeather();
    if (!mounted) return;

    setState(() {
      _weatherData = weather;
      _isLoadingWeather = false;
    });

    if (_activeMood == 'Weather Pick') {
      await _fetchSongs(weather.searchQuery);
    } else if (_activeMood == 'Offline Pack') {
      _loadOfflinePack(weather.searchQuery);
    } else if (_activeMood == 'Search' && _searchController.text.trim().isNotEmpty) {
      await _fetchSongs(_searchController.text.trim());
    } else {
      final selected = _moodFilters.firstWhere(
        (m) => m['label'] == _activeMood,
        orElse: () => _moodFilters.first,
      );
      await _fetchSongs(selected['query']!);
    }
  }

  void _loadOfflinePack([String query = '']) {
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

    setState(() {
      _isLoadingMusic = true;
    });

    late final MusicSearchResult result;
    if (query == '__trending__') {
      result = await _musicService.getTrendingSongs(
        queryFallback: _weatherData?.recommendedMood ?? '',
      );
    } else if (query == '__archive__') {
      final archive = await _musicService.searchArchiveAudio(
        _weatherData?.searchQuery ?? 'lofi',
      );
      result = archive.isNotEmpty
          ? MusicSearchResult(songs: archive, isOfflineFallback: false)
          : MusicSearchResult(
              songs: _musicService.getOfflineSongs(_weatherData?.recommendedMood ?? ''),
              isOfflineFallback: true,
            );
    } else {
      result = await _musicService.searchWithFallback(query);
    }

    if (!mounted) return;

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
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadWeatherAndMusic,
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
                        const SoulStreamLogo(size: 32),
                        const SizedBox(width: 10),
                        Text(
                          _weatherData?.timeGreeting ?? 'SoulStream',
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
                                  _onMoodSelected('Weather Pick', '');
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

              // Weather Banner
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0),
                child: _isLoadingWeather
                    ? Container(
                        height: 100,
                        decoration: BoxDecoration(
                          color: Colors.grey[900],
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Center(
                          child: CircularProgressIndicator(color: Colors.deepPurpleAccent),
                        ),
                      )
                    : Container(
                        padding: const EdgeInsets.all(16.0),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              (_weatherData?.accentColor ?? Colors.deepPurple)
                                  .withValues(alpha: 0.3),
                              Colors.grey[900]!,
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: (_weatherData?.accentColor ?? Colors.deepPurple)
                                .withValues(alpha: 0.5),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.location_on,
                                        color: Colors.white70,
                                        size: 16,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          _weatherData?.cityName ?? 'Unknown Location',
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${_weatherData?.temperature.toStringAsFixed(1)}°C • ${_weatherData?.conditionName}',
                                    style: TextStyle(
                                      color: Colors.grey[300],
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _weatherData?.accentColor ?? Colors.deepPurple,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      'Mood: ${_weatherData?.recommendedMood}',
                                      style: const TextStyle(
                                        color: Colors.black,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.refresh, color: Colors.white70),
                              onPressed: _loadWeatherAndMusic,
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
                  itemCount: _moodFilters.length,
                  itemBuilder: (context, index) {
                    final mood = _moodFilters[index];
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

              // Song List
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
                            listenable: PlayerManager(),
                            builder: (context, _) {
                              final playerManager = PlayerManager();

                              return ListView.builder(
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
