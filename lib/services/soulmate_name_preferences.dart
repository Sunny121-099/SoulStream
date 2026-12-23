import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'soulmate_session.dart';
import 'youtube_music_auth.dart';

/// Local display-name convenience only: no analytics, identifiers or network.
class SoulmateNamePreferences {
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  static String _key(bool signedIn) =>
      signedIn ? 'soulmate_custom_name_account' : 'soulmate_custom_name_guest';

  static Future<String> initial({required bool signedIn, String accountName = ''}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final custom = prefs.getString(_key(signedIn));
      if (custom != null && validSoulmateDisplayName(custom)) return custom;
    } catch (_) {
      // A missing preference must not block creating or joining a room.
    }
    final safeAccount = signedIn ? YouTubeMusicAuth.safeFirstName(accountName) : null;
    if (safeAccount != null && validSoulmateDisplayName(safeAccount)) return safeAccount;
    if (!signedIn) {
      try {
        final model = await _channel.invokeMethod<String>('getSoulmatePhoneModel');
        final label = phoneLabel(model);
        if (label != null) return label;
      } catch (_) {}
    }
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
    if (RegExp(r'^(unknown|null|undefined)$',caseSensitive:false).hasMatch(value)) return null;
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
