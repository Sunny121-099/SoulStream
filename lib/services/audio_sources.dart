import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';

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
    ready = _load();
  }

  late final Future<void> ready;
  static const _streamKey = 'soulstream_stream_quality_v2';
  static const _downloadKey = 'soulstream_download_quality';
  static const _wifiStreamKey = 'soulstream_wifi_stream_quality_v1';
  static const _mobileStreamKey = 'soulstream_mobile_stream_quality_v1';
  static const _directSourceKey = 'soulstream_direct_source_stream_v1';
  static const _addonUrl = String.fromEnvironment('SOULSTREAM_SPOTIFLAC_URL');
  static const _hifiUrl = String.fromEnvironment('SOULSTREAM_HIFI_URL');
  final _endpoints = <AudioEndpoint, Uri>{};
  AudioQuality _streamQuality = AudioQuality.lossless;
  AudioQuality _downloadQuality = AudioQuality.high;
  AudioQuality _wifiStreamQuality = AudioQuality.lossless;
  AudioQuality _mobileStreamQuality = AudioQuality.high;
  bool _directSourceStream = false;

  AudioQuality get streamQuality => _streamQuality;
  AudioQuality get downloadQuality => _downloadQuality;
  AudioQuality get wifiStreamQuality => _wifiStreamQuality;
  AudioQuality get mobileStreamQuality => _mobileStreamQuality;
  bool get directSourceStream => _directSourceStream;
  AudioQuality effectiveStreamQuality({required bool onWifi}) =>
      onWifi ? _wifiStreamQuality : _mobileStreamQuality;
  Uri? endpoint(AudioEndpoint endpoint) => _endpoints[endpoint];
  bool get canDownloadMusic =>
      _endpoints.containsKey(AudioEndpoint.tidal) ||
      (_downloadQuality == AudioQuality.high && _endpoints.isNotEmpty);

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
    final savedWifi = prefs.getString(_wifiStreamKey);
    _wifiStreamQuality = AudioQuality.values
            .where((quality) => quality.name == savedWifi)
            .firstOrNull ??
        _streamQuality;
    final savedMobile = prefs.getString(_mobileStreamKey);
    _mobileStreamQuality = AudioQuality.values
            .where((quality) => quality.name == savedMobile)
            .firstOrNull ??
        AudioQuality.high;
    _directSourceStream = prefs.getBool(_directSourceKey) ?? false;
    if (prefs.getString(_downloadKey) == AudioQuality.low.name) {
      _downloadQuality = AudioQuality.low;
    }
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
    if (forDownloads && value == AudioQuality.lossless) {
      value = AudioQuality.high;
    }
    await ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(forDownloads ? _downloadKey : _streamKey, value.name);
    if (forDownloads) {
      _downloadQuality = value;
    } else {
      _streamQuality = value;
    }
    notifyListeners();
  }

  Future<void> setNetworkStreamQuality(AudioQuality quality,
      {required bool forWifi}) async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      forWifi ? _wifiStreamKey : _mobileStreamKey,
      quality.name,
    );
    if (forWifi) {
      _wifiStreamQuality = quality;
    } else {
      _mobileStreamQuality = quality;
    }
    notifyListeners();
  }

  Future<void> setDirectSourceStream(bool enabled) async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_directSourceKey, enabled);
    _directSourceStream = enabled;
    notifyListeners();
  }

  Future<void> setEndpoint(AudioEndpoint type, Uri? uri) async {
    await ready;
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
    Future<Map> read(
        Uri endpoint, List<String> path, Map<String, String> query) {
      final remaining =
          (lookupBudget ?? const Duration(days: 1)) - elapsed.elapsed;
      if (remaining <= Duration.zero) return Future.value(const {});
      return _get(client, endpoint, path, query,
          remaining < lookupTimeout ? remaining : lookupTimeout,
          queuedPlayback: path.first == 'track');
    }

    final query = '${song.title} ${song.artist}';
    final seen = <Uri>{};
    try {
      final tidalSearch = tidal == null
          ? null
          : read(tidal, ['search', ''], {'s': query, 'limit': '15'});
      if (addon != null && quality != AudioQuality.low) {
        final data = await read(addon, ['search'], {'q': query});
        final tracks = _matchingTracks(data['tracks'], song);
        for (final provider in ['qobuz', 'tidal', 'amazon']) {
          final track = tracks
              .where((track) => track['id'].toString().startsWith('$provider:'))
              .firstOrNull;
          if (track == null) continue;
          // The add-on's "low" value is CD-quality FLAC.
          final tiers = switch (provider) {
            'qobuz' => ['lossless', 'low'],
            'tidal' => ['low'],
            _ => ['lossless'],
          };
          for (final tier in tiers) {
            final result = await read(
                addon, ['stream', track['id'].toString()], {'quality': tier});
            if (result['encrypted'] == true || result['drm'] == true) continue;
            final source = switch (provider) {
              'qobuz' => 'Qobuz',
              'tidal' => 'TIDAL',
              _ => 'Amazon Music',
            };
            final audio = _audio(result, source, quality);
            if (audio != null && seen.add(audio.uri)) yield audio;
          }
        }
      }

      if (tidal == null) return;
      final search = _map((await tidalSearch)?['data']);
      final matches = _matchingTracks(
          search['items'] ?? _map(search['tracks'])['items'], song);
      final id = matches.firstOrNull?['id'].toString() ?? '';
      if (!RegExp(r'^\d+$').hasMatch(id)) return;
      final data = _map((await read(
        tidal,
        ['track', ''],
        {'id': id, 'quality': quality == AudioQuality.low ? 'LOW' : 'LOSSLESS'},
      ))['data']);
      if (data['assetPresentation'] != null &&
          data['assetPresentation'] != 'FULL') {
        return;
      }
      if (data['manifestMimeType'] != 'application/vnd.tidal.bts') return;
      final encoded = data['manifest'];
      if (encoded is! String || encoded.isEmpty) return;
      final manifest = _map(jsonDecode(utf8.decode(base64Decode(encoded))));
      if (manifest['encryptionType'] != 'NONE') return;
      for (final url in _list(manifest['urls']).whereType<String>()) {
        final audio = _audio({
          ...data,
          'url': url,
          'codec': manifest['codecs'],
        }, 'TIDAL', quality);
        if (audio != null && seen.add(audio.uri)) yield audio;
      }
    } on FormatException {
      // A malformed playback manifest is unusable.
    } finally {
      client.close();
    }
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
    try {
      final response = await client.get(uri).timeout(timeout);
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
          next = await client.get(pending).timeout(timeout - elapsed.elapsed);
        }
        if (next.statusCode == 200) {
          pending = null;
          return _map(jsonDecode(utf8.decode(next.bodyBytes)));
        }
      }
    } catch (_) {
      // A failed lookup leaves the backup available.
    } finally {
      if (pending != null) {
        try {
          await client
              .delete(pending)
              .timeout(const Duration(milliseconds: 350));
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

  List<Map> _matchingTracks(dynamic value, Song song) {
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
          (variant.isNotEmpty && !title.endsWith(variant))) {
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
