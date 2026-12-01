import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../../models/song.dart';
import '../music_provider.dart';

/// Official Jamendo v3.0 Creative Commons streaming provider (requires free client_id).
class JamendoProvider extends MusicProvider {
  static const String _clientIdPref = 'jamendo_client_id';
  static const Map<String, String> _headers = {'User-Agent': 'SoulStream/1.0'};

  @override
  String get id => 'jamendo';

  @override
  String get displayName => 'Jamendo';

  @override
  bool get requiresConfiguration => true;

  Future<String> loadClientId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getString(_clientIdPref) ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> saveClientId(String clientId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_clientIdPref, clientId.trim());
    } catch (_) {}
  }

  Future<void> clearClientId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_clientIdPref);
    } catch (_) {}
  }

  @override
  Future<bool> isConfigured() async => (await loadClientId()).isNotEmpty;

  @override
  Future<List<Song>> search(String query) async {
    final clientId = await loadClientId();
    if (clientId.isEmpty) return const [];

    try {
      final uri = Uri.https('api.jamendo.com', '/v3.0/tracks/', {
        'client_id': clientId,
        'format': 'json',
        'limit': '25',
        'search': query.trim(),
        'audioformat': 'mp32',
        'imagesize': '500',
      });
      final resp = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return const [];
      final data = jsonDecode(resp.body);
      if (data is! Map<String, dynamic>) return const [];
      return parseTracksResponse(data);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<Song>> getTrending() async {
    final clientId = await loadClientId();
    if (clientId.isEmpty) return const [];

    try {
      final uri = Uri.https('api.jamendo.com', '/v3.0/tracks/', {
        'client_id': clientId,
        'format': 'json',
        'limit': '25',
        'order': 'popularity_total',
        'audioformat': 'mp32',
        'imagesize': '500',
      });
      final resp = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return const [];
      final data = jsonDecode(resp.body);
      if (data is! Map<String, dynamic>) return const [];
      return parseTracksResponse(data);
    } catch (_) {
      return const [];
    }
  }

  static List<Song> parseTracksResponse(Map<String, dynamic> data) {
    final results = data['results'];
    if (results is! List) return const [];

    final List<Song> songs = [];
    for (final item in results) {
      if (item is! Map) continue;
      final String trackId = (item['id'] ?? '').toString();
      final String audioUrl = (item['audio'] ?? '').toString();
      if (trackId.isEmpty || audioUrl.isEmpty) continue;

      final String title =
          decodeHtmlEntities((item['name'] ?? 'Unknown Title').toString());
      final String artist =
          decodeHtmlEntities((item['artist_name'] ?? 'Unknown Artist').toString());
      final String album =
          decodeHtmlEntities((item['album_name'] ?? 'Jamendo').toString());
      final String imageUrl =
          (item['album_image'] ?? item['image'] ?? '').toString();
      final int durationSec = (item['duration'] as num?)?.toInt() ?? 0;

      songs.add(Song(
        id: 'jamendo_$trackId',
        title: title,
        artist: artist,
        album: album,
        imageUrl: imageUrl,
        audioUrl: audioUrl,
        duration: Duration(seconds: durationSec),
        sourceName: 'Jamendo CC Stream',
      ));
    }
    return songs;
  }
}
