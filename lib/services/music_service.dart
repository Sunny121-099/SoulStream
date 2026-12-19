import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/song.dart';
import 'ai_catalog_policy.dart';

import 'music/music_provider.dart';
import 'music/providers/audius_provider.dart';
import 'music/providers/radio_browser_provider.dart';

export 'music/music_provider.dart' show MusicSearchResult;

class MusicService {
  final _audius = AudiusProvider();
  final _radio = RadioBrowserProvider();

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
      sourceName: 'Offline Vibe Pack',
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
      sourceName: 'Offline Vibe Pack',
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
      sourceName: 'Offline Vibe Pack',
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
      sourceName: 'Offline Vibe Pack',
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
      sourceName: 'Offline Vibe Pack',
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
      sourceName: 'Offline Vibe Pack',
    ),
  ];

  /// Returns the bundled offline ambient tracks, prioritizing tracks matching [query].
  List<Song> getOfflineSongs([String query = '']) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) {
      return List<Song>.from(_bundledOfflineSongs);
    }

    final terms =
        normalized.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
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
        '${song.title} ${song.artist} ${song.moodTag} ${song.album}'
            .toLowerCase();
    var score = 0;
    for (final term in terms) {
      if (haystack.contains(term)) {
        score++;
      }
    }
    return score;
  }

  /// Searches Audius full-length streams, then iTunes, and Offline Pack.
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
    final audiusSongs = (await _audius.search(query))
        .where(AiCatalogPolicy.allowsSong).toList(growable: false);
    if (audiusSongs.isNotEmpty) {
      return audiusSongs;
    }

    final previews = await _searchItunes(Uri.encodeComponent(query));
    return previews.where(AiCatalogPolicy.allowsSong).toList(growable: false);
  }

  /// Fetches live trending full-length tracks from Audius (free, no API key).
  Future<MusicSearchResult> getTrendingSongs(
      {String queryFallback = ''}) async {
    final tracks = (await _audius.getTrending())
        .where(AiCatalogPolicy.allowsSong).toList(growable: false);
    if (tracks.isNotEmpty) {
      return MusicSearchResult(songs: tracks);
    }

    return MusicSearchResult(
      songs: getOfflineSongs(queryFallback),
      isOfflineFallback: true,
    );
  }

  /// Fetches live radio stations matching [tag] from Radio Browser (free, no API key).
  Future<List<Song>> getRadioStations({String tag = 'lofi'}) =>
      _radio.getStationsByTag(tag);

  Future<List<Song>> _searchItunes(String encodedQuery) async {
    try {
      final itunesUri = Uri.parse(
        'https://itunes.apple.com/search?term=$encodedQuery&media=music&entity=song&limit=25',
      );
      final resp =
          await http.get(itunesUri).timeout(const Duration(seconds: 7));

      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body);
      final results = data['results'];
      if (results is! List) return [];

      final List<Song> songs = [];
      for (final item in results) {
        final String id = (item['trackId'] ?? '').toString();
        final String title = (item['trackName'] ?? 'Unknown Title').toString();
        final String artist =
            (item['artistName'] ?? 'Unknown Artist').toString();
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
            sourceName: 'iTunes 30s Preview',
          ));
        }
      }
      return songs;
    } catch (_) {
      return [];
    }
  }
}
