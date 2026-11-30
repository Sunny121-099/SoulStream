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
  static const Map<String, String> _headers = {'User-Agent': 'SoulStream/1.0'};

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

  /// Searches Audius full-length streams, then Internet Archive, iTunes, and Offline Pack.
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
    final audiusSongs = await _searchAudius(query);
    if (audiusSongs.isNotEmpty) {
      return audiusSongs;
    }

    final archiveSongs = await searchArchiveAudio(query);
    if (archiveSongs.isNotEmpty) {
      return archiveSongs;
    }

    return _searchItunes(Uri.encodeComponent(query));
  }

  /// Fetches live trending full-length tracks from Audius (free, no API key).
  Future<MusicSearchResult> getTrendingSongs({String queryFallback = ''}) async {
    try {
      final uri = Uri.https('api.audius.co', '/v1/tracks/trending', {
        'limit': '25',
        'app_name': 'SoulStream',
      });
      final resp = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 7));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final tracks = _parseAudiusList(data['data']);
        if (tracks.isNotEmpty) {
          return MusicSearchResult(songs: tracks, isOfflineFallback: false);
        }
      }
    } catch (_) {}

    return MusicSearchResult(
      songs: getOfflineSongs(queryFallback),
      isOfflineFallback: true,
    );
  }

  /// Searches free Creative Commons / public domain MP3 tracks from Internet Archive.
  Future<List<Song>> searchArchiveAudio(String query) async {
    try {
      final clean = query.trim().replaceAll(RegExp(r'[^\w\s]'), ' ').trim();
      final searchTerm = clean.isEmpty ? 'lofi' : clean.split(RegExp(r'\s+')).take(3).join(' ');
      final searchUri = Uri.https('archive.org', '/advancedsearch.php', {
        'q': 'mediatype:audio AND format:MP3 AND ($searchTerm)',
        'fl[]': ['identifier', 'title', 'creator'],
        'rows': '8',
        'output': 'json',
      });
      final resp = await http
          .get(searchUri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return [];

      final data = jsonDecode(resp.body);
      final docs = data['response']?['docs'];
      if (docs is! List || docs.isEmpty) return [];

      final futures = docs.take(6).map((doc) => _resolveArchiveItem(doc));
      final resolved = await Future.wait(futures);
      return resolved.whereType<Song>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<Song?> _resolveArchiveItem(dynamic doc) async {
    if (doc is! Map) return null;
    final ident = (doc['identifier'] ?? '').toString();
    if (ident.isEmpty) return null;

    try {
      final metaUri = Uri.https('archive.org', '/metadata/$ident');
      final metaResp = await http
          .get(metaUri, headers: _headers)
          .timeout(const Duration(seconds: 5));
      if (metaResp.statusCode != 200) return null;

      final meta = jsonDecode(metaResp.body);
      final files = meta['files'];
      if (files is! List) return null;

      Map? mp3File;
      for (final f in files) {
        if (f is Map &&
            (f['name'] ?? '').toString().toLowerCase().endsWith('.mp3')) {
          mp3File = f;
          break;
        }
      }
      if (mp3File == null) return null;

      final fileName = mp3File['name'].toString();
      final lengthSec =
          double.tryParse((mp3File['length'] ?? '0').toString())?.round() ?? 0;

      final rawCreator = doc['creator'];
      final artist = rawCreator is List
          ? rawCreator.join(', ')
          : (rawCreator ?? 'Internet Archive').toString();

      return Song(
        id: 'ia_$ident',
        title: _decodeHtmlEntities((doc['title'] ?? ident).toString()),
        artist: _decodeHtmlEntities(artist),
        album: 'Internet Archive',
        imageUrl: 'https://archive.org/services/img/$ident',
        audioUrl: 'https://archive.org/download/$ident/${Uri.encodeComponent(fileName)}',
        duration: Duration(seconds: lengthSec),
        sourceName: 'Internet Archive',
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches live radio stations matching [tag] from Radio Browser (free, no API key).
  Future<List<Song>> getRadioStations({String tag = 'lofi'}) async {
    try {
      final safeTag = Uri.encodeComponent(tag.trim().toLowerCase());
      final uri = Uri.parse(
        'https://de1.api.radio-browser.info/json/stations/bytag/$safeTag?limit=25&hidebroken=true&order=clickcount&reverse=true',
      );
      final resp = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return [];

      final list = jsonDecode(resp.body);
      if (list is! List) return [];

      final List<Song> stations = [];
      for (final item in list) {
        if (item is! Map) continue;
        final streamUrl = (item['url_resolved'] ?? item['url'] ?? '').toString();
        if (streamUrl.isEmpty) continue;

        final uuid = (item['stationuuid'] ?? streamUrl).toString();
        final name = _decodeHtmlEntities((item['name'] ?? 'Live Station').toString().trim());
        final country = (item['country'] ?? 'Global').toString();
        final bitrate = (item['bitrate'] as num?)?.toInt() ?? 0;
        final favicon = (item['favicon'] ?? '').toString();
        final subtitle = bitrate > 0 ? '$country • ${bitrate}kbps' : country;

        stations.add(Song(
          id: 'radio_$uuid',
          title: name,
          artist: subtitle,
          album: 'Live Radio • ${tag.toUpperCase()}',
          imageUrl: favicon,
          audioUrl: streamUrl,
          duration: Duration.zero,
          moodTag: tag,
          sourceName: 'Live Radio',
          isLiveRadio: true,
        ));
      }
      return stations;
    } catch (_) {
      return [];
    }
  }

  Future<List<Song>> _searchAudius(String query) async {
    try {
      final uri = Uri.https('api.audius.co', '/v1/tracks/search', {
        'query': query,
        'limit': '25',
        'app_name': 'SoulStream',
      });
      final resp = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));

      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body);
      return _parseAudiusList(data['data']);
    } catch (_) {
      return [];
    }
  }

  List<Song> _parseAudiusList(dynamic results) {
    if (results is! List) return [];

    final List<Song> songs = [];
    for (final item in results) {
      if (item is! Map) continue;
      if (item['is_streamable'] != true) continue;

      final String id = (item['id'] ?? '').toString();
      if (id.isEmpty) continue;

      final String title = _decodeHtmlEntities((item['title'] ?? 'Unknown Title').toString());
      final String artist =
          _decodeHtmlEntities((item['user']?['name'] ?? 'Unknown Artist').toString());
      final String mood = (item['mood'] ?? '').toString();
      final String genre = (item['genre'] ?? '').toString();
      final String album = mood.isNotEmpty ? mood : genre;

      final artwork = item['artwork'];
      String imageUrl = '';
      if (artwork is Map) {
        imageUrl = (artwork['480x480'] ??
                artwork['1000x1000'] ??
                artwork['150x150'] ??
                '')
            .toString();
      }

      final int durationSec = (item['duration'] as num?)?.toInt() ?? 0;
      final String streamUrl =
          'https://api.audius.co/v1/tracks/$id/stream?app_name=SoulStream';

      songs.add(Song(
        id: 'audius_$id',
        title: title,
        artist: artist,
        album: album,
        imageUrl: imageUrl,
        audioUrl: streamUrl,
        duration: Duration(seconds: durationSec),
        moodTag: mood,
        sourceName: 'Audius Full Stream',
      ));
    }
    return songs;
  }

  Future<List<Song>> _searchItunes(String encodedQuery) async {
    try {
      final itunesUri = Uri.parse(
        'https://itunes.apple.com/search?term=$encodedQuery&media=music&entity=song&limit=25',
      );
      final resp = await http.get(itunesUri).timeout(const Duration(seconds: 7));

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
            sourceName: 'iTunes 30s Preview',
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
