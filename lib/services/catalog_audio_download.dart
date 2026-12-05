import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'youtube_public_client.dart';

bool isGoogleAudioUrl(Uri uri) =>
    uri.scheme == 'https' &&
    uri.host.endsWith('.googlevideo.com') &&
    uri.userInfo.isEmpty &&
    !uri.hasPort;

Future<http.Response> _read(http.Client client, Uri uri) {
  final request = http.Request('GET', uri)..followRedirects = false;
  return client
      .send(request)
      .then(http.Response.fromStream)
      .timeout(const Duration(seconds: 8));
}

/// A complete packed-audio playlist with segment URLs rewritten for local use.
Future<({String manifest, List<Uri> segments})> readCatalogPlaylist(
    http.Client client, Uri uri) async {
  if (!isGoogleAudioUrl(uri)) {
    throw const FormatException('Unexpected media host');
  }
  final response = await _read(client, uri);
  final lines = response.body.split('\n').map((line) => line.trim()).toList();
  if (response.statusCode != 200 ||
      lines.firstOrNull != '#EXTM3U' ||
      !lines.contains('#EXT-X-ENDLIST') ||
      lines.any((line) =>
          line.startsWith('#') &&
          (line.contains('URI=') ||
              line.startsWith('#EXT-X-KEY') ||
              line.startsWith('#EXT-X-BYTERANGE') ||
              line.startsWith('#EXT-X-MAP')))) {
    throw const FormatException('Expected a complete packed audio playlist');
  }
  final segments = <Uri>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.isEmpty || line.startsWith('#')) continue;
    final segment = uri.resolve(line);
    if (!isGoogleAudioUrl(segment) || segments.length >= 400) {
      throw const FormatException('Unexpected audio segment');
    }
    lines[i] = 'segment-${segments.length}.aac';
    segments.add(segment);
  }
  if (segments.isEmpty) throw const FormatException('Empty audio playlist');
  return (manifest: '${lines.join('\n')}\n', segments: segments);
}

Stream<Uint8List> readCatalogSegments(
    http.Client client, List<Uri> segments) async* {
  for (var start = 0; start < segments.length; start += 3) {
    final group = await Future.wait(
        segments.skip(start).take(3).map((segment) => _read(client, segment)));
    for (final segment in group) {
      if (segment.statusCode != 200 ||
          segment.bodyBytes.length > 2 * 1024 * 1024) {
        throw const FormatException('Audio segment could not be saved');
      }
      yield segment.bodyBytes;
    }
  }
}

/// Reads packed AAC from a complete, unencrypted YouTube Music audio playlist.
Stream<List<int>> readCatalogAac(String videoId,
    {required bool lowQuality}) async* {
  final audio = await resolveCatalogAudio(videoId, lowQuality: lowQuality);
  final client = http.Client();
  try {
    final playlist = await readCatalogPlaylist(client, audio.uri);
    await for (final segment
        in readCatalogSegments(client, playlist.segments)) {
      yield stripPackedAacMetadata(segment);
    }
  } finally {
    client.close();
  }
}

Uint8List stripPackedAacMetadata(Uint8List bytes) {
  var start = 0;
  // HLS packed AAC segments can begin with an ID3 timestamp tag.
  if (bytes.length >= 10 &&
      bytes[0] == 0x49 &&
      bytes[1] == 0x44 &&
      bytes[2] == 0x33) {
    if (bytes.sublist(6, 10).any((byte) => byte > 127)) {
      throw const FormatException('Invalid ID3 timestamp');
    }
    final size =
        (bytes[6] << 21) | (bytes[7] << 14) | (bytes[8] << 7) | bytes[9];
    start = 10 + size + (bytes[3] == 4 && (bytes[5] & 0x10) != 0 ? 10 : 0);
  }
  if (bytes.length < start + 7 ||
      bytes[start] != 0xff ||
      (bytes[start + 1] & 0xf6) != 0xf0) {
    throw const FormatException('Expected an AAC audio frame');
  }
  return Uint8List.sublistView(bytes, start);
}
