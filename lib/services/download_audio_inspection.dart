import 'dart:io';
import 'dart:typed_data';

/// Information read from the saved file, never inferred from a provider label.
/// A valid lossless container does not attest that the original master was
/// lossless. This is a bounded structural check, not a full decoder or a
/// spectral provenance test.
class DownloadAudioInspection {
  const DownloadAudioInspection({
    required this.codec,
    this.bitDepth,
    this.sampleRate,
    this.duration,
    this.bitrate,
    this.possiblePadding = false,
  });

  final String codec;
  final int? bitDepth;
  final int? sampleRate;
  final Duration? duration;
  final int? bitrate;
  final bool possiblePadding;

  bool get lossless => const {'FLAC', 'WAV', 'ALAC'}.contains(codec);

  String get label => [
    codec,
    if (bitDepth != null) '$bitDepth-bit',
    if (sampleRate != null) '${sampleRate! / 1000} kHz',
    if (bitrate != null) '${(bitrate! / 1000).round()} kbps avg'
      else 'Bitrate unverified',
    if (lossless) 'Master unverified',
  ].join(' · ');

  String get warning => possiblePadding
      ? 'Possible 16-bit padding (sampled PCM); original quality unverified.'
      : '';
}

bool _magic(List<int> data, String value, [int offset = 0]) =>
    data.length >= offset + value.length &&
    List.generate(value.length, (i) => data[offset + i] == value.codeUnitAt(i))
        .every((matches) => matches);

/// Reads only bounded headers, plus small samples of uncompressed PCM.
/// Rejects contradictory or malformed lossless files before publication.
Future<DownloadAudioInspection?> inspectDownloadedAudio(
  File file,
  String extension,
) async {
  final input = await file.open();
  try {
    final length = await input.length();
    Future<Uint8List> readAt(int offset, int count) async {
      if (offset < 0 || offset + count > length) {
        throw const FormatException('Truncated audio');
      }
      await input.setPosition(offset);
      final bytes = await input.read(count);
      if (bytes.length != count) throw const FormatException('Truncated audio');
      return bytes;
    }

    if (length < 4) return null;
    final header = await readAt(0, length < 12 ? length : 12);
    if (extension == 'flac') {
      if (!_magic(header, 'fLaC')) return null;
      var offset = 4;
      DownloadAudioInspection? result;
      for (var block = 0; block < 128; block++) {
        final h = await readAt(offset, 4);
        final size = (h[1] << 16) | (h[2] << 8) | h[3];
        final type = h[0] & 127;
        if (offset + 4 + size > length) return null;
        if (block == 0) {
          if (type != 0 || size != 34) return null;
          final info = await readAt(offset + 4, 34);
          final minBlock = (info[0] << 8) | info[1];
          final maxBlock = (info[2] << 8) | info[3];
          final rate = (info[10] << 12) | (info[11] << 4) | (info[12] >> 4);
          final bits = (((info[12] & 1) << 4) | (info[13] >> 4)) + 1;
          final samples = ((info[13] & 15) << 32) |
              (info[14] << 24) | (info[15] << 16) | (info[16] << 8) | info[17];
          if (minBlock < 16 || maxBlock < minBlock ||
              rate <= 0 || rate > 655350 || bits < 4 || bits > 32) {
            return null;
          }
          result = DownloadAudioInspection(
            codec: 'FLAC',
            bitDepth: bits,
            sampleRate: rate,
            duration: samples == 0 ? null :
                Duration(microseconds: (samples * 1000000 / rate).round()),
          );
        } else if (type == 0 || type == 127) {
          return null;
        }
        offset += 4 + size;
        if ((h[0] & 128) != 0) {
          // The first frame sync follows the final metadata block. A metadata
          // header alone (or a tiny fake FLAC) is not a playable file.
          final frame = await readAt(offset, 6);
          if (frame[0] != 0xff || (frame[1] & 0xfe) != 0xf8 || result == null) {
            return null;
          }
          final micros = result.duration?.inMicroseconds ?? 0;
          return DownloadAudioInspection(
            codec: result.codec,
            bitDepth: result.bitDepth,
            sampleRate: result.sampleRate,
            duration: result.duration,
            bitrate: micros > 0 ? ((length - offset) * 8000000 / micros).round() : null,
          );
        }
      }
      return null;
    }

    if (extension == 'wav') {
      if (!_magic(header, 'RIFF') || !_magic(header, 'WAVE', 8)) return null;
      final riffSize = ByteData.sublistView(header).getUint32(4, Endian.little);
      if (riffSize + 8 > length || riffSize < 36) return null;
      final end = riffSize + 8;
      var offset = 12;
      int? rate, bits, channels, align, physicalBits, pcmType;
      int? dataOffset, dataLength;
      for (var chunk = 0; chunk < 128 && offset + 8 <= end; chunk++) {
        final h = await readAt(offset, 8);
        final size = ByteData.sublistView(h).getUint32(4, Endian.little);
        final start = offset + 8;
        if (start + size > end) return null;
        if (_magic(h, 'fmt ')) {
          if (size < 16 || rate != null) return null;
          final fmt = ByteData.sublistView(await readAt(start, size < 40 ? size : 40));
          pcmType = fmt.getUint16(0, Endian.little);
          channels = fmt.getUint16(2, Endian.little);
          rate = fmt.getUint32(4, Endian.little);
          align = fmt.getUint16(12, Endian.little);
          physicalBits = fmt.getUint16(14, Endian.little);
          bits = physicalBits;
          if (pcmType == 0xfffe) {
            if (size < 40 || fmt.getUint16(16, Endian.little) < 22) return null;
            // PCM / IEEE float extensible GUID, not a compressed WAVE codec.
            const tail = [0, 0, 0x10, 0, 0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71];
            if (!List.generate(12, (i) => fmt.getUint8(28 + i) == tail[i])
                .every((v) => v)) return null;
            pcmType = fmt.getUint32(24, Endian.little);
            bits = fmt.getUint16(18, Endian.little);
          }
          if (pcmType != 1 && pcmType != 3 ||
              channels <= 0 || channels > 32 || rate <= 0 ||
              rate > 768000 || !const {8, 16, 24, 32, 64}.contains(physicalBits) ||
              bits <= 0 || bits > physicalBits ||
              align != channels * (physicalBits ~/ 8) ||
              (pcmType == 3 && !const {32, 64}.contains(physicalBits))) {
            return null;
          }
        } else if (_magic(h, 'data')) {
          if (dataOffset != null || size == 0) return null;
          dataOffset = start;
          dataLength = size;
        }
        if (rate != null && dataLength != null) break;
        offset = start + size + (size & 1);
      }
      if (rate == null || align == null || dataOffset == null ||
          dataLength == null || dataLength % align != 0) return null;
      final frames = dataLength ~/ align;
      var padded = false;
      // A very conservative indicator, not a mastering verdict. At most
      // 3 * 4096 samples (spread over the file), and only nonzero PCM.
      if (pcmType == 1 && physicalBits == 24 && bits == 24 && frames >= 2048) {
        final window = frames < 1024 ? frames : 1024;
        var nonZero = 0;
        var lowNonZero = false;
        for (final first in {0, (frames - window) ~/ 2, frames - window}) {
          final sample = await readAt(dataOffset + first * align, window * align);
          for (var at = 0; at + 2 < sample.length; at += 3) {
            if (sample[at] != 0) lowNonZero = true;
            if (sample[at + 1] != 0 || sample[at + 2] != 0) nonZero++;
          }
        }
        padded = !lowNonZero && nonZero >= 2048;
      }
      return DownloadAudioInspection(
        codec: 'WAV',
        bitDepth: bits,
        sampleRate: rate,
        duration: Duration(microseconds: (frames * 1000000 / rate).round()),
        bitrate: rate * align * 8,
        possiblePadding: padded,
      );
    }

    if (extension == 'm4a') {
      if (!_magic(header, 'ftyp', 4)) return null;
      // Inspect MP4 audio sample entries; ftyp alone cannot distinguish AAC
      // from ALAC or encrypted/unsupported media. Walk just the media paths
      // and skip sample tables/payload by offset (moov can follow mdat).
      var inspected = 0;
      final codecs = <String>{};
      final durations = <Duration>[];
      int? alacDepth, alacRate;
      var payloadBytes = 0;
      Future<void> boxes(int start, int end, String parent, int depth) async {
        if (depth > 6) throw const FormatException('MP4 nesting');
        while (start + 8 <= end) {
          if (++inspected > 1024) throw const FormatException('MP4 too many boxes');
          final h = ByteData.sublistView(await readAt(start, 8));
          var size = h.getUint32(0);
          final type = String.fromCharCodes(List.generate(4, (i) => h.getUint8(4 + i)));
          var prefix = 8;
          if (size == 1) {
            final big = ByteData.sublistView(await readAt(start + 8, 8));
            size = big.getUint64(0);
            prefix = 16;
          } else if (size == 0) {
            size = end - start;
          }
          if (size < prefix || start + size > end) throw const FormatException('MP4 box');
          final body = start + prefix;
          final next = start + size;
          if (type == 'mdat' && parent.isEmpty) payloadBytes += next - body;
          if (type == 'mdhd' && parent == 'mdia') {
            if (body + 20 > next) throw const FormatException('MP4 media header');
            final version = (await readAt(body, 1)).first;
            if (version == 0 || version == 1) {
              final count = version == 0 ? 20 : 32;
              if (body + count > next) throw const FormatException('MP4 media timing');
              final timing = ByteData.sublistView(await readAt(body, count));
              final scale = timing.getUint32(version == 0 ? 12 : 20);
              final units = version == 0 ? timing.getUint32(16) : timing.getUint64(24);
              if (scale > 0 && units > 0 && units / scale < 86400) {
                durations.add(Duration(microseconds: (units * 1000000 / scale).round()));
              }
            }
          }
          if (<String, String>{
            'moov': '', 'trak': 'moov', 'mdia': 'trak',
            'minf': 'mdia', 'stbl': 'minf',
          }[type] == parent) {
            await boxes(body, next, type, depth + 1);
          } else if (type == 'stsd' && parent == 'stbl') {
            if (body + 8 > next) throw const FormatException('MP4 descriptions');
            final desc = ByteData.sublistView(await readAt(body, 8));
            final count = desc.getUint32(4);
            if (count > 32) throw const FormatException('MP4 descriptions');
            var entry = body + 8;
            for (var i = 0; i < count; i++) {
              if (entry + 8 > next) throw const FormatException('MP4 entry');
              final e = await readAt(entry, 8);
              final size = ByteData.sublistView(e).getUint32(0);
              if (size < 8 || entry + size > next) throw const FormatException('MP4 entry');
              final kind = String.fromCharCodes(e.sublist(4));
              if (kind == 'alac' || kind == 'mp4a' || kind == 'enca') {
                if (size < 36) throw const FormatException('MP4 audio entry');
                codecs.add(kind);
              }
              if (kind == 'alac') {
                // ALACSpecificConfig follows the version-zero AudioSampleEntry
                // in an alac atom. The outer sample-size field alone can be 16
                // even for a higher precision input, so use the codec config.
                final version = ByteData.sublistView(await readAt(entry + 16, 2)).getUint16(0);
                if (version == 0) {
                  var child = entry + 36;
                  while (child + 8 <= entry + size) {
                    if (++inspected > 1024) throw const FormatException('MP4 too many boxes');
                    final atom = await readAt(child, 8);
                    final length = ByteData.sublistView(atom).getUint32(0);
                    if (length < 8 || child + length > entry + size) {
                      throw const FormatException('ALAC config');
                    }
                    if (_magic(atom, 'alac', 4) && length >= 36) {
                      final config = ByteData.sublistView(await readAt(child + 12, 24));
                      final depth = config.getUint8(5);
                      final rate = config.getUint32(20);
                      if (!const {16, 20, 24, 32}.contains(depth) ||
                          rate <= 0 || rate > 768000) {
                        throw const FormatException('ALAC audio format');
                      }
                      if ((alacDepth != null && alacDepth != depth) ||
                          (alacRate != null && alacRate != rate)) {
                        throw const FormatException('Conflicting ALAC configs');
                      }
                      alacDepth = depth;
                      alacRate = rate;
                    }
                    child += length;
                  }
                }
              }
              entry += size;
            }
          }
          start = next;
        }
      }
      await boxes(0, length, '', 0);
      if (payloadBytes <= 0 || codecs.contains('enca') || codecs.length != 1) return null;
      // mp4a is a container entry; don't assert an exact lossy codec from it.
      if (codecs.single == 'alac') {
        if (alacDepth == null || alacRate == null) return null;
        final duration = durations.length == 1 ? durations.single : null;
        final micros = duration?.inMicroseconds ?? 0;
        return DownloadAudioInspection(
          codec: 'ALAC',
          bitDepth: alacDepth,
          sampleRate: alacRate,
          duration: duration,
          bitrate: micros > 0 ? (payloadBytes * 8000000 / micros).round() : null,
        );
      }
      return const DownloadAudioInspection(codec: 'M4A');
    }

    final valid = switch (extension) {
      'webm' => header.length >= 4 && header[0] == 0x1a &&
          header[1] == 0x45 && header[2] == 0xdf && header[3] == 0xa3,
      'ogg' || 'opus' => _magic(header, 'OggS'),
      'aac' || 'mp3' => _magic(header, 'ID3') ||
          (header.length >= 2 && header[0] == 0xff && header[1] & 0xe0 == 0xe0),
      _ => false,
    };
    // These are container checks only; avoid treating provider metadata as
    // measured bitrate or sample rate.
    return valid ? DownloadAudioInspection(codec: extension.toUpperCase()) : null;
  } on FormatException {
    return null;
  } finally {
    await input.close();
  }
}
