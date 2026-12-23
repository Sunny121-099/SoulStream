import 'dart:convert';

import 'package:http/http.dart' as http;

/// Official iTunes Search & Lookup API client (no HTML scraping).
class AppleMusicService {
  static Future<List<Map<String, dynamic>>> search(
    String query,
    String entity,
    String country,
  ) async {
    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': query,
      'entity': entity,
      'limit': '25',
      'country': country,
    });
    final res = await http.get(uri);
    if (res.statusCode != 200) throw Exception('API error ${res.statusCode}');
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return (data['results'] as List).cast<Map<String, dynamic>>();
  }

  static Future<List<Map<String, dynamic>>> lookup(
    int id,
    String entity,
    String country,
  ) async {
    final uri = Uri.https('itunes.apple.com', '/lookup', {
      'id': '$id',
      'entity': entity,
      'limit': '50',
      'country': country,
    });
    final res = await http.get(uri);
    if (res.statusCode != 200) throw Exception('API error ${res.statusCode}');
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return (data['results'] as List).cast<Map<String, dynamic>>();
  }
}

String appleMusicBigArt(String? url) =>
    (url ?? '').replaceAll('100x100bb', '1000x1000bb');

String appleMusicDurationText(dynamic ms) {
  if (ms is! int) return '';
  final d = Duration(milliseconds: ms);
  return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}
