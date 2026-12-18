import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/spotify_account_screen.dart';
import 'package:soulstream/services/spotify_oauth.dart';

void main() {
  testWidgets('unconfigured Spotify does not ask a listener for a Client ID',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SpotifyAccountTile()),
    ));
    await tester.tap(find.text('Sign in with Spotify'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text(SpotifyOAuth.unavailableMessage), findsOneWidget);
  }, skip: SpotifyOAuth.isConfigured);
}
