import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'youtube_public_client.dart';

bool isGoogleAudioUrl(Uri uri) =>
    uri.scheme == 'https' &&
    uri.host.endsWith('.googlevideo.com') &&
    uri.userInfo.isEmpty &&
    !uri.hasPort;

/// Reads packed AAC from a complete, unencrypted YouTube Music audio playlist.
Stream<List<int>> readCatalogAac(String videoId,
    {required bool lowQuality}) async* {
  final audio = await resolveCatalogAudio(videoId, lowQuality: lowQuality);
  if (!isGoogleAudioUrl(audio.uri)) {
    throw const FormatException('Unexpected media host');
  }
  final client = http.Client();
  try {
    Future<http.Response> read(Uri uri) async {
      final request = http.Request('GET', uri)..followRedirects = false;
      return client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 8));
    }

    final response = await read(audio.uri);
    final lines = response.body.split('\n').map((line) => line.trim()).toList();
    if (response.statusCode != 200 ||
        lines.firstOrNull != '#EXTM3U' ||
        !lines.contains('#EXT-X-ENDLIST') ||
        lines.any((line) =>
            line.startsWith('#EXT-X-KEY') ||
            line.startsWith('#EXT-X-BYTERANGE') ||
            line.startsWith('#EXT-X-MAP'))) {
      throw const FormatException('Expected a complete packed audio playlist');
    }
    final segments = lines
        .where((line) => line.isNotEmpty && !line.startsWith('#'))
        .map(audio.uri.resolve)
        .toList(growable: false);
    if (segments.isEmpty ||
        segments.length > 400 ||
        !segments.every(isGoogleAudioUrl)) {
      throw const FormatException('Unexpected audio segments');
    }
    for (var start = 0; start < segments.length; start += 3) {
      final group = await Future.wait(segments.skip(start).take(3).map(read));
      for (final segment in group) {
        if (segment.statusCode != 200 ||
            segment.bodyBytes.length > 2 * 1024 * 1024) {
          throw const FormatException('Audio segment could not be saved');
        }
        yield stripPackedAacMetadata(segment.bodyBytes);
      }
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
