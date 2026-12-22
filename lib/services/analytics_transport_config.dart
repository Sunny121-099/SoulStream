import 'package:flutter/foundation.dart';

/// Private Android preview only. Values come from a local build-definition file,
/// never from source control. Do not distribute the configured APK publicly.
abstract final class AnalyticsTransportConfig {
  static const previewRequested = bool.fromEnvironment('SOULSTREAM_ANALYTICS_PREVIEW');
  static const requested = previewRequested;
  static const expectedPackage = 'com.soulstream.app.preview.analytics';
  static const apiKey = String.fromEnvironment('SOULSTREAM_FIREBASE_API_KEY');
  static const appId = String.fromEnvironment('SOULSTREAM_FIREBASE_APP_ID');
  static const projectId = String.fromEnvironment('SOULSTREAM_FIREBASE_PROJECT_ID');
  static const messagingSenderId =
      String.fromEnvironment('SOULSTREAM_FIREBASE_MESSAGING_SENDER_ID');

  static bool get available => requested &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      apiKey.isNotEmpty &&
      appId.isNotEmpty &&
      projectId.isNotEmpty &&
      messagingSenderId.isNotEmpty;
}
