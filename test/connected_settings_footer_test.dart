import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/screens/settings_screen.dart';
import 'package:soulstream/services/spotify_cookie_service.dart';
import 'package:soulstream/services/youtube_music_auth.dart';

void main() {
  testWidgets('Real Settings footer restores verified Spotify after cold open, prefers YTM and clears on logout',
      (tester) async {
    // Match the actual already-connected native session's verified cache.
    // Do not visit the Spotify account page or initialize auth in another zone.
    const cookie = 'fixture-spotify';
    final digest = sha256.convert(utf8.encode(
      'soulstream-spotify-cache-v1:$cookie:Alice')).toString();
    SharedPreferences.setMockInitialValues({
      'spotify_sp_dc_token': cookie,
      'spotify_cached_profile_name': 'Alice Das',
      'spotify_local_profile_provenance_v1': digest,
      'soulmate_custom_name_account': 'Galaxy S23',
    });
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: ConnectedSettingsFooter(),
    )));
    Future<void> waitForName(String name) async {
      final finder = find.bySemanticsLabel('Crafted for $name by Sunny ♡');
      for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(finder, findsOneWidget);
      expect(find.textContaining('@'), findsNothing);
      expect(find.textContaining('Galaxy S23'), findsNothing);
      await tester.pump(const Duration(milliseconds: 700));
    }

    await waitForName('Alice');
    final auth = YouTubeMusicAuth();
    await auth.saveSession(cookie:'SAPISID=fixture-youtube', accountName:'Sunny Das');
    await waitForName('Sunny');
    await auth.signOut();
    await waitForName('Alice');
    await SpotifyCookieService.disconnect();
    await waitForName('you');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
