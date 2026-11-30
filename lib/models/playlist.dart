import 'song.dart';

/// User-created playlist persisted locally in SharedPreferences.
class UserPlaylist {
  final String id;
  final String name;
  final List<Song> songs;
  final DateTime createdAt;

  const UserPlaylist({
    required this.id,
    required this.name,
    this.songs = const [],
    required this.createdAt,
  });

  UserPlaylist copyWith({
    String? name,
    List<Song>? songs,
  }) {
    return UserPlaylist(
      id: id,
      name: name ?? this.name,
      songs: songs ?? this.songs,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'songs': songs.map((s) => s.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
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
    );
  }
}
