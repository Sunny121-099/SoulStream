import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';

enum AudioQuality {
  high('High'),
  low('Low');

  const AudioQuality(this.label);
  final String label;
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
  static const _streamKey = 'soulstream_stream_quality';
  static const _downloadKey = 'soulstream_download_quality';
  final _endpoints = <AudioEndpoint, Uri>{};
  AudioQuality _streamQuality = AudioQuality.high;
  AudioQuality _downloadQuality = AudioQuality.high;

  AudioQuality get streamQuality => _streamQuality;
  AudioQuality get downloadQuality => _downloadQuality;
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
    if (prefs.getString(_streamKey) == AudioQuality.low.name) {
      _streamQuality = AudioQuality.low;
    }
    if (prefs.getString(_downloadKey) == AudioQuality.low.name) {
      _downloadQuality = AudioQuality.low;
    }
    for (final type in AudioEndpoint.values) {
      final uri = parseEndpoint(prefs.getString(type.key) ?? '');
      if (uri != null) _endpoints[type] = uri;
    }
    notifyListeners();
  }

  Future<void> setQuality(AudioQuality value,
      {required bool forDownloads}) async {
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

  Future<void> setEndpoint(AudioEndpoint type, Uri? uri) async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    if (uri == null) {
      await prefs.remove(type.key);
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
          remaining < lookupTimeout ? remaining : lookupTimeout);
    }

    final query = '${song.title} ${song.artist}';
    final seen = <Uri>{};
    try {
      if (addon != null && quality == AudioQuality.high) {
        final data = await read(addon, ['search'], {'q': query});
        final tracks = _matchingTracks(data['tracks'], song);
        for (final provider in ['qobuz', 'tidal']) {
          final track = tracks
              .where((track) => track['id'].toString().startsWith('$provider:'))
              .firstOrNull;
          if (track == null) continue;
          // The add-on's "low" value is CD-quality FLAC.
          final tiers = provider == 'qobuz' ? ['lossless', 'low'] : ['low'];
          for (final tier in tiers) {
            final result = await read(
                addon, ['stream', track['id'].toString()], {'quality': tier});
            if (result['encrypted'] == true) continue;
            final audio = _audio(
                result, provider == 'qobuz' ? 'Qobuz' : 'TIDAL', quality);
            if (audio != null && seen.add(audio.uri)) yield audio;
          }
        }
      }

      if (tidal == null) return;
      final search = _map((await read(
          tidal, ['search', ''], {'s': query, 'limit': '15'}))['data']);
      final matches = _matchingTracks(
          search['items'] ?? _map(search['tracks'])['items'], song);
      final id = matches.firstOrNull?['id'].toString() ?? '';
      if (!RegExp(r'^\d+$').hasMatch(id)) return;
      final data = _map((await read(
        tidal,
        ['track', ''],
        {
          'id': id,
          'quality': quality == AudioQuality.high ? 'LOSSLESS' : 'LOW'
        },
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
      Map<String, String> query, Duration timeout) async {
    final uri = endpoint.replace(
      pathSegments: [
        ...endpoint.pathSegments.where((p) => p.isNotEmpty),
        ...path
      ],
      queryParameters: query,
    );
    try {
      final response = await client.get(uri).timeout(timeout);
      if (response.statusCode == 200) {
        return _map(jsonDecode(utf8.decode(response.bodyBytes)));
      }
    } catch (_) {
      // A failed lookup leaves the backup available.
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
            (quality == AudioQuality.high)) {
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
