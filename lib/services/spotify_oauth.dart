import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'youtube_music_auth.dart';
import 'package:http/http.dart' as http;

typedef SpotifyProfile = ({String name, List<String> artists});

/// The session-only public display name is never sent or saved as analytics.
final spotifyListenerName = ValueNotifier<String>('you');
// Web sign-in is session-only; this also distinguishes generic profile labels.
final spotifySessionConnected = ValueNotifier<bool>(false);
void updateSpotifyListenerName(SpotifyProfile? profile) {
  spotifySessionConnected.value = profile != null;
  spotifyListenerName.value = YouTubeMusicAuth.safeFirstName(profile?.name ?? '') ?? 'you';
}

class SpotifyOAuth {
  static const clientKey = 'spotify_client_id';
  static const androidRedirect = 'http://127.0.0.1/spotify/callback';
  static const configuredClient =
      String.fromEnvironment('SOULSTREAM_SPOTIFY_CLIENT_ID');
  static final _clientPattern = RegExp(r'^[a-fA-F0-9]{32}$');

  static bool validClient(String clientId) => _clientPattern.hasMatch(clientId);

  static bool get isConfigured => validClient(configuredClient.trim());
  static const unavailableMessage =
      'Spotify sign-in is not available in this build yet.';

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
        'scope': 'user-top-read user-read-private',
        'code_challenge_method': 'S256',
        'code_challenge': base64Url
            .encode(sha256.convert(ascii.encode(verifier)).bytes)
            .replaceAll('=', ''),
        'state': state,
      });

  static String authorizationCode(
    Map<String, String> callback,
    String expectedState,
  ) {
    if (callback['state'] != expectedState) {
      throw const FormatException('This Spotify sign-in expired. Start again.');
    }
    if (callback['error'] == 'access_denied') {
      throw const FormatException('Spotify sign-in was canceled.');
    }
    final code = callback['code'];
    if (code == null || code.isEmpty || callback.containsKey('error')) {
      throw const FormatException('Spotify did not authorize this sign-in.');
    }
    return code;
  }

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
      final tokenJson = _readObject(tokenReply);
      final token = tokenJson?['access_token'];
      if (tokenReply.statusCode != 200 || token is! String || token.isEmpty) {
        if (tokenJson?['error'] == 'invalid_client') {
          throw const FormatException('Spotify didn’t accept this Client ID.');
        }
        throw const FormatException(
          'Spotify couldn’t finish sign-in. Check the registered callback and try again.',
        );
      }
      Future<http.Response> get(String path, [Map<String, String>? query]) =>
          client
              .send(
                  http.Request('GET', Uri.https('api.spotify.com', path, query))
                    ..followRedirects = false
                    ..headers['Authorization'] = 'Bearer $token')
              .then(http.Response.fromStream)
              .timeout(const Duration(seconds: 12));

      Future<String> getName() async {
        try {
          final reply = await get('/v1/me');
          if (reply.statusCode == 200) {
            final name = _readObject(reply)?['display_name'];
            if (name is String && name.trim().isNotEmpty) return name;
          }
        } catch (_) {
          // The profile label is optional when the top artists are available.
        }
        return 'Spotify account';
      }

      final name = getName();
      final top = await get('/v1/me/top/artists', {'limit': '8'});
      switch (top.statusCode) {
        case 403:
          throw const FormatException(
            'Spotify blocked this account. Check the app’s allowed users and the owner’s Premium subscription.',
          );
        case 429:
          throw const FormatException(
              'Spotify is rate limiting requests. Try again shortly.');
        case 200:
          break;
        default:
          throw const FormatException(
              'Spotify couldn’t load your top artists. Try again.');
      }
      final items = _readObject(top)?['items'];
      if (items is! List) {
        throw const FormatException(
            'Spotify returned an unreadable artist list.');
      }
      return (
        name: await name,
        artists: [
          for (final item in items)
            if (item case {'name': final String name}) name,
        ],
      );
    } finally {
      client.close();
    }
  }

  static Map<String, Object?>? _readObject(http.Response reply) {
    try {
      final value = jsonDecode(utf8.decode(reply.bodyBytes));
      return value is Map<String, Object?> ? value : null;
    } on FormatException {
      return null;
    }
  }
}
