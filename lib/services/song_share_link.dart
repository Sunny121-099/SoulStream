import '../models/song.dart';
import 'ai_catalog_policy.dart';

/// Leave disabled for builds until the HTTPS landing page has been deployed
/// and verified on its actual public URL. Local review builds may override.
const soulStreamShareLinksReady =
    bool.fromEnvironment('SOULSTREAM_TRACK_LINKS_READY');

class SongShareLink {
  static const host = 'sunny121-099.github.io';
  static const path = '/SoulStream/song/';
  static final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

  static bool validVideoId(String id) => id.length == 11 && _videoId.hasMatch(id);

  /// Player links on the public GitHub Pages route select only one validated
  /// recording ID. The browser never autoplays a link or trusts title hints.
  static String? browserPlayerVideoId(Uri uri) {
    if (uri.path != '/SoulStream/player/' || uri.hasFragment) return null;
    final ids = uri.queryParametersAll['v'];
    if (ids == null || ids.length != 1 || !validVideoId(ids.single)) return null;
    return ids.single;
  }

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
    final web = uri.scheme == 'https' && uri.host == host &&
        uri.port == 443 && uri.path == path;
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
    if (videoId == null) return null;
    return Uri.https(host, path, {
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
    final fallback = !enabled && song.isYouTubeMusic && validVideoId(song.youtubeVideoId)
        ? Uri.https('music.youtube.com','/watch',{'v':song.youtubeVideoId})
        : null;
    final link = owned ?? fallback;
    return link == null ? text : '$text\n$link';
  }
}
