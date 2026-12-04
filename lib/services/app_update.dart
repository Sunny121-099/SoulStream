import 'dart:convert';

import 'package:http/http.dart' as http;

class AppUpdate {
  const AppUpdate(this.version, this.apk);

  static const _repository = '/Sunny121-099/SoulStream';
  static final releases = Uri.https('github.com', '$_repository/releases');
  static final latestApk = Uri.https(
    'github.com',
    '$_repository/releases/latest/download/app-release.apk',
  );
  static final _latest =
      Uri.https('api.github.com', '/repos$_repository/releases/latest');

  final String version;
  final Uri apk;

  static Future<AppUpdate?> check(String installedVersion) async {
    final client = http.Client();
    try {
      final response = await client.get(_latest, headers: {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'SoulStream',
      }).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        throw StateError('GitHub returned ${response.statusCode}');
      }
      return fromRelease(installedVersion, jsonDecode(response.body));
    } finally {
      client.close();
    }
  }

  static AppUpdate? fromRelease(String installed, Object? release) {
    if (release is! Map ||
        release['draft'] == true ||
        release['prerelease'] == true ||
        release['tag_name'] is! String) {
      throw const FormatException('Unknown GitHub release');
    }
    final tag = release['tag_name'] as String;
    final installedParts = _versionParts(installed);
    final latestParts = _versionParts(tag);
    if (installedParts == null || latestParts == null) {
      throw const FormatException('Unknown SoulStream version');
    }
    for (var i = 0; i < latestParts.length; i++) {
      if (latestParts[i] < installedParts[i]) return null;
      if (latestParts[i] > installedParts[i]) break;
      if (i == latestParts.length - 1) return null;
    }

    final expectedApk = Uri.https(
      'github.com',
      '$_repository/releases/download/$tag/app-release.apk',
    );
    final assets = release['assets'];
    if (assets is List &&
        assets.any((asset) =>
            asset is Map &&
            asset['name'] == 'app-release.apk' &&
            asset['browser_download_url'] == expectedApk.toString())) {
      return AppUpdate(latestParts.join('.'), expectedApk);
    }
    throw const FormatException('Release has no SoulStream APK');
  }

  static List<int>? _versionParts(String version) {
    final match =
        RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:\+\d+)?$').firstMatch(version.trim());
    return match == null
        ? null
        : [for (var i = 1; i <= 3; i++) int.parse(match.group(i)!)];
  }
}
