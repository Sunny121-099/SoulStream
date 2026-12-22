import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/audio_sources.dart';

const _song = Song(
  id: 'yt_test',
  title: 'Song Name',
  artist: 'Artist A, Artist B',
  album: 'Original Album',
  imageUrl: '',
  audioUrl: 'https://music.youtube.com/watch?v=12345678901',
  duration: Duration(seconds: 215),
  youtubeVideoId: '12345678901',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Migrates the old high preference and keeps the new high independent', () async {
    SharedPreferences.setMockInitialValues({'soulstream_stream_quality': 'high'});
    final sources = AudioSources();
    await sources.ready;
    expect(sources.streamQuality, AudioQuality.lossless);
    await sources.setQuality(AudioQuality.high, forDownloads: false);
    final restored = AudioSources();
    await restored.ready;
    expect(restored.streamQuality, AudioQuality.high);
    expect(restored.downloadQuality, AudioQuality.high);
  });

  test('Starts without servers and persists independent quality choices',
      () async {
    final sources = AudioSources();
    await sources.ready;
    expect(
        await sources.candidates(_song, AudioQuality.high).toList(), isEmpty);
    expect(sources.canDownloadMusic, isFalse);
    final endpoint = AudioSources.parseEndpoint('https://addon.example/api/');
    expect(AudioSources.parseEndpoint('http://addon.example'), isNull);
    expect(
        AudioSources.parseEndpoint('https://user:pass@addon.example'), isNull);
    expect(AudioSources.parseEndpoint('http://localhost:8080'), isNotNull);
    await sources.setEndpoint(AudioEndpoint.spotiflac, endpoint);
    await sources.setQuality(AudioQuality.low, forDownloads: false);

    final reloaded = AudioSources();
    await reloaded.ready;
    expect(reloaded.endpoint(AudioEndpoint.spotiflac), endpoint);
    expect(reloaded.streamQuality, AudioQuality.low);
    expect(reloaded.downloadQuality, AudioQuality.high);
    expect(reloaded.canDownloadMusic, isTrue);
    await reloaded.setQuality(AudioQuality.low, forDownloads: true);
    expect(reloaded.canDownloadMusic, isFalse);
  });

  test('Lossless download preference remains independent across reload', () async {
    final sources = AudioSources();
    await sources.ready;
    expect(sources.downloadQuality, AudioQuality.high);
    await sources.setQuality(AudioQuality.low, forDownloads: false);
    await sources.setQuality(AudioQuality.lossless, forDownloads: true);
    final restored = AudioSources();
    await restored.ready;
    expect(restored.downloadQuality, AudioQuality.lossless);
    expect(restored.streamQuality, AudioQuality.low);
    expect((await SharedPreferences.getInstance()).getString('soulstream_download_quality'), 'lossless');
  });

  test('Matches a recording and tries TIDAL if Qobuz audio is unusable',
      () async {
    final sources = AudioSources();
    await sources.setEndpoint(
        AudioEndpoint.spotiflac, Uri.https('addon.example'));
    final requests = <Uri>[];
    final candidates = await http.runWithClient(
      () => sources.candidates(_song, AudioQuality.high).toList(),
      () => MockClient((request) async {
        final url = request.url;
        requests.add(url);
        if (url.host == 'media.example') return _media(request);
        if (url.path == '/search') {
          return _json({
            'tracks': [
              _track('qobuz:1', title: 'Song Name (Live)'),
              _track('qobuz:2', seconds: 112),
              _track('qobuz:3', artist: 'Different Artist'),
              _track('qobuz:4'),
              _track('tidal:5'),
            ],
          });
        }
        if (url.path == '/stream/qobuz:4') {
          return _json({
            'url': 'https://media.example/qobuz.flac',
            'codec': 'flac',
            'encrypted': true,
          });
        }
        expect(url.path, '/stream/tidal:5');
        expect(url.queryParameters['quality'], 'low');
        return _json({
          'url': 'https://media.example/tidal.flac',
          'codec': 'flac',
          'bitDepth': 16,
          'sampleRate': 44100,
        });
      }),
    );
    expect(requests.first.queryParameters['q'], 'Song Name Artist A, Artist B');
    expect(candidates.single.source, 'TIDAL');
    expect(candidates.single.bitDepth, 16);
  });

  test('The independent HiFi endpoint backs up an unavailable add-on',
      () async {
    final sources = AudioSources();
    await sources.setEndpoint(
        AudioEndpoint.spotiflac, Uri.https('addon.example'));
    await sources.setEndpoint(
        AudioEndpoint.tidal, Uri.https('hifi.example', '/api'));
    final calls = <String>[];
    final result = await http.runWithClient(
      () => sources.candidates(_song, AudioQuality.high).first,
      () => MockClient((request) async {
        calls.add(request.url.host);
        if (request.url.host == 'media.example') return _media(request);
        if (request.url.host == 'addon.example') return http.Response('', 503);
        return _hifi(request);
      }),
    );
    expect(calls, containsAll(['hifi.example', 'addon.example', 'media.example']));
    expect(result.codec, 'FLAC');
  });

  test('Follows the HiFi server playback queue', () async {
    final sources = AudioSources();
    await sources.setEndpoint(
        AudioEndpoint.tidal, Uri.https('hifi.example', '/api'));
    final paths = <String>[];
    final result = await http.runWithClient(
      () => sources.candidates(_song, AudioQuality.high).first,
      () => MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.host == 'media.example') return _media(request);
        if (request.url.path == '/api/track/') {
          return http.Response(
            '{"status":"pending","requestId":"queue-1"}',
            202,
            headers: {'Retry-After': '1'},
          );
        }
        if (request.url.path == '/api/playback/requests/queue-1') {
          return _hifi(http.Request(
              'GET',
              Uri.https(
                  'hifi.example', '/api/track/', {'quality': 'LOSSLESS'})));
        }
        return _hifi(request);
      }),
    );
    expect(result.codec, 'FLAC');
    expect(paths,
        ['/api/search/', '/api/track/', '/api/playback/requests/queue-1', '/track.flac']);
  });

  test('Low download quality requests AAC and skips the FLAC add-on', () async {
    final sources = AudioSources();
    await sources.setEndpoint(
        AudioEndpoint.spotiflac, Uri.https('addon.example'));
    await sources.setEndpoint(
        AudioEndpoint.tidal, Uri.https('hifi.example', '/api'));
    final result = await http.runWithClient(
      () => sources.candidates(_song, AudioQuality.low).first,
      () => MockClient((request) async {
        expect(request.url.host, 'hifi.example');
        return _hifi(request, low: true);
      }),
    );
    expect(result.codec, 'AAC');
    expect(result.uri.path, '/track.m4a');
  });

  test('High accepts ALAC and WAV returned by a configured source', () async {
    final sources = AudioSources();
    await sources.setEndpoint(
        AudioEndpoint.spotiflac, Uri.https('addon.example'));
    final candidates = await http.runWithClient(
      () => sources.candidates(_song, AudioQuality.high).toList(),
      () => MockClient((request) async {
        if (request.url.host == 'media.example') return _media(request);
        if (request.url.path == '/search') {
          return _json({
            'tracks': [_track('qobuz:1'), _track('tidal:2')]
          });
        }
        final qobuz = request.url.path.endsWith('qobuz:1');
        return _json({
          'url': qobuz
              ? 'https://media.example/lossless.m4a'
              : 'https://media.example/lossless.wav',
          'codec': qobuz ? 'alac' : 'pcm_s24le',
        });
      }),
    );
    expect(candidates.map((audio) => audio.codec), ['ALAC', 'WAV']);
  });
  test('A stalled add-on cannot consume the independent HiFi budget', () async {
    final sources = AudioSources();
    await sources.setEndpoint(AudioEndpoint.spotiflac, Uri.https('addon.example'));
    await sources.setEndpoint(AudioEndpoint.tidal, Uri.https('hifi.example', '/api'));
    final opened = Completer<void>();
    final delayed = Completer<http.Response>();
    final result = await http.runWithClient(
      () => sources.candidates(_song, AudioQuality.lossless,
          lookupTimeout: const Duration(seconds: 2),
          lookupBudget: const Duration(seconds: 3)).first,
      () => MockClient((request) async {
        if (request.url.host == 'addon.example') {
          if (!opened.isCompleted) opened.complete();
          return delayed.future;
        }
        await opened.future;
        if (request.url.host == 'media.example') return _media(request);
        return _hifi(request);
      }),
    );
    expect(result.source, 'TIDAL');
    expect(delayed.isCompleted, isFalse);
    delayed.complete(http.Response('', 503));
  });

  test('Provider FLAC label cannot override actual lossy data or claimed depth',
      () async {
    final sources = AudioSources();
    await sources.setEndpoint(AudioEndpoint.spotiflac, Uri.https('addon.example'));
    final requests = <String>[];
    final candidates = await http.runWithClient(
      () => sources.candidates(_song, AudioQuality.lossless).toList(),
      () => MockClient((request) async {
        if (request.url.path == '/search') {
          return _json({'tracks': [_track('qobuz:1'), _track('tidal:2')]});
        }
        if (request.url.host == 'media.example') {
          requests.add(request.url.path);
          if (request.url.path == '/fake.flac') {
            return http.Response.bytes(List.filled(42, 0xff), 200);
          }
          return _media(request);
        }
        final fake = request.url.path.endsWith('qobuz:1');
        return _json({
          'url': 'https://media.example/${fake ? 'fake' : 'real'}.flac',
          'codec': 'flac',
          'bitDepth': 32,
          'sampleRate': 192000,
        });
      }),
    );
    expect(requests, ['/fake.flac', '/real.flac']);
    expect(candidates.single.source, 'TIDAL');
    expect(candidates.single.bitDepth, 16);
    expect(candidates.single.sampleRate, 44100);
    expect(candidates.single.bitrate, isNull);
  });

  test('Strict default rejects incomplete artist, duration and unavailable matches',
      () async {
    final sources = AudioSources();
    await sources.setEndpoint(AudioEndpoint.spotiflac, Uri.https('addon.example'));
    final candidates = await http.runWithClient(
      () => sources.candidates(_song, AudioQuality.lossless).toList(),
      () => MockClient((request) async {
        expect(request.url.path, '/search');
        return _json({'tracks': [
          _track('qobuz:1', artist: 'Artist A'),
          _track('tidal:2', seconds: 218),
          {..._track('amazon:3'), 'available': false},
        ]});
      }),
    );
    expect(candidates, isEmpty);
  });

  test('Rejects playback URL redirection without contacting target', () async {
    final sources = AudioSources();
    await sources.setEndpoint(AudioEndpoint.spotiflac, Uri.https('addon.example'));
    final candidates = await http.runWithClient(
      () => sources.candidates(_song, AudioQuality.lossless).toList(),
      () => MockClient((request) async {
        expect(request.followRedirects, isFalse);
        if (request.url.path == '/search') {
          return _json({'tracks': [_track('qobuz:1')]});
        }
        if (request.url.host == 'addon.example') {
          return _json({'url': 'https://media.example/redirection', 'codec': 'flac'});
        }
        expect(request.url.host, 'media.example');
        return http.Response('', 302, headers: {'location': 'https://other.example/secret'});
      }),
    );
    expect(candidates, isEmpty);
  });

}

Map<String, Object> _track(
  String id, {
  String title = 'Song Name',
  String artist = 'Artist A, Artist B',
  int seconds = 215,
}) =>
    {'id': id, 'title': title, 'artist': artist, 'duration': seconds};

http.Response _json(Object data) => http.Response(jsonEncode(data), 200,
    headers: {'content-type': 'application/json'});

http.Response _hifi(http.Request request, {bool low = false}) {
  if (request.url.path == '/api/search/') {
    return _json({
      'data': {
        'items': [_track('5')]
      }
    });
  }
  expect(request.url.path, '/api/track/');
  expect(request.url.queryParameters['quality'], low ? 'LOW' : 'LOSSLESS');
  return _json({
    'data': {
      'assetPresentation': 'FULL',
      'manifestMimeType': 'application/vnd.tidal.bts',
      'manifest': base64Encode(utf8.encode(jsonEncode({
        'encryptionType': 'NONE',
        'codecs': low ? 'mp4a.40.2' : 'flac',
        'urls': ['https://media.example/track.${low ? 'm4a' : 'flac'}'],
      }))),
    },
  });
}

http.Response _media(http.Request request) {
  expect(request.followRedirects, isFalse);
  expect(request.headers['Range'] ?? request.headers['range'], 'bytes=0-65535');
  final bytes = switch (request.url.path.split('.').last) {
    'flac' => _flac(),
    'wav' => _wav(),
    'm4a' => _alac(),
    _ => throw StateError('Unexpected media fixture'),
  };
  return http.Response.bytes(bytes, 200);
}

List<int> _flac() {
  final bytes = Uint8List(42);
  bytes.setAll(0, 'fLaC'.codeUnits);
  bytes[4] = 0x80;
  bytes[7] = 34;
  const rate = 44100;
  bytes[18] = rate >> 12;
  bytes[19] = (rate >> 4) & 255;
  bytes[20] = ((rate & 15) << 4) | 2;
  bytes[21] = 15 << 4;
  return bytes;
}

List<int> _wav() {
  final bytes = Uint8List(36);
  bytes.setAll(0, 'RIFF'.codeUnits);
  bytes.setAll(8, 'WAVEfmt '.codeUnits);
  final data = ByteData.sublistView(bytes);
  data.setUint32(4, 28, Endian.little);
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 2, Endian.little);
  data.setUint32(24, 48000, Endian.little);
  data.setUint16(34, 24, Endian.little);
  return bytes;
}

List<int> _box(String type, List<int> payload) {
  final size = ByteData(4)..setUint32(0, payload.length + 8);
  return [...size.buffer.asUint8List(), ...type.codeUnits, ...payload];
}

List<int> _alac() {
  var box = _box('alac', List.filled(28, 0));
  box = _box('stsd', [0, 0, 0, 0, 0, 0, 0, 1, ...box]);
  for (final type in ['stbl', 'minf', 'mdia', 'trak', 'moov']) {
    box = _box(type, box);
  }
  return [..._box('ftyp', List.filled(12, 0)), ...box];
}
