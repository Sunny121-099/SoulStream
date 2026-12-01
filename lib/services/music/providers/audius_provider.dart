import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../models/song.dart';
import '../music_provider.dart';

/// Free, key-less full-length music provider powered by Audius.
class AudiusProvider extends MusicProvider {
  static const Map<String, String> _headers = {'User-Agent': 'SoulStream/1.0'};

  @override
  String get id => 'audius';

  @override
  String get displayName => 'Audius';

  @override
  Future<List<Song>> search(String query) async {
    try {
      final uri = Uri.https('api.audius.co', '/v1/tracks/search', {
        'query': query,
        'limit': '25',
        'app_name': 'SoulStream',
      });
      final resp = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return const [];
      final data = jsonDecode(resp.body);
      return parseTracks(data['data']);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<Song>> getTrending() async {
    try {
      final uri = Uri.https('api.audius.co', '/v1/tracks/trending', {
        'limit': '25',
        'app_name': 'SoulStream',
      });
      final resp = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return const [];
      final data = jsonDecode(resp.body);
      return parseTracks(data['data']);
    } catch (_) {
      return const [];
    }
  }

  static List<Song> parseTracks(dynamic results) {
    if (results is! List) return const [];
    final List<Song> songs = [];

    for (final item in results) {
      if (item is! Map) continue;
      if (item['is_streamable'] != true) continue;

      final String trackId = (item['id'] ?? '').toString();
      if (trackId.isEmpty) continue;

      final String title =
          decodeHtmlEntities((item['title'] ?? 'Unknown Title').toString());
      final String artist = decodeHtmlEntities(
        (item['user']?['name'] ?? 'Unknown Artist').toString(),
      );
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
          'https://api.audius.co/v1/tracks/$trackId/stream?app_name=SoulStream';

      songs.add(Song(
        id: 'audius_$trackId',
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
}
