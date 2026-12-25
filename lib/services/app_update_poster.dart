import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'github_repo_identity.dart';

/// Optional, non-blocking artwork from the verified stable release's assets.
class AppUpdatePoster {
  static const maxBytes = 8 * 1024 * 1024;
  static const _timeout = Duration(seconds: 90);
  static final _cache = <Uri, Uint8List>{};
  static final _pending = <Uri, Future<Uint8List?>>{};
  static Uri url(String owner, String tag) => Uri.https(
        'github.com',
        '/$owner/SoulStream/releases/download/$tag/SoulStream-$tag-poster.png',
      );

  static Uri? fromAssets(List assets, String owner, String tag) {
    final name = 'SoulStream-$tag-poster.png';
    final matches = assets.where((a) => a is Map && a['name'] == name).toList();
    if (matches.length != 1) return null;
    final asset = matches.single as Map;
    final expected = url(owner, tag);
    final size = asset['size'];
    if (asset['browser_download_url'] != expected.toString() ||
        size is! int ||
        size <= 0 ||
        size > maxBytes) {
      return null;
    }
    return expected;
  }

  static bool _canonical(Uri uri) {
    final parts = uri.pathSegments;
    return parts.length == 6 &&
        SoulStreamGitHub.allowedOwner(parts[0]) &&
        RegExp(r'^v\d+\.\d+\.\d+$').stringMatch(parts[4]) == parts[4] &&
        uri.toString() == url(parts[0], parts[4]).toString();
  }

  static Future<Uint8List?> load(Uri uri) {
    if (!_canonical(uri)) return Future.value(null);
    final cached = _cache.remove(uri);
    if (cached != null) {
      _cache[uri] = cached;
      return Future.value(cached);
    }
    return _pending.putIfAbsent(uri, () async {
      final client = http.Client();
      try {
        final bytes = await _fetch(client, uri).timeout(_timeout);
        if (bytes != null) {
          _cache[uri] = bytes;
          while (_cache.length > 3) {
            _cache.remove(_cache.keys.first);
          }
        }
        return bytes;
      } catch (_) {
        return null;
      } finally {
        client.close();
        _pending.remove(uri);
      }
    });
  }

  static Future<Uint8List?> _fetch(http.Client client, Uri initial) async {
    var target = initial;
    final visited = <Uri>{};
    for (var i = 0; i < 4; i++) {
      if (!visited.add(target)) return null;
      final response = await client.send(
        http.Request('GET', target)
          ..followRedirects = false
          ..headers['Accept'] = 'image/png, application/octet-stream',
      );
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        final location = response.headers['location'];
        if (location == null) return null;
        final redirect = target.resolve(location);
        if (!SoulStreamGitHub.trustedCdn(redirect)) return null;
        // Cancel rather than consuming an unbounded redirect response body.
        await response.stream.listen(null).cancel();
        target = redirect;
        continue;
      }
      if (response.statusCode != 200 ||
          (response.contentLength ?? 0) > maxBytes) {
        return null;
      }
      final type = response.headers['content-type']?.split(';').first.trim();
      if (type != 'image/png' && type != 'application/octet-stream') {
        return null;
      }
      final buffer = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (buffer.length + chunk.length > maxBytes) return null;
        buffer.add(chunk);
      }
      final bytes = buffer.takeBytes();
      if (response.contentLength != null &&
          bytes.length != response.contentLength) {
        return null;
      }
      // Reject non-PNG or unexpectedly large dimensions before image decoding.
      if (bytes.length < 33) return null;
      const signature = [137, 80, 78, 71, 13, 10, 26, 10];
      for (var j = 0; j < signature.length; j++) {
        if (bytes[j] != signature[j]) return null;
      }
      final header = ByteData.sublistView(bytes);
      if (header.getUint32(8) != 13 || header.getUint32(12) != 0x49484452) {
        return null;
      }
      final width = header.getUint32(16), height = header.getUint32(20);
      if (width == 0 ||
          height == 0 ||
          width > 4096 ||
          height > 4096 ||
          width * height > 16000000) {
        return null;
      }
      return bytes;
    }
    return null;
  }
}
