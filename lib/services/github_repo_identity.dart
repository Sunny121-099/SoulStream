import 'dart:convert';
import 'package:http/http.dart' as http;

/// Immutable identity of the existing SoulStream repository. A username
/// redirect can be overridden if someone claims the old account name.
class SoulStreamGitHub {
  static const repositoryId = 1358941411;
  static const accountId = 146862231;
  static const repository = 'SoulStream';
  static const legacyOwner = 'Sunny121-099';
  static const migratedOwner = 'craftedbysunny';
  static const legacyHost = 'sunny121-099.github.io';
  static const migratedHost = 'craftedbysunny.github.io';
  static const owners = [legacyOwner, migratedOwner];
  static const hosts = [legacyHost, migratedHost];
  static const headers = {
    'Accept': 'application/vnd.github+json',
    'User-Agent': 'SoulStream',
  };

  static bool allowedOwner(String value) =>
      owners.any((owner) => owner.toLowerCase() == value.toLowerCase());
  static final metadata = Uri.https('api.github.com', '/repositories/$repositoryId');
  static final latest = Uri.https('api.github.com', '/repositories/$repositoryId/releases/latest');

  static String? ownerForHost(String host) => switch (host) {
    legacyHost => legacyOwner,
    migratedHost => migratedOwner,
    _ => null,
  };

  /// API redirects are not followed: both endpoints already identify the
  /// immutable numeric repository, never an unverified owner namespace.
  static Future<http.Response> get(
      http.Client client, Uri uri, {Duration timeout = const Duration(seconds: 5)}) =>
      client.send(http.Request('GET', uri)
        ..followRedirects = false
        ..headers.addAll(headers))
      .then(http.Response.fromStream).timeout(timeout);

  static String? verifiedOwner(Object? data) {
    if (data is! Map || data['id'] != repositoryId ||
        data['name'] != repository) return null;
    final owner = data['owner'];
    if (owner is! Map || owner['id'] != accountId) return null;
    final login = owner['login'];
    if (login is! String || !allowedOwner(login) ||
        data['full_name'] != '$login/$repository') return null;
    return login;
  }

  static Future<String?> currentOwner(http.Client client,
      {Duration timeout = const Duration(seconds: 5)}) async {
    try {
      final response = await get(client, metadata, timeout: timeout);
      if (response.statusCode != 200) return null;
      return verifiedOwner(jsonDecode(response.body));
    } catch (_) {
      return null;
    }
  }

  static Uri releasePage(String owner, String tag) =>
      Uri.https('github.com', '/$owner/$repository/releases/tag/$tag');
  static Uri releaseList(String owner) =>
      Uri.https('github.com', '/$owner/$repository/releases');
  static Uri releaseAsset(String owner, String tag) =>
      Uri.https('github.com', '/$owner/$repository/releases/download/$tag/app-release.apk');

  static String? ownerForAsset(Uri uri, String tag) {
    if (uri.pathSegments.length != 6) return null;
    final owner = uri.pathSegments.first;
    return allowedOwner(owner) &&
        uri.toString() == releaseAsset(owner, tag).toString() ? owner : null;
  }

  static bool trustedCdn(Uri url) =>
      url.scheme == 'https' && url.port == 443 && url.userInfo.isEmpty &&
      !url.hasFragment && url.path.isNotEmpty && const {
        'release-assets.githubusercontent.com', 'objects.githubusercontent.com',
      }.contains(url.host);
}
