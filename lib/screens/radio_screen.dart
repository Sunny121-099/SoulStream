import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/music_service.dart';
import '../services/player_manager.dart';
import '../widgets/song_tile.dart';

class RadioScreen extends StatefulWidget {
  const RadioScreen({super.key});

  @override
  State<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends State<RadioScreen> {
  final MusicService _musicService = MusicService();
  String _selectedTag = 'lofi';
  bool _isLoading = true;
  List<Song> _stations = [];

  static const List<Map<String, String>> _tags = [
    {'label': 'Lo-Fi', 'tag': 'lofi'},
    {'label': 'Chillout', 'tag': 'chillout'},
    {'label': 'Ambient', 'tag': 'ambient'},
    {'label': 'Jazz', 'tag': 'jazz'},
    {'label': 'Synthwave', 'tag': 'synthwave'},
    {'label': 'Acoustic', 'tag': 'acoustic'},
    {'label': 'Classical', 'tag': 'classical'},
    {'label': 'Pop', 'tag': 'pop'},
  ];

  @override
  void initState() {
    super.initState();
    _loadStations();
  }

  Future<void> _loadStations() async {
    setState(() => _isLoading = true);
    final results = await _musicService.getRadioStations(tag: _selectedTag);
    if (!mounted) return;
    setState(() {
      _stations = results;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final playerManager = PlayerManager();

    return Scaffold(
      backgroundColor: const Color(0xFF06060A),
      appBar: AppBar(
        title: const Text(
          'Live Mood Radio',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white70),
            onPressed: _loadStations,
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 42,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: _tags.length,
              itemBuilder: (context, index) {
                final item = _tags[index];
                final isSelected = _selectedTag == item['tag'];
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(item['label']!),
                    selected: isSelected,
                    selectedColor: Colors.deepPurpleAccent,
                    backgroundColor: Colors.grey[900],
                    side: BorderSide.none,
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : Colors.grey[400],
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    onSelected: (_) {
                      setState(() => _selectedTag = item['tag']!);
                      _loadStations();
                    },
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: Colors.deepPurpleAccent),
                  )
                : _stations.isEmpty
                    ? Center(
                        child: Text(
                          'No live stations reached right now. Tap refresh!',
                          style: TextStyle(color: Colors.grey[400]),
                        ),
                      )
                    : ListenableBuilder(
                        listenable: playerManager,
                        builder: (context, _) {
                          return ListView.builder(
                            itemCount: _stations.length,
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 165),
                            itemBuilder: (context, index) {
                              return SongTile(
                                song: _stations[index],
                                queue: _stations,
                                playerManager: playerManager,
                              );
                            },
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
