import '../models/song.dart';

/// Match exact recording/provider identity without conflating same-title songs.
String? likedSongIdentity(Song song) {
  final video = song.youtubeVideoId.isNotEmpty
      ? song.youtubeVideoId
      : song.downloadVideoId;
  if (video.isNotEmpty) return 'yt:$video';
  if (song.id.isNotEmpty) {
    if (song.id.startsWith('yt_') && song.id.length == 14) {
      return 'yt:${song.id.substring(3)}';
    }
    return 'id:${song.id}';
  }
  return null;
}

/// Local tracks keep precedence; account tracks are only a separate view.
List<Song> mergeLikedSongs(Iterable<Song> local, Iterable<Song> remote) {
  final seen = <String>{};
  return [
    for (final song in [...local, ...remote])
      if (likedSongIdentity(song) == null || seen.add(likedSongIdentity(song)!))
        song,
  ];
}

bool matchesLikedSong(Song a, Song b) {
  final identity = likedSongIdentity(a);
  return identity != null && identity == likedSongIdentity(b);
}
