import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/spotify_account_screen.dart';
import 'package:soulstream/services/spotify_login.dart';

void main() {
  testWidgets('Spotify settings never ask the user for a Client ID', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SpotifyAccountTile())),
    );
    await tester.tap(find.text('Connect Spotify'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    const configured = String.fromEnvironment('SOULSTREAM_SPOTIFY_CLIENT_ID');
    if (configured.isEmpty) {
      expect(
        find.text('Spotify sign-in is not available in this build.'),
        findsOneWidget,
      );
    } else {
      expect(
        find.widgetWithText(FilledButton, 'Sign in with Spotify'),
        findsOneWidget,
      );
    }
  });

  test('opens Spotify with an exact loopback URL and an S256 challenge', () {
    final login = SpotifyLogin();
    final redirect = SpotifyLogin.callbackUri(41234);
    final url = login.authorizeUri('soulstream-client', redirect);
    final expectedChallenge = base64Url
        .encode(sha256.convert(ascii.encode(login.verifier)).bytes)
        .replaceAll('=', '');

    expect(
      SpotifyLogin.registeredRedirect,
      'http://127.0.0.1/spotify/callback',
    );
    expect(redirect.toString(), 'http://127.0.0.1:41234/spotify/callback');
    expect(url.scheme, 'https');
    expect(url.host, 'accounts.spotify.com');
    expect(url.path, '/authorize');
    expect(url.queryParameters, {
      'client_id': 'soulstream-client',
      'response_type': 'code',
      'redirect_uri': redirect.toString(),
      'scope': 'user-top-read',
      'code_challenge_method': 'S256',
      'code_challenge': expectedChallenge,
      'state': login.state,
    });
    expect(login.verifier, hasLength(43));
    expect(login.state, isNot(login.verifier));
    expect(SpotifyLogin().state, isNot(login.state));
    expect(url.toString(), isNot(contains(login.verifier)));
  });

  test('accepts only one matching callback code or denial', () {
    final login = SpotifyLogin();
    final state = login.state;
    final path = SpotifyLogin.callbackPath;
    bool accepts(String target) => login.matchesCallback(Uri.parse(target));

    expect(accepts('$path?state=$state&code=abc'), isTrue);
    expect(accepts('$path?state=$state&error=access_denied'), isTrue);
    expect(accepts('$path?state=fake&code=abc'), isFalse);
    expect(accepts('$path?state=$state&state=$state&code=abc'), isFalse);
    expect(accepts('$path?state=$state&code=abc&code=def'), isFalse);
    expect(accepts('$path?state=$state&code=abc&error=access_denied'), isFalse);
    expect(accepts('$path?state=$state&code='), isFalse);
    expect(accepts('$path?state=$state'), isFalse);
    expect(accepts('/other?state=$state&code=abc'), isFalse);
  });

  test('Android return page reopens the app without credentials', () {
    final page = SpotifyLogin.returnPage(accepted: true, android: true);
    expect(page, contains('href="soulstream://spotify-return"'));
    expect(page, isNot(contains('spotify-return?')));
    expect(
      SpotifyLogin.returnPage(accepted: false, android: false),
      contains('Spotify sign-in not completed'),
    );
    expect(
      SpotifyLogin.returnPage(accepted: false, android: false),
      isNot(contains(SpotifyLogin.androidReturnUrl)),
    );
  });
}
