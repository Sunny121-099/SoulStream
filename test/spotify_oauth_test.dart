import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soulstream/services/spotify_oauth.dart';

void main() {
  test('Spotify accepts only the callback for the active sign-in', () {
    expect(
        SpotifyOAuth.authorizationCode({
          'code': 'authorized',
          'state': 'active',
        }, 'active'),
        'authorized');
    expect(
      () => SpotifyOAuth.authorizationCode({
        'code': 'authorized',
        'state': 'stale',
      }, 'active'),
      throwsFormatException,
    );
  });

  test('Spotify connects when top artists load and the optional profile fails',
      () async {
    final profile = await http.runWithClient(
      () => SpotifyOAuth.complete(
        clientId: '0123456789abcdef0123456789abcdef',
        redirect: 'http://127.0.0.1:12345/spotify/callback',
        verifier: 'test-verifier',
        code: 'test-code',
      ),
      () => MockClient((request) async {
        if (request.url.path == '/api/token') {
          expect(request.bodyFields['code_verifier'], 'test-verifier');
          return http.Response('{"access_token":"test-token"}', 200);
        }
        expect(request.headers['Authorization'], 'Bearer test-token');
        if (request.url.path == '/v1/me') return http.Response('{}', 403);
        expect(request.url.path, '/v1/me/top/artists');
        return http.Response('{"items":[{"name":"Example"}]}', 200);
      }),
    );
    expect(profile.name, 'Spotify account');
    expect(profile.artists, ['Example']);
  });
}
