import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'app_release_notes.dart';
import 'app_update_poster.dart';
import 'github_repo_identity.dart';
export 'app_release_notes.dart' show AppReleaseKind;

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
  const AppUpdate(this.version, this.apk, {this.releaseNotes, this.releasePage,
    this.releaseKind = AppReleaseKind.recommended, this.releaseSummary, this.poster});

  static final releases = SoulStreamGitHub.releaseList(SoulStreamGitHub.migratedOwner);
  static final _stableTag = RegExp(r'^v\d+\.\d+\.\d+$');
  static const _redirectCodes = {301, 302, 303, 307, 308};
  final String version;
  final Uri apk;
  final String? releaseNotes;
  final Uri? releasePage;
  final AppReleaseKind releaseKind;
  final String? releaseSummary;
  final Uri? poster;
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

  // A manual check opened during the automatic lookup joins that lookup.
  // Failed requests are removed as well, so explicit retries start fresh.
  static final _inFlight = <String, Future<AppReleaseCheck>>{};

  static Future<AppReleaseCheck> checkRelease(String installedVersion) {
    final existing = _inFlight[installedVersion];
    if (existing != null) return existing;
    late final Future<AppReleaseCheck> request;
    request = _checkReleaseOnce(installedVersion).whenComplete(() {
      if (identical(_inFlight[installedVersion], request)) {
        _inFlight.remove(installedVersion);
      }
    });
    _inFlight[installedVersion] = request;
    return request;
  }

  static Future<AppReleaseCheck> _checkReleaseOnce(String installedVersion) async {
    final client = http.Client();
    try {
      try {
        final response = await SoulStreamGitHub.get(client, SoulStreamGitHub.latest);
        if (response.statusCode == 200) {
          return releaseDetails(installedVersion, jsonDecode(response.body));
        }
      } on AppReleaseUnavailable {
        rethrow;
      } catch (_) {
        // Try the release permalink only after independently confirming the
        // current namespace. The old name may have been reclaimed.
      }
      return await _fromLatestPage(client, installedVersion);
    } finally {
      client.close();
    }
  }

  static Future<AppReleaseCheck> _fromLatestPage(
    http.Client client, String installed,
  ) async {
    final owner = await SoulStreamGitHub.currentOwner(client);
    if (owner == null) throw StateError('Could not verify release repository');
    Future<http.StreamedResponse> head(Uri uri) => client
        .send(http.Request('HEAD', uri)..followRedirects = false)
        .timeout(const Duration(seconds: 5));
    final releases = SoulStreamGitHub.releaseList(owner);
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
    if (tag == null || tagPage.toString() !=
        SoulStreamGitHub.releasePage(owner, tag).toString()) {
      throw StateError('Unexpected GitHub release page');
    }
    _validateTag(tag);
    final apk = SoulStreamGitHub.releaseAsset(owner, tag);
    final asset = await head(apk);
    final assetLocation = asset.headers['location'];
    if (asset.statusCode != 200 &&
        (!_redirectCodes.contains(asset.statusCode) || assetLocation == null ||
          !SoulStreamGitHub.trustedCdn(apk.resolve(assetLocation)))) {
      throw const AppReleaseUnavailable('The release has no downloadable APK.');
    }
    return _checkTag(installed, tag, apk, tagPage);
  }

  static AppUpdate? fromRelease(String installed, Object? release) =>
      releaseDetails(installed, release).update;

  static AppReleaseCheck releaseDetails(String installed, Object? release) {
    if (release is! Map || release['draft'] == true ||
        release['prerelease'] == true || release['tag_name'] is! String) {
      throw const AppReleaseUnavailable('No regular release is listed.');
    }
    final tag = release['tag_name'] as String;
    _validateTag(tag);
    final assets = release['assets'];
    if (assets is! List) {
      throw const AppReleaseUnavailable('The release has no SoulStream APK.');
    }
    final matches = assets.where((asset) => asset is Map &&
        asset['name'] == 'app-release.apk').toList();
    if (matches.length != 1 || matches.single['browser_download_url'] is! String) {
      throw const AppReleaseUnavailable('The release has no SoulStream APK.');
    }
    final apk = Uri.tryParse(matches.single['browser_download_url'] as String);
    final owner = apk == null ? null : SoulStreamGitHub.ownerForAsset(apk, tag);
    if (apk == null || owner == null) {
      throw const AppReleaseUnavailable('The release has no SoulStream APK.');
    }
    final page = SoulStreamGitHub.releasePage(owner, tag);
    final listedPage = release['html_url'];
    if (listedPage != null && listedPage != page.toString()) {
      throw const AppReleaseUnavailable('Unexpected regular release page.');
    }
    // The body belongs to the verified stable release and exact APK only.
    final presentation = parseAppReleasePresentation(release['body']);
    return _checkTag(installed, tag, apk, page,
      notes: presentation.notes, kind: presentation.kind,
      summary: presentation.summary,
      poster: AppUpdatePoster.fromAssets(assets, owner, tag));
  }

  static void _validateTag(String tag) {
    if (_stableTag.stringMatch(tag) != tag) {
      throw const AppReleaseUnavailable(
        'GitHub Latest is not a regular SoulStream release.',
      );
    }
  }

  static AppReleaseCheck _checkTag(String installed, String tag, Uri apk, Uri page,
      {String? notes, AppReleaseKind kind = AppReleaseKind.recommended,
        String? summary, Uri? poster}) => AppReleaseCheck(
      latestVersion: tag.substring(1),
      update: _newerVersion(installed, tag, apk, page,
        notes: notes, kind: kind, summary: summary, poster: poster),
    );

  static AppUpdate? _newerVersion(String installed, String tag, Uri apk, Uri page,
      {String? notes, required AppReleaseKind kind, String? summary, Uri? poster}) {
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
    return AppUpdate(latestParts.join('.'), apk, releasePage: page,
      releaseNotes: notes, releaseKind: kind, releaseSummary: summary, poster: poster);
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
