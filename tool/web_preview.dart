import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:soulstream/services/youtube_public_client.dart';

String _audioFormat(bool lowQuality) =>
    lowQuality ? 'worstaudio[ext=webm]' : 'bestaudio[ext=webm]';

typedef PreviewAudio = ({
  Uri url,
  Map<String, String> headers,
  String subtype,
});

Future<PreviewAudio> resolvePreviewAudio(String id,
    {bool lowQuality = false}) async {
  final process = await Process.start('yt-dlp', [
    '--ignore-config',
    '--no-playlist',
    '--quiet',
    '--no-warnings',
    '--socket-timeout',
    '10',
    '-f',
    _audioFormat(lowQuality),
    '--print',
    '%(.{url,http_headers,protocol})j',
    'https://music.youtube.com/watch?v=$id',
  ]);
  final timer = Timer(const Duration(seconds: 15), process.kill);
  try {
    final stderrDone = process.stderr.drain<void>();
    final output = await process.stdout.transform(utf8.decoder).join();
    await stderrDone;
    if (await process.exitCode != 0) {
      throw const HttpException('Unable to resolve YouTube Music audio');
    }
    final metadata = jsonDecode(output) as Map<String, dynamic>;
    final url = Uri.parse(metadata['url'] as String);
    if (metadata['protocol'] != 'https' ||
        url.scheme != 'https' ||
        !url.host.endsWith('.googlevideo.com') ||
        url.hasPort ||
        url.userInfo.isNotEmpty) {
      throw const HttpException('Audio requires the buffered preview');
    }
    return (
      url: url,
      headers: Map<String, String>.from(metadata['http_headers'] as Map),
      subtype: 'webm',
    );
  } finally {
    timer.cancel();
    process.kill();
  }
}

Future<http.StreamedResponse> openPreviewAudio(
  http.Client client,
  PreviewAudio track,
  String? range,
) async {
  final upstream = http.Request('GET', track.url)
    ..followRedirects = false
    ..headers.addAll(track.headers);
  if (range != null) upstream.headers['Range'] = range;
  final media = await client.send(upstream).timeout(const Duration(seconds: 8));
  final partial = media.statusCode == HttpStatus.partialContent &&
      media.headers.containsKey('content-range');
  if (partial || (range == null && media.statusCode == HttpStatus.ok)) {
    return media;
  }
  await media.stream.listen(null).cancel();
  throw HttpException('YouTube stream returned HTTP ${media.statusCode}');
}

Future<Uint8List> loadAudio(String id, {bool lowQuality = false}) async {
  const maxBytes = 24 * 1024 * 1024;
  final process = await Process.start('yt-dlp', [
    '--ignore-config',
    '--no-playlist',
    '--quiet',
    '--no-warnings',
    '--socket-timeout',
    '10',
    '--retries',
    '1',
    '--max-filesize',
    '24M',
    '-f',
    _audioFormat(lowQuality),
    '-o',
    '-',
    'https://music.youtube.com/watch?v=$id',
  ]);
  final timer = Timer(const Duration(seconds: 35), process.kill);
  final stderrDone = process.stderr.drain<void>();
  final bytes = BytesBuilder(copy: false);
  try {
    await for (final chunk in process.stdout) {
      if (bytes.length + chunk.length > maxBytes) {
        throw const HttpException('Track exceeds preview size limit');
      }
      bytes.add(chunk);
    }
    await stderrDone;
    if (await process.exitCode != 0 || bytes.isEmpty) {
      throw const HttpException('YouTube Music audio unavailable');
    }
    return bytes.takeBytes();
  } finally {
    timer.cancel();
    process.kill();
  }
}

void serveAudio(Uint8List audio, HttpRequest request) {
  final response = request.response;
  final range = request.headers.value(HttpHeaders.rangeHeader);
  final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range ?? 'bytes=0-');
  final size = audio.length;
  final first = int.tryParse(match?[1] ?? '');
  final last = int.tryParse(match?[2] ?? '');
  final start = first ?? (size - (last ?? 0)).clamp(0, size);
  final end = first == null ? size - 1 : (last ?? size - 1).clamp(0, size - 1);
  response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
  if (match == null || start >= size || start > end) {
    response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
    response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
    return;
  }
  if (range != null) {
    response.statusCode = HttpStatus.partialContent;
    response.headers
        .set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$size');
  }
  response.headers.contentType = ContentType('audio', 'webm');
  response.contentLength = end - start + 1;
  response.add(Uint8List.sublistView(audio, start, end + 1));
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8765);
  final client = http.Client();
  final resolved = <String, Future<PreviewAudio>>{};
  final tracks = <String, Future<Uint8List>>{};
  stdout.writeln('SoulStream web preview API on http://127.0.0.1:8765');

  Future<void> handle(HttpRequest request) async {
    final response = request.response;
    final origin = request.headers.value('origin');
    final originUri = origin == null ? null : Uri.tryParse(origin);
    if (origin != null &&
        (originUri?.scheme != 'http' ||
            !{'localhost', '127.0.0.1'}.contains(originUri?.host))) {
      response.statusCode = HttpStatus.forbidden;
      await response.close();
      return;
    }
    if (origin != null) {
      response.headers.set('Access-Control-Allow-Origin', origin);
      response.headers.set('Vary', 'Origin');
      response.headers
          .set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
      response.headers.set('Access-Control-Allow-Headers',
          'Range, Content-Type, X-SoulStream-Activity');
      response.headers
          .set('Access-Control-Expose-Headers', 'Accept-Ranges, Content-Range');
    }
    if (request.method == 'OPTIONS') {
      response.statusCode = HttpStatus.noContent;
      await response.close();
      return;
    }
    final aiRequest = request.method == 'POST' &&
        const {
          '/v1/auto-moods/rank',
          '/v1/auto-moods/diagnostics',
          '/v1/auto-moods/search',
          '/v1/auto-moods/chat',
        }
            .contains(request.uri.path);
    if (request.method != 'GET' && !aiRequest) {
      response.statusCode = HttpStatus.methodNotAllowed;
      await response.close();
      return;
    }

    try {
      if (aiRequest) {
        final body = BytesBuilder(copy: false);
        await for (final chunk in request) {
          if (body.length + chunk.length > 48 * 1024) {
            response.statusCode = HttpStatus.requestEntityTooLarge;
            return;
          }
          body.add(chunk);
        }
        final activity = request.headers.value('x-soulstream-activity');
        final outbound = http.Request(
          'POST',
          Uri.https(
            'soulstream-auto-moods-api.onrender.com',
            request.uri.path,
            request.uri.path.endsWith('/rank') &&
                    request.uri.queryParameters['copy'] == '1'
                ? {'copy': '1'}
                : null,
          ),
        )
          ..followRedirects = false
          ..headers.addAll({
            'content-type': 'application/json',
            if (activity == '1') 'x-soulstream-activity': '1',
          })
          ..bodyBytes = body.takeBytes();
        final upstream = await client
            .send(outbound)
            .then(http.Response.fromStream)
            .timeout(const Duration(seconds: 9));
        response.statusCode = upstream.statusCode;
        response.headers.contentType = ContentType.json;
        response.add(upstream.bodyBytes);
        return;
      }
      switch (request.uri.path) {
        case '/next':
          final id = request.uri.queryParameters['id'] ?? '';
          if (!RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(id)) {
            response.statusCode = HttpStatus.badRequest;
            break;
          }
          final result = await getYouTubeMusicNextMix(id);
          response.statusCode = result.statusCode;
          response.headers.contentType = ContentType.json;
          response.add(result.bodyBytes);
          break;
        case '/browse':
          final id = request.uri.queryParameters['id'] ?? '';
          final params = request.uri.queryParameters['params'];
          if (!RegExp(r'^(?:VL[A-Za-z0-9_-]{10,100}|FEmusic_(?:home|charts|moods_and_genres(?:_category)?))$')
                  .hasMatch(id) ||
              (params != null && params.length > 300)) {
            response.statusCode = HttpStatus.badRequest;
            break;
          }
          final result = await browseYouTubeMusic(id, params: params);
          response.statusCode = result.statusCode;
          response.headers.contentType = ContentType.json;
          response.add(result.bodyBytes);
          break;
        case '/catalog':
          final query = request.uri.queryParameters['q']?.trim() ?? '';
          if (query.isEmpty || query.length > 250) {
            response.statusCode = HttpStatus.badRequest;
            break;
          }
          final result = await searchYouTubeMusic(query,
              playlists: request.uri.queryParameters['playlists'] == '1');
          response.statusCode = result.statusCode;
          response.headers.contentType = ContentType.json;
          response.add(result.bodyBytes);
          break;
        case '/audio':
          final id = request.uri.queryParameters['id'] ?? '';
          if (!RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(id)) {
            response.statusCode = HttpStatus.badRequest;
            break;
          }
          final lowQuality = request.uri.queryParameters['quality'] == 'low';
          final key = lowQuality ? 'low:$id' : id;
          http.StreamedResponse? media;
          var subtype = 'webm';
          if (!tracks.containsKey(key)) {
            if (!resolved.containsKey(key) && resolved.length >= 12) {
              resolved.remove(resolved.keys.first);
            }
            for (final fallback in [false, true]) {
              final resolution = resolved.putIfAbsent(key, () async {
                if (!fallback) {
                  final format =
                      await resolveYouTubeFormat(id, lowQuality: lowQuality);
                  if (format.uri.scheme != 'https' ||
                      !format.uri.host.endsWith('.googlevideo.com') ||
                      format.uri.userInfo.isNotEmpty) {
                    throw const HttpException('Unexpected audio URL');
                  }
                  return (
                    url: format.uri,
                    headers: const <String, String>{},
                    subtype:
                        (format.codec == 'opus' || format.codec == 'vorbis')
                            ? 'webm'
                            : 'mp4',
                  );
                }
                return resolvePreviewAudio(id, lowQuality: lowQuality);
              });
              try {
                final track = await resolution;
                media = await openPreviewAudio(client, track,
                    request.headers.value(HttpHeaders.rangeHeader));
                subtype = track.subtype;
                break;
              } catch (_) {
                if (identical(resolved[key], resolution)) resolved.remove(key);
              }
            }
          }
          if (media != null) {
            response.statusCode = media.statusCode;
            response.headers.contentType = ContentType('audio', subtype);
            response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
            final range = media.headers['content-range'];
            if (range != null) {
              response.headers.set(HttpHeaders.contentRangeHeader, range);
            }
            if (media.contentLength != null) {
              response.contentLength = media.contentLength!;
            }
            await response.addStream(media.stream);
            break;
          }
          if (!tracks.containsKey(key) && tracks.length >= 3) {
            tracks.remove(tracks.keys.first);
          }
          final loading = tracks.putIfAbsent(
              key, () => loadAudio(id, lowQuality: lowQuality));
          try {
            serveAudio(await loading, request);
          } catch (_) {
            if (identical(tracks[key], loading)) tracks.remove(key);
            rethrow;
          }
          break;
        case '/art':
          final art = Uri.tryParse(request.uri.queryParameters['url'] ?? '');
          if (art == null ||
              art.scheme != 'https' ||
              !{
                'yt3.googleusercontent.com',
                'lh3.googleusercontent.com',
                'i.ytimg.com',
                'yt3.ggpht.com'
              }.contains(art.host) ||
              art.hasPort ||
              art.userInfo.isNotEmpty) {
            response.statusCode = HttpStatus.badRequest;
            break;
          }
          final image = await client
              .send(http.Request('GET', art)..followRedirects = false);
          response.statusCode = image.statusCode;
          response.headers.set('Content-Type',
              image.headers['content-type'] ?? 'application/octet-stream');
          if (image.statusCode == 200) {
            response.headers.set('Cache-Control', 'public, max-age=3600');
          }
          await response.addStream(image.stream);
          break;
        default:
          response.statusCode = HttpStatus.notFound;
      }
    } catch (_) {
      try {
        response.statusCode = HttpStatus.badGateway;
      } on StateError {
        // A disconnected client may already have received response headers.
      }
    } finally {
      try {
        await response.close();
      } on IOException {
        // The listener may seek or switch tracks mid-response.
      }
    }
  }

  await for (final request in server) {
    unawaited(handle(request));
  }
}
