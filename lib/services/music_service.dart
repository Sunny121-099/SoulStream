import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/song.dart';

/// Result of a music search, including whether offline fallback tracks were used.
class MusicSearchResult {
  final List<Song> songs;
  final bool isOfflineFallback;

  const MusicSearchResult({
    required this.songs,
    this.isOfflineFallback = false,
  });
}

class MusicService {
  static const List<Song> _bundledOfflineSongs = [
    Song(
      id: 'offline_sunny_horizon',
      title: 'Sunny Horizon',
      artist: 'SoulStream Synth',
      album: 'Offline Vibe Pack',
      imageUrl: '',
      audioUrl: 'assets/audio/sunny_horizon.wav',
      duration: Duration(seconds: 12),
      moodTag: 'Sunny & Upbeat',
    ),
    Song(
      id: 'offline_rainy_window',
      title: 'Rainy Window',
      artist: 'SoulStream Acoustic',
      album: 'Offline Vibe Pack',
      imageUrl: '',
      audioUrl: 'assets/audio/rainy_window.wav',
      duration: Duration(seconds: 12),
      moodTag: 'Rainy Day Acoustic',
    ),
    Song(
      id: 'offline_cloud_drift',
      title: 'Cloud Drift',
      artist: 'SoulStream Chill',
      album: 'Offline Vibe Pack',
      imageUrl: '',
      audioUrl: 'assets/audio/cloud_drift.wav',
      duration: Duration(seconds: 12),
      moodTag: 'Chill Vibes',
    ),
    Song(
      id: 'offline_lofi_mist',
      title: 'Lo-Fi Mist',
      artist: 'SoulStream Lo-Fi',
      album: 'Offline Vibe Pack',
      imageUrl: '',
      audioUrl: 'assets/audio/lofi_mist.wav',
      duration: Duration(seconds: 12),
      moodTag: 'Ambient & Lo-Fi',
    ),
    Song(
      id: 'offline_electric_storm',
      title: 'Electric Storm',
      artist: 'SoulStream Wave',
      album: 'Offline Vibe Pack',
      imageUrl: '',
      audioUrl: 'assets/audio/electric_storm.wav',
      duration: Duration(seconds: 12),
      moodTag: 'Electric Energy',
    ),
    Song(
      id: 'offline_cozy_ember',
      title: 'Cozy Ember',
      artist: 'SoulStream Keys',
      album: 'Offline Vibe Pack',
      imageUrl: '',
      audioUrl: 'assets/audio/cozy_ember.wav',
      duration: Duration(seconds: 12),
      moodTag: 'Cozy Warmth',
    ),
  ];

  /// Returns the bundled offline ambient tracks, prioritizing tracks matching [query].
  List<Song> getOfflineSongs([String query = '']) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) {
      return List<Song>.from(_bundledOfflineSongs);
    }

    final terms = normalized.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final scored = List<Song>.from(_bundledOfflineSongs)
      ..sort((a, b) {
        final scoreA = _matchScore(a, terms);
        final scoreB = _matchScore(b, terms);
        return scoreB.compareTo(scoreA);
      });
    return scored;
  }

  int _matchScore(Song song, List<String> terms) {
    final haystack =
        '${song.title} ${song.artist} ${song.moodTag} ${song.album}'.toLowerCase();
    var score = 0;
    for (final term in terms) {
      if (haystack.contains(term)) {
        score++;
      }
    }
    return score;
  }

  /// Searches remote streaming sources and falls back to the bundled offline pack.
  Future<MusicSearchResult> searchWithFallback(String query) async {
    final remoteSongs = await searchSongs(query);
    if (remoteSongs.isNotEmpty) {
      return MusicSearchResult(songs: remoteSongs, isOfflineFallback: false);
    }
    return MusicSearchResult(
      songs: getOfflineSongs(query),
      isOfflineFallback: true,
    );
  }

  Future<List<Song>> searchSongs(String query) async {
    final encodedQuery = Uri.encodeComponent(query);

    final saavnSongs = await _searchSaavn(encodedQuery);
    if (saavnSongs.isNotEmpty) {
      return saavnSongs;
    }

    return _searchItunes(encodedQuery);
  }

  Future<List<Song>> _searchSaavn(String encodedQuery) async {
    try {
      final saavnUri = Uri.parse(
        'https://saavn.dev/api/search/songs?query=$encodedQuery&limit=20',
      );
      final resp = await http.get(saavnUri).timeout(const Duration(seconds: 8));

      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body);
      if (data['success'] != true || data['data']?['results'] == null) {
        return [];
      }

      final List results = data['data']['results'];
      final List<Song> songs = [];
      for (final item in results) {
        final String id = (item['id'] ?? '').toString();
        final String title = _decodeHtmlEntities((item['name'] ?? 'Unknown Title').toString());
        String artist = 'Unknown Artist';
        final primary = item['artists']?['primary'];
        if (primary is List && primary.isNotEmpty) {
          artist = primary
              .map((a) => _decodeHtmlEntities((a['name'] ?? '').toString()))
              .where((name) => name.isNotEmpty)
              .join(', ');
        }
        final String album = _decodeHtmlEntities((item['album']?['name'] ?? '').toString());

        String imageUrl = '';
        final images = item['image'];
        if (images is List && images.isNotEmpty) {
          imageUrl = (images.last['url'] ?? '').toString();
        }

        String audioUrl = '';
        final downloads = item['downloadUrl'];
        if (downloads is List && downloads.isNotEmpty) {
          audioUrl = (downloads.last['url'] ?? '').toString();
        }

        final int durationSec =
            item['duration'] != null ? int.tryParse(item['duration'].toString()) ?? 0 : 0;

        if (audioUrl.isNotEmpty) {
          songs.add(Song(
            id: id,
            title: title,
            artist: artist,
            album: album,
            imageUrl: imageUrl,
            audioUrl: audioUrl,
            duration: Duration(seconds: durationSec),
          ));
        }
      }
      return songs;
    } catch (_) {
      return [];
    }
  }

  Future<List<Song>> _searchItunes(String encodedQuery) async {
    try {
      final itunesUri = Uri.parse(
        'https://itunes.apple.com/search?term=$encodedQuery&media=music&entity=song&limit=25',
      );
      final resp = await http.get(itunesUri).timeout(const Duration(seconds: 8));

      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body);
      final results = data['results'];
      if (results is! List) return [];

      final List<Song> songs = [];
      for (final item in results) {
        final String id = (item['trackId'] ?? '').toString();
        final String title = (item['trackName'] ?? 'Unknown Title').toString();
        final String artist = (item['artistName'] ?? 'Unknown Artist').toString();
        final String album = (item['collectionName'] ?? '').toString();

        String imageUrl = (item['artworkUrl100'] ?? '').toString();
        if (imageUrl.isNotEmpty) {
          imageUrl = imageUrl.replaceAll('100x100bb', '600x600bb');
        }

        final String audioUrl = (item['previewUrl'] ?? '').toString();
        final int durationMs = (item['trackTimeMillis'] as num?)?.toInt() ?? 0;

        if (audioUrl.isNotEmpty) {
          songs.add(Song(
            id: id,
            title: title,
            artist: artist,
            album: album,
            imageUrl: imageUrl,
            audioUrl: audioUrl,
            duration: Duration(milliseconds: durationMs),
          ));
        }
      }
      return songs;
    } catch (_) {
      return [];
    }
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&#039;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}
