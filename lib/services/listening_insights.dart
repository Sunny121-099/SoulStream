import 'dart:convert';
import '../models/song.dart';

enum ListeningRange { today, week, month, allTime }
enum ListeningMetric { time, songs, artists, albums }

/// A local hour/recording bucket. Counts actual recorded play starts and
/// seconds while audio is ready + playing; never infer time from song length.
class ListeningEntry {
  const ListeningEntry({
    required this.hour, required this.trackId, required this.title,
    required this.artist, required this.album,
    this.artistId = '', this.albumId = '',
    this.plays = 0, this.seconds = 0,
  });
  final DateTime hour;
  final String trackId, title, artist, album, artistId, albumId;
  final int plays, seconds;

  ListeningEntry plus(int playCount, int listeningSeconds) => ListeningEntry(
    hour: hour, trackId: trackId, title: title, artist: artist, album: album,
    artistId: artistId, albumId: albumId,
    plays: plays + playCount, seconds: seconds + listeningSeconds,
  );
  String get key => '${hour.toIso8601String()}|$trackId';
  Map<String, Object> toJson() => {
    'hour': hour.toIso8601String(), 'id': trackId, 'title': title,
    'artist': artist, 'album': album, 'artistId': artistId, 'albumId': albumId,
    'plays': plays, 'seconds': seconds,
  };

  static ListeningEntry? fromJson(Object? data) {
    if (data is! Map) return null;
    final hour = DateTime.tryParse(data['hour']?.toString() ?? '');
    final id = data['id'];
    final plays = data['plays'];
    final seconds = data['seconds'];
    if (hour == null || id is! String || id.isEmpty ||
        plays is! int || seconds is! int || plays < 0 || seconds < 0 ||
        plays + seconds == 0) return null;
    String field(String key) => data[key] is String ? data[key] as String : '';
    return ListeningEntry(
      hour: hour, trackId: id, title: field('title'), artist: field('artist'),
      album: field('album'), artistId: field('artistId'), albumId: field('albumId'),
      plays: plays, seconds: seconds,
    );
  }
}

class ListeningLedger {
  ListeningLedger({this.maxEntries = 8000});
  final int maxEntries;
  final _entries = <String, ListeningEntry>{};
  List<ListeningEntry> get entries => List.unmodifiable(_entries.values);

  static String trackKey(Song song) => song.youtubeVideoId.isNotEmpty
      ? 'yt_${song.youtubeVideoId}' : song.downloadVideoId.isNotEmpty
      ? 'yt_${song.downloadVideoId}' : song.id;

  void add(Song song, DateTime now, {int plays = 0, int seconds = 0}) {
    final id = trackKey(song);
    if (id.isEmpty || plays < 0 || seconds < 0 || plays + seconds == 0) return;
    final hour = DateTime(now.year, now.month, now.day, now.hour);
    final entry = ListeningEntry(
      hour: hour, trackId: id, title: song.title, artist: song.artist,
      album: song.album, artistId: song.artistId, albumId: song.albumId,
    );
    _entries[entry.key] = (_entries[entry.key] ?? entry).plus(plays, seconds);
    _trim();
  }

  void _trim() {
    final excess = _entries.length - maxEntries;
    if (excess <= 0) return;
    final sorted = _entries.values.toList()
        ..sort((a, b) => a.hour.compareTo(b.hour));
    for (final entry in sorted.take(excess)) {
      _entries.remove(entry.key);
    }
  }

  String encode() => jsonEncode(_entries.values.map((entry) => entry.toJson()).toList());

  void load(String? raw) {
    if (raw == null) return;
    try {
      final data = jsonDecode(raw);
      if (data is! List) return;
      for (final item in data) {
        final entry = ListeningEntry.fromJson(item);
        if (entry == null) continue;
        final pending = _entries[entry.key];
        // A play may have started before preferences finished loading.
        _entries[entry.key] = pending == null ? entry :
            entry.plus(pending.plays, pending.seconds);
      }
      _trim();
    } catch (_) {
      // Corrupted details don't erase legacy counters or block playback.
    }
  }

  void clear() => _entries.clear();
}

class ListeningRank {
  const ListeningRank(this.name, this.subtitle, this.plays, this.seconds);
  final String name, subtitle;
  final int plays, seconds;
}

class ListeningSnapshot {
  const ListeningSnapshot({
    required this.plays, required this.seconds, required this.byHour,
    required this.byDay, required this.songs, required this.artists,
    required this.albums, required this.earliest,
  });
  final int plays, seconds;
  final List<int> byHour;
  final Map<DateTime, int> byDay;
  final List<ListeningRank> songs, artists, albums;
  final DateTime? earliest;

  factory ListeningSnapshot.build(
    Iterable<ListeningEntry> source, ListeningRange range, DateTime now, {
    Map<Song, int> knownAllTimePlayCounts = const {},
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final start = switch (range) {
      ListeningRange.today => today,
      ListeningRange.week => DateTime(today.year, today.month, today.day - 6),
      ListeningRange.month => DateTime(today.year, today.month, today.day - 29),
      ListeningRange.allTime => null,
    };
    final end = DateTime(today.year, today.month, today.day + 1);
    final entries = source.where((e) =>
      (start == null || !e.hour.isBefore(start)) && e.hour.isBefore(end)).toList();
    final hours = List<int>.filled(24, 0);
    final days = <DateTime, int>{};
    if (start != null) {
      var day = start;
      while (day.isBefore(end)) {
        days[day] = 0;
        day = DateTime(day.year, day.month, day.day + 1);
      }
    }
    final tracks = <String, ListeningEntry>{};
    DateTime? earliest;
    var totalPlays = 0, totalSeconds = 0;
    for (final entry in entries) {
      if (earliest == null || entry.hour.isBefore(earliest)) earliest = entry.hour;
      hours[entry.hour.hour] += entry.seconds;
      final day = DateTime(entry.hour.year, entry.hour.month, entry.hour.day);
      days.update(day, (value) => value + entry.seconds, ifAbsent: () => entry.seconds);
      totalPlays += entry.plays;
      totalSeconds += entry.seconds;
      final previous = tracks[entry.trackId];
      tracks[entry.trackId] = previous == null ? entry : previous.plus(entry.plays, entry.seconds);
    }
    // Old versions kept exact per-track play counts but not timestamps or
    // per-song seconds. Use only known metadata, and never add the new counts
    // twice, because the legacy play counter still includes new starts.
    if (range == ListeningRange.allTime) {
      for (final item in knownAllTimePlayCounts.entries) {
        final id = ListeningLedger.trackKey(item.key);
        if (id.isEmpty || item.value <= 0) continue;
        final current = tracks[id];
        if (current != null) {
          if (item.value > current.plays) {
            tracks[id] = current.plus(item.value - current.plays, 0);
          }
        } else {
          final song = item.key;
          tracks[id] = ListeningEntry(hour: today, trackId: id,
            title: song.title, artist: song.artist, album: song.album,
            artistId: song.artistId, albumId: song.albumId, plays: item.value);
        }
      }
    }

    List<ListeningRank> ranking(String Function(ListeningEntry) key,
        String Function(ListeningEntry) name, String Function(ListeningEntry) subtitle) {
      final map = <String, ListeningRank>{};
      for (final entry in tracks.values) {
        final identity = key(entry);
        final label = name(entry).trim();
        if (identity.isEmpty || label.isEmpty ||
            (entry.plays == 0 && entry.seconds == 0)) continue;
        final old = map[identity];
        map[identity] = ListeningRank(label, subtitle(entry),
            (old?.plays ?? 0) + entry.plays, (old?.seconds ?? 0) + entry.seconds);
      }
      return map.values.toList()..sort((a,b) {
        final count = b.plays.compareTo(a.plays);
        if (count != 0) return count;
        final time = b.seconds.compareTo(a.seconds);
        return time != 0 ? time : a.name.compareTo(b.name);
      });
    }
    String artistKey(ListeningEntry e) => e.artist.trim().isEmpty ? '' :
      e.artistId.isNotEmpty ? e.artistId : e.artist.trim().toLowerCase();
    String albumKey(ListeningEntry e) => e.album.trim().isEmpty ? '' :
      e.albumId.isNotEmpty ? e.albumId : '${artistKey(e)}|${e.album.trim().toLowerCase()}';
    return ListeningSnapshot(
      plays: totalPlays, seconds: totalSeconds,
      byHour: List.unmodifiable(hours), byDay: Map.unmodifiable(days),
      songs: ranking((e) => e.trackId, (e) => e.title, (e) => e.artist),
      artists: ranking(artistKey, (e) => e.artist, (_) => ''),
      albums: ranking(albumKey, (e) => e.album, (e) => e.artist),
      earliest: earliest,
    );
  }
}
