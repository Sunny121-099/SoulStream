import 'package:flutter/material.dart';
import '../services/player_manager.dart';
import '../widgets/song_tile.dart';

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final playerManager = PlayerManager();

    return Scaffold(
      backgroundColor: const Color(0xFF06060A),
      appBar: AppBar(
        title: const Text(
          'Favorite Songs',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListenableBuilder(
        listenable: playerManager,
        builder: (context, _) {
          final favorites = playerManager.favorites;

          if (favorites.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.favorite_border, size: 64, color: Colors.grey[700]),
                  const SizedBox(height: 16),
                  const Text(
                    'No favorite songs yet',
                    style: TextStyle(color: Colors.grey, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Heart tracks you love to save them here!',
                    style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            itemCount: favorites.length,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 165),
            itemBuilder: (context, index) {
              return SongTile(
                song: favorites[index],
                queue: favorites,
                playerManager: playerManager,
                showPlayingIndicator: false,
              );
            },
          );
        },
      ),
    );
  }
}
