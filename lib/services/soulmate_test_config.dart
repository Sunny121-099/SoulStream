import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'soulmate_firebase_transport.dart';

/// Private phone test only: source contains no client configuration.
/// Values must be supplied from the final registered Android app.
abstract final class SoulmateTestConfig {
  static const official = bool.fromEnvironment('SOULSTREAM_OFFICIAL_SOULMATE') &&
      !bool.fromEnvironment('SOULSTREAM_PRIVATE_TEST_BUILD') &&
      !bool.fromEnvironment('SOULSTREAM_PREVIEW') &&
      !bool.fromEnvironment('SOULSTREAM_ANALYTICS_PREVIEW');
  static const package = official ? 'com.soulstream.app' : 'com.soulstream.app.preview.analytics';
  static const requested = official || bool.fromEnvironment('SOULSTREAM_SOULMATE_TEST') &&
      bool.fromEnvironment('SOULSTREAM_PRIVATE_TEST_BUILD') &&
      bool.fromEnvironment('SOULSTREAM_PREVIEW') &&
      bool.fromEnvironment('SOULSTREAM_ANALYTICS_PREVIEW');
  static const apiKey = String.fromEnvironment('SOULSTREAM_SOULMATE_API_KEY');
  static const appId = String.fromEnvironment('SOULSTREAM_SOULMATE_APP_ID');
  static const projectId = String.fromEnvironment('SOULSTREAM_SOULMATE_PROJECT_ID');
  static const senderId = String.fromEnvironment('SOULSTREAM_SOULMATE_SENDER_ID');
  static const databaseUrl = String.fromEnvironment('SOULSTREAM_SOULMATE_DATABASE_URL');

  static bool validDatabaseUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.hasAuthority &&
        uri.host.endsWith('.asia-southeast1.firebasedatabase.app') &&
        uri.port == 443 && uri.userInfo.isEmpty && !uri.hasQuery &&
        !uri.hasFragment && (uri.path.isEmpty || uri.path == '/');
  }

  static Future<bool> exactPackage() async {
    if (!requested || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final info = await const MethodChannel('com.soulstream.app/local_audio')
          .invokeMapMethod<String, dynamic>('getAppBuild');
      return info?['package'] == package;
    } catch (_) { return false; }
  }

  /// This constructs an inert config; no Firebase initialization/auth here.
  static Future<SoulmateFirebaseConfig?> load() async {
    if (!requested || apiKey.isEmpty || appId.isEmpty || projectId.isEmpty ||
        senderId.isEmpty || !validDatabaseUrl(databaseUrl) ||
        !await exactPackage()) return null;
    return SoulmateFirebaseConfig(
      options: const FirebaseOptions(apiKey:apiKey,appId:appId,
          messagingSenderId:senderId,projectId:projectId),
      databaseUrl:databaseUrl,
    );
  }
}
