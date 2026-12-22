import 'dart:typed_data';

import 'package:http/http.dart' as http;

typedef LosslessGeometry = ({String codec, int bitDepth, int rate, int channels});

/// Accept only native FLAC or uncompressed WAV header geometry. A provider's
/// label alone is not evidence of lossless format or precision.
LosslessGeometry? readLosslessHeader(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  if (bytes.length >= 42 && data.getUint32(0) == 0x664c6143 &&
      (bytes[4] & 127) == 0 && (bytes[5] << 16 | bytes[6] << 8 | bytes[7]) == 34) {
    final high = data.getUint32(18);
    return (
      codec: 'FLAC',
      bitDepth: ((high >> 4) & 31) + 1,
      rate: high >> 12,
      channels: ((high >> 9) & 7) + 1,
    );
  }
  if (bytes.length >= 12 && data.getUint32(0) == 0x52494646 &&
      data.getUint32(8) == 0x57415645) {
    for (var at = 12, chunks = 0; at + 8 <= bytes.length && chunks < 64; chunks++) {
      final size = data.getUint32(at + 4, Endian.little);
      if (data.getUint32(at) == 0x666d7420 && size >= 16 && at + 24 <= bytes.length) {
        if (data.getUint16(at + 8, Endian.little) != 1) return null;
        return (
          codec: 'WAV',
          bitDepth: data.getUint16(at + 22, Endian.little),
          rate: data.getUint32(at + 12, Endian.little),
          channels: data.getUint16(at + 10, Endian.little),
        );
      }
      at += 8 + size + (size & 1);
    }
  }
  return null;
}

/// Read at most a small prefix; never follow redirects or accept a server
/// that ignores Range. Nothing is persisted or downloaded beyond the probe.
Future<LosslessGeometry?> probeLosslessHeader(Uri uri) async {
  if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasFragment) return null;
  final client = http.Client();
  try {
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['Range'] = 'bytes=0-65535'
      ..headers['Accept-Encoding'] = 'identity';
    Future<LosslessGeometry?> read() async {
      final response = await client.send(request);
      final range = RegExp(r'^bytes 0-([0-9]+)/(?:[0-9]+|\*)$')
          .firstMatch(response.headers['content-range'] ?? '');
      if (response.statusCode != 206 || range == null ||
          (int.tryParse(range[1]!) ?? 65536) >= 65536) return null;
      final prefix = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (prefix.length + chunk.length > 65536) return null;
        prefix.add(chunk);
        final geometry = readLosslessHeader(prefix.toBytes());
        if (geometry != null) return geometry;
      }
      return null;
    }
    return await read().timeout(const Duration(seconds: 4));
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}
