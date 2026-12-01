import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:soulstream/services/youtube_public_client.dart';

Future<void> serveAudio(http.Client client, Uri url, HttpRequest request) async {
  final response = request.response;
  final range = request.headers.value('Range');
  final match = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(range ?? 'bytes=0-');
  if (match == null) {
    response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
    return;
  }
  final start = int.parse(match[1]!);
  var cursor = start;
  var end = int.tryParse(match[2]!);
  do {
    var last = cursor + 1048575;
    if (end != null && last > end) last = end;
    final upstream = http.Request('GET', url)
      ..headers['Range'] = 'bytes=$cursor-$last';
    final part = await client.send(upstream).timeout(const Duration(seconds: 15));
    final span = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$')
        .firstMatch(part.headers['content-range'] ?? '');
    if (part.statusCode != 206 || span == null || int.parse(span[1]!) != cursor) {
      await part.stream.drain<void>();
      throw HttpException('Invalid upstream audio range (${part.statusCode})');
    }
    final total = int.parse(span[3]!);
    final actualEnd = int.parse(span[2]!);
    if (actualEnd < cursor || actualEnd > last) throw HttpException('Invalid segment length');
    if (cursor == start) {
      if (end == null || end >= total) end = total - 1;
      response.statusCode = range == null ? 200 : 206;
      response.headers.set('Accept-Ranges', 'bytes');
      response.headers.set('Content-Type', part.headers['content-type']!);
      if (range != null) response.headers.set('Content-Range', 'bytes $start-$end/$total');
      response.contentLength = end - start + 1;
    }
    await response.addStream(part.stream);
    cursor = actualEnd + 1;
  } while (cursor <= end!);
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8765);
  final client = http.Client();
  final streams = <String, (Uri, DateTime)>{};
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
      response.headers.set('Access-Control-Allow-Methods', 'GET, OPTIONS');
      response.headers.set('Access-Control-Allow-Headers', 'Range');
      response.headers.set(
        'Access-Control-Expose-Headers', 'Accept-Ranges, Content-Range');
    }
    if (request.method == 'OPTIONS') {
      response.statusCode = HttpStatus.noContent;
      await response.close();
      return;
    }
    if (request.method != 'GET') {
      response.statusCode = HttpStatus.methodNotAllowed;
      await response.close();
      return;
    }

    try {
      switch (request.uri.path) {
        case '/catalog':
          final query = request.uri.queryParameters['q']?.trim() ?? '';
          if (query.isEmpty || query.length > 250) {
            response.statusCode = HttpStatus.badRequest;
            break;
          }
          final result = await searchYouTubeMusic(query);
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
          final cached = streams[id];
          final now = DateTime.now();
          final url = cached != null && now.isBefore(cached.$2)
              ? cached.$1
              : await resolveYouTubeAudio(id);
          if (cached == null || now.isAfter(cached.$2)) {
            if (streams.length >= 32) streams.remove(streams.keys.first);
            streams[id] = (url, now.add(const Duration(minutes: 20)));
          }
          try {
            await serveAudio(client, url, request);
          } catch (_) {
            streams.remove(id);
            rethrow;
          }
          break;
        case '/art':
          final art = Uri.tryParse(request.uri.queryParameters['url'] ?? '');
          if (art == null || art.scheme != 'https' ||
              !{'yt3.googleusercontent.com', 'lh3.googleusercontent.com', 'i.ytimg.com', 'yt3.ggpht.com'}.contains(art.host) ||
              art.hasPort || art.userInfo.isNotEmpty) {
            response.statusCode = HttpStatus.badRequest;
            break;
          }
          final image = await client.send(http.Request('GET', art)..followRedirects = false);
          response.statusCode = image.statusCode;
          response.headers.set('Content-Type', image.headers['content-type'] ?? 'application/octet-stream');
          if (image.statusCode == 200) response.headers.set('Cache-Control', 'public, max-age=3600');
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
