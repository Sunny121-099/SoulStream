import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/spotify_account_screen.dart';
import 'package:soulstream/services/spotify_android_callback.dart';
import 'package:soulstream/services/spotify_oauth.dart';

void main() {
  testWidgets('Spotify settings never ask the user for a Client ID', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SpotifyAccountTile())),
    );
    await tester.tap(find.text('Sign in with Spotify'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    if (!SpotifyOAuth.validClient(SpotifyOAuth.configuredClient)) {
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

  test('accepts only one matching callback code or denial', () {
    final state = SpotifyOAuth.nonce();
    final path = Uri.parse(SpotifyOAuth.androidRedirect).path;
    bool accepts(String target) =>
        SpotifyAndroidCallback.matches(Uri.parse(target), path, state);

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
    final page = SpotifyAndroidCallback.returnPage(accepted: true, android: true);
    expect(page, contains('href="soulstream://spotify-return"'));
    expect(page, isNot(contains('spotify-return?')));
    expect(
      SpotifyAndroidCallback.returnPage(accepted: false, android: false),
      contains('Spotify sign-in not completed'),
    );
    expect(
      SpotifyAndroidCallback.returnPage(accepted: false, android: false),
      isNot(contains(SpotifyAndroidCallback.androidReturnUrl)),
    );
  });
}
