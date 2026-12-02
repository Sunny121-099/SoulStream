import 'song.dart';

/// User-created playlist persisted locally in SharedPreferences.
class UserPlaylist {
  final String id;
  final String name;
  final List<Song> songs;
  final DateTime createdAt;
  final String youtubePlaylistId;

  const UserPlaylist({
    required this.id,
    required this.name,
    this.songs = const [],
    required this.createdAt,
    this.youtubePlaylistId = '',
  });

  UserPlaylist copyWith({
    String? name,
    List<Song>? songs,
    String? youtubePlaylistId,
  }) {
    return UserPlaylist(
      id: id,
      name: name ?? this.name,
      songs: songs ?? this.songs,
      createdAt: createdAt,
      youtubePlaylistId: youtubePlaylistId ?? this.youtubePlaylistId,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'songs': songs.map((s) => s.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        if (youtubePlaylistId.isNotEmpty) 'youtubePlaylistId': youtubePlaylistId,
      };

  factory UserPlaylist.fromJson(Map<String, dynamic> json) {
    final rawSongs = json['songs'];
    final List<Song> parsedSongs = rawSongs is List
        ? rawSongs
            .map((e) => Song.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList()
        : const [];
    return UserPlaylist(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Untitled Playlist').toString(),
      songs: parsedSongs,
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.now(),
      youtubePlaylistId: (json['youtubePlaylistId'] ?? '').toString(),
    );
  }
}
