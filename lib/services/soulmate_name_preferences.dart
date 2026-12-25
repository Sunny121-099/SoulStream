import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'listener_identity.dart';
import 'soulmate_session.dart';

/// Local display-name convenience only: no analytics or device identifiers.
class SoulmateNamePreferences {
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  static String _key(bool signedIn) =>
      signedIn ? 'soulmate_custom_name_account' : 'soulmate_custom_name_guest';
  static String _explicitKey(bool signedIn) => '${_key(signedIn)}_explicit_v2';

  static String? accountLabel(String name) {
    final safe = ListenerIdentity.accountLabel(name);
    return safe != null && validSoulmateDisplayName(safe) ? safe : null;
  }

  /// Both room entry paths share the same connected-account resolver as the
  /// Settings footer. A truly confirmed room-only alias keeps precedence.
  static Future<({bool signedIn, String name})> current() async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final session = await ListenerIdentity.snapshot();
        final signedIn = session.youtube || session.spotify;
        final custom = await _custom(signedIn);
        final account = custom == null && signedIn
            ? accountLabel(await ListenerIdentity.resolve(session) ?? '')
            : null;
        final name = custom ?? account ?? await _phoneName() ?? 'Listener';
        if (ListenerIdentity.stillCurrent(session)) {
          return (signedIn: signedIn, name: name);
        }
      } catch (_) {
        // Unavailable provider or missing preferences must not block the room.
        break;
      }
    }
    final resolved = await ListenerIdentity.current();
    return (signedIn: resolved.signedIn,
      name: await _custom(resolved.signedIn)
          ?? accountLabel(resolved.name ?? '') ?? await _phoneName() ?? 'Listener');
  }

  static Future<String?> _custom(bool signedIn) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final custom = prefs.getString(_key(signedIn));
      if (custom == null || !validSoulmateDisplayName(custom)) return null;
      // v2 distinguishes genuine confirmed edits from legacy device-model or
      // Listener suggestions that may have been saved by an earlier build.
      // Non-default legacy manual names remain honored without migration.
      if (prefs.getString(_explicitKey(signedIn)) == custom) return custom;
      if (custom.toLowerCase() == 'listener') return null;
      final model = await _phoneName();
      if (model != null && model.toLowerCase() == custom.toLowerCase()) return null;
      return custom;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _phoneName() async {
    try {
      final model = await _channel.invokeMethod<String>('getSoulmatePhoneModel')
          .timeout(const Duration(seconds: 1));
      return phoneLabel(model);
    } catch (_) {
      return null;
    }
  }

  static Future<String> initial({required bool signedIn, String accountName = '',
      Future<String?> Function()? spotifyName}) async {
    final custom = await _custom(signedIn);
    if (custom != null) return custom;
    if (signedIn) {
      final ytName = accountLabel(accountName);
      if (ytName != null) return ytName;
      try {
        final spotify = accountLabel(await spotifyName?.call() ?? '');
        if (spotify != null) return spotify;
      } catch (_) {}
    }
    return await _phoneName() ?? 'Listener';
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
      if (await prefs.setString(_key(signedIn), chosenName)) {
        await prefs.setString(_explicitKey(signedIn), chosenName);
      }
    } catch (_) {}
  }
}
