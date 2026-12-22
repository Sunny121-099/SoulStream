import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import 'navidrome_audio_source.dart';

enum AudioQuality {
  high('High'),
  low('Low'),
  lossless('Lossless');

  const AudioQuality(this.label);
  final String label;

  String get streamingLabel => switch (this) {
        low => 'Low · <120 kbps',
        high => 'High · >120 kbps',
        lossless => 'Lossless',
      };
}

enum AudioEndpoint {
  spotiflac('SpotiFLAC add-on', 'soulstream_spotiflac_url'),
  tidal('TIDAL HiFi API', 'soulstream_tidal_hifi_url');

  const AudioEndpoint(this.label, this.key);
  final String label;
  final String key;
}

typedef ProviderAudio = ({
  Uri uri,
  String source,
  String codec,
  int? bitrate,
  int? bitDepth,
  int? sampleRate,
});

class AudioSources extends ChangeNotifier {
  static final AudioSources instance = AudioSources();

  AudioSources() {
    navidrome.addListener(notifyListeners);
    ready = _load();
  }

  final navidrome = NavidromeAudioSource();
  bool get supportsPersonalLossless =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void dispose() {
    navidrome.removeListener(notifyListeners);
    navidrome.dispose();
    super.dispose();
  }

  late final Future<void> ready;
  static const _streamKey = 'soulstream_stream_quality_v2';
  static const _downloadKey = 'soulstream_download_quality';
  static const _addonUrl = String.fromEnvironment('SOULSTREAM_SPOTIFLAC_URL');
  static const _hifiUrl = String.fromEnvironment('SOULSTREAM_HIFI_URL');
  final _endpoints = <AudioEndpoint, Uri>{};
  AudioQuality _streamQuality = AudioQuality.lossless;
  AudioQuality _downloadQuality = AudioQuality.high;

  AudioQuality get streamQuality => _streamQuality;
  AudioQuality get downloadQuality => _downloadQuality;
  Uri? endpoint(AudioEndpoint endpoint) => _endpoints[endpoint];
  bool get canDownloadMusic =>
      _endpoints.containsKey(AudioEndpoint.tidal) ||
      (_downloadQuality != AudioQuality.low && _endpoints.isNotEmpty);

  static Uri? parseEndpoint(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final loopback = const {'localhost', '127.0.0.1', '::1'}.contains(uri.host);
    if (uri.scheme != 'https' && !(uri.scheme == 'http' && loopback)) {
      return null;
    }
    return uri.replace(
        path:
            uri.pathSegments.where((segment) => segment.isNotEmpty).join('/'));
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_streamKey);
    _streamQuality = AudioQuality.values
            .where((quality) => quality.name == saved)
            .firstOrNull ??
        (prefs.getString('soulstream_stream_quality') == 'low'
            ? AudioQuality.low
            : AudioQuality.lossless);
    _downloadQuality = AudioQuality.values
        .where((quality) => quality.name == prefs.getString(_downloadKey))
        .firstOrNull ?? AudioQuality.high;
    for (final type in AudioEndpoint.values) {
      final builtIn = switch (type) {
        AudioEndpoint.spotiflac => _addonUrl,
        AudioEndpoint.tidal => _hifiUrl,
      };
      final uri = parseEndpoint(prefs.getString(type.key) ?? builtIn);
      if (uri != null) _endpoints[type] = uri;
    }
    notifyListeners();
  }

  Future<void> setQuality(AudioQuality value,
      {required bool forDownloads}) async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(forDownloads ? _downloadKey : _streamKey, value.name)) {
      throw StateError('Quality preference could not be saved');
    }
    if (forDownloads) {
      _downloadQuality = value;
    } else {
      _streamQuality = value;
    }
    notifyListeners();
  }

  Future<void> setEndpoint(AudioEndpoint type, Uri? uri) async {
    await ready;
    if (uri != null && parseEndpoint(uri.toString()) == null) {
      throw ArgumentError('Invalid audio source address');
    }
    final prefs = await SharedPreferences.getInstance();
    if (uri == null) {
      await prefs.setString(type.key, '');
      _endpoints.remove(type);
    } else {
      await prefs.setString(type.key, uri.toString());
      _endpoints[type] = uri;
    }
    notifyListeners();
  }

  Stream<ProviderAudio> candidates(
    Song song,
    AudioQuality quality, {
    Duration lookupTimeout = const Duration(seconds: 4),
    Duration? lookupBudget,
    bool strictRecording = true,
  }) async* {
    await ready;
    if (!song.isYouTubeMusic ||
        song.title.trim().isEmpty ||
        song.artist.trim().isEmpty) {
      return;
    }
    final addon = endpoint(AudioEndpoint.spotiflac);
    final tidal = endpoint(AudioEndpoint.tidal);
    if ((addon == null || quality == AudioQuality.low) && tidal == null) return;

    final client = http.Client();
    final elapsed = Stopwatch()..start();
    Duration remaining() {
      final total = (lookupBudget ?? const Duration(seconds: 8)) - elapsed.elapsed;
      return total < lookupTimeout ? total : lookupTimeout;
    }

    Future<Map> read(
        Uri endpoint, List<String> path, Map<String, String> query) {
      final timeout = remaining();
      if (timeout <= Duration.zero) return Future.value(const {});
      return _get(client, endpoint, path, query, timeout,
          queuedPlayback: path.first == 'track');
    }

    final query = '${song.title} ${song.artist}';
    final seen = <Uri>{};
    final attempted = <(Uri, String)>{};
    Future<ProviderAudio?> verified(ProviderAudio? audio) async {
      if (audio == null || !attempted.add((audio.uri, audio.codec))) return null;
      if (quality == AudioQuality.low) {
        return seen.add(audio.uri) ? audio : null;
      }
      final timeout = remaining();
      if (timeout <= Duration.zero) return null;
      final proof = await _verifyLossless(client, audio, timeout);
      return proof != null && seen.add(proof.uri) ? proof : null;
    }

    Stream<ProviderAudio> addonCandidates(Uri base) async* {
      final data = await read(base, ['search'], {'q': query});
      final tracks = _matchingTracks(data['tracks'], song, strictRecording);
      for (final provider in ['qobuz', 'tidal', 'amazon']) {
        final track = tracks
            .where((track) => track['id'].toString().startsWith('$provider:'))
            .firstOrNull;
        if (track == null) continue;
        final tiers = switch (provider) {
          'qobuz' => ['lossless', 'low'],
          'tidal' => ['low'],
          _ => ['lossless'],
        };
        for (final tier in tiers) {
          if (remaining() <= Duration.zero) return;
          final result = await read(
              base, ['stream', track['id'].toString()], {'quality': tier});
          if (result['encrypted'] == true || result['drm'] == true ||
              result['available'] == false || result['allowStreaming'] == false) {
            continue;
          }
          final source = switch (provider) {
            'qobuz' => 'Qobuz',
            'tidal' => 'TIDAL',
            _ => 'Amazon Music',
          };
          final audio = await verified(_audio(result, source, quality));
          if (audio != null) yield audio;
        }
      }
    }

    Stream<ProviderAudio> hifiCandidates(Uri base) async* {
      final search = _map((await read(
        base, ['search', ''], {'s': query, 'limit': '15'},
      ))['data']);
      final matches = _matchingTracks(
          search['items'] ?? _map(search['tracks'])['items'], song, strictRecording);
      final id = matches.firstOrNull?['id'].toString() ?? '';
      if (!RegExp(r'^\d+$').hasMatch(id)) return;
      final data = _map((await read(
        base,
        ['track', ''],
        {'id': id, 'quality': quality == AudioQuality.low ? 'LOW' : 'LOSSLESS'},
      ))['data']);
      if (data['assetPresentation'] != null &&
          data['assetPresentation'] != 'FULL') {
        return;
      }
      if (data['manifestMimeType'] != 'application/vnd.tidal.bts' ||
          data['drm'] == true || data['encrypted'] == true ||
          data['allowStreaming'] == false || data['available'] == false) {
        return;
      }
      final encoded = data['manifest'];
      if (encoded is! String || encoded.isEmpty || encoded.length > 262144) return;
      final manifest = _map(jsonDecode(utf8.decode(base64Decode(encoded))));
      if (manifest['encryptionType'] != 'NONE') return;
      for (final url in _list(manifest['urls']).whereType<String>().take(3)) {
        final audio = await verified(_audio({
          ...data,
          'url': url,
          'codec': manifest['codecs'],
        }, 'TIDAL', quality));
        if (audio != null) yield audio;
      }
    }

    // YouTube is still tried by the caller first. Only the configured fallback
    // endpoints run independently here; each has one in-flight request and
    // both use the same overall deadline. A stalled source cannot starve a
    // healthy backup. A consumer that accepts a candidate closes both.
    final sources = <StreamIterator<ProviderAudio>>[
      if (tidal != null) StreamIterator(hifiCandidates(tidal)),
      if (addon != null && quality != AudioQuality.low)
        StreamIterator(addonCandidates(addon)),
    ];
    final pending = <int, Future<({int index, bool available})>>{};
    Future<({int index, bool available})> advance(int index) async {
      try {
        return (index: index, available: await sources[index].moveNext());
      } catch (_) {
        // One endpoint's malformed response must not stop the other.
        return (index: index, available: false);
      }
    }

    try {
      for (var i = 0; i < sources.length; i++) {
        pending[i] = advance(i);
      }
      while (pending.isNotEmpty) {
        final next = await Future.any(pending.values);
        pending.remove(next.index);
        if (!next.available) continue;
        yield sources[next.index].current;
        if (remaining() > Duration.zero) pending[next.index] = advance(next.index);
      }
    } finally {
      client.close();
      // Range probes and lookups have bounded timeouts. Closing first also
      // aborts the HTTP transport for an abandoned fallback.
      for (final source in sources) {
        unawaited(source.cancel().catchError((Object _) {}));
      }
    }
  }

  Future<ProviderAudio?> _verifyLossless(
      http.Client client, ProviderAudio audio, Duration timeout) async {
    // A MIME label or filename alone is not proof of a lossless codec.
    // Read at most 64 KiB of the existing URL; never follow redirects or send
    // additional credentials to the media host. This verifies the container's
    // native audio format, not whether its master was previously transcoded.
    const maximum = 65536;
    final clock = Stopwatch()..start();
    StreamIterator<List<int>>? body;
    try {
      final request = http.Request('GET', audio.uri)
        ..followRedirects = false
        ..headers['Range'] = 'bytes=0-${maximum - 1}';
      final response = await client.send(request).timeout(timeout);
      body = StreamIterator(response.stream);
      if (response.statusCode != 200 && response.statusCode != 206) return null;
      if (response.statusCode == 206 &&
          !(response.headers['content-range'] ?? '').startsWith('bytes 0-')) {
        return null;
      }
      final bytes = BytesBuilder(copy: false);
      ({int bitDepth, int sampleRate})? pcm;
      var inspectAt = audio.codec == 'FLAC' ? 42 : 64;
      while (bytes.length < maximum) {
        final time = timeout - clock.elapsed;
        if (time <= Duration.zero) return null;
        if (!await body.moveNext().timeout(time)) break;
        final chunk = body.current;
        final count = maximum - bytes.length;
        bytes.add(chunk.length <= count ? chunk : chunk.sublist(0, count));
        if (bytes.length < inspectAt) continue;
        final prefix = bytes.toBytes();
        inspectAt = bytes.length + 1024;
        pcm = switch (audio.codec) {
          'FLAC' => _flacFormat(prefix),
          'WAV' => _wavFormat(prefix),
          _ => null,
        };
        if (pcm != null) break;
        if (audio.codec == 'ALAC' && _hasAlacEntry(prefix)) break;
        if (audio.codec == 'FLAC' && prefix.length >= 42) return null;
      }
      if (audio.codec == 'ALAC') {
        if (!_hasAlacEntry(bytes.toBytes())) return null;
        // The ALAC sample entry proves the codec but not its PCM precision;
        // let the decoder report those fields rather than trust the provider.
        return (uri: audio.uri, source: audio.source, codec: 'ALAC',
            bitrate: null, bitDepth: null, sampleRate: null);
      }
      pcm ??= switch (audio.codec) {
        'FLAC' => _flacFormat(bytes.toBytes()),
        'WAV' => _wavFormat(bytes.toBytes()),
        _ => null,
      };
      if (pcm == null) return null;
      return (uri: audio.uri, source: audio.source, codec: audio.codec,
          bitrate: null, bitDepth: pcm.bitDepth, sampleRate: pcm.sampleRate);
    } catch (_) {
      return null;
    } finally {
      if (body != null) unawaited(body.cancel().catchError((Object _) {}));
    }
  }

  static bool _tag(List<int> bytes, int offset, String value) =>
      offset >= 0 && offset + value.length <= bytes.length &&
      listEquals(bytes.sublist(offset, offset + value.length), value.codeUnits);

  static ({int bitDepth, int sampleRate})? _flacFormat(Uint8List bytes) {
    if (bytes.length < 42 || !_tag(bytes, 0, 'fLaC') ||
        (bytes[4] & 0x7f) != 0 || bytes[5] != 0 || bytes[6] != 0 ||
        bytes[7] != 34) return null;
    final rate = (bytes[18] << 12) | (bytes[19] << 4) | (bytes[20] >> 4);
    final depth = (((bytes[20] & 1) << 4) | (bytes[21] >> 4)) + 1;
    if (rate <= 0 || rate > 655350 || depth < 4 || depth > 32) return null;
    return (bitDepth: depth, sampleRate: rate);
  }

  static ({int bitDepth, int sampleRate})? _wavFormat(Uint8List bytes) {
    if (bytes.length < 36 || !_tag(bytes, 0, 'RIFF') ||
        !_tag(bytes, 8, 'WAVE')) return null;
    final view = ByteData.sublistView(bytes);
    for (var i = 12; i + 8 <= bytes.length;) {
      final size = view.getUint32(i + 4, Endian.little);
      final start = i + 8;
      if (_tag(bytes, i, 'fmt ')) {
        if (size < 16 || start + 16 > bytes.length) return null;
        final format = view.getUint16(start, Endian.little);
        // Only integer PCM is accepted, not a compressed WAV wrapper.
        final channels = view.getUint16(start + 2, Endian.little);
        final rate = view.getUint32(start + 4, Endian.little);
        final containerDepth = view.getUint16(start + 14, Endian.little);
        var depth = containerDepth;
        if (format == 0xfffe) {
          // WAVE_FORMAT_EXTENSIBLE: PCM subtype GUID, plus valid-bit depth.
          const pcm = [1, 0, 0, 0, 0, 0, 16, 0, 128, 0, 0, 170, 0, 56, 155, 113];
          if (size < 40 || start + 40 > bytes.length ||
              view.getUint16(start + 16, Endian.little) < 22 ||
              !listEquals(bytes.sublist(start + 24, start + 40), pcm)) return null;
          depth = view.getUint16(start + 18, Endian.little);
        } else if (format != 1) {
          return null;
        }
        if (channels < 1 || channels > 32 || rate < 1 || rate > 768000 ||
            !const {8, 16, 24, 32}.contains(containerDepth) ||
            depth < 1 || depth > containerDepth) return null;
        return (bitDepth: depth, sampleRate: rate);
      }
      i = start + size + (size & 1);
    }
    return null;
  }

  static bool _hasAlacEntry(Uint8List bytes) {
    if (!_tag(bytes, 4, 'ftyp')) return false;
    final view = ByteData.sublistView(bytes);
    bool walk(int start, int end, int level) {
      const path = ['moov', 'trak', 'mdia', 'minf', 'stbl', 'stsd'];
      for (var i = start; i + 8 <= end;) {
        final size = view.getUint32(i);
        if (size < 8) return false;
        final limit = i + size < end ? i + size : end;
        if (_tag(bytes, i + 4, path[level])) {
          if (level == path.length - 1) {
            // stsd full-box flags and entry count precede sample entries.
            if (i + 16 > limit) return false;
            final count = view.getUint32(i + 12);
            var entry = i + 16;
            for (var j = 0; j < count && entry + 8 <= limit; j++) {
              final length = view.getUint32(entry);
              if (length < 8) return false;
              if (_tag(bytes, entry + 4, 'alac') &&
                  length >= 36 && entry + 36 <= limit) return true;
              entry += length;
            }
          } else if (walk(i + 8, limit, level + 1)) {
            return true;
          }
        }
        i += size;
      }
      return false;
    }
    return walk(0, bytes.length, 0);
  }

  Future<Map> _get(http.Client client, Uri endpoint, List<String> path,
      Map<String, String> query, Duration timeout,
      {required bool queuedPlayback}) async {
    final uri = endpoint.replace(
      pathSegments: [
        ...endpoint.pathSegments.where((p) => p.isNotEmpty),
        ...path
      ],
      queryParameters: query,
    );
    Uri? pending;
    final elapsed = Stopwatch()..start();

    Future<http.Response> obtain(Uri destination) async {
      const maximum = 512 * 1024;
      Duration budget() {
        final time = timeout - elapsed.elapsed;
        if (time <= Duration.zero) throw TimeoutException('Audio lookup', timeout);
        return time;
      }
      final request = http.Request('GET', destination)..followRedirects = false;
      final response = await client.send(request).timeout(budget());
      final iterator = StreamIterator(response.stream);
      try {
        final body = BytesBuilder(copy: false);
        while (await iterator.moveNext().timeout(budget())) {
          final chunk = iterator.current;
          if (body.length + chunk.length > maximum) {
            throw const FormatException('Oversized audio lookup response');
          }
          body.add(chunk);
        }
        return http.Response.bytes(body.takeBytes(), response.statusCode,
            headers: response.headers);
      } finally {
        unawaited(iterator.cancel().catchError((Object _) {}));
      }
    }

    try {
      final response = await obtain(uri);
      if (response.statusCode == 200) {
        return _map(jsonDecode(utf8.decode(response.bodyBytes)));
      }
      if (queuedPlayback && response.statusCode == 202) {
        final body = _map(jsonDecode(utf8.decode(response.bodyBytes)));
        final id = body['requestId'];
        if (id is! String || !RegExp(r'^[a-zA-Z0-9-]{1,80}$').hasMatch(id)) {
          return const {};
        }
        pending = endpoint.replace(pathSegments: [
          ...endpoint.pathSegments.where((p) => p.isNotEmpty),
          'playback',
          'requests',
          id,
        ]);
        var next = response;
        while (next.statusCode == 202) {
          final retryAfter =
              int.tryParse(next.headers['retry-after'] ?? '') ?? 1;
          final pause = Duration(seconds: retryAfter.clamp(1, 5));
          if (elapsed.elapsed + pause >= timeout) break;
          await Future<void>.delayed(pause);
          next = await obtain(pending);
        }
        if (next.statusCode == 200) {
          pending = null;
          return _map(jsonDecode(utf8.decode(next.bodyBytes)));
        }
      }
    } catch (_) {
      // A failed lookup leaves the backup available. No signed URLs,
      // credentials or third-party response bodies are included in errors.
    } finally {
      if (pending != null) {
        try {
          final response = await client.send(
              http.Request('DELETE', pending)..followRedirects = false)
              .timeout(const Duration(milliseconds: 350));
          unawaited(response.stream.listen((_) {}).cancel().catchError((Object _) {}));
        } catch (_) {}
      }
    }
    return const {};
  }

  ProviderAudio? _audio(Map data, String source, AudioQuality quality) {
    final uri = Uri.tryParse(data['url']?.toString() ?? '');
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      return null;
    }
    final reported =
        (data['codec'] ?? data['format'] ?? '').toString().toLowerCase();
    final codec = switch (reported) {
      'flac' || 'fla' => 'FLAC',
      'alac' => 'ALAC',
      'wav' || 'wave' || 'pcm' || 'pcm_s16le' || 'pcm_s24le' => 'WAV',
      'aac' || 'mp4a.40.2' || 'mp4a.40.5' || 'mp4a.40.29' => 'AAC',
      'mp3' => 'MP3',
      'opus' => 'Opus',
      _ => '',
    };
    if (codec.isEmpty ||
        const {'FLAC', 'ALAC', 'WAV'}.contains(codec) !=
            (quality != AudioQuality.low)) {
      return null;
    }
    int? positive(dynamic value) =>
        value is num && value.isFinite && value > 0 ? value.toInt() : null;
    return (
      uri: uri,
      source: source,
      codec: codec,
      bitrate: positive(data['bitrate']),
      bitDepth: positive(data['bitDepth']),
      sampleRate: positive(data['sampleRate']),
    );
  }

  List<Map> _matchingTracks(dynamic value, Song song, bool strict) {
    String normalized(Object? text) => (text?.toString() ?? '')
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
        .trim();

    final title = normalized(song.title);
    final artists = song.artist
        .split(RegExp(r'\s*(?:,|&|•)\s*'))
        .map(normalized)
        .where((artist) => artist.isNotEmpty)
        .toSet();
    if (title.isEmpty || artists.isEmpty) return [];
    final matches = <Map>[];
    for (final item in _list(value).whereType<Map>()) {
      final track = item['item'] is Map ? _map(item['item']) : item;
      final variant = normalized(track['version']);
      if (track['id'] == null ||
          normalized(track['title']) != title ||
          (variant.isNotEmpty && !title.endsWith(variant)) ||
          track['explicitlyUnavailable'] == true || track['available'] == false ||
          track['streamReady'] == false || track['allowStreaming'] == false ||
          track['drm'] == true || track['encrypted'] == true) {
        continue;
      }
      final artist = track['artist'];
      final names = {
        normalized(artist is Map ? artist['name'] : artist),
        ..._list(track['artists'])
            .whereType<Map>()
            .map((item) => normalized(item['name'])),
      }..remove('');
      if (names.isEmpty ||
          (!names.contains(normalized(song.artist)) &&
              !names.any(artists.contains) &&
              !(artist is String &&
                  artist
                      .split(RegExp(r'\s*(?:,|&|•)\s*'))
                      .map(normalized)
                      .any(artists.contains)))) {
        continue;
      }
      final duration = track['duration'];
      if (strict) {
        final allNames = {
          ...names,
          if (artist is String)
            ...artist.split(RegExp(r'\s*(?:,|&|•)\s*')).map(normalized),
        }..remove('');
        if (!allNames.contains(normalized(song.artist)) &&
            (!artists.every(allNames.contains) || !allNames.every(artists.contains))) {
          continue;
        }
        if (song.duration <= Duration.zero || duration is! num || !duration.isFinite || duration <= 0 ||
            (song.duration > Duration.zero &&
              (duration - song.duration.inMilliseconds / 1000).abs() > 1.25)) {
          continue;
        }
        final record = track['album'];
        final album = normalized(record is Map ? record['title'] : record);
        if (album.isNotEmpty && song.album.isNotEmpty && normalized(song.album) != album) continue;
      }
      if (duration is num &&
          duration > 0 &&
          song.duration > Duration.zero &&
          (song.duration.inMilliseconds / 1000 - duration).abs() > 5) {
        continue;
      }
      matches.add(track);
    }
    final album = normalized(song.album);
    if (album.isNotEmpty) {
      bool sameAlbum(Map track) {
        final value = track['album'];
        return normalized(value is Map ? value['title'] : value) == album;
      }

      return [
        ...matches.where(sameAlbum),
        ...matches.where((track) => !sameAlbum(track))
      ];
    }
    return matches;
  }

  static Map _map(dynamic value) => value is Map ? value : const {};
  static List _list(dynamic value) => value is List ? value : const [];
}
