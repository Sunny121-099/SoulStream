import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/navidrome_audio_source.dart';
import 'package:soulstream/services/settings_registry.dart';

const _song = Song(
  id: 'yt_test',
  title: 'Song Name',
  artist: 'Artist A',
  album: 'Original Album',
  imageUrl: '',
  audioUrl: 'https://music.youtube.com/watch?v=12345678901',
  duration: Duration(seconds: 215),
  youtubeVideoId: '12345678901',
);
const _server = 'https://my-library.example/music';
const _key = 'test-session-key';

final _match = <String, Object>{
  'id': 'track-1',
  'title': _song.title,
  'artist': _song.artist,
  'album': _song.album,
  'duration': 215,
  'suffix': 'flac',
  'size': 128,
};

List<int> _flac({int rate = 96000, int bits = 24, int seconds = 215}) {
  final bytes = Uint8List(128);
  bytes.setAll(0, [0x66, 0x4c, 0x61, 0x43, 0x80, 0, 0, 34]);
  // FLAC STREAMINFO's sample rate, 2 channels, bit depth and sample count.
  final packed = (rate << 44) | (1 << 41) |
      ((bits - 1) << 36) | (rate * seconds);
  ByteData.sublistView(bytes).setUint64(18, packed);
  return bytes;
}

http.Response _ok([Map<String, Object> data = const {}]) =>
    http.Response(jsonEncode({
      'subsonic-response': {'status': 'ok', ...data}
    }), 200, headers: {'content-type': 'application/json'});

http.Response _audio(http.Request request, List<int> bytes,
    {String mime = 'audio/flac', int? total}) {
  final range = request.headers['range'];
  final length = total ?? bytes.length;
  if (range == null) {
    return http.Response.bytes(bytes, 200, headers: {
      'content-type': mime, 'content-length': '${bytes.length}',
      'accept-ranges': 'bytes',
      'etag': '"file1"',
    });
  }
  final match = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range)!;
  final start = int.parse(match.group(1)!);
  final end = int.parse(match.group(2)!) + 1;
  return http.Response.bytes(bytes.sublist(start, end), 206, headers: {
    'content-type': mime, 'content-length': '${end - start}',
    'content-range': 'bytes $start-${end - 1}/$length',
    'accept-ranges': 'bytes',
    'etag': '"file1"',
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Optional session is empty after startup and no key persists', () async {
    final sources = AudioSources();
    await sources.ready;
    expect(sources.navidrome.connected, isFalse);
    final source = NavidromeAudioSource(clientFactory: () =>
        MockClient((request) async => _ok()));
    expect(await source.connect(_server, _key), isTrue);
    expect(source.connected, isTrue);
    expect(source.server?.query, isEmpty);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    final restored = AudioSources();
    await restored.ready;
    expect(restored.navidrome.server, isNull);
    expect(await restored.navidrome.find(_song), isNull);
    expect(SettingsRegistry.search('Navidrome').map((entry) => entry.id),
        contains('sources_servers'));
    source.dispose();
    sources.dispose();
    restored.dispose();
  });

  test('Reject insecure addresses and do not contact a server before opt-in',
      () async {
    var requests = 0;
    final source = NavidromeAudioSource(clientFactory: () =>
        MockClient((request) async {
          requests++;
          return _ok();
        }));
    for (final address in [
      'http://localhost:8096',
      'http://my-library.example',
      'https://user:pass@my-library.example',
      'https://my-library.example/?apiKey=secret',
      'https://my-library.example/#secret',
      'file:///tmp/library',
    ]) {
      expect(await source.connect(address, _key), isFalse);
    }
    expect(await source.connect(_server, ''), isFalse);
    expect(await source.find(_song), isNull);
    expect(requests, 0);
    source.dispose();
  });

  test('Uses a private raw FLAC byte source after exact match + real header',
      () async {
    final bytes = _flac();
    final paths = <String>[];
    final source = NavidromeAudioSource(clientFactory: () =>
        MockClient((request) async {
          paths.add(request.url.path);
          expect(request.url.scheme, 'https');
          expect(request.url.host, 'my-library.example');
          expect(request.followRedirects, isFalse);
          if (request.url.path.endsWith('/stream')) {
            expect(request.url.queryParameters['apiKey'], _key);
            expect(request.url.queryParameters['format'], 'raw');
            expect(request.url.queryParameters['id'], 'track-1');
            return _audio(request, bytes);
          }
          expect(request.method, 'POST');
          expect(request.url.hasQuery, isFalse);
          expect(request.bodyFields['apiKey'], _key);
          expect(request.bodyFields.containsKey('p'), isFalse);
          if (request.url.path.endsWith('/ping')) return _ok();
          expect(request.bodyFields['query'], _song.title);
          return _ok({'searchResult3': {'song': [_match]}});
        }));
    expect(await source.connect(_server, _key), isTrue);
    final track = await source.find(_song);
    expect(track, isNotNull);
    expect(track!.sampleRate, 96000);
    expect(track.bitDepth, 24);
    expect(track.opaqueUri.scheme, 'navidrome');
    expect(track.opaqueUri.toString(), isNot(contains(_key)));
    expect(track.opaqueUri.toString(), isNot(contains('my-library.example')));
    final media = track.audioSource();
    final initial = await media.request(0, 42);
    expect(initial.contentType, 'audio/flac');
    expect(initial.sourceLength, bytes.length);
    expect(initial.offset, 0);
    expect(await initial.stream.expand((chunk) => chunk).toList(),
        bytes.sublist(0, 42));
    final seek = await media.request(60, 100);
    expect(seek.offset, 60);
    expect(await seek.stream.expand((chunk) => chunk).toList(),
        bytes.sublist(60, 100));
    final full = await media.request();
    expect(full.sourceLength, isNull);
    expect(full.offset, isNull);
    expect(full.contentLength, bytes.length);
    expect(await full.stream.expand((chunk) => chunk).toList(), bytes);
    expect(paths, [
      '/music/rest/ping', '/music/rest/search3', '/music/rest/stream',
      '/music/rest/stream', '/music/rest/stream', '/music/rest/stream',
    ]);
    source.disconnect();
    await expectLater(media.request(0, 42), throwsStateError);
    source.dispose();
  });

  test('Refuses ambiguous versions, missing album/duration, and lossy files',
      () async {
    var streamRequests = 0;
    List<Map<String, Object>> matches = [];
    final source = NavidromeAudioSource(clientFactory: () =>
        MockClient((request) async {
          if (request.url.path.endsWith('/ping')) return _ok();
          if (request.url.path.endsWith('/stream')) {
            streamRequests++;
            return _audio(request, _flac());
          }
          return _ok({'searchResult3': {'song': matches}});
        }));
    expect(await source.connect(_server, _key), isTrue);
    for (final rows in [
      [{..._match, 'title': 'Song Name (Live)'}],
      [{..._match, 'album': 'Different Album'}],
      [{..._match, 'artist': 'Another Artist'}],
      [{..._match, 'duration': 219}],
      [{..._match, 'suffix': 'mp3'}],
      [{..._match}..remove('duration')],
      [_match, {..._match, 'id': 'different-recording'}],
    ]) {
      matches = rows;
      expect(await source.find(_song), isNull);
    }
    final missingAlbum = Song.fromJson({..._song.toJson(), 'album': ''});
    expect(await source.find(missingAlbum), isNull);
    expect(streamRequests, 0);
    source.dispose();
  });

  test('Fail closed on redirect, false FLAC claim, bad size or sample duration',
      () async {
    var mode = 'redirect';
    final source = NavidromeAudioSource(clientFactory: () =>
        MockClient((request) async {
          expect(request.url.host, 'my-library.example');
          expect(request.followRedirects, isFalse);
          if (request.url.path.endsWith('/ping')) return _ok();
          if (request.url.path.endsWith('/search3')) {
            return _ok({'searchResult3': {'song': [_match]}});
          }
          switch (mode) {
            case 'redirect':
              return http.Response('', 302,
                  headers: {'location': 'https://unrelated.example'});
            case 'codec':
              return _audio(request, _flac(), mime: 'audio/mpeg');
            case 'header':
              return _audio(request, Uint8List(128));
            case 'size':
              return _audio(request, _flac(), total: 999);
            default:
              return _audio(request, _flac(seconds: 180));
          }
        }));
    expect(await source.connect(_server, _key), isTrue);
    for (final value in ['redirect', 'codec', 'header', 'size', 'duration']) {
      mode = value;
      expect(await source.find(_song), isNull, reason: value);
    }
    source.dispose();
  });
}
