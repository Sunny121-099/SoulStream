import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';

/// Optional official ListenBrainz API scrobbler using user's own token.
class ScrobbleService {
  static const String _tokenPref = 'listenbrainz_user_token';

  Future<String> loadToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getString(_tokenPref) ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> saveToken(String token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenPref, token.trim());
    } catch (_) {}
  }

  Future<void> clearToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_tokenPref);
    } catch (_) {}
  }

  /// Submits a `playing_now` / `single` listen to ListenBrainz if configured.
  Future<void> submitListen(Song song) async {
    if (song.isAsset || song.isLiveRadio) return;
    final token = await loadToken();
    if (token.isEmpty) return;

    try {
      final payload = buildListenPayload(song);
      await http
          .post(
            Uri.parse('https://api.listenbrainz.org/1/submit-listens'),
            headers: {
              'Authorization': 'Token $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  static Map<String, dynamic> buildListenPayload(Song song, {int? listenedAtSec}) {
    final ts = listenedAtSec ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);
    return {
      'listen_type': 'single',
      'payload': [
        {
          'listened_at': ts,
          'track_metadata': {
            'artist_name': song.artist,
            'track_name': song.title,
            if (song.album.isNotEmpty) 'release_name': song.album,
          },
        }
      ],
    };
  }
}
