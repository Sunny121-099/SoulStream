import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import '../models/song.dart';

/// A deliberately opt-in personal library connection. The revocable API key
/// remains in memory only; no password, persistent preferences, native media
/// URL, download, or playback cache contains it.
class NavidromeAudioSource extends ChangeNotifier {
  NavidromeAudioSource({http.Client Function()? clientFactory})
      : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client Function() _clientFactory;
  final _clients = <http.Client>{};
  Uri? _server;
  String? _apiKey;
  int _generation = 0;
  static const _timeout = Duration(seconds: 3);
  static const _searchLimit = 25;
  static const _headerLength = 42;

  Uri? get server => _server;
  bool get connected => _server != null && _apiKey != null;

  static Uri? parseServer(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        uri.pathSegments.contains('..') ||
        uri.pathSegments.contains('.')) {
      return null;
    }
    return uri.replace(
        pathSegments: uri.pathSegments.where((part) => part.isNotEmpty));
  }

  static bool validApiKey(String value) =>
      value.isNotEmpty && Uri.encodeQueryComponent(value).length < 2048 &&
      !RegExp(r'\s').hasMatch(value);

  Future<bool> connect(String address, String apiKey) async {
    final endpoint = parseServer(address);
    final key = apiKey.trim();
    if (endpoint == null || !validApiKey(key)) return false;
    disconnect();
    final generation = _generation;
    try {
      final response = await _metadata(endpoint, key, 'ping', const {});
      if (generation != _generation || response == null) return false;
      _server = endpoint;
      _apiKey = key;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void disconnect() {
    _generation++;
    _server = null;
    _apiKey = null;
    for (final client in _clients) {
      client.close();
    }
    _clients.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }

  bool _current(int generation) => connected && generation == _generation;

  Uri _endpoint(Uri server, String method) => server.replace(pathSegments: [
        ...server.pathSegments.where((part) => part.isNotEmpty),
        'rest',
        method,
      ]);

  Map<String, String> _parameters(String key) => {
        'apiKey': key,
        'v': '1.16.1',
        'c': 'SoulStream',
        'f': 'json',
      };

  http.Client _openClient() {
    final client = _clientFactory();
    _clients.add(client);
    return client;
  }

  void _closeClient(http.Client client) {
    if (_clients.remove(client)) client.close();
  }

  Future<Map?> _metadata(
    Uri server,
    String key,
    String method,
    Map<String, String> parameters,
  ) async {
    final client = _openClient();
    try {
      // OpenSubsonic accepts form POST; keep secrets out of metadata URLs.
      final request = http.Request('POST', _endpoint(server, method))
        ..followRedirects = false
        ..maxRedirects = 0
        ..bodyFields = {..._parameters(key), ...parameters};
      final response = await client.send(request).timeout(_timeout);
      if (response.statusCode != 200) return null;
      final data = await _boundedBytes(response.stream, 512 * 1024);
      final value = jsonDecode(utf8.decode(data));
      final result = value is Map ? value['subsonic-response'] : null;
      return result is Map && result['status'] == 'ok' ? result : null;
    } catch (_) {
      // Never leak an HTTP exception (which could include the private URL).
      return null;
    } finally {
      _closeClient(client);
    }
  }

  static Future<List<int>> _boundedBytes(
    Stream<List<int>> stream, int limit,
  ) {
    final result = <int>[];
    return stream.forEach((chunk) {
      if (result.length + chunk.length > limit) {
        throw StateError('Personal library response exceeds limit');
      }
      result.addAll(chunk);
    }).timeout(_timeout).then((_) => result);
  }

  static String _normalized(Object? value) => (value?.toString() ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ');

  static bool _metadataMatches(Map track, Song song) {
    final title = _normalized(song.title);
    final artist = _normalized(song.artist);
    final album = _normalized(song.album);
    final seconds = track['duration'];
    // Song has no authoritative ISRC. This intentionally refuses incomplete
    // metadata instead of guessing another release, live version, or remix.
    return title.isNotEmpty && artist.isNotEmpty && album.isNotEmpty &&
        song.duration > Duration.zero &&
        _normalized(track['title']) == title &&
        _normalized(track['artist']) == artist &&
        _normalized(track['album']) == album &&
        seconds is num && seconds.isFinite && seconds > 0 &&
        (seconds - song.duration.inMilliseconds / 1000).abs() <= 1.25 &&
        track['isVideo'] != true &&
        _normalized(track['suffix']) == 'flac' &&
        track['id'] is String && (track['id'] as String).isNotEmpty &&
        track['size'] is int && (track['size'] as int) > _headerLength;
  }

  /// Source is used only as a playback fallback, never for export/download or
  /// the native seamless upgrade which expects an uncredentialed HTTPS URL.
  Future<NavidromeRecording?> find(Song song) async {
    if (!connected || !song.isYouTubeMusic ||
        _normalized(song.title).isEmpty || _normalized(song.artist).isEmpty ||
        _normalized(song.album).isEmpty || song.duration <= Duration.zero) {
      return null;
    }
    final server = _server!;
    final key = _apiKey!;
    final generation = _generation;
    try {
      final result = await _metadata(server, key, 'search3', {
        'query': song.title,
        'artistCount': '0',
        'albumCount': '0',
        'songCount': '$_searchLimit',
      });
      if (!_current(generation) || result == null) return null;
      final search = result['searchResult3'];
      final items = search is Map ? search['song'] : null;
      if (items is! List || items.length >= _searchLimit) return null;
      final matching = <String, Map>{
        for (final track in items.whereType<Map>())
          if (_metadataMatches(track, song)) track['id'] as String: track,
      };
      if (matching.length != 1) return null;
      final track = matching.values.single;
      final id = track['id'] as String;
      final size = track['size'] as int;
      final client = _openClient();
      try {
        // Probe the actual raw FLAC stream, not a claimed codec or filename.
        final response = await _streamRequest(
            client, server, key, id, 0, _headerLength, size, ranged: true);
        final header = await _boundedBytes(response.stream, _headerLength);
        if (header.length != _headerLength || !_current(generation)) return null;
        final info = _flacInfo(header);
        if (info == null ||
            (info.seconds - song.duration.inMilliseconds / 1000).abs() > 1.25) {
          return null;
        }
        return NavidromeRecording._(
          this, generation, id, size, header,
          info.rate, info.bits, (size * 8 / info.seconds).round(),
          response.headers['etag'], response.headers['last-modified'],
        );
      } finally {
        _closeClient(client);
      }
    } catch (_) {
      return null;
    }
  }

  static ({int rate, int bits, double seconds})? _flacInfo(List<int> header) {
    if (header.length != _headerLength ||
        header[0] != 0x66 || header[1] != 0x4c ||
        header[2] != 0x61 || header[3] != 0x43 ||
        (header[4] & 0x7f) != 0 ||
        header[5] != 0 || header[6] != 0 || header[7] != 34) {
      return null;
    }
    final rate = (header[18] << 12) | (header[19] << 4) | (header[20] >> 4);
    final channels = ((header[20] >> 1) & 7) + 1;
    final bits = (((header[20] & 1) << 4) | (header[21] >> 4)) + 1;
    var samples = header[21] & 15;
    for (var index = 22; index <= 25; index++) {
      samples = (samples << 8) | header[index];
    }
    if (rate < 8000 || rate > 384000 || channels > 2 ||
        (bits != 16 && bits != 24) || samples <= 0) return null;
    return (rate: rate, bits: bits, seconds: samples / rate);
  }

  Future<http.StreamedResponse> _streamRequest(
    http.Client client,
    Uri server,
    String key,
    String id,
    int start,
    int end,
    int size, {
    required bool ranged,
    String? etag,
    String? modified,
  }) async {
    // GET byte ranges are needed for seeking. Only this Dart HTTP client sees
    // the credential-bearing URL; just_audio receives a custom byte source.
    final uri = _endpoint(server, 'stream').replace(queryParameters: {
      ..._parameters(key),
      'id': id,
      'format': 'raw',
    });
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..maxRedirects = 0
      ..headers['Accept-Encoding'] = 'identity';
    if (ranged) request.headers['Range'] = 'bytes=$start-${end - 1}';
    final response = await client.send(request).timeout(_timeout);
    final mime = (response.headers['content-type'] ?? '')
        .split(';').first.trim().toLowerCase();
    final encoding = response.headers['content-encoding'];
    if ((mime != 'audio/flac' && mime != 'audio/x-flac') ||
        (encoding != null && encoding.toLowerCase() != 'identity') ||
        response.contentLength != end - start ||
        (etag != null && etag != response.headers['etag']) ||
        (modified != null && modified != response.headers['last-modified']) ||
        (ranged
            ? response.statusCode != 206 ||
                response.headers['content-range'] != 'bytes $start-${end - 1}/$size'
            : response.statusCode != 200 ||
                response.headers['accept-ranges']?.toLowerCase() != 'bytes')) {
      throw StateError('Personal lossless audio was unavailable');
    }
    return response;
  }
}

class NavidromeRecording {
  NavidromeRecording._(
    this._owner, this._generation, this._id, this._size, this._header,
    this.sampleRate, this.bitDepth, this.bitrate, this._etag, this._modified,
  );

  final NavidromeAudioSource _owner;
  final int _generation;
  final String _id;
  final int _size;
  final List<int> _header;
  final int sampleRate;
  final int bitDepth;
  final int bitrate;
  final String? _etag;
  final String? _modified;

  // This identifier has no server address, track ID or credentials.
  Uri get opaqueUri => Uri(scheme: 'navidrome');

  // just_audio 0.9.46 byte source keeps private credentials out of native URLs.
  // ignore: experimental_member_use
  StreamAudioSource audioSource({Object? tag}) =>
      _NavidromeStream(this, tag: tag);
}

// ignore: experimental_member_use
class _NavidromeStream extends StreamAudioSource {
  _NavidromeStream(this.recording, {super.tag});
  final NavidromeRecording recording;

  @override
  // ignore: experimental_member_use
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final source = recording._owner;
    final ranged = start != null || end != null;
    final first = start ?? 0;
    final last = end ?? recording._size;
    if (!source._current(recording._generation) ||
        first < 0 || last <= first || last > recording._size) {
      throw StateError('Personal lossless audio was unavailable');
    }
    final client = source._openClient();
    try {
      final response = await source._streamRequest(client, source._server!,
          source._apiKey!, recording._id, first, last, recording._size,
          ranged: ranged, etag: recording._etag, modified: recording._modified);
      if (!source._current(recording._generation)) {
        throw StateError('Personal lossless audio was unavailable');
      }
      // ignore: experimental_member_use
      return StreamAudioResponse(
        sourceLength: ranged ? recording._size : null,
        contentLength: last - first,
        offset: ranged ? first : null,
        contentType: 'audio/flac',
        stream: _checkedBytes(response.stream, client, first, last),
      );
    } catch (_) {
      source._closeClient(client);
      throw StateError('Personal lossless audio was unavailable');
    }
  }

  Stream<List<int>> _checkedBytes(
    Stream<List<int>> input, http.Client client, int offset, int end,
  ) async* {
    final source = recording._owner;
    try {
      await for (final bytes in input.timeout(const Duration(seconds: 12))) {
        if (!source._current(recording._generation) || offset + bytes.length > end) {
          throw StateError('Personal lossless audio was unavailable');
        }
        final headerCount = math.max(0,
            math.min(bytes.length, recording._header.length - offset));
        for (var index = 0; index < headerCount; index++) {
          if (bytes[index] != recording._header[offset + index]) {
            throw StateError('Personal lossless audio was unavailable');
          }
        }
        offset += bytes.length;
        yield bytes;
      }
      if (offset != end) throw StateError('Incomplete personal lossless audio');
    } catch (_) {
      throw StateError('Personal lossless audio was unavailable');
    } finally {
      source._closeClient(client);
    }
  }
}
