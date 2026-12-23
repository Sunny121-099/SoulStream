import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    const channel = MethodChannel('com.soulstream/spotify_cookie');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'clearSpotifyCookies');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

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

    // Run platform-backed preference writes in the widget's own fake clock,
    // advancing it explicitly rather than waiting forever on an unpumped
    // method-channel reply. Every operation must still complete successfully.
    Future<void> completeAction(Future<void> Function() action, String reason) async {
      var done = false;
      Object? failure;
      unawaited(action().then((_) { done = true; }, onError: (Object error) {
        failure = error;
        done = true;
      }));
      for (var i = 0; i < 80 && !done; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(done, isTrue, reason: reason);
      expect(failure, isNull, reason: reason);
    }

    await waitForName('Alice');
    final auth = YouTubeMusicAuth();
    await completeAction(() => auth.saveSession(cookie:'SAPISID=fixture-youtube',
      accountName:'Sunny Das'), 'YouTube sign-in persisted');
    await waitForName('Sunny');
    await completeAction(auth.signOut, 'YouTube sign-out persisted');
    await waitForName('Alice');
    await completeAction(SpotifyCookieService.disconnect, 'Spotify disconnect persisted');
    await waitForName('you');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
