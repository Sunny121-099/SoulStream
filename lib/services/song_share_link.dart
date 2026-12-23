import 'package:http/http.dart' as http;
import '../models/song.dart';
import 'ai_catalog_policy.dart';
import 'github_repo_identity.dart';

/// Leave disabled for builds until the HTTPS landing page has been deployed
/// and verified on its actual public URL. Local review builds may override.
const soulStreamShareLinksReady =
    bool.fromEnvironment('SOULSTREAM_TRACK_LINKS_READY');

class SongShareLink {
  // Only one verified host is registered by each APK. The old host remains
  // the default during the pre-rename test; explicit new-host builds happen
  // only after Pages and its assetlinks file are live.
  static const host = String.fromEnvironment('SOULSTREAM_TRACK_LINKS_HOST',
      defaultValue: SoulStreamGitHub.legacyHost);
  static const path = '/SoulStream/song/';
  static const previewPath = '/SoulStream/test-song/';
  static const outgoingPath = bool.fromEnvironment('SOULSTREAM_PREVIEW') ? previewPath : path;
  static final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

  static bool validVideoId(String id) => id.length == 11 && _videoId.hasMatch(id);

  /// A saved download retains its original public catalog ID, even if its
  /// local copy no longer has the provider video field. Never expose paths.
  static String? videoIdFor(Song song) {
    if (!AiCatalogPolicy.allowsSong(song)) return null;
    if (song.isYouTubeMusic && validVideoId(song.youtubeVideoId)) {
      return song.youtubeVideoId;
    }
    if (song.isLocalDevice && song.id.startsWith('yt_')) {
      final id = song.id.substring(3);
      if (validVideoId(id) &&
          (song.youtubeVideoId.isEmpty || song.youtubeVideoId == id)) return id;
    }
    return null;
  }

  static String? videoIdFromLink(String input) {
    final uri = Uri.tryParse(input);
    if (uri == null || uri.userInfo.isNotEmpty || uri.hasFragment) return null;
    final web = uri.scheme == 'https' && SoulStreamGitHub.hosts.contains(uri.host) &&
        uri.port == 443 && (uri.path == path || uri.path == previewPath);
    final native = uri.scheme == 'soulstream' && uri.host == 'song' &&
        !uri.hasPort && (uri.path.isEmpty || uri.path == '/');
    if (!web && !native) return null;
    final values = uri.queryParametersAll['v'];
    if (values == null || values.length != 1 || !validVideoId(values.single)) {
      return null;
    }
    return values.single;
  }

  static String _clean(String value) => String.fromCharCodes(
    value.replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), ' ').trim().runes.take(120));

  static Uri? landingPage(Song song) {
    final videoId = videoIdFor(song);
    if (videoId == null || !SoulStreamGitHub.hosts.contains(host)) return null;
    return Uri.https(host, outgoingPath, {
      'v': videoId,
      if (_clean(song.title).isNotEmpty) 'title': _clean(song.title),
      if (_clean(song.artist).isNotEmpty) 'artist': _clean(song.artist),
    });
  }

  static String shareText(Song song, {bool enabled = soulStreamShareLinksReady}) {
    final text = [if (_clean(song.title).isNotEmpty) _clean(song.title),
      if (_clean(song.artist).isNotEmpty) _clean(song.artist)].join(' • ');
    final owned = enabled ? landingPage(song) : null;
    // Preserve stable behavior until its own URL is genuinely reachable.
    final id = videoIdFor(song);
    final fallback = owned == null && id != null
        ? Uri.https('music.youtube.com','/watch',{'v':id})
        : null;
    final link = owned ?? fallback;
    return link == null ? text : '$text\n$link';
  }

  /// Actual Share actions check that the configured website still belongs to
  /// the current immutable GitHub repo owner, and that its route is reachable.
  /// No track information is sent for these checks. During migration/offline
  /// the existing official YouTube URL is shared rather than a broken host.
  static Future<String> shareTextForDelivery(Song song,
      {bool enabled = soulStreamShareLinksReady}) async {
    if (!enabled || landingPage(song) == null) return shareText(song, enabled: false);
    final expectedOwner = SoulStreamGitHub.ownerForHost(host);
    if (expectedOwner == null) return shareText(song, enabled: false);
    final client = http.Client();
    try {
      final owner = await SoulStreamGitHub.currentOwner(client,
          timeout: const Duration(milliseconds: 1400));
      if (owner?.toLowerCase() != expectedOwner.toLowerCase()) {
        return shareText(song, enabled: false);
      }
      final page = await client.send(http.Request('HEAD', Uri.https(host, outgoingPath))
        ..followRedirects = false).timeout(const Duration(milliseconds: 900));
      // No redirect to a different domain or opportunistic switch to the new
      // one. That needs the intentional new-host build and CI verification.
      return shareText(song, enabled: page.statusCode == 200);
    } catch (_) {
      return shareText(song, enabled: false);
    } finally {
      client.close();
    }
  }
}
