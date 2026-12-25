import 'package:flutter/foundation.dart';

/// Explicit Android opt-in transports. Build values are supplied privately,
/// never checked into source control. An unconfigured build sends nothing.
abstract final class AnalyticsTransportConfig {
  static const previewRequested = bool.fromEnvironment('SOULSTREAM_ANALYTICS_PREVIEW');
  static const officialRequested = bool.fromEnvironment('SOULSTREAM_OFFICIAL_ANALYTICS');
  static const requested = previewRequested || officialRequested;
  static const expectedPackage = officialRequested
      ? 'com.soulstream.app' : 'com.soulstream.app.preview.analytics';
  static const apiKey = String.fromEnvironment('SOULSTREAM_FIREBASE_API_KEY');
  static const appId = String.fromEnvironment('SOULSTREAM_FIREBASE_APP_ID');
  static const projectId = String.fromEnvironment('SOULSTREAM_FIREBASE_PROJECT_ID');
  static const messagingSenderId =
      String.fromEnvironment('SOULSTREAM_FIREBASE_MESSAGING_SENDER_ID');
  static const approvedProjectId =
      String.fromEnvironment('SOULSTREAM_ANALYTICS_APPROVED_PROJECT_ID');

  static bool get available => !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      validConfiguration(preview: previewRequested, official: officialRequested,
          key: apiKey, app: appId, project: projectId,
          sender: messagingSenderId, approvedProject: approvedProjectId);

  static bool validConfiguration({
    required bool preview, required bool official,
    required String key, required String app, required String project,
    required String sender, required String approvedProject,
  }) {
    if (preview == official || key.isEmpty ||
        !RegExp(r'^[a-z0-9-]{6,40}$').hasMatch(project) ||
        !RegExp(r'^\d+$').hasMatch(sender) ||
        !RegExp('^1:$sender:android:[a-f0-9]+\$').hasMatch(app)) return false;
    return !official || (approvedProject.isNotEmpty && project == approvedProject);
  }

  static bool acceptsPackage(String? package, {required bool official}) =>
      package == (official ? 'com.soulstream.app' : 'com.soulstream.app.preview.analytics');
}
