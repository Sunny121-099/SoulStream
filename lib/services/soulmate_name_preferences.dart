import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'soulmate_session.dart';
import 'spotify_cookie_service.dart';
import 'spotify_oauth.dart';
import 'youtube_music_auth.dart';

/// Local display-name convenience only: no analytics or device identifiers.
/// A Spotify profile lookup is optional and scoped to the connected session.
class SoulmateNamePreferences {
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  static String _key(bool signedIn) =>
      signedIn ? 'soulmate_custom_name_account' : 'soulmate_custom_name_guest';

  static String? accountLabel(String name) {
    final safe = YouTubeMusicAuth.safeFirstName(name);
    if (safe == null || const {
      'you', 'listener', 'user', 'guest', 'anonymous', 'google', 'youtube',
      'spotify', 'account', 'unknown', 'null', 'undefined', 'profile',
    }.contains(safe.toLowerCase())) return null;
    return validSoulmateDisplayName(safe) ? safe : null;
  }

  /// One shared resolution path for Generate and Join. A saved confirmed edit
  /// wins before any profile request, and valid YTM names avoid Spotify I/O.
  static Future<({bool signedIn, String name})> current() async {
    final auth = YouTubeMusicAuth();
    try { await auth.ensureLoaded(); } catch (_) {}
    var spotifyConnected = false;
    try {
      spotifyConnected = kIsWeb ? spotifySessionConnected.value
          : await SpotifyCookieService.hasConnectedSession();
    } catch (_) {}
    final youtubeConnected = auth.isSignedIn;
    final ytName = youtubeConnected
        ? (accountLabel(auth.listenerName) ?? accountLabel(auth.accountName) ?? '')
        : '';
    final signedIn = youtubeConnected || spotifyConnected;
    final name = await initial(signedIn: signedIn, accountName: ytName,
      spotifyName: spotifyConnected ? () async => kIsWeb
          ? spotifyListenerName.value
          : await SpotifyCookieService.soulmateProfileName() : null);
    return (signedIn: signedIn, name: name);
  }

  static Future<String> initial({required bool signedIn, String accountName = '',
      Future<String?> Function()? spotifyName}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final custom = prefs.getString(_key(signedIn));
      if (custom != null && validSoulmateDisplayName(custom)) return custom;
    } catch (_) {
      // A missing preference must not block creating or joining a room.
    }
    if (signedIn) {
      final ytName = accountLabel(accountName);
      if (ytName != null) return ytName;
      try {
        final name = await spotifyName?.call();
        final spotify = accountLabel(name ?? '');
        if (spotify != null) return spotify;
      } catch (_) {}
    }
    // A connected account may have no usable display name. Device-model
    // fallback is available in both modes, without permission or identifiers.
    try {
      final model = await _channel.invokeMethod<String>('getSoulmatePhoneModel')
          .timeout(const Duration(seconds: 1));
      final label = phoneLabel(model);
      if (label != null) return label;
    } catch (_) {}
    return 'Listener';
  }

  static String? phoneLabel(String? model) {
    final value = model?.trim() ?? '';
    if (value.isEmpty) return null;
    // Known Samsung model variants are product-family names, not serials.
    final code = value.toUpperCase();
    if (RegExp(r'^SM-A32[56][A-Z0-9]*$').hasMatch(code)) return 'Galaxy A32';
    if (RegExp(r'^SM-S91[1][A-Z0-9]*$').hasMatch(code)) return 'Galaxy S23';
    if (RegExp(r'^SM-S91[6][A-Z0-9]*$').hasMatch(code)) return 'Galaxy S23+';
    if (RegExp(r'^SM-S91[8][A-Z0-9]*$').hasMatch(code)) return 'Galaxy S23 Ultra';
    if (RegExp(r'^(unknown|null|undefined|generic|android|device)$',caseSensitive:false).hasMatch(value)) return null;
    return validSoulmateDisplayName(value) ? value : null;
  }

  /// Saving a confirmed edit is distinct from storing an automatic suggestion.
  static Future<void> rememberEdit({required bool signedIn, required String initialName,
      required String chosenName}) async {
    if (chosenName == initialName || !validSoulmateDisplayName(chosenName)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(signedIn), chosenName);
    } catch (_) {}
  }
}
