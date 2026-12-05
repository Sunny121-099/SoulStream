import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

typedef SpotifyProfile = ({String name, List<String> artists});

class SpotifyOAuth {
  static const clientKey = 'spotify_client_id';
  static const configuredClient =
      String.fromEnvironment('SOULSTREAM_SPOTIFY_CLIENT_ID');
  static final _clientPattern = RegExp(r'^[a-fA-F0-9]{32}$');

  static bool validClient(String clientId) => _clientPattern.hasMatch(clientId);

  static String nonce() {
    final random = Random.secure();
    return base64Url
        .encode(List<int>.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  static Uri authorizationUrl({
    required String clientId,
    required String redirect,
    required String verifier,
    required String state,
  }) =>
      Uri.https('accounts.spotify.com', '/authorize', {
        'client_id': clientId,
        'response_type': 'code',
        'redirect_uri': redirect,
        'scope': 'user-top-read',
        'code_challenge_method': 'S256',
        'code_challenge': base64Url
            .encode(sha256.convert(ascii.encode(verifier)).bytes)
            .replaceAll('=', ''),
        'state': state,
      });

  static Future<SpotifyProfile> complete({
    required String clientId,
    required String redirect,
    required String verifier,
    required String code,
  }) async {
    final client = http.Client();
    try {
      final tokenRequest =
          http.Request('POST', Uri.https('accounts.spotify.com', '/api/token'))
            ..followRedirects = false
            ..bodyFields = {
              'grant_type': 'authorization_code',
              'client_id': clientId,
              'redirect_uri': redirect,
              'code_verifier': verifier,
              'code': code,
            };
      final tokenReply = await client
          .send(tokenRequest)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 12));
      final token = tokenReply.statusCode == 200
          ? (jsonDecode(tokenReply.body) as Map)['access_token']
          : null;
      if (token is! String || token.isEmpty) {
        throw const FormatException(
            'Spotify sign-in failed. Check the registered callback address.');
      }
      final replies = await Future.wait([
        for (final target in [
          Uri.https('api.spotify.com', '/v1/me'),
          Uri.https('api.spotify.com', '/v1/me/top/artists', {'limit': '8'}),
        ])
          client
              .send(http.Request('GET', target)
                ..followRedirects = false
                ..headers['Authorization'] = 'Bearer $token')
              .then(http.Response.fromStream)
              .timeout(const Duration(seconds: 12)),
      ]);
      if (replies.any((reply) => reply.statusCode == 403)) {
        throw const FormatException(
            'Spotify denied access. Check the app’s allowed users.');
      }
      if (replies.any((reply) => reply.statusCode != 200)) {
        throw const FormatException(
            'Spotify couldn’t load your account. Try again.');
      }
      final profile = jsonDecode(utf8.decode(replies.first.bodyBytes)) as Map;
      final artists = jsonDecode(utf8.decode(replies.last.bodyBytes)) as Map;
      return (
        name: profile['display_name'] as String? ?? 'Spotify account',
        artists: [
          for (final item in (artists['items'] as List? ?? const []))
            if (item case {'name': final String name}) name,
        ],
      );
    } finally {
      client.close();
    }
  }
}
