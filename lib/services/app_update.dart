import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// The version listed by GitHub, even when it is not newer than the app.
class AppReleaseCheck {
  const AppReleaseCheck({required this.latestVersion, required this.update});

  final String latestVersion;
  final AppUpdate? update;
}

class AppReleaseUnavailable extends FormatException {
  const AppReleaseUnavailable(super.message);
}

class AppUpdate {
  const AppUpdate(this.version, this.apk);

  static const _repository = '/Sunny121-099/SoulStream';
  static final releases = Uri.https('github.com', '$_repository/releases');
  static final _latest =
      Uri.https('api.github.com', '/repos$_repository/releases/latest');
  static final _stableTag = RegExp(r'^v\d+\.\d+\.\d+$');
  static const _redirectCodes = {301, 302, 303, 307, 308};

  final String version;
  final Uri apk;
  static const channel = MethodChannel('com.soulstream.app/local_audio');

  static Future<String> installedVersion() async {
    final build = await channel.invokeMapMethod<String, Object?>('getAppBuild');
    final name = build?['name'];
    if (name is String && _versionParts(name) != null) return name;
    final code = build?['code'];
    if (code is int && code > 0) return '1.0.$code';
    throw StateError('App version unavailable');
  }

  static Future<AppUpdate?> check(String installedVersion) async =>
      (await checkRelease(installedVersion)).update;

  static Future<AppReleaseCheck> checkRelease(String installedVersion) async {
    final client = http.Client();
    try {
      try {
        final response = await client.get(_latest, headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'SoulStream',
        }).timeout(const Duration(seconds: 5));
        if (response.statusCode == 200) {
          return releaseDetails(installedVersion, jsonDecode(response.body));
        }
      } on AppReleaseUnavailable {
        rethrow;
      } catch (_) {
        // The release permalink also works when GitHub's API is rate limited.
      }
      return await _fromLatestPage(client, installedVersion);
    } finally {
      client.close();
    }
  }

  static Future<AppReleaseCheck> _fromLatestPage(
    http.Client client,
    String installed,
  ) async {
    Future<http.StreamedResponse> head(Uri uri) => client
        .send(
          http.Request('HEAD', uri)..followRedirects = false,
        )
        .timeout(const Duration(seconds: 5));
    final latestPage = releases.replace(path: '${releases.path}/latest');
    final response = await head(latestPage);
    final location = response.headers['location'];
    if (response.statusCode == 404) {
      throw const AppReleaseUnavailable('No regular release is listed.');
    }
    if (!_redirectCodes.contains(response.statusCode) || location == null) {
      throw StateError('Release page unavailable');
    }
    final tagPage = latestPage.resolve(location);
    final tag = tagPage.pathSegments.lastOrNull;
    if (tag == null ||
        tagPage.toString() !=
            'https://github.com$_repository/releases/tag/$tag') {
      throw StateError('Unexpected GitHub release page');
    }
    final result = _checkTag(installed, tag);
    final asset = await head(_apkForTag(tag));
    if (asset.statusCode != 200 && !_redirectCodes.contains(asset.statusCode)) {
      throw const AppReleaseUnavailable('The release has no downloadable APK.');
    }
    return result;
  }

  static AppUpdate? fromRelease(String installed, Object? release) =>
      releaseDetails(installed, release).update;

  static AppReleaseCheck releaseDetails(String installed, Object? release) {
    if (release is! Map ||
        release['draft'] == true ||
        release['prerelease'] == true ||
        release['tag_name'] is! String) {
      throw const AppReleaseUnavailable('No regular release is listed.');
    }
    final tag = release['tag_name'] as String;
    final result = _checkTag(installed, tag);
    final apk = _apkForTag(tag);
    final assets = release['assets'];
    if (assets is List &&
        assets.any((asset) =>
            asset is Map &&
            asset['name'] == 'app-release.apk' &&
            asset['browser_download_url'] == apk.toString())) {
      return result;
    }
    throw const AppReleaseUnavailable('The release has no SoulStream APK.');
  }

  static AppReleaseCheck _checkTag(String installed, String tag) {
    if (!_stableTag.hasMatch(tag)) {
      throw const AppReleaseUnavailable(
        'GitHub Latest is not a regular SoulStream release.',
      );
    }
    return AppReleaseCheck(
      latestVersion: tag.substring(1),
      update: _newerVersion(installed, tag),
    );
  }

  static Uri _apkForTag(String tag) => Uri.https(
        'github.com',
        '$_repository/releases/download/$tag/app-release.apk',
      );

  static AppUpdate? _newerVersion(String installed, String tag) {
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

    return AppUpdate(latestParts.join('.'), _apkForTag(tag));
  }

  static List<int>? _versionParts(String version) {
    final match = RegExp(
            r'^v?(\d+)\.(\d+)(?:\.(\d+))?(?:(?:[-+][\w.]+)|(?: \(\d+\)))?$',
            caseSensitive: false)
        .firstMatch(version.trim());
    return match == null
        ? null
        : [for (var i = 1; i <= 3; i++) int.parse(match.group(i) ?? '0')];
  }
}
