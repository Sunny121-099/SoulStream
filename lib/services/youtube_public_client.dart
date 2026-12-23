import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'youtube_catalog_auth_stub.dart'
    if (dart.library.ui) 'youtube_music_auth.dart';

String? _catalogVisitor;

// YouTube reports the track's measured loudness relative to its target.
final _trackGain = <String, double>{};
double? normalizationGain(String videoId) => _trackGain[videoId];

Future<http.Response> searchYouTubeMusic(String query,
        {bool playlists = false}) =>
    _catalogRequest('search', {
      'query': query,
      'params': playlists
          ? 'EgWKAQIoAWoMEA4QChADEAQQCRAF'
          : 'EgWKAQIIAWoMEA4QChADEAQQCRAF',
    });

Future<http.Response> browseYouTubeMusic(String browseId,
        {String? params, Map<String, String>? sessionHeaders}) =>
    _catalogRequest('browse', {
      'browseId': browseId,
      if (params != null) 'params': params,
    }, sessionHeaders: sessionHeaders);

Future<http.Response> postYouTubeMusic(
        String endpoint, Map<String, Object?> fields,
        {Map<String, String>? sessionHeaders}) =>
    _catalogRequest(endpoint, fields, sessionHeaders: sessionHeaders);

Future<http.Response> getYouTubeMusicSearchSuggestions(String input) =>
    _catalogRequest('music/get_search_suggestions', {'input': input});

Future<http.Response> getYouTubeMusicNextMix(String videoId) =>
    _catalogRequest('next', {
      'videoId': videoId,
      'playlistId': 'RDAMVM$videoId',
      'isAudioOnly': true,
    });

Future<http.Response> browseTimedLyrics(String browseId) =>
    _catalogRequest('browse', {'browseId': browseId}, timedLyrics: true);

Future<http.Response> _catalogRequest(
    String endpoint, Map<String, Object?> fields,
    {bool timedLyrics = false, Map<String, String>? sessionHeaders}) async {
  final catalogHeaders = sessionHeaders ?? await youtubeMusicCatalogHeaders();
  final date = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  final response = await http
      .post(
        Uri.https('music.youtube.com', '/youtubei/v1/$endpoint'),
        headers: {
          'Content-Type': 'application/json',
          'Origin': 'https://music.youtube.com',
          ...catalogHeaders,
        },
        body: jsonEncode({
          'context': {
            'client': {
              'clientName': timedLyrics ? 'ANDROID_MUSIC' : 'WEB_REMIX',
              'clientVersion': timedLyrics ? '7.21.50' : '1.${date.replaceAll('-', '')}.01.00',
              'gl': 'IN',
              'hl': 'en',
            },
          },
          ...fields,
        }),
      )
      .timeout(const Duration(seconds: 10));
  if (response.statusCode == 200) {
    try {
      final visitor =
          jsonDecode(response.body)['responseContext']?['visitorData'];
      if (visitor is String && visitor.isNotEmpty) _catalogVisitor = visitor;
    } on FormatException {
      // Catalog parsing reports an invalid response to the caller.
    }
  }
  return response;
}

typedef ResolvedAudio = ({Uri uri, int? bitrate, String? codec});

Future<Uri> resolveYouTubeAudio(String videoId) async =>
    (await resolveYouTubeFormat(videoId)).uri;

typedef _AudioCacheEntry = ({DateTime created, Future<ResolvedAudio> result});

final _directAudio = <(String, bool), _AudioCacheEntry>{};
final _catalogAudio = <(String, bool), _AudioCacheEntry>{};

void forgetYouTubeFormat(String videoId, {required bool lowQuality}) {
  _directAudio.remove((videoId, lowQuality));
  _catalogAudio.remove((videoId, lowQuality));
}

Future<ResolvedAudio> _cachedAudio(
  Map<(String, bool), _AudioCacheEntry> cache,
  String videoId,
  bool lowQuality,
  Future<ResolvedAudio> Function() resolve,
) {
  final key = (videoId, lowQuality);
  final now = DateTime.now();
  final cached = cache[key];
  if (cached != null &&
      now.difference(cached.created) < const Duration(minutes: 3)) {
    return cached.result;
  }
  if (cache.length >= 16) cache.remove(cache.keys.first);
  final result = resolve();
  cache[key] = (created: now, result: result);
  unawaited(result.then<void>((_) {}, onError: (Object _) {
    if (identical(cache[key]?.result, result)) cache.remove(key);
  }));
  return result;
}

Future<ResolvedAudio> resolveYouTubeFormat(String videoId,
        {bool lowQuality = false}) =>
    _cachedAudio(_directAudio, videoId, lowQuality,
        () => _resolveDirectAudio(videoId, lowQuality: lowQuality));

/// Direct alternatives for a deliberate one-song quality request. Use the
/// same existing manifest route; no extra endpoints or access-control bypass.
Future<List<ResolvedAudio>> resolveYouTubeUpgradeFormats(String videoId,
    {required int originalBitrate}) async {
  final youtube = YoutubeExplode();
  try {
    final manifest = await youtube.videos.streamsClient
        .getManifest(videoId, requireWatchPage: false)
        .timeout(const Duration(seconds: 8));
    return rankQualityUpgradeFormats(manifest.audioOnly.map((audio) => (
      uri: audio.url,
      bitrate: audio.bitrate.bitsPerSecond,
      codec: audio.audioCodec,
    )), originalBitrate: originalBitrate);
  } finally {
    youtube.close();
  }
}

/// Metadata only, never proof of a playable or higher-quality stream.
/// Native preparation still verifies actual codec, bitrate and waveform.
List<ResolvedAudio> rankQualityUpgradeFormats(
    Iterable<ResolvedAudio> formats, {required int originalBitrate}) {
  final candidates = formats.where((audio) {
    final codec = audio.codec?.toLowerCase() ?? '';
    final uri = audio.uri;
    return (codec == 'opus' || codec == 'aac' || codec.startsWith('mp4a')) &&
        (audio.bitrate ?? 0) > originalBitrate * 1.05 &&
        uri.scheme == 'https' && uri.host.endsWith('.googlevideo.com') &&
        uri.userInfo.isEmpty && !uri.hasFragment;
  }).toList()..sort((a, b) => b.bitrate!.compareTo(a.bitrate!));
  final seen = <Uri>{};
  final unique = candidates.where((audio) => seen.add(audio.uri)).toList();
  if (unique.length < 2) return unique;
  // If the best direct format fails, prefer a different supported codec
  // rather than a near-identical alternative that may fail the same way.
  bool opus(ResolvedAudio audio) => audio.codec?.toLowerCase() == 'opus';
  final alternative = unique.skip(1).where(
      (audio) => opus(audio) != opus(unique.first)).firstOrNull;
  return [unique.first, alternative ?? unique[1]];
}

Future<ResolvedAudio> _resolveDirectAudio(String videoId,
    {required bool lowQuality}) async {
  final youtube = YoutubeExplode();
  try {
    final manifest = await youtube.videos.streamsClient
        .getManifest(videoId, requireWatchPage: false)
        .timeout(const Duration(seconds: 8));
    final audio = lowQuality
        ? manifest.audioOnly.reduce((a, b) =>
            a.bitrate.bitsPerSecond <= b.bitrate.bitsPerSecond ? a : b)
        : manifest.audioOnly.withHighestBitrate();
    return (
      uri: audio.url,
      bitrate: audio.bitrate.bitsPerSecond,
      codec: audio.audioCodec
    );
  } finally {
    youtube.close();
  }
}

Future<http.Response> _readPlaylist(http.Client client, Uri uri) async {
  Future<http.Response> request() =>
      client.get(uri).timeout(const Duration(seconds: 8));
  try {
    return await request();
  } on TimeoutException {
    return request();
  } on http.ClientException {
    return request();
  }
}

/// Resolves a public catalog track using the same player client as the web
/// preview's yt-dlp fallback. The catalog supplies the anonymous visitor ID.
Future<ResolvedAudio> resolveCatalogAudio(String videoId,
        {bool lowQuality = false}) =>
    _cachedAudio(_catalogAudio, videoId, lowQuality,
        () => _fetchCatalogAudio(videoId, lowQuality: lowQuality));

Future<ResolvedAudio> _fetchCatalogAudio(String videoId,
    {bool lowQuality = false}) async {
  const userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';
  const playerHost = 'www.youtube.com';
  final client = http.Client();
  try {
    Future<Map<String, dynamic>> requestPlayer(String? visitor) async {
      final response = await client
          .post(
            Uri.https(
                playerHost, '/youtubei/v1/player', {'prettyPrint': 'false'}),
            headers: {
              'Content-Type': 'application/json',
              'Origin': 'https://$playerHost',
              'User-Agent': userAgent,
              'X-YouTube-Client-Name': '101',
              'X-YouTube-Client-Version': '1.02',
              if (visitor != null) 'X-Goog-Visitor-Id': visitor,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'VISIONOS',
                  'clientVersion': '1.02',
                  'deviceMake': 'Apple',
                  'deviceModel': 'RealityDevice17,1',
                  'userAgent': userAgent,
                  'osName': 'visionOS',
                  'osVersion': '26.5.23O471',
                  'hl': 'en',
                  'timeZone': 'UTC',
                  'utcOffsetMinutes': 0,
                },
              },
              'videoId': videoId,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw StateError('YouTube player returned HTTP ${response.statusCode}');
      }
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    Future<void> refreshVisitor() async {
      try {
        await browseYouTubeMusic('FEmusic_home');
      } catch (_) {}
      if (_catalogVisitor == null) {
        try {
          await searchYouTubeMusic(videoId);
        } catch (_) {
          // A saved song can still be opened before the catalog is available.
        }
      }
    }

    if (_catalogVisitor == null) {
      await refreshVisitor();
    }
    var player = await requestPlayer(_catalogVisitor);
    if (player['playabilityStatus']?['status'] != 'OK') {
      _catalogVisitor = null;
      await refreshVisitor();
      if (_catalogVisitor != null) {
        player = await requestPlayer(_catalogVisitor);
      }
    }
    if (player['playabilityStatus']?['status'] != 'OK') {
      throw StateError('Track is unavailable right now');
    }

    final measured = player['playerConfig']?['audioConfig']?['loudnessDb'];
    if (measured is num && measured.isFinite) {
      if (_trackGain.length >= 128) _trackGain.remove(_trackGain.keys.first);
      _trackGain[videoId] = (-measured.toDouble()).clamp(-12.0, 0.0);
    }
    final rawManifest = player['streamingData']?['hlsManifestUrl'];
    final master = rawManifest is String ? Uri.tryParse(rawManifest) : null;
    if (master != null &&
        master.scheme == 'https' &&
        master.host.endsWith('.googlevideo.com')) {
      final manifest = await _readPlaylist(client, master);
      if (manifest.statusCode == 200) {
        final audio = manifest.body.split('\n').where((line) =>
            line.startsWith('#EXT-X-MEDIA:') &&
            RegExp(r'(?:^|[:,])TYPE=AUDIO(?:,|$)').hasMatch(line));
        final formats = player['streamingData']?['adaptiveFormats'];
        final audioFormats = <int, ({int? bitrate, String? codec})>{};
        if (formats is List) {
          for (final format in formats.whereType<Map>()) {
            final tag = format['itag'];
            final mime = format['mimeType'];
            if (tag is! int || mime is! String || !mime.startsWith('audio/')) {
              continue;
            }
            audioFormats[tag] = (
              bitrate: (format['averageBitrate'] ?? format['bitrate']) as int?,
              codec: RegExp(r'codecs="([^"]+)"').firstMatch(mime)?.group(1),
            );
          }
        }
        final candidates = <({ResolvedAudio audio, bool preferred})>[];
        for (final line in audio) {
          final path =
              RegExp(r'(?:^|[:,])URI="([^"]+)"').firstMatch(line)?.group(1);
          if (path == null) continue;
          final playlist = master.resolve(path);
          if (playlist.scheme != 'https' ||
              !playlist.host.endsWith('.googlevideo.com')) {
            continue;
          }
          final segments = playlist.pathSegments;
          final metadataIndex = segments.indexOf('sgoap') + 1;
          final metadata = metadataIndex > 0 && metadataIndex < segments.length
              ? segments[metadataIndex]
              : '';
          final tag = int.tryParse(
              RegExp(r'(?:^|;)itag=(\d+)').firstMatch(metadata)?.group(1) ??
                  '');
          final format = audioFormats[tag];
          candidates.add((
            audio: (
              uri: playlist,
              bitrate: format?.bitrate,
              codec: format?.codec
            ),
            preferred: line.contains('DEFAULT=YES'),
          ));
        }
        candidates.sort((a, b) {
          if (lowQuality) {
            return (a.audio.bitrate ?? 1 << 30)
                .compareTo(b.audio.bitrate ?? 1 << 30);
          }
          if (a.preferred != b.preferred) return a.preferred ? -1 : 1;
          return (b.audio.bitrate ?? 0).compareTo(a.audio.bitrate ?? 0);
        });
        for (final candidate in candidates) {
          try {
            final media = await _readPlaylist(client, candidate.audio.uri);
            if (media.statusCode == 200 && media.body.contains('#EXTINF:')) {
              return candidate.audio;
            }
          } on TimeoutException {
            continue;
          } on http.ClientException {
            continue;
          }
        }
      }
    }
    final formats = player['streamingData']?['adaptiveFormats'];
    if (formats is List) {
      final direct = <ResolvedAudio>[];
      for (final format in formats.whereType<Map>()) {
        final mime = format['mimeType'];
        final rawUrl = format['url'];
        if (mime is! String ||
            !mime.startsWith('audio/') ||
            rawUrl is! String) {
          continue;
        }
        final uri = Uri.tryParse(rawUrl);
        if (uri == null ||
            uri.scheme != 'https' ||
            !uri.host.endsWith('.googlevideo.com')) {
          continue;
        }
        direct.add((
          uri: uri,
          bitrate: (format['averageBitrate'] ?? format['bitrate']) as int?,
          codec: RegExp(r'codecs="([^"]+)"').firstMatch(mime)?.group(1),
        ));
      }
      if (direct.isNotEmpty) {
        direct.sort((a, b) => lowQuality
            ? (a.bitrate ?? 1 << 30).compareTo(b.bitrate ?? 1 << 30)
            : (b.bitrate ?? 0).compareTo(a.bitrate ?? 0));
        return direct.first;
      }
    }
    throw StateError('YouTube did not provide a reachable audio format');
  } finally {
    client.close();
  }
}
